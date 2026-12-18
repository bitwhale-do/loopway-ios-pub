import 'dart:async';

import '../config/app_config.dart';
import '../data/track_store.dart';
import '../models/run_finish.dart';
import '../models/track_point.dart';
import '../models/track_upload.dart';
import '../utils/geo.dart';
import 'api_client.dart';
import 'location_service.dart';
import 'run_sensor_service.dart';

enum RunStatus { idle, running, paused }

/// A3 页面渲染所需的不可变快照。
class RunSnapshot {
  const RunSnapshot({
    required this.status,
    required this.runId,
    required this.startedAt,
    required this.elapsedSeconds,
    required this.distanceM,
    required this.sampleCount,
    required this.points,
    required this.lastAckedSeq,
    required this.pendingCount,
    required this.closeGapM,
    required this.isClosed,
    required this.message,
    required this.busy,
    required this.motion,
    required this.foregroundActive,
  });

  final RunStatus status;
  final String? runId;
  final DateTime? startedAt;
  final int elapsedSeconds;
  final double distanceM;
  final int sampleCount;
  final List<TrackPoint> points;
  final int lastAckedSeq;
  final int pendingCount;
  final double closeGapM;
  final bool isClosed;
  final String? message;
  final bool busy;

  /// 运动传感器读数（步数/步频/心率）；无硬件时为 0，UI 显示「—」。
  final MotionReading motion;
  /// 前台保活服务是否已启动（锁屏采集状态）。
  final bool foregroundActive;

  String get statusLabel {
    switch (status) {
      case RunStatus.running:
        return 'RUNNING';
      case RunStatus.paused:
        return 'PAUSED';
      case RunStatus.idle:
        return 'IDLE';
    }
  }
}

class FlushResult {
  const FlushResult({required this.ok, this.accepted = 0, this.error});

  final bool ok;
  final int accepted;
  final String? error;
}

/// 定位采样 → SQLite 缓冲 → 30s 批量上传 → 结束结算 的编排核心。
///
/// 关键约束：
///  - 采样 2s 或 5m（取或），精度 >30m / 速度 >20km/h 的点直接丢弃；
///  - 上传携带 run_id + last_seq，服务端按 (run_id, seq) 去重并增量补传；
///  - 结束构造 RunFinishRequest（含 track_hash）走 mock 或真实结算；
///  - 领地是否成立完全由服务端判定，客户端只展示服务端结果。
class TrackPipeline {
  TrackPipeline({
    required this.store,
    required this.location,
    required this.api,
    required this.config,
    RunSensorService? sensors,
  }) : sensors = sensors ?? RunSensorService();

  final TrackStore store;
  final LocationSource location;
  final ApiClient api;
  final AppConfig config;
  final RunSensorService sensors;

  final StreamController<RunSnapshot> _controller =
      StreamController<RunSnapshot>.broadcast();

  StreamSubscription<PositionSample>? _sampleSub;
  Timer? _sampleTimer;
  Timer? _uploadTimer;
  Timer? _clockTimer;

  RunStatus _status = RunStatus.idle;
  String? _runId;
  DateTime? _startedAt;
  DateTime? _lastAcceptedAt;
  TrackPoint? _firstPoint;
  TrackPoint? _lastPoint;
  List<TrackPoint> _points = const <TrackPoint>[];

  int _seq = 0;
  int _elapsedSeconds = 0;
  int _lastAckedSeq = 0;
  double _distanceM = 0;
  bool _busy = false;
  String? _message;
  MotionReading _motion = MotionReading.empty();
  bool _foregroundActive = false;

  RunFinishRequest? _lastFinishRequest;
  RunFinishResponse? _lastFinishResponse;

  Stream<RunSnapshot> get snapshots => _controller.stream;
  RunSnapshot get snapshot => _buildSnapshot();
  RunFinishRequest? get lastFinishRequest => _lastFinishRequest;
  RunFinishResponse? get lastFinishResponse => _lastFinishResponse;

