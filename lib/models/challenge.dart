class DailyKm {
  const DailyKm({required this.day, required this.km});

  final String day;
  final double km;

  factory DailyKm.fromJson(Map<String, dynamic> json) => DailyKm(
        day: json['day'] as String? ?? '',
        km: (json['km'] as num?)?.toDouble() ?? 0,
      );
}

class ChallengeParty {
  const ChallengeParty({
    required this.userCode,
    required this.daysMet,
    required this.km,
    required this.daily,
    this.result,
    this.points,
  });

  final String userCode;
  final int daysMet;
  final double km;
  final List<DailyKm> daily;
  final String? result;
  final int? points;

  factory ChallengeParty.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const ChallengeParty(userCode: '', daysMet: 0, km: 0, daily: <DailyKm>[]);
    }
    return ChallengeParty(
      userCode: json['user_code'] as String? ?? '',
      daysMet: (json['days_met'] as num?)?.toInt() ?? 0,
      km: (json['km'] as num?)?.toDouble() ?? 0,
      daily: (json['daily'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((m) => DailyKm.fromJson(m.cast<String, dynamic>()))
          .toList(growable: false),
      result: json['result'] as String?,
      points: (json['points'] as num?)?.toInt(),
    );
  }
}

class ChallengeItem {
  const ChallengeItem({
    required this.id,
    required this.title,
    required this.status,
    required this.dailyTargetKm,
    required this.days,
    required this.startOn,
    required this.endOn,
    required this.creator,
    this.type = 'DISTANCE_7D',
    this.opponent,
    this.viewer = '',
    this.viewerCode = '',
  });

  final String id;
  final String title;
  final String status;
  final double dailyTargetKm;
  final int days;
  final String startOn;
  final String endOn;
  final ChallengeParty creator;
  final ChallengeParty? opponent;
  final String viewer;
  final String viewerCode;
  final String type;

  factory ChallengeItem.fromJson(Map<String, dynamic> json) => ChallengeItem(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        status: json['status'] as String? ?? 'PENDING',
        type: json['type'] as String? ?? 'DISTANCE_7D',
        dailyTargetKm: (json['daily_target_km'] as num?)?.toDouble() ?? 0,
        days: (json['days'] as num?)?.toInt() ?? 0,
        startOn: json['start_on'] as String? ?? '',
        endOn: json['end_on'] as String? ?? '',
        creator: ChallengeParty.fromJson(json['creator'] as Map<String, dynamic>?),
        opponent: json['opponent'] is Map
            ? ChallengeParty.fromJson((json['opponent'] as Map).cast<String, dynamic>())
            : null,
        viewer: json['viewer'] as String? ?? '',
        viewerCode: json['viewer_code'] as String? ?? '',
      );

  bool get settled => status == 'SETTLED';

  String get statusLabel => switch (status) {
        'PENDING' => '待接受',
        'ACTIVE' => '进行中',
        'SETTLED' => '已结算',
        'CANCELLED' => '已取消',
        _ => status,
      };

  double get creatorProgress => _progress(creator.daysMet);
  double get opponentProgress => opponent == null ? 0 : _progress(opponent!.daysMet);

  double _progress(int daysMet) {
    if (days <= 0) return 0;
    final value = daysMet / days;
    if (value < 0) return 0;
    if (value > 1) return 1;
    return value;
  }

  bool get canAccept =>
      status == 'PENDING' && opponent == null && viewerCode.isNotEmpty && viewerCode != creator.userCode;

  bool get canSettle => status == 'ACTIVE';
}

List<String> _stringList(dynamic value) {
  if (value is List) {
    return value.map((e) => e.toString()).toList(growable: false);
  }
  return const <String>[];
}

Map<String, dynamic> _stringMap(dynamic value) {
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  return const <String, dynamic>{};
}

List<Map<String, dynamic>> _mapList(dynamic value) {
  if (value is List) {
    return value
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .toList(growable: false);
  }
  return const <Map<String, dynamic>>[];
}

class EventItem {
  const EventItem({
    required this.id,
    required this.name,
    required this.type,
    required this.description,
    required this.rewardPool,
    required this.startsAt,
    required this.endsAt,
    required this.registered,
    this.subtitle = '',
    this.coverUrl = '',
    this.titleSponsor = '',
    this.participationMode = 'MANUAL',
    this.minLevel = 1,
    this.maxParticipants,
    this.signupStartAt = '',
    this.displayStartAt = '',
    this.isRecurring = false,
    this.settledAt = '',
    this.registrations = 0,
    this.tags = const <String>[],
    this.detail = const <String, dynamic>{},
    this.sponsors = const <Map<String, dynamic>>[],
    this.reward = const <String, dynamic>{},
    this.rules = const <String, dynamic>{},
  });

  final String id;
  final String name;
  final String type;
  final String description;
  final int rewardPool;
  final String startsAt;
  final String endsAt;
  final bool registered;
  final String subtitle;
  final String coverUrl;
  final String titleSponsor;
  final String participationMode;
  final int minLevel;
  final int? maxParticipants;
  final String signupStartAt;
  final String displayStartAt;
  final bool isRecurring;
  final String settledAt;
  final int registrations;
  final List<String> tags;
  final Map<String, dynamic> detail;
  final List<Map<String, dynamic>> sponsors;
  final Map<String, dynamic> reward;
  final Map<String, dynamic> rules;

  factory EventItem.fromJson(Map<String, dynamic> json) => EventItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        type: json['type'] as String? ?? 'COMMUNITY',
        description: json['description'] as String? ?? '',
        rewardPool: (json['reward_pool'] as num?)?.toInt() ?? 0,
        startsAt: json['starts_at'] as String? ?? '',
        endsAt: json['ends_at'] as String? ?? '',
        registered: json['registered'] as bool? ?? false,
        subtitle: json['subtitle'] as String? ?? '',
        coverUrl: json['cover_url'] as String? ?? '',
        titleSponsor: json['title_sponsor'] as String? ?? '',
        participationMode: json['participation_mode'] as String? ?? 'MANUAL',
        minLevel: (json['min_level'] as num?)?.toInt() ?? 1,
        maxParticipants: (json['max_participants'] as num?)?.toInt(),
        signupStartAt: json['signup_start_at'] as String? ?? '',
        displayStartAt: json['display_start_at'] as String? ?? '',
        isRecurring: json['is_recurring'] as bool? ?? false,
        settledAt: json['settled_at'] as String? ?? '',
        registrations: (json['registrations'] as num?)?.toInt() ?? 0,
        tags: _stringList(json['tags']),
        detail: _stringMap(json['detail']),
        sponsors: _mapList(json['sponsors']),
        reward: _stringMap(json['reward']),
        rules: _stringMap(json['rules']),
      );

  String get typeText => switch (type) {
        'COMMUNITY' => '活动',
        'FACTION' => '队伍',
        'CHALLENGE' => '挑战',
        _ => type,
      };

  String get participationText => switch (mode) {
        'AUTO' => '自动参与',
        'MANUAL' => '手动报名',
        'INVITE' => '邀请制',
        'TEAM' => '队伍参赛',
        _ => mode,
      };

  String get mode => participationMode;

  String get shortStart => startsAt.length >= 16 ? startsAt.substring(0, 16).replaceFirst('T', ' ') : startsAt;
  String get shortEnd => endsAt.length >= 16 ? endsAt.substring(0, 16).replaceFirst('T', ' ') : endsAt;
}
