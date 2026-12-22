import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/app_config.dart';
import '../models/badge.dart';
import '../models/profile.dart';
import '../services/api_client.dart';
import '../theme/loopway_theme.dart';
import '../utils/profile_validation.dart';
import 'address_page.dart';
import 'rewards_page.dart';
import 'shop_page.dart';
import 'territory_yield_page.dart';
import 'widgets/badge_wall.dart';
import '../widgets/avatar_cropper.dart';
import 'widgets/level_road.dart';

/// A7 个人页：系统默认形象 + 等级称号 + 积分流水。
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.api, this.config, this.onOpenAccount, this.onKeepTab});

  final ApiClient api;

  /// 个人资料变更（昵称）需通知领地页重载铭牌，故共享同一 config 实例。
  final AppConfig? config;
  final VoidCallback? onOpenAccount;

  /// 上传形象等会拉起系统图库的场景，通知外壳把页签锁定在「我的」，
  /// 避免图库返回后落到地图页且无法切回。
  final VoidCallback? onKeepTab;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  UserProfile? _profile;
  PointsResponse? _points;
  List<BadgeItem> _badges = const <BadgeItem>[];
  String _levelName = '';
  /// P58：等级按累计里程。服务端下发的里程门槛与累计里程。
  List<RunnerLevel> _levels = RunnerLevel.all;
  int _totalDistanceM = 0;
  int _serverLevel = 1;
  List<AvatarPreset> _avatars = const <AvatarPreset>[];
  Map<String, dynamic>? _avatarRisk;
  Map<String, dynamic>? _checkin;
  Map<String, dynamic>? _yield;
  /// T3：成就数据（周/月/年 + 环比 + 段位进度）。
  Map<String, dynamic>? _stats;
  String _statsPeriod = 'month';
  bool _checkinBusy = false;
  /// v4 设计稿：签到月历内联展开，不跳二级页。
  bool _calendarExpanded = false;
  bool _showAllLedger = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final results = await Future.wait(<Future<dynamic>>[
        widget.api.getMyProfile(),
        widget.api.getMyPoints(),
        widget.api.listAvatars(),
        widget.api.getMyBadges(),
        widget.api.getMyAvatarRisk(),
        widget.api.getCheckinStatus().catchError(
          (Object _) => <String, dynamic>{},
        ),
        widget.api.getMyTerritoryYield().catchError(
          (Object _) => <String, dynamic>{},
        ),
        widget.api.getMyStats(_statsPeriod).catchError(
          (Object _) => <String, dynamic>{},
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _profile = results[0] as UserProfile;
        _points = results[1] as PointsResponse;
        _avatars = results[2] as List<AvatarPreset>;
        final badgeData = results[3] as Map<String, dynamic>;
        final rawItems = badgeData['items'] as List<dynamic>? ?? const <dynamic>[];
        // 兼容 mock 态直接返回 BadgeItem 列表，与生产 Map 列表。
        _badges = rawItems.map((dynamic m) {
          if (m is BadgeItem) return m;
          if (m is Map<String, dynamic>) return BadgeItem.fromJson(m);
          if (m is Map) return BadgeItem.fromJson(Map<String, dynamic>.from(m));
          return const BadgeItem(
            code: '', name: '铭牌', tier: 'BRONZE', material: '',
            iconKey: '', serialNo: 0, unlockedAt: '',
          );
        }).where((b) => b.code.isNotEmpty).toList();
        _levelName = badgeData['level_name'] as String? ?? '';
        // P58：里程口径等级。服务端 level 为权威；门槛用服务端下发的 levels。
        _serverLevel = (badgeData['level'] as num?)?.toInt() ?? 1;
        _totalDistanceM = (badgeData['total_distance_m'] as num?)?.toInt() ?? 0;
        final rawLevels = badgeData['levels'] as List<dynamic>?;
        if (rawLevels != null && rawLevels.isNotEmpty) {
          _levels = RunnerLevel.fromServerLevels(rawLevels);
        }
        _avatarRisk = results[4] as Map<String, dynamic>?;
        _checkin = (results[5] as Map<String, dynamic>?) ?? <String, dynamic>{};
        _yield = results.length > 6 ? (results[6] as Map<String, dynamic>?) : null;
        _stats = results.length > 7 ? (results[7] as Map<String, dynamic>?) : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _reloadCheckin() async {
    try {
      final s = await widget.api.getCheckinStatus();
      if (!mounted) return;
      setState(() => _checkin = s);
    } catch (_) {
      // 签到卡是首页增强模块，读取失败不影响个人页主体。
    }
  }

  /// T3：切换周/月/年时重新拉取成就数据。
  Future<void> _switchStatsPeriod(String period) async {
    if (period == _statsPeriod) return;
    setState(() => _statsPeriod = period);
    try {
      final s = await widget.api.getMyStats(period);
      if (!mounted) return;
      setState(() => _stats = s);
    } catch (_) {
      // 成就卡是增强模块，切换失败保留原数据，不打断页面。
    }
  }

  Future<void> _quickCheckin() async {
    if (_checkinBusy) return;
    setState(() => _checkinBusy = true);
    try {
      final r = await widget.api.doCheckin();
      final grants = r['grants'] as List<dynamic>? ?? const <dynamic>[];
      await _reloadCheckin();
      await _load();
      _toast(grants.isEmpty ? '签到成功，明日继续' : '签到成功，额外奖励已到账');
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('签到失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _checkinBusy = false);
    }
  }

  /// v4 设计稿：月历内联在「我的」页，补登就地完成，不再跳 CheckinPage。
  Future<void> _inlineMakeup(String date) async {
    if (_checkinBusy) return;
    final c = _checkin ?? const <String, dynamic>{};
    final cards = c['makeup_card_qty'] as int? ?? 0;
    final used = c['makeup_used_month'] as int? ?? 0;
    final limit = c['makeup_limit_month'] as int? ?? 4;
    final remaining = limit > used ? limit - used : 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: LoopwayColors.glass2,
        title: const Text('补签确认',
            style: TextStyle(color: LoopwayColors.ink, fontSize: 15)),
        content: Text('消耗 1 张补登卡补签 $date？\n本月还剩 $remaining 次。',
            style: const TextStyle(color: LoopwayColors.muted, fontSize: 12)),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认补签', style: TextStyle(color: LoopwayColors.lime)),
          ),
        ],
      ),
    );
    if (ok != true || cards <= 0 || remaining <= 0) return;
    setState(() => _checkinBusy = true);
    try {
      await widget.api.makeupCheckin(date);
      await _reloadCheckin();
      _toast('补签成功，连续天数已续接');
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('补签失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _checkinBusy = false);
    }
  }

  /// v4 设计稿：内联月历组件。数据是 _load 里已拉取的 getCheckinStatus，
  /// 不再单独请求，也不跳页。
  Widget _inlineCalendar() {
    final c = _checkin ?? const <String, dynamic>{};
    final cards = c['makeup_card_qty'] as int? ?? 0;
    final used = c['makeup_used_month'] as int? ?? 0;
    final limit = c['makeup_limit_month'] as int? ?? 4;
    final remaining = limit > used ? limit - used : 0;
    final calendar = (c['calendar'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map>()
        .map((dynamic m) => Map<String, dynamic>.from(m))
        .toList();
    final makeupDates = (c['makeup_dates'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic d) => d.toString())
        .toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            const Text('本月日历',
                style: TextStyle(color: LoopwayColors.ink, fontSize: 12, fontWeight: FontWeight.w700)),
            Text('补登卡 ×$cards · 本月可补 $remaining 次',
                style: const TextStyle(color: LoopwayColors.muted, fontSize: 10)),
          ],
        ),
        const SizedBox(height: 10),
        if (calendar.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('暂无日历数据',
                style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7, mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: 1,
            ),
            itemCount: calendar.length,
            itemBuilder: (BuildContext ctx, int i) {
              final day = calendar[i];
              final date = day['date'] as String? ?? '';
              final status = day['status'] as String? ?? 'FUTURE';
              final canFix = status == 'MISSED' &&
                  makeupDates.contains(date) &&
                  cards > 0 &&
                  remaining > 0;
              return GestureDetector(
                onTap: canFix ? () => unawaited(_inlineMakeup(date)) : null,
                child: Container(
                  decoration: BoxDecoration(
                    color: status == 'CHECKED'
                        ? LoopwayColors.lime.withValues(alpha: 0.22)
                        : status == 'MISSED'
                            ? LoopwayColors.coral.withValues(alpha: 0.12)
                            : LoopwayColors.page2.withValues(
                                alpha: status == 'INACTIVE' ? 0.35 : 1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: canFix ? LoopwayColors.coral : LoopwayColors.line,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      date.isEmpty ? '' : date.substring(8),
                      style: TextStyle(
                        fontSize: 11,
                        color: status == 'FUTURE' ? LoopwayColors.muted : LoopwayColors.ink,
                        fontWeight: status == 'CHECKED' ? FontWeight.w800 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 8),
        const Text('绿=已签到 · 红框缺勤日可点击补签 · 补签后连续天数自动续接',
            style: TextStyle(color: LoopwayColors.muted, fontSize: 10)),
      ],
    );
  }

  Future<void> _openRiskEvents() async {
    showDialog<void>(
      context: context,
      builder: (ctx) => const Center(child: CircularProgressIndicator(color: LoopwayColors.lime)),
    );
    try {
      final events = await widget.api.myRiskEvents();
      if (!mounted) return;
      Navigator.of(context).pop();
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: LoopwayColors.page2,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('异常判定记录', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                if (events.isEmpty)
                  const Text('暂无异常判定记录。', style: TextStyle(color: Colors.white60, fontSize: 12)),
                ...events.map<Widget>((raw) {
                  final item = Map<String, dynamic>.from(raw as Map);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      '${item['created_at'] ?? ''} · ${item['rule_code']} · ${item['severity']}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  );
                }),
                const SizedBox(height: 6),
                const Text(
                  '如判定有误，请在消息中心打开“运动数据异常”消息提交申诉。',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('读取异常记录失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final points = _points;
    final balance = points?.balance ?? 0;
    // P58：等级按累计里程，服务端 level 为权威；里程门槛用服务端下发值。
    RunnerLevel level;
    try {
      level = _levels[_serverLevel.clamp(1, _levels.length) - 1];
    } catch (_) {
      level = RunnerLevel.fromDistance(_totalDistanceM);
    }
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      body: SafeArea(
        child: _loadingOrContent(profile, points, balance, level),
      ),
    );
  }

  Widget _loadingOrContent(
    UserProfile? profile,
    PointsResponse? points,
    int balance,
    RunnerLevel level,
  ) {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(_error!, style: const TextStyle(fontSize: 12, color: LoopwayColors.danger)),
            const SizedBox(height: 10),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime),
              onPressed: () => unawaited(_load()),
              child: const Text('重试', style: TextStyle(color: LoopwayColors.page)),
            ),
          ],
        ),
      );
    }
    if (profile == null || points == null) {
      return const Center(
        child: CircularProgressIndicator(color: LoopwayColors.lime),
      );
    }
    return RefreshIndicator(
      color: LoopwayColors.lime,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 100),
        children: <Widget>[
          _glass(
            child: Column(
              children: <Widget>[
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: <Color>[
                        _colorFromHex(profile.avatarColor),
                        LoopwayColors.cyan,
                      ],
                    ),
                    border: Border.all(color: _colorFromHex(profile.avatarColor), width: 2),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: _colorFromHex(profile.avatarColor).withValues(alpha: 0.3),
                        blurRadius: 14,
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(_avatarEmoji(profile.nickname), style: const TextStyle(fontSize: 36)),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  profile.nickname,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: LoopwayColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${profile.userCode} · Lv.${level.index + 1} ${level.name} · ${_avatarLabel(profile)}',
                  style: const TextStyle(fontSize: 11, color: LoopwayColors.muted),
                ),
                if (profile.cityName.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.location_city_outlined, size: 12, color: LoopwayColors.cyan),
                      const SizedBox(width: 4),
                      Text(
                        '归属城市 · ${profile.cityName}',
                        style: const TextStyle(fontSize: 11, color: LoopwayColors.cyan),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    OutlinedButton.icon(
                      onPressed: _editNickname,
                      icon: const Icon(Icons.edit, size: 14),
                      label: const Text('改昵称', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: LoopwayColors.lime,
                        side: const BorderSide(color: LoopwayColors.line),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showAvatarPicker,
                      icon: const Icon(Icons.auto_awesome, size: 14),
                      label: const Text('换形象', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: LoopwayColors.cyan,
                        side: const BorderSide(color: LoopwayColors.line),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(_uploadAvatar()),
                      icon: const Icon(Icons.upload, size: 14),
                      label: const Text('上传形象', style: TextStyle(fontSize: 11)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: LoopwayColors.amber,
                        side: const BorderSide(color: LoopwayColors.line),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '昵称 ${_statusText(profile.nicknameStatus)} · 形象 ${_statusText(profile.avatarStatus)}',
                  style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
                ),
                if (_avatarRisk?['has_upload'] == true) ...<Widget>[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: LoopwayColors.amber.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '风险扫描 ${_avatarRisk?['risk_decision'] ?? 'PENDING'}${_avatarRisk?['needs_manual_review'] == true ? ' · 仍需人工复审后启用' : ''}',
                      style: const TextStyle(fontSize: 10, color: LoopwayColors.amber),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _stat('积分余额', '$balance', LoopwayColors.lime),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _stat(
                        '距下一等级',
                        level.index + 1 < _levels.length
                            ? _kmLabel(_levels[level.index + 1].threshold - _totalDistanceM)
                            : '已达最高',
                        LoopwayColors.cyan,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _checkinCard(),
          const SizedBox(height: 12),
          // v4 设计稿：铭牌墙提升为一级模块，紧跟签到之后。
          _badgeWallCard(),
          const SizedBox(height: 12),
          _territoryYieldCard(),
          const SizedBox(height: 12),
          // T3：数据成就化（周/月/年 + 环比 + 段位进度），不替换产出卡。
          _statsCard(),
          const SizedBox(height: 22),
          _sectionTitle('资产成长'),
          const SizedBox(height: 10),
          _glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _subTitle('等级晋升'),
                const SizedBox(height: 10),
                // 盘山公路等级图（效果图 07）。
                LevelRoad(currentPoints: _totalDistanceM),
                if (level.index + 1 < _levels.length) ...<Widget>[
                  const SizedBox(height: 10),
                  LevelProgressCard(
                    currentPoints: _totalDistanceM,
                    currentName: _levels[level.index].name,
                    nextName: _levels[level.index + 1].name,
                    nextPoints: _levels[level.index + 1].threshold,
                    startPoints: _levels[level.index].threshold,
                  ),
                ],
                const SizedBox(height: 14),
                const Divider(color: LoopwayColors.line, height: 1),
                const SizedBox(height: 14),
                _subTitle(
                  '积分流水',
                  trailing: points.ledger.length > 3
                      ? (_showAllLedger ? '收起' : '查看全部 ${points.ledger.length} 条')
                      : null,
                  onTrailingTap: points.ledger.length > 3
                      ? () => setState(() => _showAllLedger = !_showAllLedger)
                      : null,
                ),
                const SizedBox(height: 8),
                _ledgerList(_showAllLedger ? points.ledger : points.ledger.take(3).toList()),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _sectionTitle('权益服务'),
          const SizedBox(height: 10),
          _glass(
            child: Column(
              children: <Widget>[
                _menuTile(Icons.storefront_outlined, LoopwayColors.amber,
                    '积分商城', '虚拟 · 道具 · 实物兑换', () => unawaited(Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(builder: (BuildContext ctx) => ShopPage(api: widget.api)),
                        ))),
                _menuTile(Icons.card_giftcard, LoopwayColors.lime,
                    '我的奖励', '领取与物流进度', () => unawaited(Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(builder: (BuildContext ctx) => RewardsPage(api: widget.api)),
                        ))),
                _menuTile(Icons.location_on_outlined, LoopwayColors.cyan,
                    '收货地址', '姓名 · 地址 · 电话', () => unawaited(Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(builder: (BuildContext ctx) => AddressPage(api: widget.api)),
                        ))),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _sectionTitle('账号设置'),
          const SizedBox(height: 10),
          _glass(
            child: Column(
              children: <Widget>[
                _menuTile(Icons.manage_accounts, LoopwayColors.lime,
                    '手机号 / 密码 / 验证码登录', '管理登录方式与账号安全',
                    widget.onOpenAccount == null ? null : () => widget.onOpenAccount!()),
                _menuTile(Icons.gpp_good_outlined, LoopwayColors.cyan,
                    '异常判定记录与申诉', '查看运动数据判定与申诉入口', _openRiskEvents),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 内置随机昵称池：在改昵称弹窗内一键填入，保存仍走统一校验。
  static const List<String> _nicknamePool = <String>[
    '追风的栗子', '夜色跑者', '南山区团长', '海边的风', '不加班的鹿',
    '配速六分半', '晨光小队', '绕城达人', '山谷回声', '林间疾风',
    '城市漫游者', '星光足迹',
  ];

  String _nextRandomNickname(String current) {
    final i = _nicknamePool.indexOf(current);
    return _nicknamePool[(i + 1 + _nicknamePool.length) % _nicknamePool.length];
  }

  Future<void> _editNickname() async {
    final current = _profile;
    if (current == null) return;
    final controller = TextEditingController(text: current.nickname);
    final next = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: LoopwayColors.page2,
          title: const Text('修改昵称', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 16,
            maxLines: 1,
            style: const TextStyle(color: LoopwayColors.ink, fontSize: 14),
            decoration: const InputDecoration(
              hintText: '2–16 字，不含联系方式',
              hintStyle: TextStyle(color: LoopwayColors.muted, fontSize: 12),
              border: UnderlineInputBorder(),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                controller.text = _nextRandomNickname(controller.text);
              },
              child: const Text('随机一个', style: TextStyle(color: LoopwayColors.cyan)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消', style: TextStyle(color: LoopwayColors.muted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime),
              onPressed: () {
                final check = checkNicknameLocally(controller.text);
                if (!check.ok) {
                  _toast(localRuleMessage(check.rule!));
                  return;
                }
                Navigator.of(ctx).pop(check.normalized);
              },
              child: const Text('保存', style: TextStyle(color: LoopwayColors.page)),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (next == null) return;
    await _applyUpdate(nickname: next, success: '昵称已更新');
  }

  Future<void> _uploadAvatar() async {
    // 拉起图库前先锁定「我的」页签；图库 Activity 返回后系统可能重建页面或
    // 把焦点交给地图页，这里在上传前、返回后各锁定一次，确保用户留在个人页。
    widget.onKeepTab?.call();
    try {
      await widget.api.avatarUploadToken();
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      // 图库返回后立即再锁一次，防止返回动画期间页签被改写。
      widget.onKeepTab?.call();
      if (file == null || !mounted) return;
      // 选图后先进入裁剪页，用户确认取景后才上传；避免整图或错误比例进入审核队列。
      final cropped = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute<Uint8List>(builder: (_) => AvatarCropperPage(file: file)),
      );
      widget.onKeepTab?.call();
      if (cropped == null || !mounted) return;
      await widget.api.uploadAvatarBytes(cropped);
      widget.onKeepTab?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('形象已提交，等待人工审核后启用')),
      );
      await _load();
    } catch (error) {
      widget.onKeepTab?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('上传失败：${error is ApiException ? error.message : '请稍后重试'}')),
      );
    }
  }

  Future<void> _showAvatarPicker() async {
    final current = _profile;
    if (current == null) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: LoopwayColors.page2,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('选择预设形象', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
                const SizedBox(height: 6),
                const Text('V1 仅开放平台预设图库；上传形象后续版本开放。', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
                const SizedBox(height: 14),
                if (_avatars.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('暂无可用形象', style: TextStyle(fontSize: 12, color: LoopwayColors.muted))),
                  )
                else
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: <Widget>[
                      for (final avatar in _avatars)
                        InkWell(
                          onTap: () {
                            Navigator.of(ctx).pop();
                            unawaited(_applyUpdate(avatarId: avatar.id, success: '形象已更新'));
                          },
                          child: SizedBox(
                            width: 64,
                            child: Column(
                              children: <Widget>[
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _colorFromHex(avatar.colorHex).withValues(alpha: 0.18),
                                    border: Border.all(
                                      color: avatar.id == current.avatarId
                                          ? LoopwayColors.lime
                                          : _colorFromHex(avatar.colorHex),
                                      width: avatar.id == current.avatarId ? 2 : 1,
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(_avatarEmoji(avatar.label), style: const TextStyle(fontSize: 20)),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(avatar.label, style: const TextStyle(fontSize: 11, color: LoopwayColors.ink)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _applyUpdate({String? nickname, String? avatarId, required String success}) async {
    try {
      await widget.api.updateProfile(nickname: nickname, avatarId: avatarId);
      // 昵称变更后通知领地页按新昵称重载铭牌（否则一直显示旧昵称）。
      if (nickname != null) widget.config?.profileRevision.value++;
      await _load();
      if (mounted) _toast(success);
    } on ApiException catch (error) {
      if (mounted) _toast(error.message);
    } catch (_) {
      if (mounted) _toast('资料更新失败');
    }
  }

  void _toast(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: LoopwayColors.ink, fontSize: 12)),
        backgroundColor: LoopwayColors.page2,
      ),
    );
  }

  Color _colorFromHex(String hex) {
    try {
      final value = hex.replaceFirst('#', '');
      if (value.length == 6) return Color(0xFF000000 | int.parse(value, radix: 16));
      if (value.length == 8) return Color(int.parse(value, radix: 16));
    } catch (_) {
      // 非法色值回落默认主色。
    }
    return LoopwayColors.lime;
  }

  String _avatarLabel(UserProfile profile) {
    for (final avatar in _avatars) {
      if (avatar.id == profile.avatarId || avatar.assetKey == profile.avatarKey) {
        return avatar.label;
      }
    }
    return '默认形象';
  }

  String _statusText(String status) {
    switch (status) {
      case 'APPROVED':
        return '已生效';
      case 'PENDING':
        return '审核中';
      case 'REJECTED':
        return '已拒绝';
      default:
        return '默认';
    }
  }

  Widget _sectionTitle(String title) {
    return Row(
      children: <Widget>[
        Container(width: 3, height: 15,
            decoration: BoxDecoration(color: LoopwayColors.lime, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
      ],
    );
  }

  Widget _subTitle(String title, {String? trailing, VoidCallback? onTrailingTap}) {
    return Row(
      children: <Widget>[
        Expanded(child: Text(title, style: const TextStyle(
            fontSize: 13, fontWeight: FontWeight.w700, color: LoopwayColors.ink))),
        if (trailing != null)
          GestureDetector(
            onTap: onTrailingTap,
            child: Text(trailing, style: const TextStyle(fontSize: 10, color: LoopwayColors.cyan)),
          ),
      ],
    );
  }

  Widget _menuTile(IconData icon, Color color, String title, String subtitle, VoidCallback? onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 17, color: color),
      ),
      title: Text(title, style: const TextStyle(fontSize: 12, color: LoopwayColors.ink)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
      trailing: const Icon(Icons.chevron_right, color: Colors.white54, size: 16),
      onTap: onTap,
    );
  }

  Widget _ledgerList(List<PointsLedgerEntry> entries) {
    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: Text('暂无流水', style: TextStyle(fontSize: 11, color: LoopwayColors.muted))),
      );
    }
    return Column(
      children: <Widget>[
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(entry.reasonText, style: const TextStyle(fontSize: 12, color: LoopwayColors.ink)),
                      const SizedBox(height: 2),
                      Text(
                        entry.yieldDate != null
                            ? '${entry.createdAt ?? ''} · 产出日 ${entry.yieldDate}'
                            : (entry.createdAt ?? ''),
                        style: const TextStyle(fontSize: 9, color: LoopwayColors.muted),
                      ),
                    ],
                  ),
                ),
                Text(
                  entry.delta >= 0 ? '+${entry.delta}' : '${entry.delta}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: entry.delta >= 0 ? LoopwayColors.lime : LoopwayColors.coral,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// v4 设计稿：铭牌墙独立一级模块，排在签到之后、产出之前。
  Widget _badgeWallCard() {
    return _glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _subTitle('铭牌墙', trailing: _levelName.isEmpty ? null : _levelName),
          const SizedBox(height: 10),
          _badges.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('暂无铭牌，完成首次圈地即可解锁',
                        style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
                  ),
                )
              : BadgeWall(
                  items: _badges,
                  unlockedCodes: _badges
                      .where((b) => b.unlockedAt.isNotEmpty)
                      .map((b) => b.code)
                      .toSet(),
                ),
        ],
      ),
    );
  }

  Widget _checkinCard() {
    final c = _checkin ?? const <String, dynamic>{};
    final streak = c['streak_days'] as int? ?? 0;
    final checked = c['today_checked'] as bool? ?? false;
    final cards = c['makeup_card_qty'] as int? ?? 0;
    final monthFull = c['month_full'] as bool? ?? false;
    final used = c['makeup_used_month'] as int? ?? 0;
    final limit = c['makeup_limit_month'] as int? ?? 4;
    final remaining = limit > used ? limit - used : 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LoopwayColors.lime.withValues(alpha: 0.30)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            LoopwayColors.lime.withValues(alpha: 0.13),
            LoopwayColors.glass2,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: LoopwayColors.lime.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.whatshot, size: 15, color: LoopwayColors.lime),
              ),
              const SizedBox(width: 8),
              const Text('每日签到',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: LoopwayColors.lime.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('连续 $streak 天',
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.lime)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text('$streak',
                  style: const TextStyle(
                      fontSize: 40, fontWeight: FontWeight.w900, color: LoopwayColors.lime, height: 1)),
              const SizedBox(width: 4),
              const Text('天', style: TextStyle(fontSize: 14, color: LoopwayColors.ink)),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text('补登卡 ×$cards',
                      style: const TextStyle(fontSize: 12, color: LoopwayColors.amber)),
                  const SizedBox(height: 2),
                  Text('本月可补 $remaining 次',
                      style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: checked ? LoopwayColors.page2 : LoopwayColors.lime,
                foregroundColor: checked ? LoopwayColors.muted : LoopwayColors.page,
                disabledBackgroundColor: LoopwayColors.page2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: checked || _checkinBusy ? null : _quickCheckin,
              child: Text(
                checked ? '今日已签到 · 明日继续' : (_checkinBusy ? '签到中…' : '签到领 +10 积分'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Divider(color: LoopwayColors.line, height: 1),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(child: _miniMilestone('7 天', '+100', streak / 7.0, LoopwayColors.cyan)),
              const SizedBox(width: 10),
              Expanded(child: _miniMilestone('15 天', '+300', streak / 15.0, LoopwayColors.violet)),
              const SizedBox(width: 10),
              Expanded(child: _miniMilestone('月全勤', '+800', monthFull ? 1.0 : 0.0, LoopwayColors.amber)),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => setState(() => _calendarExpanded = !_calendarExpanded),
            behavior: HitTestBehavior.opaque,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(_calendarExpanded ? '收起本月日历' : '展开本月日历与补登',
                    style: const TextStyle(fontSize: 11, color: LoopwayColors.cyan)),
                Icon(_calendarExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 14, color: LoopwayColors.cyan),
              ],
            ),
          ),
          if (_calendarExpanded) _inlineCalendar(),
        ],
      ),
    );
  }

  /// G1：领地每日产出卡（自动入账，维护状态可点进明细）。
  /// T3：数据成就卡 —— 周/月/年切换 + 四项核心数据环比 + 段位进度条。
  Widget _statsCard() {
    final s = _stats;
    final cur = (s?['current'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final prev = (s?['previous'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    if (cur.isEmpty) return const SizedBox.shrink();

    int numOf(Map<String, dynamic> m, String k) => (m[k] as num?)?.toInt() ?? 0;
    final distance = numOf(cur, 'distance_m');
    final runs = numOf(cur, 'valid_runs');
    final territories = numOf(cur, 'territories');
    final area = numOf(cur, 'area_m2');
    final earned = numOf(cur, 'points_earned');

    // P58：段位进度用累计里程（服务端 level 为权威）。
    RunnerLevel segLevel;
    try {
      segLevel = _levels[_serverLevel.clamp(1, _levels.length) - 1];
    } catch (_) {
      segLevel = RunnerLevel.fromDistance(_totalDistanceM);
    }
    final next = _levels.length > segLevel.index + 1
        ? _levels[segLevel.index + 1]
        : null;
    final segStart = segLevel.threshold;
    final segEnd = next?.threshold ?? segLevel.threshold;
    final segProgress = next == null
        ? 1.0
        : ((_totalDistanceM - segStart) / (segEnd - segStart)).clamp(0.0, 1.0);

    Widget metric(String label, String value, int now, int before, Color accent) {
      final delta = now - before;
      final pct = before > 0 ? (delta / before * 100).round() : (now > 0 ? 100 : 0);
      final trend = delta == 0 ? '持平' : '${delta > 0 ? '+' : ''}$pct%';
      final trendColor = delta > 0 ? LoopwayColors.lime : delta < 0 ? LoopwayColors.coral : LoopwayColors.muted;
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: accent)),
            const SizedBox(height: 2),
            Text(trend, style: TextStyle(fontSize: 10, color: trendColor)),
          ],
        ),
      );
    }

    return _glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text('奔跑成就', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
              const Spacer(),
              ...<String>['week', 'month', 'year'].map((p) {
                final selected = p == _statsPeriod;
                final label = switch (p) { 'week' => '周', 'month' => '月', _ => '年' };
                return GestureDetector(
                  onTap: () => unawaited(_switchStatsPeriod(p)),
                  child: Container(
                    margin: const EdgeInsets.only(left: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: selected ? LoopwayColors.lime.withValues(alpha: 0.16) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: selected ? LoopwayColors.lime.withValues(alpha: 0.5) : LoopwayColors.line),
                    ),
                    child: Text(label, style: TextStyle(fontSize: 11, color: selected ? LoopwayColors.lime : LoopwayColors.muted)),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              metric('里程', '${(distance / 1000).toStringAsFixed(1)}km', distance, numOf(prev, 'distance_m'), LoopwayColors.cyan),
              metric('有效圈', '$runs', runs, numOf(prev, 'valid_runs'), LoopwayColors.violet),
              metric('领地', '$territories', territories, numOf(prev, 'territories'), LoopwayColors.lime),
              metric('获积分', '$earned', earned, numOf(prev, 'points_earned'), LoopwayColors.amber),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(color: LoopwayColors.line, height: 1),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '段位 · ${segLevel.name}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: LoopwayColors.ink),
                ),
              ),
              Text(
                next == null
                    ? '已达最高段位'
                    : '距 ${next.name} ${_kmLabel(next.threshold - _totalDistanceM)}',
                style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: segProgress,
              minHeight: 8,
              backgroundColor: LoopwayColors.line,
              color: LoopwayColors.lime,
            ),
          ),
          if (area > 0) ...<Widget>[
            const SizedBox(height: 10),
            Text('本周期新增领地 ${(area / 10000).toStringAsFixed(2)} 万㎡',
                style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
          ],
        ],
      ),
    );
  }

  /// G1-live：加入「产出中」实时进度动画，当天即可看到积分在增长。
  Widget _territoryYieldCard() {
    final y = _yield;
    if (y == null || y.isEmpty) return const SizedBox.shrink();
    // est_today = 服务端按当前时刻实时估算的今日产出（每次打开都会重算、随时间增长）。
    // points = 昨日已实际到账。territory_count = 真实有效领地数。
    final pts = y['est_today'] as int? ?? y['points'] as int? ?? 0;
    final estFull = y['est_full'] as int? ?? pts;
    final settled = y['points'] as int? ?? 0;
    final cnt = y['territory_count'] as int? ?? y['territories'] as int? ?? 0;
    final expiring = y['est_expiring'] as int? ?? 0;
    final ratio = cnt > 0 ? (cnt - expiring) / cnt : 0.0;
    return GestureDetector(
      onTap: () => unawaited(Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => TerritoryYieldPage(
            api: widget.api,
            initial: y,
          ),
        ),
      )),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: LoopwayColors.cyan.withValues(alpha: 0.30)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              LoopwayColors.cyan.withValues(alpha: 0.12),
              LoopwayColors.glass2,
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: LoopwayColors.cyan.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.terrain_outlined, size: 15, color: LoopwayColors.cyan),
                ),
                const SizedBox(width: 8),
                const Text('领地今日产出',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
                const Spacer(),
                Text('+$pts 积分',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.cyan)),
              ],
            ),
            const SizedBox(height: 9),
            Text('$cnt 块领地 · 满维护 ${cnt - expiring} 块${expiring > 0 ? ' · $expiring 块临期' : ''}',
                style: const TextStyle(fontSize: 11, color: LoopwayColors.muted)),
            const SizedBox(height: 8),
            // 实时产出进度：服务端按当前时刻估算（est_today 随时间增长），
            // est_full 为全天预计；每次打开都会重算，当天可见「增长中」。
            _YieldLiveProgress(
              estimatedToday: pts,
              estimatedFull: estFull,
              settled: settled,
              maintainRatio: ratio.clamp(0.0, 1.0),
              active: cnt > 0,
            ),
            if (expiring > 0) ...<Widget>[
              const SizedBox(height: 8),
              const Text('保护期将到的领地产出已下降，去续期恢复满额 →',
                  style: TextStyle(fontSize: 10, color: LoopwayColors.amber)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniMilestone(String label, String reward, double ratio, Color color) {
    final value = ratio.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(label, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
            const Spacer(),
            Text(reward, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 4,
            backgroundColor: LoopwayColors.page2,
            color: color,
          ),
        ),
      ],
    );
  }

  /// P58：里程文案（米 -> km）。不足 1km 时显示米，避免 0.0km 误导。
  String _kmLabel(int meters) {
    if (meters <= 0) return '0 km';
    if (meters < 1000) return '$meters m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  Widget _stat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color),
          ),
          const SizedBox(height: 3),
          Text(label, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
        ],
      ),
    );
  }

  Widget _glass({required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: LoopwayColors.glass2,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: LoopwayColors.line),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// 领地产出「增长中」实时进度组件。
/// 服务端每日 00:10 结算一次，这里按当日已过时间线性累积展示，
/// 配合呼吸动画与数字滚动，让用户当天就能看到产出正在发生，而非次日才见数字。
class _YieldLiveProgress extends StatefulWidget {
  const _YieldLiveProgress({
    required this.estimatedToday,
    required this.estimatedFull,
    required this.settled,
    required this.maintainRatio,
    required this.active,
  });

  /// 服务端按当前时刻估算的今日产出（随时间增长）。
  final int estimatedToday;
  /// 服务端估算的全天预计产出。
  final int estimatedFull;
  /// 昨日已实际到账积分。
  final int settled;
  /// 满维护领地占比，用于进度条最终落点。
  final double maintainRatio;
  /// 是否有领地在产出。
  final bool active;

  @override
  State<_YieldLiveProgress> createState() => _YieldLiveProgressState();
}

class _YieldLiveProgressState extends State<_YieldLiveProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  double _dayRatio = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _recalc();
  }

  void _recalc() {
    final now = DateTime.now();
    // 结算点 00:10，到次日 00:10 为一个产出周期。
    final minutes = now.hour * 60 + now.minute;
    final sinceSettle = minutes >= 10 ? minutes - 10 : minutes + (24 * 60 - 10);
    _dayRatio = (sinceSettle / (24 * 60)).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) {
      return const Text('暂无产出中的领地，圈地后每日自动到账',
          style: TextStyle(fontSize: 10, color: LoopwayColors.muted));
    }
    // 进度条 = 当日时间进度 × 维护系数，叠加轻微呼吸，体现「正在累积」。
    final base = (_dayRatio * (0.35 + 0.65 * widget.maintainRatio)).clamp(0.0, 1.0);
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (BuildContext context, Widget? child) {
        final breathe = 0.015 * _ctrl.value;
        final shown = (base + breathe).clamp(0.0, 1.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 6, height: 6,
                  decoration: BoxDecoration(
                    color: LoopwayColors.lime,
                    shape: BoxShape.circle,
                    boxShadow: <BoxShadow>[
                      BoxShadow(color: LoopwayColors.lime.withValues(alpha: 0.4 * (1 - _ctrl.value)), blurRadius: 6 * _ctrl.value + 2),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text('产出中 · 当前累计 ${widget.estimatedToday} 分',
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.lime, fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('全天预计 +${widget.estimatedFull}',
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
              ],
            ),
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: shown,
                minHeight: 6,
                backgroundColor: LoopwayColors.line,
                valueColor: AlwaysStoppedAnimation<Color>(LoopwayColors.lime),
              ),
            ),
            const SizedBox(height: 5),
            Text('昨日已到账 ${widget.settled} 分 · 次日 00:10 自动结算',
                style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
          ],
        );
      },
    );
  }
}

/// 依据昵称确定插画头像 emoji（内置默认头像池，替代文字头像）。
String _avatarEmoji(String nickname) {
  const emoji = <String>['🦊', '🐺', '🐳', '🦁', '🐼', '🐯', '🦅', '🐙', '🦄', '🐧', '🐝', '🦋'];
  final h = nickname.codeUnits.fold<int>(0, (s, c) => s + c);
  return emoji[h % emoji.length];
}
