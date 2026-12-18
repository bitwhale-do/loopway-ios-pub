import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:getuiflut/getuiflut.dart';

import 'push_service.dart';

/// 个推 SDK 的 [PushTokenProvider] 实现。
/// Android 的 AppID 由 android/gradle.properties 的 getuiAppId 注入 Manifest；
/// iOS 的 AppID/AppKey/AppSecret 由 --dart-define 注入，避免硬编码进源码。
class GetuiPushTokenProvider implements PushTokenProvider {
  GetuiPushTokenProvider() {
    _sdk.addEventHandler(
      onReceiveClientId: (String cid) async => _setClientId(cid),
      onRegisterDeviceToken: (String token) async {},
      onNotificationMessageArrived: (Map<String, dynamic> msg) async {},
      onNotificationMessageClicked: (Map<String, dynamic> msg) async => _emit(msg),
      onTransmitUserMessageReceive: (Map<String, dynamic> msg) async => _emit(msg),
      onReceiveOnlineState: (String state) async {},
      onReceivePayload: (Map<String, dynamic> msg) async => _emit(msg),
      onReceiveNotificationResponse: (Map<String, dynamic> msg) async => _emit(msg),
      onAppLinkPayload: (String payload) async {},
      onPushModeResult: (Map<String, dynamic> msg) async {},
      onSetTagResult: (Map<String, dynamic> msg) async {},
      onAliasResult: (Map<String, dynamic> msg) async {},
      onQueryTagResult: (Map<String, dynamic> msg) async {},
      onWillPresentNotification: (Map<String, dynamic> msg) async {},
      onOpenSettingsForNotification: (Map<String, dynamic> msg) async {},
      onGrantAuthorization: (String granted) async {},
      onLiveActivityResult: (Map<String, dynamic> msg) async {},
      onRegisterPushToStartTokenResult: (Map<String, dynamic> msg) async {},
    );
  }

  final Getuiflut _sdk = Getuiflut();
  final StreamController<Map<String, dynamic>> _controller =
      StreamController<Map<String, dynamic>>.broadcast();
  final Completer<String> _clientIdCompleter = Completer<String>();

  String? _clientId;
  bool _initialized = false;

  @override
  String get providerName => 'GETUI';

  @override
  String get platform => Platform.isIOS ? 'IOS' : 'ANDROID';

  @override
  Stream<Map<String, dynamic>> get onMessage => _controller.stream;

  /// 初始化 SDK。重复调用安全。
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (Platform.isAndroid) {
      // 插件封装了 PushManager.initialize，内部会注册 CID 回调。
      _sdk.initGetuiSdk;
      _sdk.onActivityCreate();
    } else if (Platform.isIOS) {
      const appId = String.fromEnvironment('LOOPWAY_GETUI_APPID');
      const appKey = String.fromEnvironment('LOOPWAY_GETUI_APPKEY');
      const appSecret = String.fromEnvironment('LOOPWAY_GETUI_APPSECRET');
      if (appId.isNotEmpty && appKey.isNotEmpty && appSecret.isNotEmpty) {
        _sdk.startSdk(appId: appId, appKey: appKey, appSecret: appSecret);
      }
    }
    await _refreshClientId();
  }

  @override
  Future<String?> getToken() async {
    if (_clientId != null && _clientId!.isNotEmpty) return _clientId;
    await _refreshClientId();
    if (_clientId != null && _clientId!.isNotEmpty) return _clientId;
    try {
      return await _clientIdCompleter.future.timeout(const Duration(seconds: 3));
    } catch (_) {
      return _clientId;
    }
  }

  Future<void> _refreshClientId() async {
    try {
      final cid = await _sdk.getClientId;
      _setClientId(cid);
    } catch (_) {
      // SDK 未就绪时忽略；CID 回调到达后会重新填充。
    }
  }

  void _setClientId(String cid) {
    if (cid.isEmpty) return;
    _clientId = cid;
    if (!_clientIdCompleter.isCompleted) _clientIdCompleter.complete(cid);
  }

  void _emit(Map<String, dynamic> raw) {
    if (!_controller.hasListener) return;
    _controller.add(_normalize(raw));
  }

  Map<String, dynamic> _normalize(Map<String, dynamic> raw) {
    final out = Map<String, dynamic>.from(raw);
    for (final key in <String>['payload', 'custom', 'message']) {
      final value = out[key];
      if (value is! String) continue;
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) {
          decoded.forEach((k, v) => out[k.toString()] = v);
        }
      } catch (_) {
        // 非 JSON 透传内容保持原样。
      }
    }
    return out;
  }

  void dispose() {
    _controller.close();
  }
}
