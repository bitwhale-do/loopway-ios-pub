import 'dart:async';

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/territory.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../utils/location_bbox.dart';
import '../services/presence_client.dart';
import '../services/track_pipeline.dart';
import '../services/ws_client.dart';
import '../theme/loopway_theme.dart';
import 'auth_page.dart';
import 'goals_page.dart';
import 'messages_page.dart';
import 'profile_page.dart';
import 'run_page.dart';
import 'team_page.dart';
import 'territory_detail_sheet.dart';
import 'territory_home_page.dart';
import 'widgets/app_chrome.dart';

/// 应用导航外壳（效果图 v1.3 全局框架）。
/// 顶部：统一横条（品牌/城市/搜索/消息角标/积分/更多）。
/// 底部：领地 / 目标 / 中央圈地 / 队伍 / 我的，共 5 项，真正居中。
/// 消息折叠进顶部铃铛，点击以全屏页打开消息中心。
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.api,
    required this.config,
    required this.pipeline,
    required this.ws,
    this.presence,
  });

  final ApiClient api;
  final AppConfig config;
  final TrackPipeline pipeline;
  final TerritoryWsClient ws;

  /// V1 同场 Presence；由入口注入共享实例，独立使用时可为空（本页自管）。
  final PresenceClient? presence;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _tabKey = 'loopway.last_tab';
  int _tab = 0;
  int _authEpoch = 0;
  int _unread = 0;
  int _points = 0;
  Timer? _unreadTimer;
  String? _renewalTargetId;
  late final PresenceClient _presence;
  late final bool _ownsPresence;

  // 页签对应的顶栏配置。
  static const _chrome = <_ChromeMeta>[
    _ChromeMeta('领地地图', '今日领地动态 · 实时同步', Icons.location_on_outlined, LoopwayColors.lime),
    _ChromeMeta('目标', '本周目标 · 赛季 S3', Icons.flag_outlined, LoopwayColors.cyan),
    _ChromeMeta('自由圈地', 'GPS 信号良好 · 轨迹实时记录', Icons.play_arrow_rounded, LoopwayColors.lime),
    _ChromeMeta('队伍', '我的阵营 · 协作挑战', Icons.groups_outlined, LoopwayColors.violet),
    _ChromeMeta('我的', '成长 · 铭牌 · 等级', Icons.person_outline, LoopwayColors.lime),
  ];

  Future<void> _restoreTab() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_tabKey) ?? 0;
      if (saved >= 0 && saved <= 4 && saved != _tab && mounted) {
        setState(() => _tab = saved);
      }
    } catch (_) {
      // 读取失败保持默认页，不影响启动。
    }
  }

  void _switchTab(int index) {
    if (index < 0 || index > 4) return;
    if (mounted) setState(() => _tab = index);
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_tabKey, index);
      } catch (_) {
        // 持久化失败不影响本次使用。
      }
    }());
  }

  @override
  void initState() {
    super.initState();
    // 首帧后再定位：Activity 已 attach，权限请求不会挂起。
    // 定位完成 / 状态变化会触发 locationRevision，本页监听后刷新顶栏与地图视野。
    widget.config.locationRevision.addListener(_onLocationChanged);
    widget.config.authRevision.addListener(_onAuthChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(LocationBootstrap.apply(widget.config, api: widget.api));
    });
    unawaited(_restoreTab());
    unawaited(widget.ws.connect());
    _ownsPresence = widget.presence == null;
    _presence = widget.presence ?? PresenceClient(config: widget.config, api: widget.api);
    unawaited(_presence.connect());
    unawaited(_refreshBadges());
    _unreadTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_refreshBadges()),
    );
  }

  @override
  void dispose() {
    widget.config.locationRevision.removeListener(_onLocationChanged);
    widget.config.authRevision.removeListener(_onAuthChanged);
    _unreadTimer?.cancel();
    if (_ownsPresence) _presence.dispose();
    super.dispose();
  }

  void _onLocationChanged() {
    if (!mounted) return;
    setState(() {});
  }

  /// 登录态变化（刷新成功/失败、主动退出）后重建外壳。
  /// token 被清空时 build() 会自动切到 AuthPage，不再卡在错误页。
  void _onAuthChanged() {
    if (!mounted) return;
    setState(() {});
    if (widget.config.authToken.isNotEmpty) {
      unawaited(widget.ws.connect());
      unawaited(_presence.connect());
      unawaited(_refreshBadges());
    }
  }

  Future<void> _logout() async {
    await AuthService(widget.api).logout();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _refreshBadges() async {
    try {
      final results = await Future.wait(<Future<int>>[
        widget.api.messageUnreadCount(),
        _fetchPoints(),
      ]);
      if (mounted) {
        setState(() {
          _unread = results[0];
          _points = results[1];
        });
      }
    } on ApiException {
      // 角标/积分刷新失败静默处理，不影响主流程。
    }
  }

  Future<int> _fetchPoints() async {
    try {
      final p = await widget.api.getMyPoints();
      return p.balance;
    } on ApiException {
      return _points;
    }
  }

  void _openDetail(Territory territory) {
    unawaited(TerritoryDetailSheet.show(
      context: context,
      api: widget.api,
      territory: territory,
      onRenew: () {
        if (!mounted) return;
        setState(() => _renewalTargetId = territory.id);
        _switchTab(2);
      },
    ));
  }

  void _openMessages() {
    unawaited(Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MessagesPage(api: widget.api, standalone: true),
      ),
    ));
  }

  void _onAuthenticated() {
    if (!mounted) return;
    setState(() => _authEpoch++);
    unawaited(widget.ws.connect());
    unawaited(_presence.connect());
    unawaited(_refreshBadges());
  }

  void _openAccount() {
    unawaited(Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AuthPage(
          api: widget.api,
          onDone: () {
            Navigator.of(context).pop();
            _onAuthenticated();
          },
        ),
      ),
    ));
  }

  String _locationTitle() {
    final c = widget.config;
    switch (c.locationStatus) {
      case 'locating':
        return '正在定位…';
      case 'failed':
        // 失败态绝不显示 cityName：MIUI 缓存定位可能把旧的"成都"带进来。
        return '未定位 · 选城市';
      case 'manual':
      case 'unavailable':
      case 'ready':
      default:
        return c.cityName;
    }
  }

  String _locationSubtitle() {
    final c = widget.config;
    if (c.locationStatus == 'manual') {
      return '手动选择城市 · 非实时定位，点城市标签可切换';
    }
    if (c.locationStatus == 'ready' && c.currentLng != null) {
      return '已定位 ${c.currentLat!.toStringAsFixed(4)}, ${c.currentLng!.toStringAsFixed(4)} · 实时同步';
    }
    if (c.locationStatus == 'locating') return '正在获取当前位置，请稍候';
    if (c.locationStatus == 'unavailable') {
      return '当前城市暂未开通，无法占领';
    }
    if (c.locationStatus == 'failed') {
      return c.locationError ?? '定位失败，可点地图内城市标签重试';
    }
    return '今日领地动态 · 实时同步';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.config.authToken.isEmpty) {
      return AuthPage(api: widget.api, onDone: _onAuthenticated);
    }
    final meta = _chrome[_tab.clamp(0, _chrome.length - 1)];
    // 领地页顶栏跟随真实定位；定位中/失败给出明确状态，不再显示写死的"成都"。
    final displayMeta = _tab == 0
        ? _ChromeMeta(_locationTitle(), _locationSubtitle(), meta.icon, meta.color)
        : meta;
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      body: Column(
        children: <Widget>[
          AppTopBar(
            title: displayMeta.title,
            subtitle: displayMeta.subtitle,
            icon: displayMeta.icon,
            iconColor: displayMeta.color,
            unread: _unread,
            points: _points,
            onSearch: _showSearch,
            onMessages: _openMessages,
            onMore: _showMore,
          ),
          Expanded(
            // 百度地图是 Android PlatformView：IndexedStack 中 offstage 的
            // 原生地图仍会绘制到屏幕上，切到「队伍/我的」后主体还是地图。
            // 改为按需构建，离开地图页即销毁原生 View。
            child: _buildTabPage(),
          ),
        ],
      ),
      bottomNavigationBar: _buildNav(),
    );
  }

  Widget _buildTabPage() {
    switch (_tab) {
      case 0:
        return TerritoryHomePage(
          api: widget.api,
          config: widget.config,
          ws: widget.ws,
          presence: _presence,
          onOpenDetail: _openDetail,
          onGoRun: () => _switchTab(2),
        );
      case 1:
        return GoalsPage(api: widget.api);
      case 2:
        return RunPage(
          pipeline: widget.pipeline,
          config: widget.config,
          ws: widget.ws,
          presence: _presence,
          renewalTargetId: _renewalTargetId,
        );
      case 3:
        return TeamPage(api: widget.api);
      case 4:
      default:
        return ProfilePage(
          key: ValueKey<int>(_authEpoch),
          api: widget.api,
          config: widget.config,
          onOpenAccount: _openAccount,
          onKeepTab: () => _switchTab(4),
        );
    }
  }

  void _showCityNotOpen() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('当前城市暂未开通，无法占领。可先浏览地图，开通后再来圈地。'),
      ),
    );
  }

  void _showSearch() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('搜索：即将开放，可先浏览领地地图')),
    );
  }

  void _showMore() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: LoopwayColors.page2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '更多功能',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: LoopwayColors.ink),
              ),
            ),
            _moreTile(Icons.notifications_none, '消息中心', _openMessages),
            _moreTile(Icons.logout, '退出登录', _logout),
            // v4 设计稿：铭牌墙与等级晋升已提升为「我的」一级模块，
            // 不再在此重复保留二级入口。
          ],
        ),
      ),
    );
  }

  Widget _moreTile(IconData icon, String label, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: LoopwayColors.lime, size: 20),
      title: Text(label, style: const TextStyle(fontSize: 13, color: LoopwayColors.ink)),
      onTap: onTap,
    );
  }

  Widget _buildNav() {
    return Container(
      decoration: const BoxDecoration(
        color: LoopwayColors.page2,
        border: Border(top: BorderSide(color: LoopwayColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 50,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _navItem(0, Icons.map_outlined, '领地'),
              _navItem(1, Icons.flag_outlined, '目标'),
              Expanded(
                child: Center(
                  child: GestureDetector(
                    onTap: () {
                      if (!widget.config.cityOpen) {
                        _showCityNotOpen();
                        return;
                      }
                      _switchTab(2);
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        // 去掉外圈：不再用圆形容器 + 光晕裁切，图标按原比例直接显示。
                        Image.asset(
                          'assets/images/territory_runner.png',
                          width: 26,
                          height: 26,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          '圈地',
                          style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            color: LoopwayColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              _navItem(3, Icons.groups_outlined, '队伍'),
              _navItem(4, Icons.person_outline, '我的'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label) {
    final active = _tab == index;
    return Expanded(
      child: InkWell(
        onTap: () => _switchTab(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 19, color: active ? LoopwayColors.lime : LoopwayColors.muted),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
              fontSize: 8,
              fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                color: active ? LoopwayColors.lime : LoopwayColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChromeMeta {
  const _ChromeMeta(this.title, this.subtitle, this.icon, this.color);

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
}
