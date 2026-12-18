// ignore: deprecated_member_use // Flutter 3.50 沿用 SDK 内置 Material
import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/loopway_theme.dart';

/// 圈途统一完成动效：描边成环 → 中心点亮 → 粒子扩散 → 结果卡浮现。
/// 用于圈地成功、挑战结算、奖励/铭牌到账等确认场景。
Future<void> showCelebration(
  BuildContext context, {
  required String title,
  required String subtitle,
  int points = 0,
  String? badgeLabel,
  IconData icon = Icons.check_rounded,
  Color accent = LoopwayColors.lime,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '完成确认',
    barrierColor: const Color(0xCC050912),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondary) {
      return _CelebrationDialog(
        title: title,
        subtitle: subtitle,
        points: points,
        badgeLabel: badgeLabel,
        icon: icon,
        accent: accent,
      );
    },
    transitionBuilder: (BuildContext context, Animation<double> animation,
        Animation<double> secondary, Widget child) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
}

class _CelebrationDialog extends StatefulWidget {
  const _CelebrationDialog({
    required this.title,
    required this.subtitle,
    required this.points,
    this.badgeLabel,
    required this.icon,
    required this.accent,
  });

  final String title;
  final String subtitle;
  final int points;
  final String? badgeLabel;
  final IconData icon;
  final Color accent;

  @override
  State<_CelebrationDialog> createState() => _CelebrationDialogState();
}

class _CelebrationDialogState extends State<_CelebrationDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _closeTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..forward();
    _closeTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (BuildContext context, Widget? child) {
          final double p = _controller.value.clamp(0.0, 1.0);
          final double eased = Curves.easeOutCubic.transform(p);
          return SizedBox(
            width: 320,
            height: 372,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                CustomPaint(
                  size: const Size(320, 372),
                  painter: _CelebrationPainter(progress: eased, accent: widget.accent),
                ),
                Positioned(
                  top: 46,
                  child: Opacity(
                    opacity: (p * 1.4).clamp(0.0, 1.0),
                    child: Container(
                      width: 82,
                      height: 82,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: LoopwayColors.page2.withValues(alpha: 0.96),
                        border: Border.all(color: widget.accent.withValues(alpha: 0.85), width: 2),
                        boxShadow: <BoxShadow>[
                          BoxShadow(color: widget.accent.withValues(alpha: 0.22), blurRadius: 30),
                        ],
                      ),
                      child: Icon(widget.icon, color: widget.accent, size: 38),
                    ),
                  ),
                ),
                Positioned(
                  top: 178,
                  left: 18,
                  right: 18,
                  child: Transform.translate(
                    offset: Offset(0, (1 - eased) * 26),
                    child: Opacity(
                      opacity: (p * 1.25).clamp(0.0, 1.0),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                        decoration: BoxDecoration(
                          color: LoopwayColors.glass2,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: LoopwayColors.line),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              widget.title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: LoopwayColors.ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.subtitle,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: LoopwayColors.muted,
                              ),
                            ),
                            if (widget.points > 0) ...<Widget>[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(
                                  color: widget.accent.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: widget.accent.withValues(alpha: 0.4)),
                                ),
                                child: Text(
                                  '+${widget.points} 积分',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: widget.accent,
                                  ),
                                ),
                              ),
                            ],
                            if (widget.badgeLabel != null) ...<Widget>[
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  Icon(Icons.workspace_premium_outlined,
                                      size: 14, color: LoopwayColors.amber),
                                  const SizedBox(width: 5),
                                  Text(
                                    widget.badgeLabel!,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: LoopwayColors.amber,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      '完成',
                      style: TextStyle(fontSize: 12, color: LoopwayColors.muted),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CelebrationPainter extends CustomPainter {
  const _CelebrationPainter({required this.progress, required this.accent});

  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, 128);
    final double radius = 68;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius + 26,
      Paint()..color = accent.withValues(alpha: 0.06 * progress),
    );

    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      Paint()
        ..color = accent.withValues(alpha: 0.95)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 14),
      -math.pi / 2 + 0.55,
      math.pi * 1.45 * progress,
      false,
      Paint()
        ..color = LoopwayColors.cyan.withValues(alpha: 0.72)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    for (int i = 0; i < 14; i++) {
      final double angle = (i / 14) * math.pi * 2 + progress * 0.8;
      final double r = radius + 8 + progress * 54;
      final double alpha = (1 - progress) * 0.75;
      if (alpha <= 0) continue;
      canvas.drawCircle(
        center + Offset(math.cos(angle) * r, math.sin(angle) * r),
        2.2 + (i % 3),
        Paint()..color = i.isEven ? accent.withValues(alpha: alpha) : LoopwayColors.cyan.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CelebrationPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.accent != accent;
}
