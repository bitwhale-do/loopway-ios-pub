class ZoneFactionScore {
  const ZoneFactionScore({
    required this.factionId,
    required this.name,
    required this.score,
    required this.rank,
  });

  final String factionId;
  final String name;
  final double score;
  final int rank;

  factory ZoneFactionScore.fromJson(Map<String, dynamic> json) => ZoneFactionScore(
        factionId: json['faction_id'] as String? ?? '',
        name: json['name'] as String? ?? '散跑者',
        score: (json['score'] as num?)?.toDouble() ?? 0,
        rank: (json['rank'] as num?)?.toInt() ?? 0,
      );
}

class ZoneItem {
  const ZoneItem({
    required this.id,
    required this.cityId,
    required this.name,
    required this.windowStart,
    required this.windowEnd,
    required this.status,
    required this.basePoints,
    required this.rankBonus,
    required this.perUserCap,
    required this.scores,
    required this.myScore,
    required this.myRank,
    required this.contributorCount,
  });

  final String id;
  final String cityId;
  final String name;
  final String windowStart;
  final String windowEnd;
  final String status;
  final int basePoints;
  final int rankBonus;
  final int perUserCap;
  final List<ZoneFactionScore> scores;
  final double myScore;
  final int myRank;
  final int contributorCount;

  factory ZoneItem.fromJson(Map<String, dynamic> json) => ZoneItem(
        id: json['id'] as String? ?? '',
        cityId: json['city_id'] as String? ?? '',
        name: json['name'] as String? ?? '目标区',
        windowStart: json['window_start'] as String? ?? '',
        windowEnd: json['window_end'] as String? ?? '',
        status: json['status'] as String? ?? 'SCHEDULED',
        basePoints: (json['base_points'] as num?)?.toInt() ?? 20,
        rankBonus: (json['rank_bonus'] as num?)?.toInt() ?? 80,
        perUserCap: (json['per_user_cap'] as num?)?.toInt() ?? 300,
        scores: (json['scores'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(ZoneFactionScore.fromJson)
            .toList(),
        myScore: (json['my_score'] as num?)?.toDouble() ?? 0,
        myRank: (json['my_rank'] as num?)?.toInt() ?? 0,
        contributorCount: (json['contributor_count'] as num?)?.toInt() ?? 0,
      );

  bool get isLive => status == 'ACTIVE' || status == 'SCHEDULED';

  /// 面向用户的中文状态；未知枚举原样返回便于排查。
  String get statusText => switch (status) {
        'SCHEDULED' => '待开启',
        'ACTIVE' => '进行中',
        'ENDED' => '已结束',
        'SETTLED' => '已结算',
        _ => status,
      };
}

class MyRunItem {
  const MyRunItem({
    required this.id,
    required this.distanceM,
    required this.startedAt,
    required this.endedAt,
    required this.cityId,
  });

  final String id;
  final double distanceM;
  final String startedAt;
  final String endedAt;
  final String cityId;

  factory MyRunItem.fromJson(Map<String, dynamic> json) => MyRunItem(
        id: json['id'] as String? ?? '',
        distanceM: (json['distance_m'] as num?)?.toDouble() ?? 0,
        startedAt: json['started_at'] as String? ?? '',
        endedAt: json['ended_at'] as String? ?? '',
        cityId: json['city_id'] as String? ?? '',
      );
}

class RelayResult {
  const RelayResult({
    required this.territoryId,
    required this.accepted,
    required this.seq,
    required this.requiredKm,
    required this.actualKm,
    required this.pointsDelta,
    this.rejectReason,
  });

  final String territoryId;
  final bool accepted;
  final int seq;
  final double requiredKm;
  final double actualKm;
  final int pointsDelta;
  final String? rejectReason;

  factory RelayResult.fromJson(Map<String, dynamic> json) => RelayResult(
        territoryId: json['territory_id'] as String? ?? '',
        accepted: json['accepted'] as bool? ?? false,
        seq: (json['seq'] as num?)?.toInt() ?? 0,
        requiredKm: (json['required_km'] as num?)?.toDouble() ?? 0,
        actualKm: (json['actual_km'] as num?)?.toDouble() ?? 0,
        pointsDelta: (json['points_delta'] as num?)?.toInt() ?? 0,
        rejectReason: json['reject_reason'] as String?,
      );
}
