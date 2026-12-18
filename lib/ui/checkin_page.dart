import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../theme/loopway_theme.dart';

/// 每日签到：自然月全勤、连续 7/15 天里程碑、补登卡补签。
class CheckinPage extends StatefulWidget {
  const CheckinPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<CheckinPage> createState() => _CheckinPageState();
}

class _CheckinPageState extends State<CheckinPage> {
  Map<String, dynamic> _status = <String, dynamic>{};
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final s = await widget.api.getCheckinStatus();
      if (!mounted) return;
      setState(() { _status = s; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; });
      _toast('读取签到状态失败：$e');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _checkin() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await widget.api.doCheckin();
      final grants = (r['grants'] as List<dynamic>? ?? const <dynamic>[]);
      await _load();
      _toast(grants.isEmpty ? '签到成功，明日继续' : '签到成功，额外奖励已到账');
    } catch (e) {
      _toast('签到失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _makeup(String date) async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121820),
        title: const Text('补签确认', style: TextStyle(color: Colors.white, fontSize: 15)),
        content: Text('消耗 1 张补登卡补签 $date？\n本月还剩 ${_remainingMakeup()} 次。',
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认补签', style: TextStyle(color: LoopwayColors.lime)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await widget.api.makeupCheckin(date);
      await _load();
      _toast('补签成功，连续天数已续接');
    } catch (e) {
      _toast('补签失败：${e is ApiException ? e.message : '请稍后重试'}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _remainingMakeup() {
    final used = _status['makeup_used_month'] as int? ?? 0;
    final limit = _status['makeup_limit_month'] as int? ?? 4;
    return limit > used ? limit - used : 0;
  }

  @override
  Widget build(BuildContext context) {
    final checked = _status['today_checked'] as bool? ?? false;
    final streak = _status['streak_days'] as int? ?? 0;
    final cards = _status['makeup_card_qty'] as int? ?? 0;
    final monthFull = _status['month_full'] as bool? ?? false;
    final calendar = (_status['calendar'] as List<dynamic>? ?? const <dynamic>[])
        .cast<Map<String, dynamic>>();
    final makeupDates = (_status['makeup_dates'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic d) => d.toString())
        .toSet();

    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(
        backgroundColor: LoopwayColors.page,
        title: const Text('每日签到', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
        iconTheme: const IconThemeData(color: LoopwayColors.ink),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: LoopwayColors.lime))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: <Widget>[
                  _glass(
                    child: Column(
                      children: <Widget>[
                        const Text('已连续签到', style: TextStyle(color: LoopwayColors.muted, fontSize: 11)),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: <Widget>[
                            Text('$streak', style: const TextStyle(
                                color: LoopwayColors.lime, fontSize: 48, fontWeight: FontWeight.w900)),
                            const Text(' 天', style: TextStyle(color: LoopwayColors.ink, fontSize: 15)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: checked ? LoopwayColors.page2 : LoopwayColors.lime,
                              foregroundColor: checked ? LoopwayColors.ink : Colors.black,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: checked || _busy ? null : _checkin,
                            child: Text(checked ? '今日已签到' : '签到领积分 +10',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _glass(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('里程碑奖励', style: TextStyle(color: LoopwayColors.ink, fontSize: 13, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 12),
                        _milestone('连续 7 天', '+100 分 + 补登卡 ×1', streak >= 7, streak, 7, LoopwayColors.cyan),
                        const SizedBox(height: 10),
                        _milestone('连续 15 天', '+300 分', streak >= 15, streak, 15, LoopwayColors.violet),
                        const SizedBox(height: 10),
                        _milestone('自然月全勤', '+800 分', monthFull, monthFull ? 1 : 0, 1, LoopwayColors.amber),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _glass(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            const Text('本月日历', style: TextStyle(color: LoopwayColors.ink, fontSize: 13, fontWeight: FontWeight.w700)),
                            Text('补登卡 ×$cards · 本月可补 ${_remainingMakeup()} 次',
                                style: const TextStyle(color: LoopwayColors.muted, fontSize: 10)),
                          ],
                        ),
                        const SizedBox(height: 12),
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
                                _remainingMakeup() > 0;
                            return GestureDetector(
                              onTap: canFix ? () => unawaited(_makeup(date)) : null,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: status == 'CHECKED'
                                      ? LoopwayColors.lime.withValues(alpha: 0.22)
                                      : status == 'MISSED'
                                          ? LoopwayColors.coral.withValues(alpha: 0.12)
                                          : LoopwayColors.page2.withValues(alpha: status == 'INACTIVE' ? 0.35 : 1),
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
                        const SizedBox(height: 10),
                        const Text('缺勤日点击可用补登卡补签；补签后连续天数自动续接。',
                            style: TextStyle(color: LoopwayColors.muted, fontSize: 10)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _milestone(String title, String reward, bool done, int value, int target, Color color) {
    final ratio = target <= 0 ? 0.0 : (value >= target ? 1.0 : value / target);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(title, style: const TextStyle(color: LoopwayColors.ink, fontSize: 12)),
            Text(reward, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 6,
            backgroundColor: LoopwayColors.page2,
            color: done ? color : color.withValues(alpha: 0.45),
          ),
        ),
      ],
    );
  }

  Widget _glass({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: child,
    );
  }
}
