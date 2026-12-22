import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../theme/loopway_theme.dart';

/// 约赛模式/状态的中文展示；未知值原样返回便于排查。
String _matchModeText(String v) => switch (v) {
      'DISTANCE' => '距离赛',
      'AREA' => '面积赛',
      'RELAY' => '接力赛',
      _ => v,
    };
String _matchStatusText(String v) => switch (v) {
      'PENDING' => '待开始',
      'ACTIVE' => '进行中',
      'SETTLED' => '已结算',
      'CANCELLED' => '已取消',
      _ => v,
    };

/// F4-1 阵营看板：人数/活跃/里程/面积/预计池 + 每人里程榜（周/总切换）。
class FactionDashboardPage extends StatefulWidget {
  const FactionDashboardPage({super.key, required this.api, required this.factionId, required this.name, this.color = '#b8ff5c'});
  final ApiClient api;
  final String factionId;
  final String name;
  final String color;

  @override
  State<FactionDashboardPage> createState() => _FactionDashboardPageState();
}

class _FactionDashboardPageState extends State<FactionDashboardPage> {
  Map<String, dynamic>? _data;
  String _period = 'week';
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.getFactionDashboard(widget.factionId, period: _period);
      if (!mounted) return;
      setState(() { _data = data; _error = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _colorOf(widget.color);
    final data = _data;
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(backgroundColor: LoopwayColors.page, elevation: 0, title: Text('${widget.name} · 看板', style: const TextStyle(fontSize: 16, color: LoopwayColors.ink))),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          color: LoopwayColors.lime,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
            children: <Widget>[
              Row(
                children: <Widget>[
                  _chip('本周', _period == 'week', accent, () => setState(() { _period = 'week'; unawaited(_load()); })),
                  const SizedBox(width: 8),
                  _chip('累计', _period == 'total', accent, () => setState(() { _period = 'total'; unawaited(_load()); })),
                ],
              ),
              const SizedBox(height: 16),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: LoopwayColors.danger, fontSize: 12))
              else if (data == null)
                const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
              else ...<Widget>[
                _metrics(data, accent),
                const SizedBox(height: 22),
                const _SectionTitle('每人里程榜', Icons.leaderboard_outlined),
                const SizedBox(height: 10),
                ..._board(data),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _metrics(Map<String, dynamic> d, Color accent) {
    final unlocked = d['unlocked'] as bool? ?? false;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _stat('成员', '${d['member_count'] ?? 0}'),
              const SizedBox(width: 20),
              _stat('活跃', '${d['active_members'] ?? 0}'),
              const SizedBox(width: 20),
              _stat('总里程', '${(d['total_distance_km'] as num?)?.toStringAsFixed(1) ?? '0'} km'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              _stat('领地面积', '${d['area_m2'] ?? 0}㎡'),
              const SizedBox(width: 20),
              _stat('预计产出池', '${d['estimated_pool'] ?? 0} 分'),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: (unlocked ? LoopwayColors.lime : LoopwayColors.amber).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              unlocked ? '已解锁周产出' : '未达产出门槛',
              style: TextStyle(fontSize: 10, color: unlocked ? LoopwayColors.lime : LoopwayColors.amber),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _board(Map<String, dynamic> d) {
    final list = (d['board'] as List? ?? <dynamic>[]);
    if (list.isEmpty) return <Widget>[const _Empty('暂无里程数据')];
    return list.asMap().entries.map((entry) {
      final i = entry.key;
      final m = Map<String, dynamic>.from(entry.value as Map);
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: LoopwayColors.line)),
        child: Row(
          children: <Widget>[
            SizedBox(width: 24, child: Text('#${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: i < 3 ? LoopwayColors.amber : LoopwayColors.muted))),
            Expanded(child: Text('${m['nickname'] ?? ''}', style: const TextStyle(fontSize: 12, color: LoopwayColors.ink))),
            Text('${(m['distance_km'] as num?)?.toStringAsFixed(1) ?? '0'} km', style: const TextStyle(fontSize: 12, color: LoopwayColors.cyan, fontWeight: FontWeight.w700)),
          ],
        ),
      );
    }).toList();
  }

  Widget _stat(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
        ],
      );

  Widget _chip(String label, bool selected, Color accent, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.18) : LoopwayColors.glass,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: selected ? accent : LoopwayColors.line),
          ),
          child: Text(label, style: TextStyle(fontSize: 11, color: selected ? accent : LoopwayColors.muted, fontWeight: FontWeight.w700)),
        ),
      );
}

