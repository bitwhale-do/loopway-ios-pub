import 'dart:math';

import '../models/track_point.dart';

/// WGS84 球面距离（米）。仅用于客户端里程估算与 5m 采样判定，
/// 正式判定里程由服务端重算。
double haversineMeters(double lng1, double lat1, double lng2, double lat2) {
  const double earthRadiusM = 6371000;
  final rad = pi / 180.0;
  final dLat = (lat2 - lat1) * rad;
  final dLng = (lng2 - lng1) * rad;
  final s1 = sin(dLat / 2);
  final s2 = sin(dLng / 2);
  final a = s1 * s1 + cos(lat1 * rad) * cos(lat2 * rad) * s2 * s2;
  final c = 2 * atan2(sqrt(a), sqrt(1 - a));
  return earthRadiusM * c;
}

double distanceBetween(TrackPoint a, TrackPoint b) =>
    haversineMeters(a.lng, a.lat, b.lng, b.lat);

/// 三段 A→B→C 在 B 处的转向夹角（度，0=直行，180=原路折回）。
/// 用局部平面近似，仅供渲染层识别 GPS 回摆尖刺，不参与任何判定。
double turnAngleDeg(double aLng, double aLat, double bLng, double bLat,
    double cLng, double cLat) {
  const mPerLng = 111320.0;
  const mPerLat = 110540.0;
  final cosLatVal = cos(bLat * pi / 180);
  final v1x = (bLng - aLng) * mPerLng * cosLatVal;
  final v1y = (bLat - aLat) * mPerLat;
  final v2x = (cLng - bLng) * mPerLng * cosLatVal;
  final v2y = (cLat - bLat) * mPerLat;
  final l1 = v1x * v1x + v1y * v1y;
  final l2 = v2x * v2x + v2y * v2y;
  if (l1 < 1e-8 || l2 < 1e-8) return 0;
  final dot = v1x * v2x + v1y * v2y;
  final cosTheta = (dot / (sqrt(l1) * sqrt(l2))).clamp(-1.0, 1.0);
  return acos(cosTheta) * 180 / pi;
}

/// 轨迹点序列哈希（FNV-1a 32bit），用于 RunFinishRequest.track_hash。
/// 使用定点小数保证跨请求稳定，避免浮点末位差异影响幂等。
String trackHash(List<TrackPoint> points) {
  var hash = 0x811c9dc5;
  for (final p in points) {
    final line = '${p.seq},'
        '${p.lng.toStringAsFixed(6)},'
        '${p.lat.toStringAsFixed(6)},'
        '${p.recordedAt.toUtc().toIso8601String()};';
    for (final unit in line.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

/// 客户端生成 run_id（UUID v4）。MVP 足够；生产可换 uuid 包。
String newRunId() {
  final random = Random();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).toList();
  return '${hex[0]}${hex[1]}${hex[2]}${hex[3]}-'
      '${hex[4]}${hex[5]}-${hex[6]}${hex[7]}-'
      '${hex[8]}${hex[9]}-'
      '${hex[10]}${hex[11]}${hex[12]}${hex[13]}${hex[14]}${hex[15]}';
}

String formatDuration(Duration d) {
  final hours = d.inHours.toString().padLeft(2, '0');
  final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}

/// 配速：分'秒"/km。distanceM 为 0 或无有效速度时返回 "--'--\""。
String formatPace(double distanceM, int durationSeconds) {
  if (distanceM < 1 || durationSeconds <= 0) return '--\'--"';
  final secondsPerKm = durationSeconds / (distanceM / 1000);
  if (secondsPerKm.isNaN || secondsPerKm.isInfinite || secondsPerKm > 36000) {
    return '--\'--"';
  }
  final minutes = (secondsPerKm / 60).floor();
  final seconds = (secondsPerKm % 60).round();
  return "$minutes'${seconds.toString().padLeft(2, '0')}\"";
}

String formatDistance(double meters) => (meters / 1000).toStringAsFixed(2);
