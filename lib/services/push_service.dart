import 'dart:async';

import 'api_client.dart';

/// 圈途 LOOPWAY · P26 离线推送预留。
/// 具体 SDK（极光/个推/厂商）只需实现 [PushTokenProvider]，
/// 注册与跳转逻辑由 [PushService] 统一处理，业务页面不感知服务商。
abstract class PushTokenProvider {
  /// 服务商标识：JPUSH / GETUI / VENDOR / FCM。
  String get providerName;

  /// 平台：ANDROID / IOS。
  String get platform;

  /// SDK 返回的 registration id / CID / device token；未就绪返回 null。
  Future<String?> getToken();

  /// 服务商透传消息（点击通知、应用内收到）。
  Stream<Map<String, dynamic>> get onMessage;
}

/// 默认实现：不接任何 SDK，注册时静默跳过。
class NoopPushTokenProvider implements PushTokenProvider {
  @override
  String get providerName => 'NOOP';

  @override
  String get platform => 'ANDROID';

  @override
  Future<String?> getToken() async => null;

  @override
  Stream<Map<String, dynamic>> get onMessage => const Stream<Map<String, dynamic>>.empty();
}

/// 推送服务：负责令牌上报与通知跳转，不依赖具体 SDK。
class PushService {
  PushService({required this.api, PushTokenProvider? provider})
      : provider = provider ?? NoopPushTokenProvider();

  final ApiClient api;
  final PushTokenProvider provider;

  StreamSubscription<Map<String, dynamic>>? _subscription;

  /// 上报设备令牌。sdk 未接入或 token 未就绪时什么都不做。
  Future<bool> register({String deviceId = ''}) async {
    final token = await provider.getToken();
    if (token == null || token.isEmpty) return false;
    try {
      await api.registerPushToken(
        provider: provider.providerName,
        platform: provider.platform,
        token: token,
        deviceId: deviceId,
      );
      return true;
    } on ApiException {
      // 推送注册失败不影响主流程；下次启动会重试。
      return false;
    }
  }

  /// 监听服务商通知，交给调用方路由。
  void listen(void Function(Map<String, dynamic> payload) onPayload) {
    _subscription?.cancel();
    _subscription = provider.onMessage.listen(
      onPayload,
      onError: (_) {
        // 通知解析失败时忽略，避免影响 App 稳定性。
      },
    );
  }

  /// 点击通知的路由约定：与 messages.payload.route 一致。
  String routeOf(Map<String, dynamic> payload) =>
      (payload['route'] as String?) ?? 'messages';

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
