/// 领地列表项（对齐 openapi.yaml Territory / TerritoryListResponse）。
class Territory {
  const Territory({
    required this.id,
    required this.geom,
    required this.status,
    required this.version,
    this.areaM2,
    this.ownerCode,
    this.ownerNickname,
    this.badgeTier = 'NONE',
    this.protectedUntil,
    this.factionColor,
    this.factionShort = '',
    this.statusText,
    this.ownerLabel,
    this.canClaim = false,
    this.yieldActive = false,
  });

  final String id;
  final Map<String, dynamic> geom;
  final String status;
  final int version;
  final int? areaM2;
  final String? ownerCode;
  final String? ownerNickname;
  final String badgeTier;
  final String? protectedUntil;
  final String? factionColor;
  final String factionShort;
  // P58：服务端下发的中文状态 / 归属文案 / 占领与产出标志。
  final String? statusText;
  final String? ownerLabel;
  final bool canClaim;
  final bool yieldActive;

  /// 状态中文：优先用服务端字段，缺失时本地兜底（兼容 mock/旧接口）。
  String get displayStatus => statusText ?? switch (status) {
        'PROTECTED' => '保护中',
        'LOCKED' => '保护中',
        'CONTESTABLE' => '已到期 · 可占领',
        'FREE' => '已到期 · 可占领',
        'EXPIRED' => '已消解',
        'INVALID' => '已失效',
        _ => status,
      };

  bool get isClaimable =>
      canClaim || status == 'CONTESTABLE' || status == 'FREE';

  factory Territory.fromJson(Map<String, dynamic> json) {
    return Territory(
      id: json['id'] as String? ?? '',
      geom: (json['geom'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{},
      status: json['status'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      areaM2: (json['area_m2'] as num?)?.toInt(),
      ownerCode: json['owner_code'] as String?,
      ownerNickname: json['owner_nickname'] as String?,
      badgeTier: json['badge_tier'] as String? ?? 'NONE',
      protectedUntil: json['protected_until'] as String?,
      factionColor: json['faction_color'] as String?,
      factionShort: json['faction_short'] as String? ?? '',
      statusText: json['status_text'] as String?,
      ownerLabel: json['owner_label'] as String?,
      canClaim: json['can_claim'] as bool? ?? false,
      yieldActive: json['yield_active'] as bool? ?? false,
    );
  }
}

class TerritoryList {
  const TerritoryList({required this.version, required this.territories});

  final int version;
  final List<Territory> territories;

  factory TerritoryList.fromJson(Map<String, dynamic> json) {
    final raw = (json['territories'] as List?) ?? const <dynamic>[];
    return TerritoryList(
      version: (json['version'] as num?)?.toInt() ?? 0,
      territories: raw
          .whereType<Map>()
          .map((m) => Territory.fromJson(m.cast<String, dynamic>()))
          .toList(growable: false),
    );
  }
}
