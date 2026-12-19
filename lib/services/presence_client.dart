import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/app_config.dart';
import '../models/presence.dart';
import '../models/track_point.dart';
import '../services/api_client.dart';
import '../services/ws_client.dart';
import '../utils/geo.dart';

/// V1 同场 Presence 客户端。
///
/// 链路：5s 心跳 → 服务端校验跑步状态与速度 → cell 级模糊坐标 → Redis TTL 20s
/// → runner.appear/move/disappear 增量下发。客户端只更新变化光点，
/// 本地再做一次 TTL 淘汰，避免断线后残留幽灵点。
class PresenceClient {
  PresenceClient({
    required this.config,
    required this.api,
    this.city = AppConfig.defaultCity,
    List<double>? bbox,
    this.ttlSeconds = 20,
    this.heartbeatSeconds = 5,
    this.maxDots = 200,
    Duration? initialBackoff,
    Duration? maxBackoff,
  })  : bbox = bbox ?? List<double>.from(AppConfig.defaultBbox),
        _initialBackoff = initialBackoff ?? const Duration(milliseconds: 800),
        _maxBackoff = maxBackoff ?? const Duration(seconds: 15);

  final AppConfig config;
  final ApiClient api;
  final String city;
  final int ttlSeconds;
  final int heartbeatSeconds;
  final int maxDots;
  final Duration _initialBackoff;
  final Duration _maxBackoff;

  final StreamController<List<RunnerDot>> _dots =
      StreamController<List<RunnerDot>>.broadcast();
  final StreamController<WsStatus> _status =
      StreamController<WsStatus>.broadcast();
  final StreamController<String> _notices = StreamController<String>.broadcast();

  Stream<List<RunnerDot>> get dots => _dots.stream;
  Stream<WsStatus> get status => _status.stream;
  Stream<String> get notices => _notices.stream;

  WsStatus _statusValue = WsStatus.disconnected;
  WsStatus get currentStatus => _statusValue;

  List<RunnerDot> _items = <RunnerDot>[];
  List<RunnerDot> get current => List<RunnerDot>.unmodifiable(_items);
  int _overflow = 0;
  int get overflow => _overflow;

  List<double> bbox;
  String visibility = 'TEAM_ONLY';

  String? _runId;
  TrackPoint? _lastPoint;
  TrackPoint? _lastSentPoint;
  int _lastHeartbeatMs = 0;
  int _rejectStreak = 0;
  int _lastRejectNoticeMs = 0;
  static const _rejectNoticeThreshold = 3;
  static const _rejectNoticeCooldownMs = 30000;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _messageSub;
  Timer? _retry;
  Timer? _heartbeatTimer;
  Timer? _cleanupTimer;
  bool _closed = false;
  Duration _backoff = const Duration(milliseconds: 800);

  Uri get _uri {
    final base = Uri.parse(config.baseUrl);
    final scheme = base.scheme == 'https' ? 'wss' : 'ws';
    final params = <String, String>{
      'city': city,
      'bbox': bbox.map((v) => v.toStringAsFixed(6)).join(','),
    };
    if (config.authToken.isNotEmpty) params['token'] = config.authToken;
    return Uri.parse(
      '$scheme://${base.host}${base.hasPort ? ':${base.port}' : ''}/ws/presence',
    ).replace(queryParameters: params);
  }

  Future<void> connect() async {
    if (_closed) return;
    if (config.mockMode) {
      _setStatus(WsStatus.disabled);
      _startMockDots();
      return;
    }
    _setStatus(WsStatus.connecting);
    try {
      final socket = await WebSocket.connect(_uri.toString());
      if (_closed) {
        socket.close();
        return;
      }
      _socket = socket;
      _backoff = _initialBackoff;
      _setStatus(WsStatus.connected);
      _messageSub = socket.listen(
        _onMessage,
        onError: (Object error) => _scheduleReconnect('$error'),
        onDone: () => _scheduleReconnect('连接关闭'),
        cancelOnError: true,
      );
      _startTimers();
      await _loadSnapshot();
    } catch (error) {
      _scheduleReconnect('$error');
    }
  }

