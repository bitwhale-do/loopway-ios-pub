/// P4 社交模型：本周目标、阵营、成员、补给品类与标记回执。
library;

class GoalItem {
  const GoalItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.current,
    required this.target,
    required this.unit,
    required this.reward,
    required this.status,
  });

  final String id;
  final String title;
  final String subtitle;
  final double current;
  final double target;
  final String unit;
  final int reward;
  final String status;

  double get progress => target <= 0 ? 0 : (current / target).clamp(0.0, 1.0);
  bool get claimable => status == 'CLAIMABLE';

  factory GoalItem.fromJson(Map<String, dynamic> json) {
    return GoalItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      current: (json['current'] as num?)?.toDouble() ?? 0,
      target: (json['target'] as num?)?.toDouble() ?? 1,
      unit: json['unit'] as String? ?? '',
      reward: (json['reward'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'IN_PROGRESS',
    );
  }
}

class GoalList {
  const GoalList({required this.items, this.note = ''});

  final List<GoalItem> items;
  final String note;

  factory GoalList.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List? ?? const <dynamic>[];
    return GoalList(
      items: raw.whereType<Map>().map((m) => GoalItem.fromJson(m.cast<String, dynamic>())).toList(),
      note: json['note'] as String? ?? '',
    );
  }
}

/// V1 阵营目标：队伍进度 + 我的贡献 + 达标自动奖励。
class FactionGoalItem {
  const FactionGoalItem({
    required this.id,
    required this.type,
    required this.title,
    required this.current,
    required this.target,
    required this.unit,
    required this.status,
    required this.myContribution,
    required this.rewardedPoints,
    required this.myRank,
    required this.firstReward,
    required this.endAt,
  });

  final String id;
  final String type;
  final String title;
  final double current;
  final double target;
  final String unit;
  final String status;
  final double myContribution;
  final int rewardedPoints;
  final int myRank;
  final int firstReward;
  final String endAt;

  double get progress => target <= 0 ? 0 : (current / target).clamp(0.0, 1.0);
  bool get settled => status == 'SETTLED';
  bool get rewarded => rewardedPoints > 0;

  factory FactionGoalItem.fromJson(Map<String, dynamic> json) {
    return FactionGoalItem(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? '',
      title: json['title'] as String? ?? '',
      current: (json['current'] as num?)?.toDouble() ?? 0,
      target: (json['target'] as num?)?.toDouble() ?? 1,
      unit: json['unit'] as String? ?? '',
      status: json['status'] as String? ?? 'ACTIVE',
      myContribution: (json['my_contribution'] as num?)?.toDouble() ?? 0,
      rewardedPoints: (json['rewarded_points'] as num?)?.toInt() ?? 0,
      myRank: (json['my_rank'] as num?)?.toInt() ?? 0,
      firstReward: (json['first_reward'] as num?)?.toInt() ?? 0,
      endAt: json['end_at'] as String? ?? '',
    );
  }
}

class FactionGoalList {
  const FactionGoalList({
    required this.factionId,
    required this.items,
    this.note = '',
  });

  final String factionId;
  final List<FactionGoalItem> items;
  final String note;

  factory FactionGoalList.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List? ?? const <dynamic>[];
    return FactionGoalList(
      factionId: json['faction_id'] as String? ?? '',
      items: raw.whereType<Map>().map((m) => FactionGoalItem.fromJson(m.cast<String, dynamic>())).toList(),
      note: json['note'] as String? ?? '',
    );
  }
}

class FactionItem {
  const FactionItem({
    required this.id,
    required this.cityId,
    required this.cityName,
    required this.name,
    required this.color,
    required this.memberCount,
    required this.landCount,
    required this.joined,
    this.role = '',
  });

  final String id;
  final String cityId;
  final String cityName;
  final String name;
  final String color;
  final int memberCount;
  final int landCount;
  final bool joined;
  final String role;

  factory FactionItem.fromJson(Map<String, dynamic> json) {
    return FactionItem(
      id: json['id'] as String? ?? '',
      cityId: json['city_id'] as String? ?? '',
      cityName: json['city_name'] as String? ?? '',
      name: json['name'] as String? ?? '',
      color: json['color'] as String? ?? '#b8ff5c',
      memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
      landCount: (json['land_count'] as num?)?.toInt() ?? 0,
      joined: json['joined'] as bool? ?? false,
      role: json['role'] as String? ?? '',
    );
  }
}

class FactionList {
  const FactionList({required this.cityId, required this.items});

  final String cityId;
  final List<FactionItem> items;

  factory FactionList.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List? ?? const <dynamic>[];
    return FactionList(
      cityId: json['city_id'] as String? ?? '',
      items: raw.whereType<Map>().map((m) => FactionItem.fromJson(m.cast<String, dynamic>())).toList(),
    );
  }

  FactionItem? get mine {
    for (final item in items) {
      if (item.joined) return item;
    }
    return null;
  }
}

class MemberItem {
  const MemberItem({
    required this.userCode,
    required this.nickname,
    required this.role,
    required this.points,
    required this.lands,
  });

  final String userCode;
  final String nickname;
  final String role;
  final int points;
  final int lands;

