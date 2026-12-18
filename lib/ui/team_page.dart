import 'dart:async';

// ignore: deprecated_member_use // Flutter 3.50 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/social.dart';
import '../services/api_client.dart';
import '../theme/loopway_theme.dart';
import 'faction_play_pages.dart';

/// A11 队伍页：我的阵营、成员列表、可加入阵营。
class TeamPage extends StatefulWidget {
  const TeamPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  FactionList? _factions;
  FactionDetail? _detail;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final factions = await widget.api.listFactions();
      FactionDetail? detail;
      final mine = factions.mine;
      if (mine != null) {
        detail = await widget.api.getFaction(mine.id);
      }
      if (!mounted) return;
      setState(() {
        _factions = factions;
        _detail = detail;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _join(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.joinFaction(id);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已加入阵营，出发吧！')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加入失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestName() async {
    if (_busy) return;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: LoopwayColors.page2,
        title: const Text('自起阵营名', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
        content: TextField(
          controller: controller,
          maxLength: 16,
          style: const TextStyle(color: LoopwayColors.ink, fontSize: 13),
          decoration: const InputDecoration(
            hintText: '2-16 字，审核通过后自动建队',
            hintStyle: TextStyle(color: LoopwayColors.muted, fontSize: 12),
            border: OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消', style: TextStyle(color: LoopwayColors.muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime, foregroundColor: LoopwayColors.page),
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('提交'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.length < 2 || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.submitFactionNameRequest(name);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('阵营名已提交，审核通过后自动建队')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('提交失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final factions = _factions;
    final detail = _detail;
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          color: LoopwayColors.lime,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 32),
            children: <Widget>[
              _Header(color: detail != null ? _colorOf(detail.color) : null),
              const SizedBox(height: 8),
              // 队伍按城市分组：明确告诉用户当前看到的是哪座城市的阵营。
              if (factions != null && factions.items.isNotEmpty)
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(Icons.location_on_outlined, size: 12, color: LoopwayColors.cyan),
                      const SizedBox(width: 4),
                      Text(
                        '${factions.items.first.cityName} · 同城队伍',
                        style: const TextStyle(fontSize: 11, color: LoopwayColors.cyan),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              if (_error != null)
                _ErrorState(error: _error!, onRetry: () => unawaited(_load()))
              else if (factions == null)
                const _Skeleton()
              else ...<Widget>[
                if (detail != null) _MyFactionCard(detail: detail),
                if (detail != null) ...<Widget>[
                  const SizedBox(height: 14),
                  _FactionEntries(detail: detail, api: widget.api, factions: factions),
                  const SizedBox(height: 18),
                  const _SectionTitle(title: '阵营成员', icon: Icons.groups_outlined),
                  const SizedBox(height: 10),
                  ...detail.members.map((m) => _MemberRow(member: m)),
                ],
                const SizedBox(height: 22),
                _SectionTitle(title: detail == null ? '选择阵营' : '切换阵营', icon: Icons.flag_outlined),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 38,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: LoopwayColors.cyan,
                      side: const BorderSide(color: LoopwayColors.line),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => unawaited(_requestName()),
                    icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
                    label: const Text('自起阵营名', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 12),
                ...factions.items.where((f) => !f.joined).map(
                  (f) => _JoinCard(faction: f, busy: _busy, onJoin: () => unawaited(_join(f.id))),
                ),
                if (factions.items.every((f) => f.joined))
                  const Text('已加入当前城市全部阵营', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _colorOf(String hex) {
    final value = int.tryParse(hex.replaceAll('#', ''), radix: 16);
    return value == null ? LoopwayColors.lime : Color(0xFF000000 | value);
  }
}

class _Header extends StatelessWidget {
  const _Header({this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: (color ?? LoopwayColors.cyan).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: (color ?? LoopwayColors.cyan).withValues(alpha: 0.32)),
          ),
          child: Icon(Icons.groups_rounded, color: color ?? LoopwayColors.cyan, size: 21),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('队伍', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
              SizedBox(height: 3),
              Text('同场动态 · 阵营目标 V1 开放', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
            ],
          ),
        ),
      ],
    );
  }
}

/// L1 入口区：看板 / 约赛 / 聊天 / 战报 / 转移，点击进入 L2 页面（不堆单页）。
class _FactionEntries extends StatelessWidget {
  const _FactionEntries({required this.detail, required this.api, required this.factions});

  final FactionDetail detail;
  final ApiClient api;
  final FactionList? factions;

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final entries = <Map<String, dynamic>>[
      <String, dynamic>{'icon': Icons.leaderboard_outlined, 'label': '阵营看板', 'desc': '人数 · 里程 · 面积 · 产出', 'color': LoopwayColors.lime, 'page': FactionDashboardPage(api: api, factionId: detail.id, name: detail.name, color: detail.color)},
      <String, dynamic>{'icon': Icons.sports_esports_outlined, 'label': '约赛', 'desc': '发起挑战 · 平台出奖', 'color': LoopwayColors.amber, 'page': FactionMatchesPage(api: api, myFactionId: detail.id, myFactionName: detail.name, factions: (factions?.items ?? <FactionItem>[]).map((f) => <String, dynamic>{'id': f.id, 'name': f.name}).toList())},
      <String, dynamic>{'icon': Icons.chat_bubble_outline, 'label': '阵营聊天', 'desc': '队友沟通 · 内容过滤', 'color': LoopwayColors.cyan, 'page': FactionChatPage(api: api, factionId: detail.id, name: detail.name)},
      <String, dynamic>{'icon': Icons.article_outlined, 'label': '战报', 'desc': '周产出 · 我的分配', 'color': LoopwayColors.violet, 'page': FactionReportPage(api: api)},
      <String, dynamic>{'icon': Icons.swap_horiz, 'label': '转移阵营', 'desc': '每月限次 · 扣分', 'color': LoopwayColors.coral, 'page': FactionTransferPage(api: api, factions: (factions?.items ?? <FactionItem>[]).map((f) => <String, dynamic>{'id': f.id, 'name': f.name}).toList(), currentId: detail.id)},
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.85,
      children: entries.map((e) {
        final color = e['color'] as Color;
        return GestureDetector(
          onTap: () => _push(context, e['page'] as Widget),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: LoopwayColors.glass,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: LoopwayColors.line),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                  child: Icon(e['icon'] as IconData, size: 18, color: color),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(e['label'] as String, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
                      const SizedBox(height: 2),
                      Text(e['desc'] as String, style: const TextStyle(fontSize: 9, color: LoopwayColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _MyFactionCard extends StatelessWidget {
  const _MyFactionCard({required this.detail});

  final FactionDetail detail;

  @override
  Widget build(BuildContext context) {
    final color = Color(0xFF000000 | (int.tryParse(detail.color.replaceAll('#', ''), radix: 16) ?? 0xB8FF5C));
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[color.withValues(alpha: 0.18), LoopwayColors.glass2],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 阵营徽章 + 名称 + 排名。
          Row(
            children: <Widget>[
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    colors: <Color>[color, LoopwayColors.cyan],
                  ),
                ),
                child: Icon(Icons.bolt_rounded, color: LoopwayColors.page, size: 24),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(detail.name, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
                    Text('${detail.cityName} · 第 3 名 / 12 支队伍',
                        style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: LoopwayColors.lime.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: LoopwayColors.lime.withValues(alpha: 0.3)),
                ),
                child: Text(
                  detail.myRole == 'OWNER' ? '已加入 · 主理人'
                      : detail.myRole == 'ADMIN' ? '已加入 · 管理员' : '已加入',
                  style: const TextStyle(fontSize: 9, color: LoopwayColors.lime, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // 阵营周目标进度。
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              const Text('阵营周目标', style: TextStyle(fontSize: 10, color: LoopwayColors.muted)),
              Text(
                '${detail.members.fold<int>(0, (s, m) => s + m.lands)} / 10 块',
                style: const TextStyle(fontSize: 10, color: LoopwayColors.lime, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (detail.members.fold<int>(0, (s, m) => s + m.lands) / 10).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.09),
              color: LoopwayColors.lime,
            ),
          ),
          const SizedBox(height: 14),
          // 成员头像墙。
          Row(
            children: <Widget>[
              ...detail.members.take(6).map((m) => _avatarBubble(m)),
              if (detail.members.length > 6)
                Container(
                  margin: const EdgeInsets.only(left: -6),
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: LoopwayColors.glass2,
                    border: Border.all(color: LoopwayColors.line, width: 2),
                  ),
                  child: Center(
                    child: Text('+${detail.members.length - 6}',
                        style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              _stat('本周贡献', '${detail.members.fold<int>(0, (s, m) => s + m.lands)} 块'),
              const SizedBox(width: 24),
              _stat('阵营积分', '${detail.members.fold<int>(0, (s, m) => s + m.points)}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _avatarBubble(MemberItem m) {
    // 用昵称哈希确定插画配色 + emoji 头像，避免文字超圈。
    const emoji = <String>['🦊', '🐺', '🐳', '🦁', '🐼', '🐯', '🦅', '🐙', '🦄', '🐧'];
    const palette = <List<Color>>[
      <Color>[LoopwayColors.lime, LoopwayColors.cyan],
      <Color>[LoopwayColors.violet, LoopwayColors.cyan],
      <Color>[LoopwayColors.amber, LoopwayColors.coral],
      <Color>[LoopwayColors.cyan, LoopwayColors.violet],
    ];
    final h = m.nickname.codeUnits.fold<int>(0, (s, c) => s + c);
    final grad = palette[h % palette.length];
    return Container(
      width: 30,
      height: 30,
      margin: const EdgeInsets.only(left: -6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: grad),
        border: Border.all(color: LoopwayColors.page2, width: 2),
      ),
      child: Center(child: Text(emoji[h % emoji.length], style: const TextStyle(fontSize: 14))),
    );
  }

  Widget _stat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member});

  final MemberItem member;

  @override
  Widget build(BuildContext context) {
    final isOwner = member.role == 'OWNER';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: LoopwayColors.lime.withValues(alpha: 0.14),
              border: Border.all(color: LoopwayColors.lime.withValues(alpha: 0.3)),
            ),
            child: Center(
              child: Text(
                _avatarEmoji(member.nickname),
                style: const TextStyle(fontSize: 17),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(member.nickname, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
                const SizedBox(height: 2),
                Text('${member.userCode} · ${member.lands} 块领地', style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
              ],
            ),
          ),
          if (isOwner)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: LoopwayColors.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text('主理人', style: TextStyle(fontSize: 9, color: LoopwayColors.amber)),
            )
          else
            Text('${member.points} 分', style: const TextStyle(fontSize: 11, color: LoopwayColors.muted)),
        ],
      ),
    );
  }
}

class _JoinCard extends StatelessWidget {
  const _JoinCard({required this.faction, required this.busy, required this.onJoin});

  final FactionItem faction;
  final bool busy;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final color = Color(0xFF000000 | (int.tryParse(faction.color.replaceAll('#', ''), radix: 16) ?? 0xB8FF5C));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Row(
        children: <Widget>[
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(faction.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
                const SizedBox(height: 2),
                Text('${faction.memberCount} 人 · ${faction.landCount} 块领地', style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
              ],
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: color.withValues(alpha: 0.55)),
              foregroundColor: color,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: busy ? null : onJoin,
            child: const Text('加入', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 15, color: LoopwayColors.cyan),
        const SizedBox(width: 7),
        Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
      ],
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List<Widget>.generate(
        4,
        (_) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          height: 88,
          decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: <Widget>[
          Text(error, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: LoopwayColors.danger)),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime),
            onPressed: onRetry,
            child: const Text('重试', style: TextStyle(color: LoopwayColors.page)),
          ),
        ],
      ),
    );
  }
}

/// 依据昵称确定插画头像 emoji（与头像墙一致，纯展示，无文字超圈问题）。
String _avatarEmoji(String nickname) {
  const emoji = <String>['🦊', '🐺', '🐳', '🦁', '🐼', '🐯', '🦅', '🐙', '🦄', '🐧'];
  final h = nickname.codeUnits.fold<int>(0, (s, c) => s + c);
  return emoji[h % emoji.length];
}
