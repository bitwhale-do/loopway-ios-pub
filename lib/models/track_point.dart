/// 与 `loopway-contract/openapi.yaml` 的 `TrackPoint` 严格对齐：
/// 必填 seq / lng / lat / accuracy_m / recorded_at，可选 speed_mps。
class TrackPoint {
  const TrackPoint({
    required this.seq,
    required this.lng,
    required this.lat,
    required this.accuracyM,
    required this.recordedAt,
    this.speedMps,
    this.isMock = false,
    this.provider,
    this.interpolated = false,
  });

  /// 客户端自增序号，服务端据此去重与补传。
  final int seq;
  final double lng;
  final double lat;
  final double accuracyM;
  final double? speedMps;
  final DateTime recordedAt;
  final bool isMock;
  final String? provider;

  /// 隧道/失锁期间的线性插值补点。上报时以 provider=INTERPOLATED 标记，
  /// 服务端据此从反作弊的速度/瞬移判定中豁免，仅用于轨迹闭合与多边形质量。
  final bool interpolated;

  String get effectiveProvider => interpolated ? 'INTERPOLATED' : (provider ?? '');

  Map<String, dynamic> toJson() => <String, dynamic>{
        'seq': seq,
        'lng': lng,
        'lat': lat,
        'accuracy_m': accuracyM,
        if (speedMps != null) 'speed_mps': speedMps,
        if (isMock) 'is_mock': true,
        if (effectiveProvider.isNotEmpty) 'provider': effectiveProvider,
        'recorded_at': recordedAt.toUtc().toIso8601String(),
      };

  factory TrackPoint.fromJson(Map<String, dynamic> json) {
    return TrackPoint(
      seq: (json['seq'] as num).toInt(),
      lng: (json['lng'] as num).toDouble(),
      lat: (json['lat'] as num).toDouble(),
      accuracyM: (json['accuracy_m'] as num).toDouble(),
      speedMps: json['speed_mps'] == null
          ? null
          : (json['speed_mps'] as num).toDouble(),
      recordedAt: DateTime.parse(json['recorded_at'] as String).toUtc(),
      isMock: json['is_mock'] == true,
      provider: json['provider'] as String?,
      interpolated: (json['provider'] as String?) == 'INTERPOLATED',
    );
  }

  /// sqflite 行 -> 模型。
  factory TrackPoint.fromDb(Map<String, Object?> row) {
    return TrackPoint(
      seq: (row['seq'] as num).toInt(),
      lng: (row['lng'] as num).toDouble(),
      lat: (row['lat'] as num).toDouble(),
      accuracyM: (row['accuracy_m'] as num).toDouble(),
      speedMps: row['speed_mps'] == null
          ? null
          : (row['speed_mps'] as num).toDouble(),
      recordedAt: DateTime.parse(row['recorded_at'] as String).toUtc(),
      isMock: row['is_mock'] == 1,
      provider: row['provider'] as String?,
      interpolated: (row['provider'] as String?) == 'INTERPOLATED',
    );
  }

  Map<String, Object?> toDb(String runId) => <String, Object?>{
        'seq': seq,
        'run_id': runId,
        'lng': lng,
        'lat': lat,
        'accuracy_m': accuracyM,
        'speed_mps': speedMps,
        'recorded_at': recordedAt.toUtc().toIso8601String(),
        'uploaded': 0,
        'is_mock': isMock ? 1 : 0,
        'provider': effectiveProvider.isEmpty ? null : effectiveProvider,
      };

  @override
  String toString() => 'TrackPoint(#$seq $lng,$lat acc=${accuracyM.toStringAsFixed(1)})';
}
