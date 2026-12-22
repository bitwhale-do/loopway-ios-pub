// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter_test/flutter_test.dart';

import 'package:loopway_app/config/app_config.dart';
import 'package:loopway_app/models/presence.dart';
import 'package:loopway_app/models/profile.dart';
import 'package:loopway_app/services/api_client.dart';
import 'package:loopway_app/utils/profile_validation.dart';

AppConfig _mockConfig() => AppConfig(
      baseUrl: 'http://127.0.0.1:8080',
      mockMode: true,
      sampleIntervalSeconds: 2,
      sampleDistanceMeters: 5,
      uploadBatchSeconds: 30,
      accuracyMaxMeters: 30,
      speedMaxKmh: 20,
      closeGapMaxMeters: 20,
      authToken: '',
    );

void main() {
  test('mock 领地列表返回真实多边形结构', () async {
    final api = ApiClient(_mockConfig());
    final list = await api.listTerritories(bbox: AppConfig.defaultBbox);
    expect(list.territories.length, 2);
    expect(list.territories.first.geom['type'], 'Polygon');
    expect(list.territories.first.status, 'PROTECTED');
  });

  test('mock 领地详情包含续期门槛', () async {
    final api = ApiClient(_mockConfig());
    final detail = await api.getTerritory('t-mock-chengdu-1');
    expect(detail.renewalSeq, 1);
    expect(detail.nextRequiredKm, 3.3);
    expect(detail.createdAt, isNotNull);
  });

  test('mock 个人页与积分流水', () async {
    final api = ApiClient(_mockConfig());
    final profile = await api.getMyProfile();
    final points = await api.getMyPoints();
    expect(profile.nickname, '跑者#0001');
    expect(points.balance, 1820);
    expect(points.ledger.length, 3);
  });

  test('预设形象列表与资料更新保留审核状态', () async {
    final api = ApiClient(_mockConfig());
    final avatars = await api.listAvatars();
    expect(avatars.length, 5);
    final updated = await api.updateProfile(
      nickname: '夜跑的猫',
      avatarId: avatars.last.id,
    );
    expect(updated.nickname, '夜跑的猫');
    expect(updated.avatarKey, avatars.last.assetKey);
    expect(updated.nicknameStatus, 'APPROVED');
    expect(updated.avatarStatus, 'APPROVED');
  });

  test('昵称客户端预校验拦截联系方式与全角变体', () {
    expect(checkNicknameLocally('夜跑的猫').ok, isTrue);
    expect(checkNicknameLocally('１３８００１３８０００').rule, 'contact.phone');
    expect(checkNicknameLocally('微信 wxid_abc123').rule, 'contact.wechat');
    expect(checkNicknameLocally('跑').rule, 'nickname.length');
  });

  test('mock 续期提交返回受理结果与积分', () async {
    final api = ApiClient(_mockConfig());
    final result = await api.createRenewal(
      territoryId: 't-mock-chengdu-1',
      runId: 'run-test',
    );
    expect(result.accepted, isTrue);
    expect(result.pointsDelta, 70);
  });

  test('等级称号门槛映射', () {
    // P58：等级按累计里程（米）判定，门槛 0/3000/10000/25000/60000/150000。
    expect(RunnerLevel.fromDistance(0).name, '见习跑者');
    expect(RunnerLevel.fromDistance(10000).name, '城市游侠');
    expect(RunnerLevel.fromDistance(60000).name, '城市领航者');
    expect(RunnerLevel.fromDistance(150000).name, '城市领主');
  });

  test('积分流水 reason 中文映射', () {
    PointsLedgerEntry entry(String reason) => PointsLedgerEntry(
          id: 1, delta: 10, reason: reason, createdAt: '2026-12-22T00:00:00Z');
    expect(entry('signin').reasonText, '签到奖励');
    expect(entry('territory_daily').reasonText, '领地产出');
    expect(entry('claim').reasonText, '圈地奖励');
    expect(entry('checkin_bonus').reasonText, '签到额外奖励');
    // 未知枚举原样返回，便于排查新增 reason。
    expect(entry('brand_new_reason').reasonText, 'brand_new_reason');
  });

  test('领地产出流水解析产出日期', () {
    PointsLedgerEntry withRef(String refId) => PointsLedgerEntry(
          id: 1,
          delta: 29,
          reason: 'territory_daily',
          refId: refId,
          createdAt: '2026-12-20T11:45:56Z',
        );
    expect(withRef('00000000-0000-0000-0000-0000000000ab@2026-12-19').yieldDate,
        '2026-12-19');
    // 旧数据（纯 territoryID）无日期，保持兼容。
    expect(withRef('00000000-0000-0000-0000-0000000000ab').yieldDate, isNull);
    // 非产出流水即便带 @ 日期也不解析。
    final signin = PointsLedgerEntry(
        id: 2, delta: 10, reason: 'signin', refId: 'abc@2026-12-19');
    expect(signin.yieldDate, isNull);
  });

  test('mock 阵营目标返回队伍进度与奖励状态', () async {
    final api = ApiClient(_mockConfig());
    final goals = await api.getFactionGoals('f1');
    expect(goals.factionId, 'f1');
    expect(goals.items.length, 2);
    expect(goals.items.first.settled, isTrue);
    expect(goals.items.first.rewardedPoints, 70);
    expect(goals.items.last.progress, lessThan(1));
  });

  test('挑战赛进度与结算字段解析', () async {
    final api = ApiClient(_mockConfig());
    final items = await api.listChallenges();
    expect(items.length, 1);
    expect(items.first.canAccept, isTrue);
    final settled = await api.settleChallenge('c-mock-1');
    expect(settled.status, 'SETTLED');
    expect(settled.creator.result, 'WIN');
    expect(settled.creator.points, 100);
    expect(settled.opponent?.result, 'LOSE');
  });

  test('同场光点快照解析与匿名脱敏字段', () {
    final snapshot = PresenceSnapshot.fromJson(<String, dynamic>{
      'items': <dynamic>[
        <String, dynamic>{
          'dot_code': 'P-1A2B3C',
          'lng': 104.062,
          'lat': 30.672,
          'visibility': 'TEAM_ONLY',
          'updated_at': 1765080000,
          'is_teammate': true,
          'user_code': 'R-0042',
        },
        <String, dynamic>{
          'dot_code': 'P-9F8E7D',
          'lng': 104.083,
          'lat': 30.668,
          'visibility': 'CITY',
          'updated_at': 1765080001,
        },
      ],
      'total': 2,
      'capped': false,
      'city': 'chengdu',
    });
    expect(snapshot.items.length, 2);
    expect(snapshot.items.first.displayName, 'R-0042');
    expect(snapshot.items.last.displayName, '同场跑者');
    expect(snapshot.items.last.userCode, isNull);
    expect(snapshot.capped, isFalse);
  });

  test('赛事详情字段解析：冠名、标签、奖励与赞助商', () async {
    final api = ApiClient(_mockConfig());
    final items = await api.listEvents();
    expect(items.length, 1);
    final event = items.first;
    expect(event.titleSponsor, '圈途冠名');
    expect(event.tags, contains('夜跑'));
    expect(event.reward['rank1'], 100);
    expect(event.sponsors.first['name'], '圈途');
    expect(event.participationText, '手动报名');
    final detail = await api.getEvent(event.id);
    expect(detail.id, event.id);
  });
}