  void _startTimers() {
    _heartbeatTimer?.cancel();
    _cleanupTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      Duration(seconds: heartbeatSeconds),
      (_) => _sendHeartbeat(force: true),
    );
    _cleanupTimer = Timer.periodic(const Duration(seconds: 1), (_) => _cleanup());
  }

  Future<void> _loadSnapshot() async {
    try {
      final response = await api.listPresence(bbox: bbox, city: city);
      _merge(response.items);
    } catch (_) {
      // 快照失败不影响 WS 增量；重连后会再拉一次。
    }
  }

  void _onMessage(dynamic raw) {
    Map<String, dynamic> json;
    try {
      json = (jsonDecode(raw as String) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }
    switch (json['event'] as String?) {
      case 'presence.snapshot':
        final items = (json['data']?['items'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((m) => RunnerDot.fromJson(m.cast<String, dynamic>()))
            .toList();
        _merge(items);
        _rejectStreak = 0;
      case 'runner.appear':
      case 'runner.move':
        final data = json['data'];
        if (data is Map) {
          _merge(<RunnerDot>[RunnerDot.fromJson(data.cast<String, dynamic>())]);
        }
        _rejectStreak = 0;
      case 'runner.disappear':
        final code = json['data']?['dot_code'] as String?;
        if (code != null && code.isNotEmpty) {
          _items = _items.where((d) => d.dotCode != code).toList();
          _emit();
        }
      case 'presence.rejected':
        // 室内/高楼 GPS 漂移偶发一次不必打扰：连续多次且在冷却期外才提示。
        _rejectStreak++;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (_rejectStreak >= _rejectNoticeThreshold &&
            now - _lastRejectNoticeMs >= _rejectNoticeCooldownMs) {
          _lastRejectNoticeMs = now;
          _notices.add('定位信号波动，同场位置暂未同步，不影响轨迹与积分');
        }
      default:
        break;
    }
  }

  void _merge(List<RunnerDot> incoming) {
    if (incoming.isEmpty) return;
    final byCode = <String, RunnerDot>{for (final d in _items) d.dotCode: d};
    for (final dot in incoming) {
      if (dot.dotCode.isEmpty) continue;
      final old = byCode[dot.dotCode];
      if (old == null || dot.updatedAt >= old.updatedAt) {
        byCode[dot.dotCode] = dot;
      }
    }
    _items = byCode.values.toList();
    _emit();
  }

  void _cleanup() {
    final now = DateTime.now().toUtc();
    final ttl = Duration(seconds: ttlSeconds);
    final kept = _items.where((d) => !d.expired(now, ttl)).toList();
    if (kept.length != _items.length) {
      _items = kept;
      _emit();
    }
  }

  void _emit() {
    final sorted = List<RunnerDot>.from(_items)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _overflow = sorted.length > maxDots ? sorted.length - maxDots : 0;
    final visible = sorted.take(maxDots).toList();
    if (!_dots.isClosed) _dots.add(List<RunnerDot>.unmodifiable(visible));
  }

  /// 跑步开始：绑定 run_id 并立即发第一次心跳。
  void setRun(String runId) {
    _runId = runId;
    _lastSentPoint = null;
    _rejectStreak = 0;
    _sendHeartbeat(force: true);
  }

  /// 随轨迹采样更新服务端可见位置；有节流，不会每次采样都发心跳。
  void updatePoint(TrackPoint point) {
    _lastPoint = point;
    _sendHeartbeat();
  }

  void _sendHeartbeat({bool force = false}) {
    final runId = _runId;
    final point = _lastPoint;
    final socket = _socket;
    if (runId == null || point == null || socket == null || _closed) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final elapsedMs = now - _lastHeartbeatMs;
    if (!force && elapsedMs < (heartbeatSeconds * 1000 - 400)) return;
    _lastHeartbeatMs = now;
    // B：上报坐标做限速钳制，避免室内 GPS 漂移被服务端判超速、拒绝广播。
    // 只影响同场光点上报，不改真实轨迹采样与结算。
    final sent = _clampHeartbeatPoint(point, elapsedMs);
    _lastSentPoint = sent;
    socket.add(jsonEncode(<String, dynamic>{
      'type': 'heartbeat',
      'run_id': runId,
      'lng': sent.lng,
      'lat': sent.lat,
      'accuracy_m': sent.accuracyM,
      'visibility': visibility,
    }));
  }

  /// 相邻心跳位移超过合理奔跑速度时，按上次上报点做线性回拉。
  /// 服务端阈值约 30km/h，这里按 25km/h 留余量，从根本上减少漂移误判。
  TrackPoint _clampHeartbeatPoint(TrackPoint p, int elapsedMs) {
    final prev = _lastSentPoint;
    if (prev == null) return p;
    final dtSec = (elapsedMs / 1000).clamp(1.0, 60.0);
    final maxM = 25.0 / 3.6 * dtSec;
    final distM = haversineMeters(prev.lng, prev.lat, p.lng, p.lat);
    if (distM <= maxM || distM == 0) return p;
    final ratio = maxM / distM;
    return TrackPoint(
      seq: p.seq,
      lng: prev.lng + (p.lng - prev.lng) * ratio,
      lat: prev.lat + (p.lat - prev.lat) * ratio,
      accuracyM: p.accuracyM,
      recordedAt: p.recordedAt,
      speedMps: p.speedMps,
      isMock: p.isMock,
      provider: p.provider,
      interpolated: p.interpolated,
    );
  }

  /// 结束跑步：立即上报 stop，服务端清 Redis，不等 TTL。
  void stopRun() {
    _runId = null;
    _lastPoint = null;
    final socket = _socket;
    if (socket != null && !_closed) {
      socket.add(jsonEncode(<String, dynamic>{'type': 'stop'}));
    }
  }

  /// 切换隐私级别，切换立即生效（HTTP 路径保证 WS 断线时也能生效）。
  Future<void> setVisibility(String next, {bool persist = true}) async {
    visibility = next == 'OFF' || next == 'CITY' ? next : 'TEAM_ONLY';
    final socket = _socket;
    if (socket != null && !_closed) {
      socket.add(jsonEncode(<String, dynamic>{
        'type': 'visibility', 'visibility': visibility,
      }));
    }
    if (!persist || config.mockMode) return;
    try {
      await api.updatePresenceVisibility(visibility: visibility, city: city);
    } catch (_) {
      // WS 已下发，HTTP 失败只影响跨设备即时性。
    }
  }

  void updateBBox(List<double> next) {
    if (next.length != 4) return;
    bbox = next;
    final socket = _socket;
    if (socket != null && !_closed) {
      socket.add(jsonEncode(<String, dynamic>{
        'type': 'bbox',
        'bbox': next.map((v) => v.toStringAsFixed(6)).join(','),
      }));
    }
  }

  void _startMockDots() {
    // mock 模式用两个 cell 级假点验证渲染，不发网络请求。
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    _items = <RunnerDot>[
      RunnerDot(dotCode: 'P-MOCK1', lng: 104.062, lat: 30.672, updatedAt: now, visibility: 'CITY', isTeammate: true, userCode: 'R-0042'),
      RunnerDot(dotCode: 'P-MOCK2', lng: 104.083, lat: 30.668, updatedAt: now, visibility: 'CITY'),
    ];
    _emit();
  }

  void _scheduleReconnect(String reason) {
    if (_closed) return;
    _messageSub?.cancel();
    _messageSub = null;
    _socket?.close();
    _socket = null;
    _heartbeatTimer?.cancel();
    _cleanupTimer?.cancel();
    _setStatus(WsStatus.disconnected);
    _retry?.cancel();
    _retry = Timer(_backoff, () {
      _backoff *= 2;
      if (_backoff > _maxBackoff) _backoff = _maxBackoff;
      unawaited(connect());
    });
  }

  void _setStatus(WsStatus next) {
    if (_statusValue == next) return;
    _statusValue = next;
    if (!_status.isClosed) _status.add(next);
  }

  void dispose() {
    _closed = true;
    _retry?.cancel();
    _heartbeatTimer?.cancel();
    _cleanupTimer?.cancel();
    _messageSub?.cancel();
    _socket?.close();
    _setStatus(WsStatus.disabled);
    unawaited(_dots.close());
    unawaited(_status.close());
    unawaited(_notices.close());
  }
}
