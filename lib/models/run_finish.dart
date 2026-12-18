/// POST /api/runs/finish 请求体，对齐 openapi.yaml 的 RunFinishRequest。
class RunFinishRequest {
  const RunFinishRequest({
    required this.runId,
    required this.startedAt,
    required this.endedAt,
    required this.distanceM,
    required this.trackHash,
    this.durationS,
  });

  final String runId;
  final DateTime startedAt;
  final DateTime endedAt;

  /// 客户端累计里程，仅作参考；判定里程由服务端重算。
  final double distanceM;
  final int? durationS;

  /// 轨迹点序列哈希，用于幂等与重复轨迹检测。
  final String trackHash;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'run_id': runId,
        'started_at': startedAt.toUtc().toIso8601String(),
        'ended_at': endedAt.toUtc().toIso8601String(),
        'distance_m': distanceM,
        if (durationS != null) 'duration_s': durationS,
        'track_hash': trackHash,
      };
}

/// 跑步判定结果；仅 VALID 生成领地（契约 RunValidity）。
enum RunValidity {
  valid,
  noClose,
  selfIntersect,
  tooSmall,
  sensitiveClipped,
  tooFast,
  duplicateTrack,
  noIntersect;

  static RunValidity fromCode(String code) {
    switch (code) {
      case 'VALID':
        return RunValidity.valid;
      case 'NO_CLOSE':
        return RunValidity.noClose;
      case 'SELF_INTERSECT':
        return RunValidity.selfIntersect;
      case 'TOO_SMALL':
        return RunValidity.tooSmall;
      case 'SENSITIVE_CLIPPED':
        return RunValidity.sensitiveClipped;
      case 'TOO_FAST':
        return RunValidity.tooFast;
      case 'DUPLICATE_TRACK':
        return RunValidity.duplicateTrack;
      case 'NO_INTERSECT':
        return RunValidity.noIntersect;
      default:
        return RunValidity.noClose;
    }
  }

  String get code {
    switch (this) {
      case RunValidity.valid:
        return 'VALID';
      case RunValidity.noClose:
        return 'NO_CLOSE';
      case RunValidity.selfIntersect:
        return 'SELF_INTERSECT';
      case RunValidity.tooSmall:
        return 'TOO_SMALL';
      case RunValidity.sensitiveClipped:
        return 'SENSITIVE_CLIPPED';
      case RunValidity.tooFast:
        return 'TOO_FAST';
      case RunValidity.duplicateTrack:
        return 'DUPLICATE_TRACK';
      case RunValidity.noIntersect:
        return 'NO_INTERSECT';
    }
  }

  String get label {
    switch (this) {
      case RunValidity.valid:
        return '圈地成功';
      case RunValidity.noClose:
        return '轨迹未闭合';
      case RunValidity.selfIntersect:
        return '轨迹自交';
      case RunValidity.tooSmall:
        return '面积不足';
      case RunValidity.sensitiveClipped:
        return '涉及敏感区域';
      case RunValidity.tooFast:
        return '速度异常';
      case RunValidity.duplicateTrack:
        return '重复轨迹';
      case RunValidity.noIntersect:
        return '未与目标领地相交';
    }
  }
}

/// POST /api/runs/finish 响应体，对齐 RunFinishResponse。
class RunFinishResponse {
  const RunFinishResponse({
    required this.runId,
    required this.validity,
    required this.pointsDelta,
    required this.territoryIds,
    required this.version,
    this.reasonCode,
    this.renewedTerritoryId,
    this.distanceM,
    this.areaM2,
    this.claimedAt,
  });

  final String runId;
  final RunValidity validity;
  final String? reasonCode;
  final List<String> territoryIds;
  final String? renewedTerritoryId;
  final double? distanceM;
  final int? areaM2;
  final String? claimedAt;
  final int pointsDelta;
  final int version;

  factory RunFinishResponse.fromJson(Map<String, dynamic> json) {
    return RunFinishResponse(
      runId: json['run_id'] as String,
      validity: RunValidity.fromCode(json['validity'] as String),
      reasonCode: json['reason_code'] as String?,
      territoryIds: (json['territory_ids'] as List<dynamic>? ?? <dynamic>[])
          .map((e) => e as String)
          .toList(growable: false),
      renewedTerritoryId: json['renewed_territory_id'] as String?,
      distanceM: json['distance_m'] == null
          ? null
          : (json['distance_m'] as num).toDouble(),
      areaM2: (json['area_m2'] as num?)?.toInt(),
      claimedAt: json['claimed_at'] as String?,
      pointsDelta: (json['points_delta'] as num).toInt(),
      version: (json['version'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'run_id': runId,
        'validity': validity.code,
        'reason_code': reasonCode ?? validity.code,
        'territory_ids': territoryIds,
        if (renewedTerritoryId != null) 'renewed_territory_id': renewedTerritoryId,
        if (distanceM != null) 'distance_m': distanceM,
        if (areaM2 != null) 'area_m2': areaM2,
        if (claimedAt != null) 'claimed_at': claimedAt,
        'points_delta': pointsDelta,
        'version': version,
      };
}