/// F4-3 约赛页：列表 + 发起（奖励包从后台配置读取，前端不写死）。
class FactionMatchesPage extends StatefulWidget {
  const FactionMatchesPage({super.key, required this.api, this.myFactionId = '', this.myFactionName = '', this.factions = const <Map<String, dynamic>>[]});
  final ApiClient api;
  final String myFactionId;
  final String myFactionName;
  final List<Map<String, dynamic>> factions;

  @override
  State<FactionMatchesPage> createState() => _FactionMatchesPageState();
}

class _FactionMatchesPageState extends State<FactionMatchesPage> {
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  Map<String, dynamic> _rewardPack = <String, dynamic>{};
  String? _error;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadConfig());
  }

  Future<void> _load() async {
    try {
      final items = await widget.api.listMatches();
      if (!mounted) return;
      setState(() { _items = items; _error = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  Future<void> _loadConfig() async {
    try {
      final cfg = await widget.api.getFactionConfig();
      if (!mounted) return;
      final raw = cfg['faction.match.reward_pack_json'];
      setState(() {
        _rewardPack = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      });
    } catch (_) {
      // 配置读取失败不影响列表浏览。
    }
  }

  String _rewardLabel(String key) {
    final def = _rewardPack[key];
    if (def is! Map) return '未配置';
    final kind = def['kind'] ?? '';
    if (kind == 'POINTS') return '${def['points'] ?? 0} 积分';
    return (def['name'] as String?) ?? (kind as String? ?? '商品');
  }

  Future<void> _openCreate() async {
    if (widget.myFactionId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先加入阵营再发起约赛')));
      return;
    }
    final opponents = widget.factions.where((f) => (f['id'] ?? '') != widget.myFactionId).toList();
    if (opponents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('当前没有其他阵营可挑战')));
      return;
    }
    String? rivalId = opponents.first['id'] as String?;
    String mode = 'DISTANCE';
    int duration = 30;
    final startsAt = DateTime.now().add(const Duration(minutes: 10));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: LoopwayColors.page,
          title: const Text('发起约赛', style: TextStyle(fontSize: 16, color: LoopwayColors.ink)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('对阵：${widget.myFactionName} vs 对手', style: const TextStyle(fontSize: 13, color: LoopwayColors.ink)),
                const SizedBox(height: 10),
                const Text('选择对手阵营', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
                DropdownButton<String>(
                  value: rivalId,
                  isExpanded: true,
                  dropdownColor: LoopwayColors.page,
                  items: opponents.map((f) => DropdownMenuItem<String>(
                        value: f['id'] as String? ?? '',
                        child: Text(f['name'] as String? ?? '阵营', style: const TextStyle(color: LoopwayColors.ink)),
                      )).toList(),
                  onChanged: (v) => setDlg(() => rivalId = v),
                ),
                const SizedBox(height: 6),
                const Text('赛制', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
                Wrap(
                  children: <Widget>[
                    for (final m in <String, String>{'DISTANCE': '里程', 'AREA': '面积', 'RELAY': '接力'}.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(m.value),
                          selected: mode == m.key,
                          onSelected: (_) => setDlg(() => mode = m.key),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text('时长', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
                Wrap(
                  children: <Widget>[
                    for (final d in <int>[30, 60, 90])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('$d 分钟'),
                          selected: duration == d,
                          onSelected: (_) => setDlg(() => duration = d),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('奖励包（后台配置）', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
                const SizedBox(height: 4),
                Text('达标参与 ${_rewardLabel('PARTICIPANT')}  ·  胜方 ${_rewardLabel('WINNER')}  ·  败方 ${_rewardLabel('LOSER')}  ·  MVP ${_rewardLabel('MVP')}',
                    style: const TextStyle(fontSize: 11, color: LoopwayColors.cyan)),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认发起')),
          ],
        ),
      ),
    );
    if (ok != true || rivalId == null || rivalId!.isEmpty) return;
    setState(() => _submitting = true);
    try {
      await widget.api.createMatch(<String, dynamic>{
        'faction_a': widget.myFactionId,
        'faction_b': rivalId,
        'mode': mode,
        'duration_min': duration,
        'starts_at': startsAt.toUtc().toIso8601String(),
        'region_wkt': '',
        'reward_pack': _rewardPack,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('约赛已发起')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('发起失败：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(
        backgroundColor: LoopwayColors.page, elevation: 0,
        title: const Text('约赛', style: TextStyle(fontSize: 16, color: LoopwayColors.ink)),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.add_circle_outline, color: LoopwayColors.lime),
            tooltip: '发起约赛',
            onPressed: _submitting ? null : _openCreate,
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          color: LoopwayColors.lime,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: LoopwayColors.line)),
                child: const Text('奖品由平台从后台统一配置（积分 / 实物 / 虚拟），发起时自动读取奖励包，前端不写死。', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
              ),
              const SizedBox(height: 14),
              if (_error != null) Text(_error!, style: const TextStyle(color: LoopwayColors.danger, fontSize: 12)),
              if (_items.isEmpty)
                const _Empty('暂无约赛')
              else
                ..._items.map((m) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(16), border: Border.all(color: LoopwayColors.line)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('${m['faction_a'] ?? ''}  vs  ${m['faction_b'] ?? ''}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
                          const SizedBox(height: 6),
                          Text('${_matchModeText(m['mode'] ?? '')} · ${m['starts_at'] ?? ''} · ${_matchStatusText(m['status'] ?? '')}', style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                        ],
                      ),
                    )),
            ],
          ),
        ),
      ),
    );
  }
}

/// F4-4 阵营聊天页：5s 轮询 + 发送。
class FactionChatPage extends StatefulWidget {
  const FactionChatPage({super.key, required this.api, required this.factionId, required this.name});
  final ApiClient api;
  final String factionId;
  final String name;

  @override
  State<FactionChatPage> createState() => _FactionChatPageState();
}

class _FactionChatPageState extends State<FactionChatPage> {
  final TextEditingController _ctrl = TextEditingController();
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_load(silent: true)));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final items = await widget.api.listChat(widget.factionId);
      if (!mounted) return;
      setState(() => _items = items);
    } catch (_) {
      // 轮询静默失败。
    }
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    try {
      await widget.api.sendChat(widget.factionId, text);
      _ctrl.clear();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('发送失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(backgroundColor: LoopwayColors.page, elevation: 0, title: Text('${widget.name} · 聊天', style: const TextStyle(fontSize: 16, color: LoopwayColors.ink))),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: _items.isEmpty
                  ? <Widget>[const _Empty('还没有消息，打个招呼吧')]
                  : _items.map((m) => Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: LoopwayColors.line)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('${m['nickname'] ?? ''}', style: const TextStyle(fontSize: 11, color: LoopwayColors.cyan)),
                            const SizedBox(height: 4),
                            Text('${m['content'] ?? ''}', style: const TextStyle(fontSize: 13, color: LoopwayColors.ink)),
                          ],
                        ),
                      )).toList(),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
            decoration: const BoxDecoration(color: LoopwayColors.page2, border: Border(top: BorderSide(color: LoopwayColors.line))),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    style: const TextStyle(color: LoopwayColors.ink, fontSize: 13),
                    decoration: const InputDecoration(hintText: '说点什么…', hintStyle: TextStyle(color: LoopwayColors.muted, fontSize: 12), border: InputBorder.none),
                    onSubmitted: (_) => unawaited(_send()),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime, foregroundColor: LoopwayColors.page, minimumSize: const Size(56, 36)),
                  onPressed: () => unawaited(_send()),
                  child: const Text('发送', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// F4-7 转移阵营页。
class FactionTransferPage extends StatefulWidget {
  const FactionTransferPage({super.key, required this.api, required this.factions, required this.currentId});
  final ApiClient api;
  final List<Map<String, dynamic>> factions;
  final String currentId;

  @override
  State<FactionTransferPage> createState() => _FactionTransferPageState();
}

class _FactionTransferPageState extends State<FactionTransferPage> {
  bool _busy = false;

  Future<void> _transfer(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.api.transferFaction(id);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已转移阵营')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('转移失败：$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final others = widget.factions.where((f) => f['id'] != widget.currentId).toList();
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(backgroundColor: LoopwayColors.page, elevation: 0, title: const Text('转移阵营', style: TextStyle(fontSize: 16, color: LoopwayColors.ink))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: LoopwayColors.line)),
              child: const Text('每自然月限次、每次扣分，加入后有冷静期；历史贡献仍归原阵营。', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
            ),
            const SizedBox(height: 14),
            if (others.isEmpty)
              const _Empty('暂无可转移的其他阵营')
            else
              ...others.map((f) => Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: LoopwayColors.line)),
                    child: Row(
                      children: <Widget>[
                        Expanded(child: Text('${f['name'] ?? ''}', style: const TextStyle(fontSize: 13, color: LoopwayColors.ink))),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: LoopwayColors.cyan, side: const BorderSide(color: LoopwayColors.line)),
                          onPressed: _busy ? null : () => unawaited(_transfer('${f['id']}')),
                          child: const Text('转入', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                  )),
          ],
        ),
      ),
    );
  }
}