  /// 开始跑步：申请权限 → 生成 run_id → 启动采样/上传/计时三组定时器。
  Future<void> start() async {
    if (_status != RunStatus.idle) return;
    try {
      await location.ensureReady();
    } catch (error) {
      _message = '定位不可用：$error';
      _emit();
      return;
    }

    _runId = newRunId();
    _startedAt = DateTime.now().toUtc();
    _lastAcceptedAt = null;
    _firstPoint = null;
    _lastPoint = null;
    _points = const <TrackPoint>[];
    _seq = 0;
    _elapsedSeconds = 0;
    _lastAckedSeq = 0;
    _distanceM = 0;
    _lastFinishRequest = null;
    _lastFinishResponse = null;
    _message = null;
    _status = RunStatus.running;

    // 启动前台保活服务：锁屏可见通知 + WakeLock + 运动传感器采样。
    // 服务启动失败不阻断 GPS 主链路。
    await sensors.start();
    _foregroundActive = sensors.started;
    _motion = await sensors.read();

    _sampleSub = location.watch().listen(
          _onSample,
          onError: (Object error) {
            _message = '定位流异常：$error';
            _emit();
          },
        );

    // 静止时位置流不触发，按 2s 定时取当前位置兜底。
    _sampleTimer = Timer.periodic(
      Duration(seconds: config.sampleIntervalSeconds),
      (_) async {
        try {
          await _accept(await location.current());
        } catch (error) {
          _message = '定时采样失败：$error';
          _emit();
        }
      },
    );

    _uploadTimer = Timer.periodic(
      Duration(seconds: config.uploadBatchSeconds),
      (_) => unawaited(flush()),
    );

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_status == RunStatus.running) {
        _elapsedSeconds++;
        // 每 5 秒刷新一次传感器读数与前台通知，避免频繁 IPC。
        if (_elapsedSeconds % 5 == 0) {
          unawaited(_refreshMotion());
        }
        _emit();
      }
    });

    _emit();
  }

  void _onSample(PositionSample sample) {
    if (_status != RunStatus.running) return;
    if (sample.accuracyM > config.accuracyMaxMeters) return;
    // 速度异常点不再在本地丢弃：必须上传原始轨迹，由服务端反作弊规则判定并留证。

    // 2 秒或 5 米取或：两个条件都未满足时不记点。
    if (_lastAcceptedAt != null && _lastPoint != null) {
      final elapsedMs = sample.recordedAt.difference(_lastAcceptedAt!).inMilliseconds;
      final movedM = haversineMeters(
        _lastPoint!.lng,
        _lastPoint!.lat,
        sample.lng,
        sample.lat,
      );
      if (elapsedMs < config.sampleIntervalSeconds * 1000 &&
          movedM < config.sampleDistanceMeters) {
        return;
      }
    }
    unawaited(_accept(sample));
  }

  /// 真实位移门槛（米）。静止时 GPS 漂移通常 1–5m；低于该值不记点、
  /// 不累加里程，避免"站着不动公里数和点数还在涨"的假轨迹。
  /// 走路 2s 采样约 2.8m，故 2.0m 不会漏掉正常运动。
  static const double _minMoveMeters = 2.0;

  Future<void> _accept(PositionSample sample) async {
    final runId = _runId;
    if (runId == null || _status != RunStatus.running) return;
    if (sample.accuracyM > config.accuracyMaxMeters) return;

    final prev = _lastPoint;
    final prevAt = _lastAcceptedAt;
    final point = TrackPoint(
      seq: _seq + 1,
      lng: sample.lng,
      lat: sample.lat,
      accuracyM: sample.accuracyM,
      speedMps: sample.speedMps,
      recordedAt: sample.recordedAt,
      isMock: sample.isMock,
      provider: sample.provider,
    );

    if (prev != null && prevAt != null) {
      final movedM = distanceBetween(prev, point);
      // 1) 静止漂移：不记点、不计里程、不入库。
      if (movedM < _minMoveMeters) return;
      // 2) 异常跳点 / 模拟定位：以坐标位移与时间反算速度，
      //    不信任设备上报 speed（mock 定位会把 speed 伪造成正常值）。
      final dtMs = sample.recordedAt.difference(prevAt).inMilliseconds;
      if (dtMs > 0) {
        final speedKmh = movedM / (dtMs / 1000) * 3.6;
        if (speedKmh > config.speedMaxKmh) {
          _message = '已过滤异常速度点 ${speedKmh.toStringAsFixed(0)} km/h（反作弊）';
          _emit();
          return;
        }
      }
      _distanceM += movedM;
    }

    _seq++;
    _firstPoint ??= point;
    _lastPoint = point;
    _lastAcceptedAt = sample.recordedAt;
    _points = List<TrackPoint>.unmodifiable(<TrackPoint>[..._points, point]);

    await store.insertPoint(runId, point);
    _emit();
  }

  Future<void> _refreshMotion() async {
    _motion = await sensors.read();
    if (_foregroundActive) {
      final mins = _elapsedSeconds ~/ 60;
      final secs = _elapsedSeconds % 60;
      await sensors.updateNotification(
        '圈途 · 正在圈地 ${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}',
        '${(_distanceM / 1000).toStringAsFixed(2)} km · ${_motion.steps} 步 · ${_motion.cadenceLabel} · 锁屏持续采集',
      );
    }
    _emit();
  }

  void pause() {
    if (_status != RunStatus.running) return;
    _status = RunStatus.paused;
    _message = '已暂停，采样停止';
    _emit();
  }

  void resume() {
    if (_status != RunStatus.paused) return;
    _status = RunStatus.running;
    _lastAcceptedAt = null; // 恢复后立即接受一个点，避免长时间空档
    _message = null;
    _emit();
  }

  /// 30s 批量上传；失败时本地未确认点保留，下轮按 last_seq 补传。
  Future<FlushResult> flush() async {
    final runId = _runId;
    if (runId == null) {
      return const FlushResult(ok: true);
    }
    try {
      final points = await store.pendingPoints(
        runId,
        afterSeq: _lastAckedSeq,
      );
      if (points.isEmpty) {
        _emit();
        return const FlushResult(ok: true);
      }
      final response = await api.uploadTrack(
        TrackUploadRequest(
          runId: runId,
          lastSeq: _lastAckedSeq,
          points: points,
        ),
      );
      _lastAckedSeq = response.lastSeq;
      await store.markUploaded(runId, response.lastSeq);
      _message = '已上传 ${response.accepted} 点 · last_seq=${response.lastSeq}';
      _emit();
      return FlushResult(ok: true, accepted: response.accepted);
    } catch (error) {
      _message = '上传失败，${_points.length - _lastAckedSeq} 点待补传';
      _emit();
      return FlushResult(ok: false, error: error.toString());
    }
  }

  /// 结束跑步：上传终态 → 构造 RunFinishRequest → mock/真实结算。
  Future<RunFinishResponse> finish() async {
    final runId = _runId;
    if (runId == null || _status == RunStatus.idle) {
      throw StateError('尚未开始跑步');
    }
    if (_busy) throw StateError('正在结算，请稍候');

    _busy = true;
    _emit();
    try {
      final flushed = await flush();
      if (!flushed.ok) {
        throw StateError(flushed.error ?? '仍有未上传轨迹点');
      }

      final endedAt = DateTime.now().toUtc();
      final request = RunFinishRequest(
        runId: runId,
        startedAt: _startedAt!,
        endedAt: endedAt,
        distanceM: _distanceM,
        durationS: _elapsedSeconds,
        trackHash: trackHash(_points),
      );
      final response = await api.finishRun(request);
      _lastFinishRequest = request;
      _lastFinishResponse = response;

      if (response.validity == RunValidity.valid) {
        _status = RunStatus.idle;
        _stopTimers();
        await sensors.stop();
        _foregroundActive = false;
        await store.clearRun(runId);
        _message = response.validity.label;
      } else {
        // 失败不销毁现场：采样定时器、传感器、本地轨迹全部保留，
        // 用户可点「返回继续圈地」补足闭合后再次结算。
        _message = '${response.validity.label} · 可继续圈地后重新结算';
      }
      _emit();
      return response;
    } finally {
      _busy = false;
      _emit();
    }
  }

  /// 结算失败后续跑。服务端会把失败 run 标记为 FINISHED，
  /// 同一 run_id 再次 finish 会被幂等逻辑锁死在首次失败结果，
  /// 因此必须换新 run_id 并把已有真实轨迹整体迁移过去。
  Future<void> resumeAfterFailedFinish() async {
    final oldRunId = _runId;
    if (oldRunId == null || _status == RunStatus.idle) return;
    final nextId = newRunId();
    await store.clearRun(oldRunId);
    for (final p in _points) {
      await store.insertPoint(nextId, p);
    }
    _runId = nextId;
    _lastAckedSeq = 0;
    _lastFinishRequest = null;
    _lastFinishResponse = null;
    _message = null;
    _status = RunStatus.running;
    if (!sensors.started) {
      await sensors.start();
      _foregroundActive = sensors.started;
    }
    _emit();
  }

  /// 彻底放弃本次圈地：停止采样、清空本地缓冲与现场。
  Future<void> abandon() async {
    final runId = _runId;
    _status = RunStatus.idle;
    _stopTimers();
    await sensors.stop();
    _foregroundActive = false;
    if (runId != null) await store.clearRun(runId);
    _runId = null;
    _points = const <TrackPoint>[];
    _firstPoint = null;
    _lastPoint = null;
    _lastAcceptedAt = null;
    _distanceM = 0;
    _seq = 0;
    _elapsedSeconds = 0;
    _lastAckedSeq = 0;
    _lastFinishRequest = null;
    _lastFinishResponse = null;
    _message = '已终止本次圈地';
    _emit();
  }

  void _stopTimers() {
    _sampleSub?.cancel();
    _sampleSub = null;
    _sampleTimer?.cancel();
    _sampleTimer = null;
    _uploadTimer?.cancel();
    _uploadTimer = null;
    _clockTimer?.cancel();
    _clockTimer = null;
  }

  RunSnapshot _buildSnapshot() {
    final gap = _firstPoint != null && _lastPoint != null
        ? distanceBetween(_firstPoint!, _lastPoint!)
        : 0.0;
    return RunSnapshot(
      status: _status,
      runId: _runId,
      startedAt: _startedAt,
      elapsedSeconds: _elapsedSeconds,
      distanceM: _distanceM,
      sampleCount: _points.length,
      points: _points,
      lastAckedSeq: _lastAckedSeq,
      pendingCount:
          (_points.length - _lastAckedSeq).clamp(0, 1 << 30).toInt(),
      closeGapM: gap,
      isClosed: _points.length >= 4 && gap <= config.closeGapMaxMeters,
      message: _message,
      busy: _busy,
      motion: _motion,
      foregroundActive: _foregroundActive,
    );
  }

  void _emit() {
    if (!_controller.isClosed) _controller.add(_buildSnapshot());
  }

  void dispose() {
    _stopTimers();
    if (_foregroundActive) unawaited(sensors.stop());
    unawaited(_controller.close());
  }
}
