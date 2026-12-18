// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../../models/badge.dart';
import '../../theme/loopway_theme.dart';
import 'app_chrome.dart';

/// 铭牌墙（效果图 06）：金/银/铜三档金属质感 + 扫光动效 + 未点亮灰暗。
/// 点击铭牌展开解锁条件与已完成进度。
class BadgeWall extends StatefulWidget {
  const BadgeWall({
    super.key,
    required this.items,
    required this.unlockedCodes,
    this.progress = const <String, double>{},
  });

  /// 全部铭牌目录（含未获得）。
  final List<BadgeItem> items;
  /// 已解锁的 code 集合。
  final Set<String> unlockedCodes;
  /// 每种铭牌的完成进度 0..1（未解锁时展示）。
  final Map<String, double> progress;

  @override
  State<BadgeWall> createState() => _BadgeWallState();
}

class _BadgeWallState extends State<BadgeWall> with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  )..repeat();
  String? _selected;

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sorted = List<BadgeItem>.from(widget.items)
      ..sort((a, b) {
        final au = widget.unlockedCodes.contains(a.code) ? 0 : 1;
        final bu = widget.unlockedCodes.contains(b.code) ? 0 : 1;
        return au.compareTo(bu);
      });

    final selected = _selected != null
        ? widget.items.where((b) => b.code == _selected).firstOrNull
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 14,
            crossAxisSpacing: 10,
            childAspectRatio: 0.78,
          ),
          itemCount: sorted.length,
          itemBuilder: (context, index) {
            final b = sorted[index];
            final unlocked = widget.unlockedCodes.contains(b.code);
            // 错峰扫光：每个铭牌相位不同。
            final phase = (index * 0.17) % 1.0;
            return GestureDetector(
              onTap: () => setState(() => _selected = b.code),
              child: AnimatedBuilder(
                animation: _shine,
                builder: (context, _) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      CustomPaint(
                        size: const Size(72, 80),
                        painter: _MedalPainter(
                          tier: b.tier,
                          unlocked: unlocked,
                          shinePhase: phase,
                          animationValue: _shine.value,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        b.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: unlocked ? _tierColor(b.tier) : LoopwayColors.muted,
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
        if (selected != null)
          _buildDetail(context, selected),
      ],
    );
  }

  Widget _buildDetail(BuildContext context, BadgeItem b) {
    final unlocked = widget.unlockedCodes.contains(b.code);
    final progress = widget.progress[b.code] ?? (unlocked ? 1.0 : 0.0);
    return GlassCard(
      margin: const EdgeInsets.only(top: 14),
      borderColor: LoopwayColors.lime.withValues(alpha: 0.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                unlocked ? Icons.lock_open : Icons.lock_outline,
                size: 18,
                color: unlocked ? LoopwayColors.lime : LoopwayColors.muted,
              ),
              const SizedBox(width: 8),
              Text(
                '${b.name} · ${unlocked ? '已解锁' : '未解锁'}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: LoopwayColors.ink,
                ),
              ),
              const Spacer(),
              Chip(
                label: Text(b.material, style: const TextStyle(fontSize: 9)),
                visualDensity: VisualDensity.compact,
                labelStyle: const TextStyle(color: LoopwayColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _unlockHint(b),
            style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.09),
              color: LoopwayColors.lime,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                unlocked ? '已点亮' : '${(progress * 100).round()}%',
                style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: LoopwayColors.lime,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _unlockHint(BadgeItem b) {
    const hints = <String, String>{
      'FIRST_CLAIM': '完成首次圈地即可点亮「初占」。',
      'STREAK_WEEK': '连续守护领地满 7 天。',
      'SEASON_RUNNER': '完成一个赛季的里程目标。',
      'SEASON_KEEPER': '赛季内圈下 3 块新领地。',
      'CITY_LORD': '累计积分达到 15,000，登顶城市领主。',
    };
    return hints[b.code] ?? '持续参与跑步、圈地与阵营活动即可解锁。';
  }

  static Color _tierColor(String tier) {
    return switch (tier.toUpperCase()) {
      'GOLD' || 'LEGENDARY' => LoopwayColors.amber,
      'SILVER' => const Color(0xFFdbe6f0),
      'BRONZE' => const Color(0xFFe0a066),
      _ => LoopwayColors.lime,
    };
  }
}

class _MedalPainter extends CustomPainter {
  _MedalPainter({
    required this.tier,
    required this.unlocked,
    required this.shinePhase,
    required this.animationValue,
  });

  final String tier;
  final bool unlocked;
  final double shinePhase;
  final double animationValue;

  List<Color> _metal() {
    if (!unlocked) return <Color>[Color(0xFF6b7889), Color(0xFF3f4a59)];
    return switch (tier.toUpperCase()) {
      'GOLD' || 'LEGENDARY' => <Color>[Color(0xFFfff6c2), Color(0xFFffd35e), Color(0xFFb9821f), Color(0xFFffe9a0)],
      'SILVER' => <Color>[Color(0xFFFFFFFF), Color(0xFFdbe6f0), Color(0xFF8797aa), Color(0xFFf2f7fc)],
      'BRONZE' => <Color>[Color(0xFFffdab0), Color(0xFFdf9552), Color(0xFF8d4f22), Color(0xFFf3bd85)],
      _ => <Color>[Color(0xFFc9ff5c), Color(0xFF8bf07a), Color(0xFF3de3c0)],
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 70;
    canvas.save();
    canvas.scale(s, s);

    final path = Path();
    path.moveTo(35, 3);
    path.lineTo(63, 13);
    path.lineTo(63, 43);
    path.cubicTo(63, 59, 51, 69, 35, 75);
    path.cubicTo(19, 69, 7, 59, 7, 43);
    path.lineTo(7, 13);
    path.close();

    final metal = _metal();
    final fill = Paint()
      ..shader = LinearGradient(
        colors: metal,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(const Rect.fromLTWH(7, 3, 56, 72));
    canvas.drawPath(path, fill);

    // 内描边斜面。
    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white.withValues(alpha: unlocked ? 0.38 : 0.12)
      ..strokeWidth = 1.3;
    final innerPath = Path();
    innerPath.moveTo(35, 9);
    innerPath.lineTo(57, 18);
    innerPath.lineTo(57, 43);
    innerPath.cubicTo(57, 55, 48, 62, 35, 67);
    innerPath.cubicTo(22, 62, 13, 55, 13, 43);
    innerPath.lineTo(13, 18);
    innerPath.close();
    canvas.drawPath(innerPath, inner);

    // 中心徽记（星形，暗色压印）。
    final mark = Paint()
      ..style = PaintingStyle.fill
      ..color = unlocked ? Color(0xFF07120b).withValues(alpha: 0.82) : Color(0xFF0b1220).withValues(alpha: 0.6);
    final star = Path();
    star.moveTo(35, 20);
    star.lineTo(39, 31);
    star.lineTo(50, 32);
    star.lineTo(42, 39);
    star.lineTo(44, 50);
    star.lineTo(35, 44);
    star.lineTo(26, 50);
    star.lineTo(28, 39);
    star.lineTo(20, 32);
    star.lineTo(31, 31);
    star.close();
    canvas.drawPath(star, mark);

    // 扫光：斜向高光带沿盾牌扫过。
    if (unlocked) {
      canvas.save();
      canvas.clipPath(path);
      final t = (animationValue + shinePhase) % 1.0;
      final dx = -40 + t * 150;
      final shine = Paint()
        ..shader = LinearGradient(
          colors: <Color>[
            Colors.transparent,
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.85),
            Colors.white.withValues(alpha: 0.0),
            Colors.transparent,
          ],
          stops: const <double>[0.0, 0.35, 0.5, 0.65, 1.0],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Rect.fromLTWH(dx - 12, -10, 24, 100));
      canvas.drawRect(Rect.fromLTWH(dx - 12, -10, 24, 100), shine);
      canvas.restore();

      // 星芒闪烁。
      final twinkle = 0.12 + 0.88 * ((animationValue * 2 + shinePhase) % 1.0);
      final glint = Paint()..color = Colors.white.withValues(alpha: twinkle);
      canvas.drawCircle(const Offset(53, 22), 1.6, glint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MedalPainter old) =>
      old.animationValue != animationValue || old.shinePhase != shinePhase || old.unlocked != unlocked || old.tier != tier;
}
