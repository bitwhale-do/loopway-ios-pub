import 'dart:math' as math;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/territory.dart';
import '../theme/loopway_theme.dart';

/// A1 领地地图占位层：按经纬度绘制服务端下发的真实轨迹多边形。
/// 国内生产必须替换为有资质地图 SDK；此层只用于 MVP 验证领地表达。
class TerritoryMapPainter extends CustomPainter {
  const TerritoryMapPainter({
    required this.bbox,
    required this.territories,
    this.selectedId,
    this.highlightId,
    this.dashPhase = 0,
  });

  final List<double> bbox;
  final List<Territory> territories;
  final String? selectedId;
  final String? highlightId;
  final double dashPhase;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = LoopwayColors.page2);
    _drawRoads(canvas, size);

    final (minLng, minLat, maxLng, maxLat) = (
      bbox[0],
      bbox[1],
      bbox[2],
      bbox[3],
    );
    Offset project(double lng, double lat) => Offset(
          (lng - minLng) / (maxLng - minLng) * size.width,
          size.height - (lat - minLat) / (maxLat - minLat) * size.height,
        );

    for (final territory in territories) {
      final rings = _ringsOf(territory.geom);
      if (rings.isEmpty) continue;
      final selected = territory.id == selectedId;
      final highlighted = territory.id == highlightId;
      final color = switch (territory.status) {
        'OPEN' => LoopwayColors.coral,
        'PROTECTED' => LoopwayColors.violet,
        _ => LoopwayColors.cyan,
      };

      for (final ring in rings) {
        if (ring.length < 3) continue;
        final path = Path()..moveTo(
              project(ring.first[0], ring.first[1]).dx,
              project(ring.first[0], ring.first[1]).dy,
            );
        for (var i = 1; i < ring.length; i++) {
          final o = project(ring[i][0], ring[i][1]);
          path.lineTo(o.dx, o.dy);
        }
        path.close();

        canvas.drawPath(
          path,
          Paint()..color = color.withValues(alpha: selected ? 0.26 : 0.13),
        );
        if (highlighted) {
          canvas.drawPath(
            path,
            Paint()
              ..color = LoopwayColors.coral
              ..style = PaintingStyle.stroke
              ..strokeWidth = 10
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
          );
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = color.withValues(alpha: selected ? 1.0 : 0.75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = selected ? 2.8 : 1.8,
        );

        final center = path.getBounds().center;
        canvas.drawCircle(
          center,
          selected ? 6 : 4,
          Paint()..color = color,
        );
        canvas.drawCircle(
          center,
          selected ? 14 : 10,
          Paint()
            ..color = color.withValues(alpha: 0.16)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
  }

  List<List<List<double>>> _ringsOf(Map<String, dynamic> geom) {
    final type = geom['type'] as String?;
    final coords = geom['coordinates'];
    if (coords is! List) return const <List<List<double>>>[];
    if (type == 'Polygon') {
      return <List<List<double>>>[_ringOf(coords.first)];
    }
    if (type == 'MultiPolygon') {
      return coords
          .whereType<List>()
          .map((poly) => poly.isEmpty ? <List<double>>[] : _ringOf(poly.first))
          .toList();
    }
    return const <List<List<double>>>[];
  }

  List<List<double>> _ringOf(dynamic raw) {
    if (raw is! List) return const <List<double>>[];
    return raw
        .whereType<List>()
        .map((p) => <double>[
              (p[0] as num?)?.toDouble() ?? 0,
              (p[1] as num?)?.toDouble() ?? 0,
            ])
        .toList();
  }

  void _drawRoads(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF24324A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-20, size.height * 0.28),
      Offset(size.width + 20, size.height * 0.24),
      paint,
    );
    canvas.drawLine(
      Offset(-20, size.height * 0.68),
      Offset(size.width + 20, size.height * 0.72),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.36, -20),
      Offset(size.width * 0.44, size.height + 20),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.76, -20),
      Offset(size.width * 0.70, size.height + 20),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant TerritoryMapPainter oldDelegate) {
    return oldDelegate.bbox != bbox ||
        oldDelegate.territories != territories ||
        oldDelegate.selectedId != selectedId ||
        oldDelegate.highlightId != highlightId ||
        oldDelegate.dashPhase != dashPhase;
  }
}

/// A1 页签共用：把 GeoJSON 的所有外环顶点取出来算中心，供列表排序/定位提示。
Offset territoryCenter(Iterable<Territory> territories, String id) {
  final t = territories.firstWhere(
    (item) => item.id == id,
    orElse: () => territories.first,
  );
  final geom = t.geom;
  final coords = geom['coordinates'];
  if (coords is! List || coords.isEmpty) return Offset.zero;
  final ring = (coords.first as List).first;
  if (ring is! List || ring.isEmpty) return Offset.zero;
  final xs = <double>[];
  final ys = <double>[];
  for (final p in ring) {
    if (p is! List) continue;
    xs.add((p[0] as num?)?.toDouble() ?? 0);
    ys.add((p[1] as num?)?.toDouble() ?? 0);
  }
  if (xs.isEmpty) return Offset.zero;
  return Offset(
    xs.reduce(math.min) + (xs.reduce(math.max) - xs.reduce(math.min)) / 2,
    ys.reduce(math.min) + (ys.reduce(math.max) - ys.reduce(math.min)) / 2,
  );
}