/// F4-2 战报/分配记录页。
class FactionReportPage extends StatefulWidget {
  const FactionReportPage({super.key, required this.api});
  final ApiClient api;

  @override
  State<FactionReportPage> createState() => _FactionReportPageState();
}

class _FactionReportPageState extends State<FactionReportPage> {
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final items = await widget.api.listMyDistributions();
      if (!mounted) return;
      setState(() => _items = items);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(backgroundColor: LoopwayColors.page, elevation: 0, title: const Text('战报 · 我的分配', style: TextStyle(fontSize: 16, color: LoopwayColors.ink))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: _items.isEmpty
              ? <Widget>[const _Empty('暂无周分配记录')]
              : _items.map((m) => Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(color: LoopwayColors.glass, borderRadius: BorderRadius.circular(14), border: Border.all(color: LoopwayColors.line)),
                    child: Row(
                      children: <Widget>[
                        Expanded(child: Text('${m['week_key'] ?? ''} · ${_matchModeText(m['mode'] ?? '')}', style: const TextStyle(fontSize: 12, color: LoopwayColors.ink))),
                        Text('+${m['points'] ?? 0} 分', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.lime)),
                      ],
                    ),
                  )).toList(),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, this.icon);
  final String title;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Row(
        children: <Widget>[
          Icon(icon, size: 15, color: LoopwayColors.cyan),
          const SizedBox(width: 7),
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
        ],
      );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(child: Text(text, style: const TextStyle(fontSize: 12, color: LoopwayColors.muted))),
      );
}

Color _colorOf(String hex) {
  final value = int.tryParse(hex.replaceAll('#', ''), radix: 16);
  return value == null ? LoopwayColors.lime : Color(0xFF000000 | value);
}
