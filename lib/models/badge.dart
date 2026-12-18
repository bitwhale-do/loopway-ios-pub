class BadgeItem {
  const BadgeItem({
    required this.code,
    required this.name,
    required this.tier,
    required this.material,
    required this.iconKey,
    required this.serialNo,
    required this.unlockedAt,
    this.limited = false,
    this.seasonCode = '',
  });

  final String code;
  final String name;
  final String tier;
  final String material;
  final String iconKey;
  final int serialNo;
  final String unlockedAt;
  final bool limited;
  final String seasonCode;

  factory BadgeItem.fromJson(Map<String, dynamic> json) => BadgeItem(
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '铭牌',
        tier: json['tier'] as String? ?? 'BRONZE',
        material: json['material'] as String? ?? '',
        iconKey: json['icon_key'] as String? ?? '',
        serialNo: (json['serial_no'] as num?)?.toInt() ?? 0,
        unlockedAt: json['unlocked_at'] as String? ?? '',
        limited: json['limited'] as bool? ?? false,
        seasonCode: json['season_code'] as String? ?? '',
      );
}
