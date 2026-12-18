import 'dart:math' as math;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/presence.dart';
import '../models/track_point.dart';
import '../theme/loopway_theme.dart';

/// 占位地图上的同场光点层。投影规则与 TrackMapPainter / TerritoryMapPainter
/// 保持一致：有轨迹时按轨迹 bounds，否则按城市 bbox。
class PresencePainter extends CustomPainter {
  const PresencePainter({
    required this.dots,
    required this.bbox,
    required this.points,
    this.overflow = 0,
    this.repaint = 0,
  });

  final List<RunnerDot> dots;
  final List<double> bbox;
  final List<TrackPoint> points;
  final int overflow;
  final int repaint;

  @override
  bool shouldRepaint(covariant PresencePainter old) =>
      old.dots != dots || old.bbox != bbox || old.points != points ||
      old.overflow != overflow || old.repaint != repaint;

  @override
  void paint(Canvas canvas, Size size) {
    if (dots.isEmpty && overflow == 0) return;
    late final Offset Function(double, double) project;

    if (points.length >= 2) {
      var minLng = points.first.lng;
      var maxLng = points.first.lng;
      var minLat = points.first.lat;
      var maxLat = points.first.lat;
      for (final p in points) {
        minLng = math.min(minLng, p.lng);
        maxLng = math.max(maxLng, p.lng);
        minLat = math.min(minLat, p.lat);
        maxLat = math.max(maxLat, p.lat);
      }
      if (maxLng - minLng < 0.0005) {
        minLng -= 0.0005;
        maxLng += 0.0005;
      }
      if (maxLat - minLat < 0.0005) {
        minLat -= 0.0005;
        maxLat += 0.0005;
      }
      final centerLng = (minLng + maxLng) / 2;
      final centerLat = (minLat + maxLat) / 2;
      final rawScale = math.min(
        size.width / ((maxLng - minLng) * 1.5),
        size.height / ((maxLat - minLat) * 1.5),
      );
      final scale = rawScale.isFinite && rawScale > 0 ? rawScale : 1.0;
      project = (lng, lat) => Offset(
            size.width / 2 + (lng - centerLng) * scale,
            size.height / 2 - (lat - centerLat) * scale,
          );
    } else {
      final minLng = bbox[0];
      final minLat = bbox[1];
      final maxLng = bbox[2];
      final maxLat = bbox[3];
      project = (lng, lat) => Offset(
            (lng - minLng) / (maxLng - minLng) * size.width,
            size.height - (lat - minLat) / (maxLat - minLat) * size.height,
          );
    }

    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );

    for (final dot in dots) {
      final o = project(dot.lng, dot.lat);
      final color = dot.isSelf
          ? LoopwayColors.lime
          : dot.isTeammate
              ? LoopwayColors.cyan
              : LoopwayColors.amber;
      canvas.drawCircle(o, 12, Paint()..color = color.withValues(alpha: 0.14));
      canvas.drawCircle(o, 5.5, Paint()..color = color);
      canvas.drawCircle(
        o,
        5.5,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      if (dot.isSelf || dot.isTeammate) {
        textPainter.text = TextSpan(
          text: dot.displayName,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: LoopwayColors.ink,
          ),
        );
        textPainter.layout();
        textPainter.paint(canvas, Offset(o.dx - textPainter.width / 2, o.dy + 9));
      }
    }

    if (overflow > 0) {
      textPainter.text = TextSpan(
        text: '附近 $overflow 人正在跑',
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: LoopwayColors.ink,
        ),
      );
      textPainter.layout();
      final rect = Rect.fromLTWH(
        size.width - textPainter.width - 22,
        84,
        textPainter.width + 12,
        24,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(12)),
        Paint()..color = LoopwayColors.glass2,
      );
      textPainter.paint(
        canvas,
        Offset(rect.left + 6, rect.top + (rect.height - textPainter.height) / 2),
      );
    }
  }
}
