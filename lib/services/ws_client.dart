import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/app_config.dart';

/// WS 连接状态，供 UI 展示"实时链路"健康度。
enum WsStatus { connecting, connected, disconnected, disabled }

/// 服务端推送的领地增量事件（对齐技术方案 3.5 事件协议）：
///   {"event":"territory.updated","seq":4821,"city":"chengdu",
///    "data":{"id":"t_991","geom":{...},"status":"PROTECTED","version":7}}
class TerritoryEvent {
  const TerritoryEvent({
    required this.event,
    required this.seq,
    required this.city,
    required this.data,
    required this.receivedAt,
  });

  final String event;
  final int seq;
  final String city;
  final Map<String, dynamic> data;
  final DateTime receivedAt;

  String get territoryId => data['id'] as String? ?? '';
  int get version {
    final v = data['version'];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return 0;
  }

  bool get isUpdated => event == 'territory.updated';
  bool get isLost => event == 'territory.lost';
  bool get isRenewalReady => event == 'renewal.ready';

  factory TerritoryEvent.fromJson(Map<String, dynamic> json) {
    return TerritoryEvent(
      event: json['event'] as String? ?? '',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      city: json['city'] as String? ?? '',
      data: (json['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{},
      receivedAt: DateTime.now().toUtc(),
    );
  }
}

/// P2 WebSocket 客户端。
///
/// 设计要点（技术方案 3.5 一致性约束）：
///  - seq 单调递增，客户端只接受 seq > 已见最大 seq 的事件；
///  - 同一领地的 version 必须递增，丢弃旧版本；
///  - 断线指数退避重连，重连成功后调用方应主动拉一次 /api/territories?version=
///    做增量同步（本类通过 onReconnect 回调通知，不直接依赖 ApiClient）。
///  - mock 模式下不建连，状态为 disabled。
class TerritoryWsClient {
  TerritoryWsClient({
    required this.config,
    String? city,
    Duration? initialBackoff,
    Duration? maxBackoff,
  })  : city = city ?? AppConfig.defaultCity,
        _initialBackoff = initialBackoff ?? const Duration(milliseconds: 500),
        _maxBackoff = maxBackoff ?? const Duration(seconds: 15);

  final AppConfig config;
  final String city;
  final Duration _initialBackoff;
  final Duration _maxBackoff;

  final StreamController<TerritoryEvent> _events =
      StreamController<TerritoryEvent>.broadcast();
  final StreamController<WsStatus> _status =
      StreamController<WsStatus>.broadcast();

  Stream<TerritoryEvent> get events => _events.stream;
  Stream<WsStatus> get status => _status.stream;
  WsStatus get currentStatus => _statusValue;
  int get lastSeq => _lastSeq;
  int get eventCount => _eventCount;

  WsStatus _statusValue = WsStatus.disconnected;
  WebSocket? _socket;
  Timer? _retry;
  StreamSubscription<dynamic>? _messageSub;
  bool _closed = false;
  Duration _backoff = const Duration(milliseconds: 500);
  int _lastSeq = 0;
  int _eventCount = 0;
  final Map<String, int> _territoryVersion = <String, int>{};

  /// 重连成功回调：调用方据此拉取 ?version= 增量，避免断线期间漏事件。
  void Function()? onReconnect;

  Uri get _uri {
    final base = Uri.parse(config.wsUrl);
    final params = Map<String, String>.from(base.queryParameters)..['city'] = city;
    if (config.authToken.isNotEmpty) {
      // WS 握手不能带 Authorization 头，用 query token（服务端 middleware 兼容解析）。
      params['token'] = config.authToken;
    }
    return base.replace(queryParameters: params);
  }

  Future<void> connect() async {
    if (_closed) return;
    if (config.mockMode) {
      _setStatus(WsStatus.disabled);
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
      final isReconnect = _lastSeq > 0;
      _setStatus(WsStatus.connected);
      if (isReconnect) onReconnect?.call();

      _messageSub = socket.listen(
        _onMessage,
        onError: (Object error) => _scheduleReconnect('$error'),
        onDone: () => _scheduleReconnect('连接关闭'),
        cancelOnError: true,
      );
    } catch (error) {
      _scheduleReconnect('$error');
    }
  }

  void _onMessage(dynamic raw) {
    Map<String, dynamic> json;
    try {
      json = (jsonDecode(raw as String) as Map).cast<String, dynamic>();
    } catch (_) {
      return; // 忽略非 JSON 帧（如 ping/pong 文本）
    }
    final event = TerritoryEvent.fromJson(json);
    if (event.seq <= _lastSeq) return; // 全局 seq 去重
    _lastSeq = event.seq;

    // 领地版本去重：同 id 的 version 必须严格递增。
    final id = event.territoryId;
    if (id.isNotEmpty) {
      final seen = _territoryVersion[id] ?? 0;
      if (event.version <= seen) return;
      _territoryVersion[id] = event.version;
    }
    _eventCount++;
    _events.add(event);
  }

  void _scheduleReconnect(String reason) {
    if (_closed) return;
    _messageSub?.cancel();
    _messageSub = null;
    _socket?.close();
    _socket = null;
    _setStatus(WsStatus.disconnected);
    _retry?.cancel();
    _retry = Timer(_backoff, () {
      _backoff = _backoff * 2;
      if (_backoff > _maxBackoff) _backoff = _maxBackoff;
      connect();
    });
  }

  void _setStatus(WsStatus next) {
    if (_statusValue == next) return;
    _statusValue = next;
    if (!_status.isClosed) _status.add(next);
  }

  /// 主动断开，不再重连。
  void dispose() {
    _closed = true;
    _retry?.cancel();
    _messageSub?.cancel();
    _socket?.close();
    _setStatus(WsStatus.disabled);
    unawaited(_events.close());
    unawaited(_status.close());
  }
}
