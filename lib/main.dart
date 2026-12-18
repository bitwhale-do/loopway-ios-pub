import 'dart:async';

import 'package:app_links/app_links.dart';
// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'config/app_config.dart';
import 'data/track_store.dart';
import 'services/api_client.dart';
import 'services/auth_service.dart';
import 'services/location_service.dart';
import 'services/map_service.dart';
import 'services/presence_client.dart';
import 'services/getui_push_provider.dart';
import 'services/push_service.dart';
import 'services/track_pipeline.dart';
import 'services/ws_client.dart';
import 'utils/location_bbox.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // P49：捕获邀请 deep link（loopway://invite?code=XXX），缓存供注册页使用。
  try {
    final links = AppLinks();
    final initialUri = await links.getInitialLink();
    if (initialUri != null) await _cacheInviteCode(initialUri);
    links.uriLinkStream.listen((uri) {
      unawaited(_cacheInviteCode(uri));
    });
  } catch (_) {
    // 链接捕获失败不影响启动。
  }

  final config = AppConfig.fromEnvironment();
  // 定位必须在 runApp 之后、首帧渲染完成再触发：Android Activity 此时才 attach，
  // 否则 Geolocator 的权限请求 Future 会挂起（"future not completed"）并回退成都。
  await MapService.initialize(config);

  final store = TrackStore();
  await store.open();

  final LocationSource location = config.mockMode
      ? MockLocationSource()
      : GeolocatorLocationSource();
  final api = ApiClient(config);
  // 不再自动创建 GUEST：没有登录态时首页直接显示登录窗口；
  // 已登录用户恢复本机 token，网络异常也不阻塞启动。
  try {
    await AuthService(api).restoreSession();
  } catch (_) {
    config.authToken = '';
  }
  // P49：拉取后端可配的客户端开关（定位兜底时效/海报开关），缓存到本地。
  unawaited(LocationBootstrap.cacheAppConfig(api));
  final pipeline = TrackPipeline(
    store: store,
    location: location,
    api: api,
    config: config,
  );

  final ws = TerritoryWsClient(config: config);
  final presence = PresenceClient(config: config, api: api);
  // P26：个推离线推送。凭据已配置在 gradle.properties / --dart-define；
  // SDK 初始化失败或 CID 未就绪时 PushService 静默跳过，不影响主流程。
  final pushProvider = GetuiPushTokenProvider();
  await pushProvider.initialize();
  final push = PushService(api: api, provider: pushProvider);
  unawaited(push.register());
  runApp(LoopwayApp(
    api: api,
    pipeline: pipeline,
    ws: ws,
    config: config,
    presence: presence,
  ));
}

/// 缓存邀请码到 SharedPreferences（注册页读取后随注册请求提交）。
Future<void> _cacheInviteCode(Uri uri) async {
  String? code;
  if (uri.host == 'invite') {
    code = uri.queryParameters['code'];
  } else {
    // 兼容 https://loopway.net/?invite=XXX 形式的落地页链接。
    code = uri.queryParameters['invite'];
  }
  code = code?.trim().toUpperCase();
  if (code == null || code.isEmpty) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pending_invite_code', code);
  } catch (_) {}
}
