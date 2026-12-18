/// GET /api/presence/nearby 的响应。
class PresenceSnapshot {
  const PresenceSnapshot({
    required this.items,
    required this.total,
    required this.capped,
    this.city = AppConfigDefaultCity.city,
  });

  final List<RunnerDot> items;
  final int total;
  final bool capped;
  final String city;

  factory PresenceSnapshot.fromJson(Map<String, dynamic> json) {
    return PresenceSnapshot(
      items: (json['items'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((m) => RunnerDot.fromJson(m.cast<String, dynamic>()))
          .toList(),
      total: (json['total'] as num?)?.toInt() ?? 0,
      capped: json['capped'] as bool? ?? false,
      city: json['city'] as String? ?? AppConfigDefaultCity.city,
    );
  }
}

/// 避免模型层反向依赖 AppConfig；与 AppConfig.defaultCity 保持一致。
class AppConfigDefaultCity {
  static const String city = 'chengdu';
}

/// V1 同场跑者光点。服务端只下发 cell 级模糊坐标与匿名 dot_code，
/// user_code / faction_id 仅队友视角可见。
class RunnerDot {
  const RunnerDot({
    required this.dotCode,
    required this.lng,
    required this.lat,
    required this.updatedAt,
    this.visibility = 'TEAM_ONLY',
    this.isSelf = false,
    this.isTeammate = false,
    this.userCode,
    this.factionId,
    this.runId,
    this.cell,
  });

  final String dotCode;
  final double lng;
  final double lat;

  /// Unix 秒，服务端心跳时间。
  final int updatedAt;
  final String visibility;
  final bool isSelf;
  final bool isTeammate;
  final String? userCode;
  final String? factionId;
  final String? runId;
  final String? cell;

  factory RunnerDot.fromJson(Map<String, dynamic> json) {
    return RunnerDot(
      dotCode: json['dot_code'] as String? ?? '',
      lng: (json['lng'] as num?)?.toDouble() ?? 0,
      lat: (json['lat'] as num?)?.toDouble() ?? 0,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
      visibility: json['visibility'] as String? ?? 'TEAM_ONLY',
      isSelf: json['is_self'] as bool? ?? false,
      isTeammate: json['is_teammate'] as bool? ?? false,
      userCode: json['user_code'] as String?,
      factionId: json['faction_id'] as String?,
      runId: json['run_id'] as String?,
      cell: json['cell'] as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'dot_code': dotCode,
        'lng': lng,
        'lat': lat,
        'updated_at': updatedAt,
        'visibility': visibility,
        if (isSelf) 'is_self': true,
        if (isTeammate) 'is_teammate': true,
        if (userCode != null) 'user_code': userCode,
        if (factionId != null) 'faction_id': factionId,
        if (runId != null) 'run_id': runId,
        if (cell != null) 'cell': cell,
      };

  DateTime get updated => DateTime.fromMillisecondsSinceEpoch(updatedAt * 1000);

  bool expired(DateTime now, Duration ttl) => now.difference(updated) >= ttl;

  String get displayName => isSelf
      ? '我'
      : isTeammate && userCode != null && userCode!.isNotEmpty
          ? userCode!
          : '同场跑者';
}
