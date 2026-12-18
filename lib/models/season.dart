class SeasonGoal {
  const SeasonGoal({
    required this.id,
    required this.templateId,
    required this.code,
    required this.type,
    required this.target,
    required this.progress,
    required this.points,
    required this.badgeCode,
    required this.badgeName,
    required this.status,
    required this.joined,
    this.rewardImageUrl = '',
    this.description = '',
  });

  final String id;
  final String templateId;
  final String code;
  final String type;
  final int target;
  final int progress;
  final int points;
  final String badgeCode;
  final String badgeName;
  final String status;
  final bool joined;
  final String rewardImageUrl;
  final String description;

  bool get claimable => joined && status == 'ACTIVE' && progress >= target;
  double get ratio => target <= 0 ? 0 : (progress / target).clamp(0.0, 1.0);

  String get typeLabel => const <String, String>{
        'DISTANCE': '累计里程',
        'LANDS': '圈地数',
        'RENEWALS': '续期次数',
      }[type] ?? type;

  String get unit => const <String, String>{
        'DISTANCE': ' km',
        'LANDS': ' 块',
        'RENEWALS': ' 次',
      }[type] ?? '';

  factory SeasonGoal.fromJson(Map<String, dynamic> json) {
    return SeasonGoal(
      id: json['id'] as String? ?? '',
      templateId: json['template_id'] as String? ?? '',
      code: json['code'] as String? ?? '',
      type: json['type'] as String? ?? '',
      target: (json['target'] as num?)?.toInt() ?? 0,
      progress: (json['progress'] as num?)?.toInt() ?? 0,
      points: (json['points_reward'] as num?)?.toInt() ?? 0,
      badgeCode: json['badge_code'] as String? ?? '',
      badgeName: json['badge_name'] as String? ?? '',
      status: json['status'] as String? ?? '',
      joined: json['joined'] as bool? ?? false,
      rewardImageUrl: json['reward_image_url'] as String? ?? '',
      description: json['description'] as String? ?? '',
    );
  }
}

class Season {
  const Season({
    required this.id,
    required this.cityId,
    required this.code,
    required this.name,
    required this.intro,
    required this.coverUrl,
    required this.startsAt,
    required this.endsAt,
    required this.status,
    required this.goals,
    required this.myGoals,
  });

  final String id;
  final String cityId;
  final String code;
  final String name;
  final String intro;
  final String coverUrl;
  final String startsAt;
  final String endsAt;
  final String status;
  final List<SeasonGoal> goals;
  final List<SeasonGoal> myGoals;

  bool get joined => myGoals.isNotEmpty;

  factory Season.fromJson(Map<String, dynamic> json) {
    final rawGoals = json['goals'] as List? ?? const <dynamic>[];
    final rawMine = json['my_goals'] as List? ?? const <dynamic>[];
    return Season(
      id: json['id'] as String? ?? '',
      cityId: json['city_id'] as String? ?? '',
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      intro: json['intro'] as String? ?? '',
      coverUrl: json['cover_url'] as String? ?? '',
      startsAt: json['starts_at'] as String? ?? '',
      endsAt: json['ends_at'] as String? ?? '',
      status: json['status'] as String? ?? '',
      goals: rawGoals.whereType<Map>().map((m) => SeasonGoal.fromJson(m.cast<String, dynamic>())).toList(),
      myGoals: rawMine.whereType<Map>().map((m) => SeasonGoal.fromJson(m.cast<String, dynamic>())).toList(),
    );
  }
}
