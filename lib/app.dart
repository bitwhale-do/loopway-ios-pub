// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import 'config/app_config.dart';
import 'services/api_client.dart';
import 'services/presence_client.dart';
import 'services/track_pipeline.dart';
import 'services/ws_client.dart';
import 'theme/loopway_theme.dart';
import 'ui/home_shell.dart';

/// 应用根：领地 / 目标 / 圈地 / 队伍 / 我的 的导航外壳。
class LoopwayApp extends StatelessWidget {
  const LoopwayApp({
    super.key,
    required this.api,
    required this.pipeline,
    required this.ws,
    required this.config,
    this.presence,
  });

  final ApiClient api;
  final TrackPipeline pipeline;
  final TerritoryWsClient ws;
  final AppConfig config;
  final PresenceClient? presence;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '圈途 LOOPWAY',
      theme: LoopwayTheme.dark,
      home: HomeShell(
        api: api,
        config: config,
        pipeline: pipeline,
        ws: ws,
        presence: presence,
      ),
    );
  }
}
