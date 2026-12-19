import 'dart:async';

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../theme/loopway_theme.dart';

/// G1：领地产出明细二级页 —— 按领地展示今日产出、面积、维护状态；近 7 日趋势。
class TerritoryYieldPage extends StatefulWidget {
  const TerritoryYieldPage({
    super.key,
    required this.api,
    required this.initial,
  });

  final ApiClient api;
  final Map<String, dynamic> initial;

  @override
  State<TerritoryYieldPage> createState() => _TerritoryYieldPageState();
}

class _TerritoryYieldPageState extends State<TerritoryYieldPage> {
  late Map<String, dynamic> _data;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _data = widget.initial;
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = await widget.api.getMyTerritoryYield();
    if (!mounted) return;
    setState(() {
      _data = next;
      _busy = false;
    });
  }

  String _status(String detail) {
    if (detail.contains('EXPIRE_SOON')) return '即将失保 · 50%';
    if (detail.contains('NEAR_EXPIRE')) return '临近到期 · ${detail.contains('RUN_BOOST') ? '已加成' : '80%'}';
    if (detail.contains('IDLE')) return '满维护 · 未活跃';
    return '满维护 · 100%';
  }

  Color _statusColor(String detail) {
    if (detail.contains('EXPIRE_SOON')) return LoopwayColors.danger;
    if (detail.contains('NEAR_EXPIRE')) return LoopwayColors.amber;
    return LoopwayColors.cyan;
  }

  @override
  Widget build(BuildContext context) {
    final items = (_data['items'] as List<dynamic>?) ?? const <dynamic>[];
    final trend = (_data['trend'] as List<dynamic>?) ?? const <dynamic>[];
    final pts = _data['points'] as int? ?? 0;
    final estToday = _data['est_today'] as int? ?? 0;
    final estFull = _data['est_full'] as int? ?? 0;
    final date = (_data['date'] as String?) ?? '';
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(
        backgroundColor: LoopwayColors.page,
        title: const Text('领地产出明细',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.refresh, color: LoopwayColors.cyan, size: 20),
            onPressed: () => unawaited(_refresh()),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
          children: <Widget>[
            _summary(pts, items.length, date),
            const SizedBox(height: 10),
            _todayEstimate(estToday, estFull),
            const SizedBox(height: 18),
            const Text('近 7 日趋势',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
            const SizedBox(height: 10),
            _trend(trend),
            const SizedBox(height: 18),
            const Text('各领地今日产出',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
            const SizedBox(height: 10),
            if (items.isEmpty)
              const Text('今日暂无产出明细，圈地成功后次日起自动结算。',
                  style: TextStyle(fontSize: 11, color: LoopwayColors.muted))
            else
              ...items.map((dynamic m) => _item(m is Map<String, dynamic> ? m : <String, dynamic>{})),
          ],
        ),
      ),
    );
  }

  Widget _summary(int pts, int cnt, String date) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LoopwayColors.cyan.withValues(alpha: 0.30)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[LoopwayColors.cyan.withValues(alpha: 0.14), LoopwayColors.glass2],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('昨日自动入账',
              style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text('+$pts',
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: LoopwayColors.cyan)),
              const SizedBox(width: 6),
              const Text('积分', style: TextStyle(fontSize: 13, color: LoopwayColors.muted)),
            ],
          ),
          const SizedBox(height: 6),
          Text('$cnt 块有效领地 · $date · 1 积分 = 0.01 元',
              style: const TextStyle(fontSize: 11, color: LoopwayColors.muted)),
        ],
      ),
    );
  }

  /// 今日实时预估：服务端按当前时刻重算，每次进入/刷新都会变化。
  Widget _todayEstimate(int estToday, int estFull) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: LoopwayColors.glass2,
        border: Border.all(color: LoopwayColors.lime.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.auto_graph, size: 16, color: LoopwayColors.lime),
          const SizedBox(width: 8),
          const Text('今日实时预估',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
          const Spacer(),
          Text('+$estToday / 全天 $estFull',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: LoopwayColors.lime)),
        ],
      ),
    );
  }

  Widget _trend(List<dynamic> trend) {
    if (trend.isEmpty) {
      return const Text('暂无趋势数据', style: TextStyle(fontSize: 11, color: LoopwayColors.muted));
    }
    final max = trend
        .map((dynamic m) => (m is Map<String, dynamic> ? m['points'] as int? ?? 0 : 0))
        .fold<int>(0, (int a, int b) => a > b ? a : b);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: LoopwayColors.glass2,
        border: Border.all(color: LoopwayColors.line),
      ),
      child: SizedBox(
        height: 78,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: trend.map((dynamic m) {
            final map = m is Map<String, dynamic> ? m : <String, dynamic>{};
            final pts = map['points'] as int? ?? 0;
            final h = max > 0 ? (pts / max * 58).clamp(3.0, 58.0) : 3.0;
            return Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  Text('$pts', style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
                  const SizedBox(height: 3),
                  Container(
                    height: h,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: LoopwayColors.cyan.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text((map['date'] as String?) ?? '',
                      style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _item(Map<String, dynamic> m) {
    final detail = (m['detail'] as String?) ?? '';
    final pts = m['points'] as int? ?? 0;
    final area = m['area_m2'] as int? ?? 0;
    final base = m['base_points'] as int? ?? 0;
    final maintain = m['maintain_pct'] as int? ?? 0;
    final active = m['active_pct'] as int? ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: LoopwayColors.glass2,
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text('领地 · ${(area / 10000).toStringAsFixed(2)} 万㎡',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
              const Spacer(),
              Text('+$pts',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _statusColor(detail))),
            ],
          ),
          const SizedBox(height: 6),
          Text('面积基础 $base × 维护 $maintain% × 活跃 $active%',
              style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
          const SizedBox(height: 4),
          Text(_status(detail),
              style: TextStyle(fontSize: 10, color: _statusColor(detail))),
        ],
      ),
    );
  }
}
