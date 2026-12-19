// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../../theme/loopway_theme.dart';
import 'app_chrome.dart';

/// 等级晋升（效果图 07）：盘山公路 + 6 级站点 + 山巅城市领主。
/// 用 CustomPainter 绘制之字形山路，站点沿弯道分布，相比平铺列表更省版面。
class LevelRoad extends StatelessWidget {
  const LevelRoad({
    super.key,
    required this.currentPoints,
    // P58：站点门槛改为累计里程（米）；currentPoints 传的也是里程米数。
    this.levels = const <LevelStop>[
      LevelStop(0, '见习跑者', 0, Icons.egg_outlined, LoopwayColors.cyan),
      LevelStop(1, '街区探索者', 3000, Icons.directions_run, LoopwayColors.cyan),
      LevelStop(2, '城市游侠', 10000, Icons.hiking, LoopwayColors.lime),
      LevelStop(3, '领地守护者', 25000, Icons.shield_outlined, LoopwayColors.violet),
      LevelStop(4, '城市领航者', 60000, Icons.explore_outlined, LoopwayColors.violet),
      LevelStop(5, '城市领主', 150000, Icons.emoji_events, LoopwayColors.amber),
    ],
  });

  final int currentPoints;
  final List<LevelStop> levels;

  @override
  Widget build(BuildContext context) {
    final currentIndex = _currentIndex();
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        final h = w * 1.2;
        return Stack(
          children: <Widget>[
            CustomPaint(
              size: Size(w, h),
              painter: _RoadPainter(levels: levels, currentIndex: currentIndex),
            ),
            ...levels.asMap().entries.map((entry) {
              final i = entry.key;
              final stop = entry.value;
              final pos = _stopPosition(i, w, h);
              final reached = currentPoints >= stop.minPoints;
              final isCurrent = i == currentIndex;
              final isPeak = i == levels.length - 1;
              return Positioned(
                left: pos.dx - (isPeak ? 46 : 40),
                top: pos.dy - (isPeak ? 46 : 40),
                child: SizedBox(
                  width: isPeak ? 92 : 80,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: isCurrent ? 40 : 32,
                        height: isCurrent ? 40 : 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: LoopwayColors.page2,
                          border: Border.all(
                            color: reached ? stop.color : LoopwayColors.muted.withValues(alpha: 0.5),
                            width: isCurrent || isPeak ? 2.5 : 1.5,
                          ),
                          boxShadow: isCurrent || isPeak
                              ? <BoxShadow>[
                                  BoxShadow(
                                    color: stop.color.withValues(alpha: 0.3),
                                    blurRadius: 12,
                                  ),
                                ]
                              : null,
                        ),
                        child: Icon(
                          stop.icon,
                          size: isCurrent || isPeak ? 20 : 16,
                          color: reached ? stop.color : LoopwayColors.muted,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${stop.name}${isCurrent ? ' · 当前' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: isCurrent || isPeak ? FontWeight.w800 : FontWeight.w600,
                          color: isCurrent ? LoopwayColors.lime : (reached ? LoopwayColors.ink : LoopwayColors.muted),
                          // 深色描边：避免浅色路面/山体上白字看不清
                          shadows: const <Shadow>[
                            Shadow(offset: Offset(0, 1), blurRadius: 3, color: Color(0xE6000000)),
                            Shadow(offset: Offset(0, 0), blurRadius: 2, color: Color(0x99000000)),
                          ],
                        ),
                      ),
                      Text(
                        '${(stop.minPoints / 1000).toStringAsFixed(0)} km',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 8,
                          color: LoopwayColors.muted,
                          shadows: <Shadow>[
                            Shadow(offset: Offset(0, 1), blurRadius: 2, color: Color(0xE6000000)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  int _currentIndex() {
    var idx = 0;
    for (var i = 0; i < levels.length; i++) {
      if (currentPoints >= levels[i].minPoints) idx = i;
    }
    return idx;
  }

  /// 站点坐标（viewBox 360x430 归一到实际尺寸）。
  Offset _stopPosition(int i, double w, double h) {
    const pts = <Offset>[
      Offset(26, 374),
      Offset(300, 350),
      Offset(44, 288),
      Offset(286, 226),
      // 城市领航者移到左腰（截图中箭头所指位置），不再与领主同处右侧。
      Offset(70, 172),
      Offset(232, 78),
    ];
    final p = pts[i % pts.length];
    return Offset(p.dx / 360 * w, p.dy / 430 * h);
  }
}

class LevelStop {
  const LevelStop(this.index, this.name, this.minPoints, this.icon, this.color);

  final int index;
  final String name;
  final int minPoints;
  final IconData icon;
  final Color color;
}

class _RoadPainter extends CustomPainter {
  _RoadPainter({required this.levels, required this.currentIndex});

  final List<LevelStop> levels;
  final int currentIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 360;
    final sy = size.height / 430;

    // 天空：夜色到青绿的渐变，营造山水氛围。
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0xFF0B1526), Color(0xFF12262B), Color(0xFF0A1A1E)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // 远山层（浅），再叠近山层（深），形成层峦。
    final farHill = Path()
      ..moveTo(0, 250 * sy)
      ..lineTo(70 * sx, 150 * sy)
      ..lineTo(150 * sx, 210 * sy)
      ..lineTo(232 * sx, 96 * sy)
      ..lineTo(310 * sx, 200 * sy)
      ..lineTo(360 * sx, 160 * sy)
      ..lineTo(360 * sx, 430 * sy)
      ..lineTo(0, 430 * sy)
      ..close();
    canvas.drawPath(
      farHill,
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0xFF2A3D6B), Color(0xFF101A2E)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // 主山体剪影：山巅落在城市领主站点。
    final mountain = Path()
      ..moveTo(0, 430 * sy)
      ..lineTo(232 * sx, 34 * sy)
      ..lineTo(360 * sx, 430 * sy)
      ..close();
    canvas.drawPath(
      mountain,
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0x3D8B7CFF), Color(0x008B7CFF)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // 山脚湖水：底部一条青色水面，呼应"有山有水"。
    final lake = Path()
      ..moveTo(0, 400 * sy)
      ..quadraticBezierTo(180 * sx, 384 * sy, 360 * sx, 404 * sy)
      ..lineTo(360 * sx, 430 * sy)
      ..lineTo(0, 430 * sy)
      ..close();
    canvas.drawPath(
      lake,
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0xFF40C9B8), Color(0xFF30A0A0)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    // 山顶光晕。
    canvas.drawCircle(
      Offset(232 * sx, 62 * sy),
      74 * sx,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0x66FFC76B), Color(0x00FFC76B)],
        ).createShader(Rect.fromCircle(center: Offset(232 * sx, 62 * sy), radius: 74 * sx)),
    );

    final road = _roadPath(sx, sy);
    // 深色路基。
    canvas.drawPath(
      road,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 15 * sx
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF050810),
    );
    // 彩色路面。
    canvas.drawPath(
      road,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9 * sx
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = const LinearGradient(
          colors: <Color>[LoopwayColors.cyan, LoopwayColors.lime],
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
    // 中线虚线。
    canvas.drawPath(
      road,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 * sx
        ..color = Colors.white.withValues(alpha: 0.5)
        ..strokeCap = StrokeCap.round,
    );
  }

  Path _roadPath(double sx, double sy) {
    final p = <Offset>[
      Offset(26, 374),
      Offset(300, 350),
      Offset(296, 312),
      Offset(44, 288),
      Offset(48, 252),
      Offset(286, 226),
      Offset(282, 188),
      Offset(70, 172),
      Offset(72, 136),
      Offset(250, 122),
      Offset(248, 86),
      Offset(232, 78),
    ];
    final path = Path()..moveTo(p.first.dx * sx, p.first.dy * sy);
    for (var i = 1; i < p.length - 1; i++) {
      final curr = p[i];
      final next = p[i + 1];
      final mid = Offset((curr.dx + next.dx) / 2 * sx, (curr.dy + next.dy) / 2 * sy);
      path.quadraticBezierTo(curr.dx * sx, curr.dy * sy, mid.dx, mid.dy);
    }
    path.lineTo(p.last.dx * sx, p.last.dy * sy);
    return path;
  }

  @override
  bool shouldRepaint(covariant _RoadPainter old) =>
      old.currentIndex != currentIndex || old.levels != levels;
}

/// 升级进度卡（挂在等级图下方）。
class LevelProgressCard extends StatelessWidget {
  const LevelProgressCard({
    super.key,
    required this.currentPoints,
    required this.currentName,
    required this.nextName,
    required this.nextPoints,
    this.startPoints = 0,
  });

  final int currentPoints;
  final String currentName;
  final String nextName;
  final int nextPoints;
  /// 当前等级门槛（里程米数），用于计算真实进度。
  final int startPoints;

  @override
  Widget build(BuildContext context) {
    final span = (nextPoints - startPoints).clamp(1, 1000000);
    final progress = (nextPoints <= startPoints)
        ? 1.0
        : ((currentPoints - startPoints) / span).clamp(0.0, 1.0);
    // 还差里程 = 下一级门槛 − 当前累计里程，随跑步实时递减。
    final remainingM = (nextPoints - currentPoints).clamp(0, 1000000);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '距离下一级「$nextName」',
                style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
              ),
              Text(
                '还差 ${(remainingM / 1000).toStringAsFixed(1)} km',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: LoopwayColors.amber,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.09),
              color: LoopwayColors.lime,
            ),
          ),
        ],
      ),
    );
  }
}
