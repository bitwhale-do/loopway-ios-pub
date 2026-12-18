/// 圈途 LOOPWAY · P26 站内消息。
class AppMessage {
  const AppMessage({
    required this.id,
    required this.type,
    required this.channel,
    required this.priority,
    required this.title,
    required this.body,
    required this.payload,
    required this.read,
    required this.createdAt,
    this.readAt = '',
  });

  final String id;
  final String type;
  final String channel;
  final int priority;
  final String title;
  final String body;
  final Map<String, dynamic> payload;
  final bool read;
  final String createdAt;
  final String readAt;

  factory AppMessage.fromJson(Map<String, dynamic> json) => AppMessage(
        id: json['id'] as String? ?? '',
        type: json['type'] as String? ?? 'SYSTEM',
        channel: json['channel'] as String? ?? 'INBOX',
        priority: (json['priority'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '通知',
        body: json['body'] as String? ?? '',
        payload: json['payload'] is Map
            ? Map<String, dynamic>.from(json['payload'] as Map)
            : <String, dynamic>{},
        read: json['read'] as bool? ?? false,
        createdAt: json['created_at'] as String? ?? '',
        readAt: json['read_at'] as String? ?? '',
      );

  String get displayTime {
    if (createdAt.isEmpty) return '';
    final parts = createdAt.split('T');
    if (parts.length < 2) return createdAt;
    return '${parts[0]} ${parts[1].substring(0, parts[1].length.clamp(0, 5))}';
  }

  /// 消息类型对应的中文短标签与强调色（十六进制，供 UI 解析）。
  ({String label, String color}) get meta => switch (type) {
        'TERRITORY_GAINED' => (label: '占领', color: '#b8ff5c'),
        'TERRITORY_LOST' => (label: '失守', color: '#ff7a66'),
        'TERRITORY_RENEWED' => (label: '续期', color: '#b8ff5c'),
        'TERRITORY_EXPIRED' => (label: '消解', color: '#ff7a66'),
        'TERRITORY_TAKEN_OVER' => (label: '易主', color: '#ffc76b'),
        'CHECKIN' || 'CHECKIN_MAKEUP' => (label: '签到', color: '#4de3d0'),
        'SHOP_EXCHANGE' => (label: '兑换', color: '#ffc76b'),
        'FACTION_REPORT' => (label: '战报', color: '#8b7cff'),
        'FACTION_REWARD' => (label: '阵营奖励', color: '#8b7cff'),
        'FACTION_MATCH_RESULT' => (label: '约赛', color: '#8b7cff'),
        'FACTION_TRANSFER' => (label: '转移', color: '#4de3d0'),
        'CHALLENGE_RESULT' => (label: '挑战', color: '#8b7cff'),
        'DISPUTE_RESULT' => (label: '申诉', color: '#ffc76b'),
        'FACTION_NAME_RESULT' => (label: '阵营', color: '#4de3d0'),
        'AVATAR_REVIEW_RESULT' || 'PHOTO_REVIEW_RESULT' =>
          (label: '审核', color: '#4de3d0'),
        'SEASON_REWARD' || 'ZONE_RESULT' => (label: '奖励', color: '#ffc76b'),
        'PARTNER_SETTLEMENT' => (label: '结算', color: '#4de3d0'),
        _ => (label: '系统', color: '#8b9bb4'),
      };
}

/// 消息列表接口返回。
class MessagePage {
  const MessagePage({
    required this.items,
    required this.nextCursor,
    required this.unreadCount,
  });

  final List<AppMessage> items;
  final String nextCursor;
  final int unreadCount;

  factory MessagePage.fromJson(Map<String, dynamic> json) => MessagePage(
        items: (json['items'] as List? ?? [])
            .map((e) => AppMessage.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        nextCursor: json['next_cursor'] as String? ?? '',
        unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      );
}
