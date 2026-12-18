/// GET /api/me/profile 的响应。
class UserProfile {
  const UserProfile({
    required this.userCode,
    required this.nickname,
    required this.avatarKey,
    required this.avatarColor,
    required this.visibility,
    this.avatarId = '',
    this.nicknameStatus = 'DEFAULT',
    this.avatarStatus = 'DEFAULT',
    this.version = 1,
    this.cityId = '',
    this.cityName = '',
  });

  final String userCode;
  final String nickname;
  final String avatarKey;
  final String avatarColor;
  final String visibility;
  final String avatarId;
  final String nicknameStatus;
  final String avatarStatus;
  final int version;
  final String cityId;
  final String cityName;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      userCode: json['user_code'] as String? ?? 'R-0001',
      nickname: json['nickname'] as String? ?? '跑者#0001',
      avatarKey: json['avatar_key'] as String? ?? 'avatar/default',
      avatarColor: json['avatar_color'] as String? ?? '#b8ff5c',
      visibility: json['visibility'] as String? ?? 'TEAM_ONLY',
      avatarId: json['avatar_id'] as String? ?? '',
      nicknameStatus: json['nickname_status'] as String? ?? 'DEFAULT',
      avatarStatus: json['avatar_status'] as String? ?? 'DEFAULT',
      version: (json['version'] as num?)?.toInt() ?? 1,
      cityId: json['city_id'] as String? ?? '',
      cityName: json['city_name'] as String? ?? '',
    );
  }
}

/// GET /api/me/avatars 的平台预设形象；V1 不接受用户上传。
class AvatarPreset {
  const AvatarPreset({
    required this.id,
    required this.assetKey,
    required this.label,
    required this.colorHex,
  });

  final String id;
  final String assetKey;
  final String label;
  final String colorHex;

  factory AvatarPreset.fromJson(Map<String, dynamic> json) {
    return AvatarPreset(
      id: json['id'] as String? ?? '',
      assetKey: json['asset_key'] as String? ?? '',
      label: json['label'] as String? ?? '未命名',
      colorHex: json['color_hex'] as String? ?? '#b8ff5c',
    );
  }
}

/// GET /api/me/points 的响应与流水条目。
class PointsLedgerEntry {
  const PointsLedgerEntry({
    required this.id,
    required this.delta,
    required this.reason,
    this.refId,
    this.createdAt,
  });

  final int id;
  final int delta;
  final String reason;
  final String? refId;
  final String? createdAt;

  factory PointsLedgerEntry.fromJson(Map<String, dynamic> json) {
    return PointsLedgerEntry(
      id: (json['id'] as num?)?.toInt() ?? 0,
      delta: (json['delta'] as num?)?.toInt() ?? 0,
      reason: json['reason'] as String? ?? '',
      refId: json['ref_id'] as String?,
      createdAt: json['created_at'] as String?,
    );
  }
}

class PointsResponse {
  const PointsResponse({
    required this.balance,
    required this.ledger,
    this.nextCursor,
  });

  final int balance;
  final List<PointsLedgerEntry> ledger;
  final int? nextCursor;

  factory PointsResponse.fromJson(Map<String, dynamic> json) {
    final raw = (json['ledger'] as List?) ?? const <dynamic>[];
    return PointsResponse(
      balance: (json['balance'] as num?)?.toInt() ?? 0,
      ledger: raw
          .whereType<Map>()
          .map((m) => PointsLedgerEntry.fromJson(m.cast<String, dynamic>()))
          .toList(growable: false),
      nextCursor: (json['next_cursor'] as num?)?.toInt(),
    );
  }
}

/// POST /api/renewals 的响应。
class RenewalResponse {
  const RenewalResponse({
    required this.territoryId,
    required this.seq,
    required this.requiredKm,
    required this.actualKm,
    required this.accepted,
    this.rejectReason,
    this.rewardedTier = 'NONE',
    this.pointsDelta = 0,
  });

  final String territoryId;
  final int seq;
  final double requiredKm;
  final double actualKm;
  final bool accepted;
  final String? rejectReason;
  final String rewardedTier;
  final int pointsDelta;

  factory RenewalResponse.fromJson(Map<String, dynamic> json) {
    return RenewalResponse(
      territoryId: json['territory_id'] as String? ?? '',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      requiredKm: (json['required_km'] as num?)?.toDouble() ?? 0,
      actualKm: (json['actual_km'] as num?)?.toDouble() ?? 0,
      accepted: json['accepted'] as bool? ?? false,
      rejectReason: json['reject_reason'] as String?,
      rewardedTier: json['rewarded_tier'] as String? ?? 'NONE',
      pointsDelta: (json['points_delta'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 等级称号（P58：晋升口径由积分余额改为累计有效里程，单位米）。
/// 消费积分不再影响等级；门槛由服务端 level_rules.min_distance_m 下发。
class RunnerLevel {
  const RunnerLevel({
    required this.name,
    required this.threshold,
    required this.index,
  });

  final String name;
  /// 里程门槛（米）。0/3000/10000/25000/60000/150000。
  final int threshold;
  final int index;

  static const List<RunnerLevel> all = <RunnerLevel>[
    RunnerLevel(name: '见习跑者', threshold: 0, index: 0),
    RunnerLevel(name: '街区探索者', threshold: 3000, index: 1),
    RunnerLevel(name: '城市游侠', threshold: 10000, index: 2),
    RunnerLevel(name: '领地守护者', threshold: 25000, index: 3),
    RunnerLevel(name: '城市领航者', threshold: 60000, index: 4),
    RunnerLevel(name: '城市领主', threshold: 150000, index: 5),
  ];

  /// 按累计里程（米）判定等级。
  static RunnerLevel fromDistance(int distanceM) {
    RunnerLevel level = all.first;
    for (final candidate in all) {
      if (distanceM >= candidate.threshold) level = candidate;
    }
    return level;
  }

  /// 保留旧名以兼容其它调用点；传入的 now 视为里程（米）。
  static RunnerLevel fromPoints(int distanceM) => fromDistance(distanceM);

  /// 用服务端下发的 levels 覆盖默认门槛，保证后台改门槛后 App 同步。
  static List<RunnerLevel> fromServerLevels(List<dynamic> raw) {
    final list = <RunnerLevel>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final level = (item['level'] as num?)?.toInt();
      if (level == null || level < 1 || level > all.length) continue;
      list.add(RunnerLevel(
        name: (item['name'] as String?) ?? all[level - 1].name,
        threshold: (item['min_distance_m'] as num?)?.toInt() ?? all[level - 1].threshold,
        index: level - 1,
      ));
    }
    list.sort((a, b) => a.index.compareTo(b.index));
    return list.isEmpty ? all : list;
  }
}
