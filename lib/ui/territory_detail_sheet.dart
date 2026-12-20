import 'dart:async';
import 'dart:ui' as ui;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/territory.dart';
import '../models/territory_detail.dart';
import '../services/api_client.dart';
import '../theme/loopway_theme.dart';
import '../widgets/celebration_overlay.dart';

/// A5 领地详情：真实多边形摘要 + 续期门槛 + 去续期入口。
class TerritoryDetailSheet extends StatefulWidget {
  const TerritoryDetailSheet({
    super.key,
    required this.api,
    required this.territory,
    required this.onRenew,
  });

  final ApiClient api;
  final Territory territory;
  final VoidCallback onRenew;

  static Future<void> show({
    required BuildContext context,
    required ApiClient api,
    required Territory territory,
    required VoidCallback onRenew,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: LoopwayColors.page2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext context) => TerritoryDetailSheet(
        api: api,
        territory: territory,
        onRenew: onRenew,
      ),
    );
  }

  @override
  State<TerritoryDetailSheet> createState() => _TerritoryDetailSheetState();
}

class _TerritoryDetailSheetState extends State<TerritoryDetailSheet> {
  TerritoryDetail? _detail;
  Map<String, dynamic>? _yield;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait(<Future<dynamic>>[
        widget.api.getTerritory(widget.territory.id),
        widget.api.getTerritoryYield(widget.territory.id, days: 1).catchError(
          (Object _) => <String, dynamic>{
            'items': <dynamic>[], 'est_today': 0, 'est_full': 0, 'load_failed': true,
          },
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _detail = results[0] as TerritoryDetail;
        _yield = results[1] as Map<String, dynamic>;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _startRelay() async {
    try {
      final runs = await widget.api.listMyRuns();
      if (!mounted) return;
      if (runs.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂无可接力守护的有效轨迹，请先完成一次圈地。')),
        );
        return;
      }
      final selected = await showDialog<String>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          backgroundColor: LoopwayColors.page2,
          title: const Text('选择接力轨迹', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: runs.length,
              separatorBuilder: (_, __) => const Divider(height: 1, color: LoopwayColors.line),
              itemBuilder: (BuildContext context, int index) {
                final run = runs[index];
                return ListTile(
                  dense: true,
                  title: Text(
                    '${(run.distanceM / 1000).toStringAsFixed(1)} km · ${run.startedAt.substring(0, 16)}',
                    style: const TextStyle(fontSize: 12, color: LoopwayColors.ink),
                  ),
                  subtitle: const Text('归属不变，仅延长保护期', style: TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                  onTap: () => Navigator.of(context).pop(run.id),
                );
              },
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消', style: TextStyle(color: LoopwayColors.muted)),
            ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final result = await widget.api.relayGuard(widget.territory.id, selected);
      if (!mounted) return;
      if (result.accepted) {
        await showCelebration(
          context,
          title: '接力守护成功',
          subtitle: '第 ${result.seq} 次守护 · 领地归属不变',
          points: result.pointsDelta,
          icon: Icons.group_outlined,
          accent: LoopwayColors.cyan,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('接力未通过：${result.rejectReason ?? "未知原因"}')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('接力失败：$error')));
    }
  }

  Future<void> _startDispute() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: LoopwayColors.page2,
        title: const Text('领地申诉', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
        content: TextField(
          controller: controller,
          maxLines: 4,
          maxLength: 200,
          style: const TextStyle(color: LoopwayColors.ink, fontSize: 13),
          decoration: const InputDecoration(
            hintText: '请说明争议原因，至少 4 个字',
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
    if (reason == null || reason.length < 4 || !mounted) return;
    try {
      await widget.api.submitTerritoryDispute(widget.territory.id, reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('申诉已提交，平台将在 24 小时内复核')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('申诉失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail ?? widget.territory;
    final nextKm = _detail?.nextRequiredKm;
    final seq = _detail?.renewalSeq ?? 0;
    final color = detail.status == 'OPEN' ? LoopwayColors.coral : LoopwayColors.violet;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: LoopwayColors.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border: Border.all(color: color),
                  ),
                  child: Icon(Icons.route, color: color, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        detail.isClaimable
                            ? '无主领地 · 可占领'
                            : '${detail.ownerNickname ?? detail.ownerCode ?? '未知跑者'} 的领地',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: LoopwayColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${detail.displayStatus} · v${detail.version}'
                        '${detail.badgeTier.isEmpty ? '' : ' · ${detail.badgeTier}'}',
                        style: const TextStyle(fontSize: 11, color: LoopwayColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _row('面积', '${((detail.areaM2 ?? 0) / 10000).toStringAsFixed(2)} 万㎡'),
            _row('续期次数', '$seq'),
            _row(
              '保护至',
              _formatTime(detail.protectedUntil) ?? '已开放',
            ),
            _row(
              '下次续期门槛',
              nextKm == null ? '加载中…' : '${nextKm.toStringAsFixed(1)} km',
            ),
            _yieldRow(),
            _yieldStatus(),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(fontSize: 10, color: LoopwayColors.danger),
              ),
            ],
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: LoopwayColors.glass2,
                    border: Border.all(color: LoopwayColors.line),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '${detail.isClaimable
                        ? '占领须用一段真实轨迹：跑满最小成环里程并覆盖该无主领地，'
                        : '续期须用一段真实轨迹：沿已有领地跑满门槛里程并与领地相交，'}'
                    '成功后保护期为 7 天，积分由平台发放。',
                    style: const TextStyle(fontSize: 11, color: LoopwayColors.muted, height: 1.5),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: LoopwayColors.lime,
                  foregroundColor: LoopwayColors.page,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                ),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onRenew();
                },
                child: Text(
                  detail.isClaimable ? '去跑步占领这块领地' : '去跑步续期',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            if (!detail.isClaimable) ...<Widget>[
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LoopwayColors.cyan,
                    side: const BorderSide(color: LoopwayColors.line),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  ),
                  onPressed: () => unawaited(_startRelay()),
                  icon: const Icon(Icons.group_outlined, size: 17),
                  label: const Text('队友接力守护', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 40,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LoopwayColors.muted,
                    side: const BorderSide(color: LoopwayColors.line),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  ),
                  onPressed: () => unawaited(_startDispute()),
                  icon: const Icon(Icons.gavel_outlined, size: 16),
                  label: const Text('申诉复核', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: const TextStyle(fontSize: 12, color: LoopwayColors.muted)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 230),
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: LoopwayColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// G1：今日产出与维护状态。est_today 为服务端按当前时刻的实时预估，
  /// 结算空档期也能看到随时间增长的数值，不再显示「结算中 / 暂无产出」。
  Widget _yieldRow() {
    final raw = _yield;
    final failed = raw?['load_failed'] == true;
    final pts = raw?['est_today'] as int? ?? 0;
    final full = raw?['est_full'] as int? ?? 0;
    // 区分三种状态：加载失败 / 真实暂无预估 / 有预估，避免把失败误报成"首次结算中"。
    final String label;
    if (failed) {
      label = '产出数据加载失败 · 请稍后重试';
    } else if (pts > 0) {
      label = '+$pts 积分 · 预计 $full';
    } else {
      label = '保护期内 · 次日 00:10 结算到账';
    }
    return _row('今日产出', label);
  }

  Widget _yieldStatus() {
    final detailModel = _detail ?? widget.territory;
    final items = (_yield?['items'] as List<dynamic>?) ?? const <dynamic>[];
    final first = items.isNotEmpty && items.first is Map<String, dynamic>
        ? items.first as Map<String, dynamic>
        : <String, dynamic>{};
    final detail = (first['detail'] as String?) ?? '';
    final maintain = first['maintain_pct'] as int? ?? 100;
    String text;
    Color color;
    if (detailModel.isClaimable) {
      // 到期领地已停止产出，展示真实状态而非"满维护持续产出"。
      text = '保护期已结束 · 已停止产出，可用新轨迹重新圈地占领';
      color = LoopwayColors.danger;
    } else if (detail.contains('EXPIRE_SOON') || maintain <= 0 || detail.contains('NEAR_EXPIRE')) {
      text = '保护期将到 · 产出下降，续期恢复满额';
      color = LoopwayColors.amber;
    } else {
      text = '保护期内 · 积分实时预估中，次日 00:10 结算到账';
      color = LoopwayColors.cyan;
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Row(
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 10, color: color)),
          ),
        ],
      ),
    );
  }

  String? _formatTime(String? raw) {
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    return '${local.month}/${local.day} ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}
