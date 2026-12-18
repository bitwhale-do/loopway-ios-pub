import 'territory.dart';

/// GET /api/territories/{id} 的详情响应（对齐 openapi.yaml TerritoryDetail）。
class TerritoryDetail extends Territory {
  const TerritoryDetail({
    required super.id,
    required super.geom,
    required super.status,
    required super.version,
    super.areaM2,
    super.ownerCode,
    super.ownerNickname,
    super.badgeTier,
    super.protectedUntil,
    super.statusText,
    super.ownerLabel,
    super.canClaim,
    super.yieldActive,
    this.renewalSeq = 0,
    this.nextRequiredKm = 3.0,
    this.createdAt,
  });

  final int renewalSeq;
  final double nextRequiredKm;
  final String? createdAt;

  factory TerritoryDetail.fromJson(Map<String, dynamic> json) {
    return TerritoryDetail(
      id: json['id'] as String? ?? '',
      geom: (json['geom'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{},
      status: json['status'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      areaM2: (json['area_m2'] as num?)?.toInt(),
      ownerCode: json['owner_code'] as String?,
      ownerNickname: json['owner_nickname'] as String?,
      badgeTier: json['badge_tier'] as String? ?? 'NONE',
      protectedUntil: json['protected_until'] as String?,
      statusText: json['status_text'] as String?,
      ownerLabel: json['owner_label'] as String?,
      canClaim: json['can_claim'] as bool? ?? false,
      yieldActive: json['yield_active'] as bool? ?? false,
      renewalSeq: (json['renewal_seq'] as num?)?.toInt() ?? 0,
      nextRequiredKm: (json['next_required_km'] as num?)?.toDouble() ?? 3.0,
      createdAt: json['created_at'] as String?,
    );
  }
}