  factory MemberItem.fromJson(Map<String, dynamic> json) {
    return MemberItem(
      userCode: json['user_code'] as String? ?? '',
      nickname: json['nickname'] as String? ?? '',
      role: json['role'] as String? ?? 'MEMBER',
      points: (json['points'] as num?)?.toInt() ?? 0,
      lands: (json['lands'] as num?)?.toInt() ?? 0,
    );
  }
}

class FactionDetail {
  const FactionDetail({
    required this.id,
    required this.name,
    required this.color,
    required this.cityName,
    required this.myRole,
    required this.members,
    this.memberLimit = 0,
  });

  final String id;
  final String name;
  final String color;
  final String cityName;
  final String myRole;
  final int memberLimit;
  final List<MemberItem> members;

  factory FactionDetail.fromJson(Map<String, dynamic> json) {
    final raw = json['members'] as List? ?? const <dynamic>[];
    return FactionDetail(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      color: json['color'] as String? ?? '#b8ff5c',
      cityName: json['city_name'] as String? ?? '',
      myRole: json['my_role'] as String? ?? '',
      memberLimit: (json['member_limit'] as num?)?.toInt() ?? 0,
      members: raw.whereType<Map>().map((m) => MemberItem.fromJson(m.cast<String, dynamic>())).toList(),
    );
  }
}

class SupplyCategory {
  const SupplyCategory({
    required this.id,
    required this.code,
    required this.name,
    required this.icon,
    required this.points,
    required this.minSpacingM,
    required this.cooldownMin,
    required this.dailyCap,
    required this.markedToday,
    required this.enabled,
    this.photoRequired = false,
  });

  final String id;
  final String code;
  final String name;
  final String icon;
  final int points;
  final int minSpacingM;
  final int cooldownMin;
  final int dailyCap;
  final int markedToday;
  final bool enabled;
  final bool photoRequired;

  int get remaining => dailyCap - markedToday > 0 ? dailyCap - markedToday : 0;

  factory SupplyCategory.fromJson(Map<String, dynamic> json) {
    return SupplyCategory(
      id: json['id'] as String? ?? '',
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      icon: json['icon'] as String? ?? '',
      points: (json['points'] as num?)?.toInt() ?? 0,
      minSpacingM: (json['min_spacing_m'] as num?)?.toInt() ?? 0,
      cooldownMin: (json['cooldown_min'] as num?)?.toInt() ?? 0,
      dailyCap: (json['daily_cap'] as num?)?.toInt() ?? 0,
      markedToday: (json['marked_today'] as num?)?.toInt() ?? 0,
      enabled: json['enabled'] as bool? ?? false,
      photoRequired: json['photo_required'] as bool? ?? false,
    );
  }
}

class SupplyMarkResult {
  const SupplyMarkResult({
    required this.status,
    required this.message,
    required this.pointsDelta,
    required this.markedToday,
    required this.dailyCap,
    this.cooldownLeft = 0,
  });

  final String status;
  final String message;
  final int pointsDelta;
  final int markedToday;
  final int dailyCap;
  final int cooldownLeft;
  bool get accepted => status == 'APPROVED';

  factory SupplyMarkResult.fromJson(Map<String, dynamic> json) {
    return SupplyMarkResult(
      status: json['status'] as String? ?? '',
      message: json['message'] as String? ?? '',
      pointsDelta: (json['points_delta'] as num?)?.toInt() ?? 0,
      markedToday: (json['marked_today'] as num?)?.toInt() ?? 0,
      dailyCap: (json['daily_cap'] as num?)?.toInt() ?? 0,
      cooldownLeft: (json['cooldown_left_s'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 异步榜单条目（周联赛 / 俱乐部榜 / 激战区）。
class LeaderboardItem {
  const LeaderboardItem({
    required this.rank,
    required this.name,
    required this.score,
    required this.metric,
  });

  final int rank;
  final String name;
  final double score;
  final String metric;

  factory LeaderboardItem.fromJson(Map<String, dynamic> json) {
    return LeaderboardItem(
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      score: (json['score'] as num?)?.toDouble() ?? 0,
      metric: json['metric'] as String? ?? '',
    );
  }
}

/// 俱乐部领地台账条目。
class LedgerItem {
  const LedgerItem({
    required this.action,
    required this.areaM2,
    required this.points,
    required this.user,
    required this.createdAt,
  });

  final String action;
  final int areaM2;
  final int points;
  final String user;
  final String createdAt;

  factory LedgerItem.fromJson(Map<String, dynamic> json) {
    return LedgerItem(
      action: json['action'] as String? ?? '',
      areaM2: (json['area_m2'] as num?)?.toInt() ?? 0,
      points: (json['points'] as num?)?.toInt() ?? 0,
      user: json['user'] as String? ?? '',
      createdAt: json['created_at'] as String? ?? '',
    );
  }

  String get actionLabel => const <String, String>{
        'CAPTURE': '圈得', 'RENEW': '续期', 'LOSE': '失守',
        'TRANSFER': '转移', 'MERGE': '合并',
      }[action] ?? action;
}

class ClubLedger {
  const ClubLedger({required this.clubName, required this.items});

  final String clubName;
  final List<LedgerItem> items;

  factory ClubLedger.fromJson(Map<String, dynamic> json) {
    final raw = (json['items'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((m) => LedgerItem.fromJson(m.cast<String, dynamic>()))
        .toList();
    return ClubLedger(clubName: json['club_name'] as String? ?? '', items: raw);
  }
}
