import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/track_point.dart';
import '../theme/loopway_theme.dart';

/// MVP 地图占位层：不接高德/百度 SDK，纯 CustomPainter 绘制。
/// 上线时国内生产必须换有资质地图服务商，本绘制层仅用于验证轨迹反馈。
class TrackMapPainter extends CustomPainter {
  const TrackMapPainter({
    required this.points,
    required this.dashPhase,
    required this.isClosed,
    required this.showStaticTerritories,
  });

  final List<TrackPoint> points;
  final double dashPhase;
  final bool isClosed;
  final bool showStaticTerritories;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = LoopwayColors.page2);
    if (showStaticTerritories) {
      _drawRoads(canvas, size);
      _drawStaticTerritories(canvas, size);
    }
    if (points.isEmpty) return;

    final bounds = _bounds(points);
    final centerLng = (bounds.left + bounds.right) / 2;
    final centerLat = (bounds.top + bounds.bottom) / 2;
    final rawScale = math.min(
      size.width / ((bounds.right - bounds.left) * 1.5),
      size.height / ((bounds.top - bounds.bottom) * 1.5),
    );
    final scale = rawScale.isFinite && rawScale > 0 ? rawScale : 1.0;

    Offset project(TrackPoint p) => Offset(
          size.width / 2 + (p.lng - centerLng) * scale,
          size.height / 2 - (p.lat - centerLat) * scale,
        );

    final path = Path()..moveTo(project(points.first).dx, project(points.first).dy);
    for (var i = 1; i < points.length; i++) {
      final o = project(points[i]);
      path.lineTo(o.dx, o.dy);
    }

    // 领地填充：闭合后显示青柠→青色半透明渐变。
    if (points.length >= 3) {
      final fill = Path.from(path)..close();
      final rect = Rect.fromLTWH(0, 0, size.width, size.height);
      canvas.drawPath(
        fill,
        Paint()
          ..shader = ui.Gradient.linear(
            rect.topLeft,
            rect.bottomRight,
            <Color>[
              LoopwayColors.lime.withValues(alpha: isClosed ? 0.26 : 0.08),
              LoopwayColors.cyan.withValues(alpha: isClosed ? 0.12 : 0.04),
            ],
          ),
      );
    }

    // 发光底线 + 流动虚线，表达实时采样。
    canvas.drawPath(
      path,
      Paint()
        ..color = LoopwayColors.cyan.withValues(alpha: 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = LoopwayColors.cyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    _drawDashed(canvas, path, LoopwayColors.lime, 3.2, dashPhase);

    // 起点 / 当前点。
    _drawMarker(canvas, project(points.first), LoopwayColors.cyan, 7);
    _drawMarker(canvas, project(points.last), LoopwayColors.lime, 6);
  }

  Rect _bounds(List<TrackPoint> pts) {
    var minLng = pts.first.lng;
    var maxLng = pts.first.lng;
    var minLat = pts.first.lat;
    var maxLat = pts.first.lat;
    for (final p in pts) {
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
    }
    // 单点或极小范围时给一个默认视野，避免除零。
    if (maxLng - minLng < 0.0005) {
      minLng -= 0.0005;
      maxLng += 0.0005;
    }
    if (maxLat - minLat < 0.0005) {
      minLat -= 0.0005;
      maxLat += 0.0005;
    }
    return Rect.fromLTRB(minLng, maxLat, maxLng, minLat);
  }

  void _drawMarker(Canvas canvas, Offset center, Color color, double radius) {
    canvas.drawCircle(
      center,
      radius * 2.2,
      Paint()..color = color.withValues(alpha: 0.16),
    );
    canvas.drawCircle(center, radius, Paint()..color = color);
  }

  void _drawDashed(
    Canvas canvas,
    Path path,
    Color color,
    double width,
    double phase,
  ) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    const dash = 7.0;
    const gap = 8.0;
    for (final metric in path.computeMetrics()) {
      var d = phase % (dash + gap);
      while (d < metric.length) {
        final end = (d + dash).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(d, end), paint);
        d += dash + gap;
      }
    }
  }

  void _drawRoads(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF24324A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-20, size.height * 0.26),
      Offset(size.width + 20, size.height * 0.22),
      paint,
    );
    canvas.drawLine(
      Offset(-20, size.height * 0.66),
      Offset(size.width + 20, size.height * 0.72),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.34, -20),
      Offset(size.width * 0.42, size.height + 20),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.74, -20),
      Offset(size.width * 0.68, size.height + 20),
      paint,
    );
  }

  void _drawStaticTerritories(Canvas canvas, Size size) {
    // 其他跑友领地（紫）：HiFi A1/A3 中的"保护中"。
    final violetPath = Path()
      ..moveTo(size.width * 0.61, size.height * 0.14)
      ..lineTo(size.width * 0.92, size.height * 0.18)
      ..lineTo(size.width * 0.96, size.height * 0.35)
      ..lineTo(size.width * 0.72, size.height * 0.33)
      ..close();
    canvas.drawPath(
      violetPath,
      Paint()..color = LoopwayColors.violet.withValues(alpha: 0.12),
    );
    canvas.drawPath(
      violetPath,
      Paint()
        ..color = LoopwayColors.violet.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // 可争夺区（珊瑚）：
    final coralPath = Path()
      ..moveTo(size.width * 0.08, size.height * 0.76)
      ..lineTo(size.width * 0.30, size.height * 0.72)
      ..lineTo(size.width * 0.34, size.height * 0.88)
      ..lineTo(size.width * 0.12, size.height * 0.90)
      ..close();
    canvas.drawPath(
      coralPath,
      Paint()..color = LoopwayColors.coral.withValues(alpha: 0.10),
    );
    canvas.drawPath(
      coralPath,
      Paint()
        ..color = LoopwayColors.coral.withValues(alpha: 0.60)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant TrackMapPainter oldDelegate) {
    return oldDelegate.dashPhase != dashPhase ||
        oldDelegate.points.length != points.length ||
        oldDelegate.isClosed != isClosed ||
        oldDelegate.showStaticTerritories != showStaticTerritories;
  }
}
