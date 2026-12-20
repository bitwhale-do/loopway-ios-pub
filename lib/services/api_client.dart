import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../models/badge.dart';
import '../models/challenge.dart';
import '../models/message.dart';
import '../models/presence.dart';
import '../models/profile.dart';
import '../models/run_finish.dart';
import '../models/season.dart';
import '../models/social.dart';
import '../models/territory.dart';
import '../models/territory_detail.dart';
import '../models/track_upload.dart';
import '../models/zone.dart';

class ApiException implements Exception {
  const ApiException(
    this.code,
    this.message, {
    this.statusCode,
    this.traceId,
    this.retryAfterSeconds,
  });

  final String code;
  final String message;
  final int? statusCode;
  final String? traceId;
  final int? retryAfterSeconds;

  /// 面向用户的文案：只返回服务端可读 message，隐藏 code / status / traceId 等技术细节。
  @override
  String toString() => message;

  /// 仅供日志与排障使用，不直接展示给用户。
  String get debugLabel => 'ApiException($code, status=$statusCode): $message';
}

/// 401 自动刷新包装器。
/// 所有业务请求都经过它；只有带 Authorization 的非认证接口会触发刷新。
/// 刷新过程单飞（single-flight），避免个人页并发请求同时打多次 /api/auth/refresh。
class _RefreshingHttpClient extends http.BaseClient {
  _RefreshingHttpClient(
    this._inner,
    this._canRefresh,
    this._refresh,
    this._currentToken,
  );

  final http.Client _inner;
  final bool Function(http.BaseRequest request) _canRefresh;
  final Future<bool> Function() _refresh;
  final String Function() _currentToken;

  Future<bool>? _refreshing;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (response.statusCode != 401 || !_canRefresh(request)) return response;
    final retried = await _retryOnce(request, response);
    return retried ?? response;
  }

  Future<http.StreamedResponse?> _retryOnce(
    http.BaseRequest request,
    http.StreamedResponse first,
  ) async {
    final pending = _refreshing ??= _refresh().whenComplete(() {
      _refreshing = null;
    });
    final ok = await pending;
    if (!ok || _currentToken().isEmpty) return null;
    final retry = _cloneWithFreshToken(request);
    if (retry == null) return null;
    await first.stream.drain<void>();
    return _inner.send(retry);
  }

  http.BaseRequest? _cloneWithFreshToken(http.BaseRequest request) {
    final headers = Map<String, String>.from(request.headers)
      ..['Authorization'] = 'Bearer ${_currentToken()}';
    if (request is http.Request) {
      return http.Request(request.method, request.url)
        ..headers.addAll(headers)
        ..bodyBytes = request.bodyBytes
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection;
    }
    if (request is http.MultipartRequest) {
      return http.MultipartRequest(request.method, request.url)
        ..headers.addAll(headers)
        ..fields.addAll(request.fields)
        ..files.addAll(request.files)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection;
    }
    return null;
  }
}

/// P0 契约的 HTTP 客户端。mockMode=true 时不发网络请求，便于本地演示。
class ApiClient {
  ApiClient(this._config, {http.Client? client}) : _rawClient = client ?? http.Client() {
    _client = _RefreshingHttpClient(
      _rawClient,
      _canRefreshRequest,
      _refreshToken,
      () => _config.authToken,
    );
  }

  final AppConfig _config;
  final http.Client _rawClient;
  late final http.Client _client;

  /// 由 AuthService 注入：用 refresh_token 换新 access token。
  /// 返回 false 表示刷新失败，调用方应清除本地登录态。
  Future<bool> Function()? tokenRefresher;

  bool _canRefreshRequest(http.BaseRequest request) {
    final path = request.url.path;
    if (path.startsWith('/api/auth/')) return false;
    return request.headers.containsKey('Authorization');
  }

  Future<bool> _refreshToken() async {
    final refresher = tokenRefresher;
    if (refresher == null) return false;
    return refresher();
  }

  Map<String, String> get _headers => <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'Accept': 'application/json',
        if (_config.authToken.isNotEmpty)
          'Authorization': 'Bearer ${_config.authToken}',
      };

  Uri _uri(String path) => Uri.parse('${_config.baseUrl}$path');

  /// 当前配置引用；登录成功后 token 会写回这里，后续所有请求自动携带。
  AppConfig get config => _config;

  Future<Map<String, dynamic>> _postAuth(String path, Map<String, dynamic> body) async {
    final response = await _client
        .post(_uri(path), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '认证请求失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  void applyAuthResult(Map<String, dynamic> result) {
    final token = result['access_token'] as String? ?? '';
    if (token.isNotEmpty) _config.authToken = token;
  }

  /// 用 refresh_token 换取新的 access/refresh token。
  /// 这里必须走原始 client，避免再次触发 401 刷新包装造成递归。
  Future<Map<String, dynamic>> refreshAccessToken(String refreshToken) async {
    final response = await _rawClient
        .post(
          _uri('/api/auth/refresh'),
          headers: const <String, String>{
            'Content-Type': 'application/json; charset=utf-8',
            'Accept': 'application/json',
          },
          body: jsonEncode(<String, String>{'refresh_token': refreshToken}),
        )
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '登录已过期，请重新登录');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> deviceAuth(String deviceId) =>
      _postAuth('/api/auth/device', <String, dynamic>{'device_id': deviceId});

  Future<Map<String, dynamic>> registerWithPassword({
    required String phone,
    required String password,
    required String deviceId,
    String? inviteCode,
  }) =>
      _postAuth('/api/auth/register', <String, dynamic>{
        'phone': phone,
        'password': password,
        'device_id': deviceId,
        if (inviteCode != null && inviteCode.isNotEmpty) 'invite_code': inviteCode,
      });

  Future<Map<String, dynamic>> loginWithPassword({
    required String phone,
    required String password,
    required String deviceId,
  }) =>
      _postAuth('/api/auth/password-login', <String, dynamic>{
        'phone': phone,
        'password': password,
        'device_id': deviceId,
      });

  Future<Map<String, dynamic>> sendSmsCode(String phone) =>
      _postAuth('/api/auth/send-code', <String, dynamic>{'phone': phone});

  Future<Map<String, dynamic>> loginWithCode({
    required String phone,
    required String code,
    required String deviceId,
  }) =>
      _postAuth('/api/auth/login', <String, dynamic>{
        'phone': phone,
        'code': code,
        'device_id': deviceId,
      });

  Future<Map<String, dynamic>> setPassword(String password) =>
      _postAuth('/api/auth/set-password', <String, dynamic>{'password': password});

  /// 把定位/手动选择的真实城市写回账号（根治注册时的成都占位）。
  /// 真实定位传 lng/lat，服务端按 50km 反查校验；手动选城传 cityId。
  /// 未登录（token 为空）时静默跳过，等登录成功后由调用方补写。
  Future<bool> updateMyCity({String? cityId, double? lng, double? lat}) async {
    if (_config.authToken.isEmpty) return false;
    if (cityId == null && (lng == null || lat == null)) return false;
    try {
      final body = <String, dynamic>{
        if (cityId != null) 'city_id': cityId,
        if (lng != null) 'lng': lng,
        if (lat != null) 'lat': lat,
      };
      final response = await _client
          .post(_uri('/api/me/city'), headers: _headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) return false;
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return decoded['updated'] as bool? ?? false;
    } catch (_) {
      return false; // 写回失败不影响定位/登录主流程
    }
  }

  Future<Map<String, dynamic>> authMe() async {
    final response = await _client.get(_uri('/api/auth/me'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '读取账号信息失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<dynamic>> myRiskEvents() async {
    final response = await _client.get(_uri('/api/me/risk-events'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '读取风险记录失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List?) ?? const <dynamic>[];
  }

  Future<void> submitRiskAppeal(String eventId, String reason) async {
    await _postAuth('/api/me/risk-events/$eventId/appeal', <String, dynamic>{'reason': reason});
  }

  /// POST /api/tracks —— 30s 批量上传，服务端按 (run_id, seq) 去重。
  Future<TrackUploadResponse> uploadTrack(TrackUploadRequest request) async {
    if (_config.mockMode) {
      // 模拟服务端回执：确认本批全部点，last_seq 推进到最后一个点。
      final last = request.points.isEmpty
          ? request.lastSeq
          : request.points.last.seq;
      return TrackUploadResponse(
        runId: request.runId,
        lastSeq: last > request.lastSeq ? last : request.lastSeq,
        accepted: request.points.length,
        duplicated: 0,
      );
    }

    final response = await _client
        .post(_uri('/api/tracks'), headers: _headers, body: jsonEncode(request.toJson()))
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '轨迹上传失败');
    return TrackUploadResponse.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// POST /api/runs/finish —— 结束跑步触发服务端结算（幂等）。
  Future<RunFinishResponse> finishRun(RunFinishRequest request) async {
    if (_config.mockMode) {
      // mock 结算规则：里程 >= 1km 视为闭合成功，返回一条模拟领地。
      final ok = request.distanceM >= 1000;
      return RunFinishResponse(
        runId: request.runId,
        validity: ok ? RunValidity.valid : RunValidity.noClose,
        reasonCode: ok ? 'OK' : 'NO_CLOSE',
        territoryIds: ok ? <String>['t-mock-${request.runId.substring(0, 8)}'] : const <String>[],
        pointsDelta: ok ? 120 : 0,
        distanceM: request.distanceM,
        version: ok ? 1 : 0,
      );
    }

    final response = await _client
        .post(
          _uri('/api/runs/finish'),
          headers: _headers,
          body: jsonEncode(request.toJson()),
        )
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '跑步结算失败');
    return RunFinishResponse.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// GET /api/territories?bbox=&version= —— WS 重连后的增量同步。
  /// 304 Not Modified 表示客户端版本已是最新，返回空列表 + 传入的 version。
  Future<TerritoryList> listTerritories({
    required List<double> bbox,
    int version = 0,
  }) async {
    if (bbox.length != 4) {
      throw const ApiException('INVALID_BBOX', 'bbox 必须为 4 个坐标');
    }
    if (_config.mockMode) {
      return TerritoryList(version: 1, territories: _mockTerritories());
    }
    final query = <String, String>{
      'bbox': bbox.map((v) => v.toStringAsFixed(6)).join(','),
      if (version > 0) 'version': '$version',
    };
    final uri = _uri('/api/territories').replace(queryParameters: query);
    final response = await _client.get(uri, headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    if (response.statusCode == 304) {
      return TerritoryList(version: version, territories: const <Territory>[]);
    }
    _check(response, fallback: '领地列表加载失败');
    return TerritoryList.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// GET /api/territories/{id} —— A5 领地详情。
  Future<TerritoryDetail> getTerritory(String id) async {
    if (_config.mockMode) {
      final base = _mockTerritories().firstWhere(
        (t) => t.id == id,
        orElse: () => _mockTerritories().first,
      );
      return TerritoryDetail(
        id: base.id,
        geom: base.geom,
        status: base.status,
        version: base.version,
        areaM2: base.areaM2,
        ownerCode: base.ownerCode,
        badgeTier: base.badgeTier,
        protectedUntil: base.protectedUntil,
        renewalSeq: 1,
        nextRequiredKm: 3.3,
        createdAt: '2026-12-06T10:00:00Z',
      );
    }
    final response = await _client
        .get(_uri('/api/territories/$id'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '领地详情加载失败');
    return TerritoryDetail.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// GET /api/me/profile —— A7 个人身份。
  Future<UserProfile> getMyProfile() async {
    if (_config.mockMode) {
      return const UserProfile(
        userCode: 'R-0001',
        nickname: '跑者#0001',
        avatarKey: 'preset/dawn',
        avatarColor: '#b8ff5c',
        visibility: 'TEAM_ONLY',
        avatarId: '10000000-0000-0000-0000-000000000001',
        nicknameStatus: 'APPROVED',
        avatarStatus: 'APPROVED',
      );
    }
    final response = await _client
        .get(_uri('/api/me/profile'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '个人资料加载失败');
    return UserProfile.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/me/avatars —— V1 仅平台预设形象，不接受上传。
  Future<List<AvatarPreset>> listAvatars() async {
    if (_config.mockMode) {
      return const <AvatarPreset>[
        AvatarPreset(id: '10000000-0000-0000-0000-000000000001', assetKey: 'preset/dawn', label: '晨曦', colorHex: '#b8ff5c'),
        AvatarPreset(id: '10000000-0000-0000-0000-000000000002', assetKey: 'preset/night', label: '夜行', colorHex: '#8b7cff'),
        AvatarPreset(id: '10000000-0000-0000-0000-000000000003', assetKey: 'preset/dew', label: '晨露', colorHex: '#5b9cff'),
        AvatarPreset(id: '10000000-0000-0000-0000-000000000004', assetKey: 'preset/wave', label: '热浪', colorHex: '#ff7a66'),
        AvatarPreset(id: '10000000-0000-0000-0000-000000000005', assetKey: 'preset/ridge', label: '山脊', colorHex: '#ffc857'),
      ];
    }
    final response = await _client
        .get(_uri('/api/me/avatars'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '预设形象加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final items = (body['items'] as List?) ?? const <dynamic>[];
    return items
        .whereType<Map>()
        .map((m) => AvatarPreset.fromJson(m.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// PUT /api/me/profile —— 昵称或预设形象更新，服务端做最终内容安全判定。
  Future<UserProfile> updateProfile({String? nickname, String? avatarId}) async {
    final payload = <String, dynamic>{
      if (nickname != null) 'nickname': nickname,
      if (avatarId != null) 'avatar_id': avatarId,
    };
    if (_config.mockMode) {
      final preset = avatarId == null
          ? null
          : (await listAvatars()).cast<AvatarPreset?>().firstWhere(
                (a) => a?.id == avatarId,
                orElse: () => null,
              );
      return UserProfile(
        userCode: 'R-0001',
        nickname: nickname ?? '跑者#0001',
        avatarKey: preset?.assetKey ?? 'preset/dawn',
        avatarColor: preset?.colorHex ?? '#b8ff5c',
        visibility: 'TEAM_ONLY',
        avatarId: avatarId ?? '10000000-0000-0000-0000-000000000001',
        nicknameStatus: 'APPROVED',
        avatarStatus: 'APPROVED',
        version: 2,
      );
    }
    final response = await _client
        .put(
          _uri('/api/me/profile'),
          headers: _headers,
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '资料更新失败');
    return UserProfile.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/me/points —— A7 积分余额与流水。
  Future<PointsResponse> getMyPoints({int cursor = 0}) async {
    if (_config.mockMode) {
      return const PointsResponse(
        balance: 1820,
        ledger: <PointsLedgerEntry>[
          PointsLedgerEntry(id: 12, delta: 120, reason: 'territory', createdAt: '2026-12-06T10:00:00Z'),
          PointsLedgerEntry(id: 11, delta: 60, reason: 'renewal', createdAt: '2026-12-05T18:20:00Z'),
          PointsLedgerEntry(id: 10, delta: 100, reason: 'signin', createdAt: '2026-12-05T08:00:00Z'),
        ],
      );
    }
    final query = <String, String>{if (cursor > 0) 'cursor': '$cursor'};
    final uri = _uri('/api/me/points').replace(queryParameters: query);
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '积分流水加载失败');
    return PointsResponse.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// POST /api/renewals —— 用一次真实轨迹续期指定领地。
  Future<RenewalResponse> createRenewal({
    required String territoryId,
    required String runId,
  }) async {
    if (_config.mockMode) {
      return RenewalResponse(
        territoryId: territoryId,
        seq: 2,
        requiredKm: 3.3,
        actualKm: 3.5,
        accepted: true,
        pointsDelta: 70,
      );
    }
    final response = await _client
        .post(
          _uri('/api/renewals'),
          headers: _headers,
          body: jsonEncode(<String, String>{
            'territory_id': territoryId,
            'run_id': runId,
          }),
        )
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '续期提交失败');
    return RenewalResponse.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  /// GET /api/leaderboard —— 异步榜单快照（周榜 / 俱乐部榜 / 激战区）。
  Future<List<LeaderboardItem>> listLeaderboard({String scope = 'USER_WEEK'}) async {
    if (_config.mockMode) {
      return const <LeaderboardItem>[
        LeaderboardItem(rank: 1, name: '跑者·风', score: 42.6, metric: 'km'),
        LeaderboardItem(rank: 2, name: '跑者·山', score: 38.2, metric: 'km'),
        LeaderboardItem(rank: 3, name: '跑者·江', score: 31.5, metric: 'km'),
      ];
    }
    final response = await _client
        .get(_uri('/api/leaderboard?scope=$scope'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '榜单加载失败');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final items = (data['items'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((m) => LeaderboardItem.fromJson(m.cast<String, dynamic>()))
        .toList();
    return items;
  }

  /// GET /api/me/club-ledger —— 我的俱乐部领地台账。
  Future<ClubLedger> getClubLedger() async {
    if (_config.mockMode) return const ClubLedger(clubName: '', items: <LedgerItem>[]);
    final response = await _client
        .get(_uri('/api/me/club-ledger'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '俱乐部台账加载失败');
    return ClubLedger.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/goals —— 本周目标实时进度。
  Future<GoalList> getGoals() async {
    if (_config.mockMode) {
      return const GoalList(
        items: <GoalItem>[
          GoalItem(id: 'week_lands', title: '本周圈地', subtitle: '用真实轨迹圈下新的领地', current: 1, target: 2, unit: '块', reward: 20, status: 'IN_PROGRESS'),
          GoalItem(id: 'week_renewals', title: '守护续期', subtitle: '为已有领地续上保护期', current: 0, target: 2, unit: '次', reward: 30, status: 'IN_PROGRESS'),
          GoalItem(id: 'week_distance', title: '城市里程', subtitle: '本周有效跑步累计里程', current: 6.4, target: 10, unit: 'km', reward: 50, status: 'IN_PROGRESS'),
        ],
        note: '奖励发放将在 V1 开启，本版本仅展示进度',
      );
    }
    final response = await _client.get(_uri('/api/goals'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '目标进度加载失败');
    return GoalList.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/factions —— 当前城市阵营与我的加入状态。
  Future<FactionList> listFactions() async {
    if (_config.mockMode) {
      return const FactionList(
        cityId: 'chengdu',
        items: <FactionItem>[
          FactionItem(id: 'f1', cityId: 'chengdu', cityName: '成都', name: '晨曦', color: '#b8ff5c', memberCount: 12, landCount: 5, joined: true, role: 'OWNER'),
          FactionItem(id: 'f2', cityId: 'chengdu', cityName: '成都', name: '追风', color: '#45e0ff', memberCount: 9, landCount: 3, joined: false),
          FactionItem(id: 'f3', cityId: 'chengdu', cityName: '成都', name: '江潮', color: '#ffb86b', memberCount: 7, landCount: 2, joined: false),
        ],
      );
    }
    final response = await _client.get(_uri('/api/factions'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '阵营列表加载失败');
    return FactionList.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/factions/{id} —— 阵营成员。
  Future<FactionDetail> getFaction(String id) async {
    if (_config.mockMode) {
      return FactionDetail(
        id: id, name: '晨曦', color: '#b8ff5c', cityName: '成都', myRole: 'OWNER', memberLimit: 120,
        members: const <MemberItem>[
          MemberItem(userCode: 'R-0001', nickname: '跑者#0001', role: 'OWNER', points: 1280, lands: 5),
          MemberItem(userCode: 'R-0042', nickname: '夜跑的猫', role: 'ADMIN', points: 960, lands: 3),
          MemberItem(userCode: 'R-0088', nickname: '跑者#0088', role: 'MEMBER', points: 420, lands: 1),
        ],
      );
    }
    final response = await _client.get(_uri('/api/factions/$id'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '阵营详情加载失败');
    return FactionDetail.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// POST /api/factions/{id}/join —— 加入阵营（MVP 单阵营）。
  Future<void> joinFaction(String id) async {
    if (_config.mockMode) return;
    final response = await _client.post(_uri('/api/factions/$id/join'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '加入阵营失败');
  }

  /// GET /api/factions/{id}/goals —— 阵营目标进度与达标奖励。
  Future<FactionGoalList> getFactionGoals(String factionId) async {
    if (_config.mockMode) {
      return FactionGoalList(
        factionId: factionId,
        items: const <FactionGoalItem>[
          FactionGoalItem(
            id: 'fg1', type: 'DISTANCE', title: '本周队伍里程', current: 12.4, target: 8,
            unit: 'km', status: 'SETTLED', myContribution: 5.2, rewardedPoints: 70,
            myRank: 1, firstReward: 70, endAt: '',
          ),
          FactionGoalItem(
            id: 'fg2', type: 'LANDS', title: '本周队伍圈地', current: 1, target: 2,
            unit: '块', status: 'ACTIVE', myContribution: 1, rewardedPoints: 0,
            myRank: 0, firstReward: 70, endAt: '',
          ),
        ],
        note: '贡献来自有效跑步、圈地与守护；达标自动发分。',
      );
    }
    final response = await _client.get(_uri('/api/factions/$factionId/goals'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '阵营目标加载失败');
    return FactionGoalList.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/supply/categories —— 当前城市补给品类。
  Future<List<SupplyCategory>> listSupplyCategories() async {
    if (_config.mockMode) {
      return const <SupplyCategory>[
        SupplyCategory(id: 's1', code: 'CONVENIENCE', name: '便利店', icon: 'supply/store', points: 10, minSpacingM: 80, cooldownMin: 10, dailyCap: 4, markedToday: 0, enabled: true),
        SupplyCategory(id: 's2', code: 'RESTROOM', name: '洗手间', icon: 'supply/restroom', points: 10, minSpacingM: 80, cooldownMin: 10, dailyCap: 4, markedToday: 1, enabled: true),
        SupplyCategory(id: 's3', code: 'WATER', name: '饮水点', icon: 'supply/water', points: 10, minSpacingM: 80, cooldownMin: 10, dailyCap: 4, markedToday: 0, enabled: true),
        SupplyCategory(id: 's4', code: 'AED', name: '急救设备', icon: 'supply/aed', points: 15, minSpacingM: 120, cooldownMin: 15, dailyCap: 3, markedToday: 0, enabled: true, photoRequired: true),
        SupplyCategory(id: 's5', code: 'VENDING', name: '自动售货机', icon: 'supply/vending', points: 10, minSpacingM: 100, cooldownMin: 10, dailyCap: 4, markedToday: 0, enabled: true, photoRequired: true),
      ];
    }
    final response = await _client.get(_uri('/api/supply/categories'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '补给品类加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final raw = body['items'] as List? ?? const <dynamic>[];
    return raw.whereType<Map>().map((m) => SupplyCategory.fromJson(m.cast<String, dynamic>())).toList();
  }

  /// POST /api/territories/{id}/disputes —— V2 领地申诉复核。
  Future<Map<String, dynamic>> submitTerritoryDispute(String territoryId, String reason) async {
    if (_config.mockMode) {
      return <String, dynamic>{'id': 'MOCK', 'status': 'PENDING', 'message': '申诉已登记'};
    }
    final response = await _client.post(
      _uri('/api/territories/$territoryId/disputes'),
      headers: _headers,
      body: jsonEncode(<String, dynamic>{'reason': reason}),
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '申诉提交失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// GET /api/me/disputes —— 我的申诉进度。
  Future<List<Map<String, dynamic>>> listMyDisputes() async {
    if (_config.mockMode) {
      return <Map<String, dynamic>>[
        <String, dynamic>{'id': 'MOCK', 'status': 'PENDING', 'reason': '演示申诉', 'created_at': '2026-12-07 11:00'},
      ];
    }
    final response = await _client.get(_uri('/api/me/disputes'), headers: _headers).timeout(
      const Duration(seconds: 15),
    );
    _check(response, fallback: '申诉列表加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final raw = body['items'] as List? ?? const <dynamic>[];
    return raw.whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }

  /// POST /api/faction-name-requests —— V2 用户自起阵营名。
  Future<Map<String, dynamic>> submitFactionNameRequest(String name) async {
    if (_config.mockMode) {
      return <String, dynamic>{'id': 'MOCK', 'status': 'PENDING', 'message': '阵营名已提交'};
    }
    final response = await _client.post(
      _uri('/api/faction-name-requests'),
      headers: _headers,
      body: jsonEncode(<String, dynamic>{'name': name}),
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '阵营名提交失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// POST /api/supply/marks —— 标记补给站，返回去重/冷却与积分结果。
  Future<SupplyMarkResult> createSupplyMark({
    required String categoryCode,
    required String runId,
    required double lng,
    required double lat,
    required double accuracyM,
  }) async {
    if (_config.mockMode) {
      return const SupplyMarkResult(
        status: 'APPROVED', message: '已记录补给点', pointsDelta: 10,
        markedToday: 1, dailyCap: 4,
      );
    }
    final response = await _client.post(
      _uri('/api/supply/marks'),
      headers: _headers,
      body: jsonEncode(<String, dynamic>{
        'category_code': categoryCode,
        'run_id': runId,
        'lng': lng,
        'lat': lat,
        'accuracy_m': accuracyM,
      }),
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '补给标记失败');
    return SupplyMarkResult.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/presence/nearby —— 同场光点快照（断线重连与首次进视野）。
  Future<PresenceSnapshot> listPresence({
    required List<double> bbox,
    String city = AppConfig.defaultCity,
  }) async {
    if (_config.mockMode) {
      return const PresenceSnapshot(items: <RunnerDot>[], total: 0, capped: false);
    }
    final uri = _uri('/api/presence/nearby').replace(queryParameters: <String, String>{
      'city': city,
      'bbox': bbox.map((v) => v.toStringAsFixed(6)).join(','),
    });
    final response = await _client.get(uri, headers: _headers).timeout(
          const Duration(seconds: 10),
        );
    _check(response, fallback: '同场状态加载失败');
    return PresenceSnapshot.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// PUT /api/presence/visibility —— OFF / TEAM_ONLY / CITY 即时生效。
  Future<void> updatePresenceVisibility({
    required String visibility,
    String city = AppConfig.defaultCity,
  }) async {
    if (_config.mockMode) return;
    final response = await _client
        .put(
          _uri('/api/presence/visibility'),
          headers: _headers,
          body: jsonEncode(<String, String>{'visibility': visibility, 'city': city}),
        )
        .timeout(const Duration(seconds: 10));
    _check(response, fallback: '隐私设置失败');
  }

  /// GET /api/challenges —— 我的挑战与公开挑战。
  Future<List<ChallengeItem>> listChallenges() async {
    if (_config.mockMode) {
      return const <ChallengeItem>[
        ChallengeItem(
          id: 'c-mock-1', title: '本周 3km × 7 天', status: 'PENDING',
          dailyTargetKm: 3, days: 7, startOn: '2026-12-07', endOn: '2026-12-13',
          creator: ChallengeParty(userCode: 'R-0001', daysMet: 0, km: 0, daily: <DailyKm>[]),
          viewerCode: 'R-0042',
        ),
      ];
    }
    final response = await _client.get(_uri('/api/challenges'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '挑战列表加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((m) => ChallengeItem.fromJson(m.cast<String, dynamic>()))
        .toList();
  }

  /// POST /api/challenges —— 发起挑战；opponentCode 为空表示公开挑战。
  Future<ChallengeItem> createChallenge({
    required String title,
    double dailyTargetKm = 3,
    int days = 7,
    String opponentCode = '',
  }) async {
    if (_config.mockMode) {
      return ChallengeItem(
        id: 'c-mock-new', title: title, status: 'PENDING',
        dailyTargetKm: dailyTargetKm, days: days,
        startOn: '2026-12-07', endOn: '2026-12-13',
        creator: ChallengeParty(userCode: 'R-0001', daysMet: 0, km: 0, daily: const <DailyKm>[]),
        viewerCode: 'R-0001',
      );
    }
    final response = await _client.post(
      _uri('/api/challenges'), headers: _headers,
      body: jsonEncode(<String, dynamic>{
        'title': title, 'daily_target_km': dailyTargetKm,
        'days': days, 'opponent_code': opponentCode,
      }),
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '发起挑战失败');
    return ChallengeItem.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// POST /api/challenges/{id}/accept —— 接受挑战。
  Future<ChallengeItem> acceptChallenge(String id) async {
    if (_config.mockMode) {
      return ChallengeItem(
        id: id, title: '本周 3km × 7 天', status: 'ACTIVE',
        dailyTargetKm: 3, days: 7, startOn: '2026-12-07', endOn: '2026-12-13',
        creator: ChallengeParty(userCode: 'R-0001', daysMet: 0, km: 0, daily: const <DailyKm>[]),
        opponent: ChallengeParty(userCode: 'R-0042', daysMet: 0, km: 0, daily: const <DailyKm>[]),
        viewerCode: 'R-0042',
      );
    }
    final response = await _client.post(
      _uri('/api/challenges/$id/accept'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '接受挑战失败');
    return ChallengeItem.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// POST /api/challenges/{id}/settle —— 结束后结算，重复调用幂等。
  Future<ChallengeItem> settleChallenge(String id) async {
    if (_config.mockMode) {
      return ChallengeItem(
        id: id, title: '本周 3km × 7 天', status: 'SETTLED',
        dailyTargetKm: 3, days: 7, startOn: '2026-11-30', endOn: '2026-12-06',
        creator: ChallengeParty(userCode: 'R-0001', daysMet: 7, km: 22.4, daily: const <DailyKm>[], result: 'WIN', points: 100),
        opponent: ChallengeParty(userCode: 'R-0042', daysMet: 3, km: 6.0, daily: const <DailyKm>[], result: 'LOSE', points: 20),
        viewerCode: 'R-0001',
      );
    }
    final response = await _client.post(
      _uri('/api/challenges/$id/settle'), headers: _headers,
    ).timeout(const Duration(seconds: 20));
    _check(response, fallback: '挑战结算失败');
    return ChallengeItem.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// GET /api/events —— 当前城市已发布赛事。
  Future<List<EventItem>> listEvents() async {
    if (_config.mockMode) {
      return const <EventItem>[
        EventItem(
          id: 'e-mock-1', name: '城市周末夜跑', type: 'COMMUNITY',
          description: '完成 5km 有效跑步即可参与排名', rewardPool: 500,
          startsAt: '2026-12-12T18:00:00+08:00', endsAt: '2026-12-12T22:00:00+08:00',
          registered: false, subtitle: '跑出城市节奏', titleSponsor: '圈途冠名',
          participationMode: 'MANUAL', minLevel: 1, maxParticipants: 200,
          tags: <String>['夜跑', '城市'],
          detail: <String, dynamic>{'intro': '完成有效跑步后按里程排名'},
          sponsors: <Map<String, dynamic>>[
            <String, dynamic>{'name': '圈途', 'url': 'https://loopway.net'},
          ],
          reward: <String, dynamic>{'participation': 20, 'rank1': 100},
          rules: <String, dynamic>{'distance_km': 5, 'period': 'DAILY'},
        ),
      ];
    }
    final response = await _client.get(_uri('/api/events'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '赛事加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((m) => EventItem.fromJson(m.cast<String, dynamic>()))
        .toList();
  }

  /// GET /api/events/{id} —— 赛事详情。
  Future<EventItem> getEvent(String id) async {
    if (_config.mockMode) {
      final items = await listEvents();
      return items.firstWhere((e) => e.id == id, orElse: () => items.first);
    }
    final response = await _client.get(_uri('/api/events/$id'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '赛事详情加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return EventItem.fromJson(body);
  }

  /// GET /api/zones —— V2 目标区争夺窗口与阵营排名。
  Future<List<ZoneItem>> listZones() async {
    if (_config.mockMode) {
      return const <ZoneItem>[
        ZoneItem(
          id: 'zone-mock-1', cityId: 'chengdu', name: '锦江守护区',
          windowStart: '2026-12-07T08:00:00+08:00',
          windowEnd: '2026-12-07T22:00:00+08:00',
          status: 'ACTIVE', basePoints: 20, rankBonus: 80, perUserCap: 300,
          scores: <ZoneFactionScore>[
            ZoneFactionScore(factionId: 'f1', name: '晨曦', score: 12.4, rank: 1),
            ZoneFactionScore(factionId: 'f2', name: '追风', score: 8.1, rank: 2),
          ],
          myScore: 3.2, myRank: 1, contributorCount: 24,
        ),
      ];
    }
    final response = await _client.get(_uri('/api/zones'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '目标区加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((m) => ZoneItem.fromJson(m.cast<String, dynamic>()))
        .toList();
  }

  /// GET /api/me/runs —— 本人最近有效轨迹，供接力守护选择。
  Future<List<MyRunItem>> listMyRuns() async {
    if (_config.mockMode) {
      return const <MyRunItem>[
        MyRunItem(
          id: 'run-mock-1', distanceM: 4200,
          startedAt: '2026-12-07T08:10:00+08:00',
          endedAt: '2026-12-07T08:22:00+08:00', cityId: 'chengdu',
        ),
      ];
    }
    final response = await _client.get(_uri('/api/me/runs'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '轨迹列表加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((m) => MyRunItem.fromJson(m.cast<String, dynamic>()))
        .toList();
  }

  /// GET /api/seasons —— P25 城市赛季、目标模板与本人进度。
  Future<List<Season>> listSeasons() async {
    if (_config.mockMode) {
      return const <Season>[
        Season(
          id: 'season-mock', cityId: 'chengdu', code: 'S2026-12-CD', name: '成都 · 十二月环城季',
          intro: '本月与同城跑者一起完成三档目标，解锁限定铭牌与奖励。', coverUrl: '',
          startsAt: '2026-12-01', endsAt: '2026-12-31', status: 'ACTIVE',
          goals: <SeasonGoal>[
            SeasonGoal(id: '', templateId: 't1', code: 'DISTANCE_30', type: 'DISTANCE', target: 30, progress: 0, points: 200, badgeCode: 'SEASON_RUNNER', badgeName: '月度跑者', status: '', joined: false),
            SeasonGoal(id: 'g1', templateId: 't2', code: 'LANDS_3', type: 'LANDS', target: 3, progress: 2, points: 300, badgeCode: 'SEASON_KEEPER', badgeName: '月度守望', status: 'ACTIVE', joined: true),
          ],
          myGoals: <SeasonGoal>[
            SeasonGoal(id: 'g1', templateId: 't2', code: 'LANDS_3', type: 'LANDS', target: 3, progress: 2, points: 300, badgeCode: 'SEASON_KEEPER', badgeName: '月度守望', status: 'ACTIVE', joined: true),
          ],
        ),
      ];
    }
    final response = await _client.get(_uri('/api/seasons'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '赛季加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final raw = body['items'] as List? ?? const <dynamic>[];
    return raw.whereType<Map>().map((m) => Season.fromJson(m.cast<String, dynamic>())).toList();
  }

  /// POST /api/seasons/{id}/join —— 加入本赛季全部目标。
  Future<void> joinSeason(String seasonId) async {
    if (_config.mockMode) return;
    final response = await _client.post(
      _uri('/api/seasons/$seasonId/join'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '加入赛季失败');
  }

  /// POST /api/seasons/goals/{id}/claim —— 幂等领取赛季奖励。
  Future<Map<String, dynamic>> claimSeasonGoal(String goalId) async {
    if (_config.mockMode) {
      return <String, dynamic>{'status': 'SETTLED', 'awarded_points': 300, 'badge_code': 'SEASON_KEEPER'};
    }
    final response = await _client.post(
      _uri('/api/seasons/goals/$goalId/claim'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '领取赛季奖励失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// GET /api/me/badges —— 铭牌墙与当前等级。
  Future<Map<String, dynamic>> getMyBadges() async {
    if (_config.mockMode) {
      return <String, dynamic>{
        'level': 3,
        'level_name': '城市游侠',
        'items': <BadgeItem>[
          BadgeItem(code: 'FIRST_CLAIM', name: '初占', tier: 'BRONZE', material: '铜质 · 暖棕拉丝', iconKey: 'badge_claim', serialNo: 42, unlockedAt: '2026-12-01T08:00:00+08:00'),
          BadgeItem(code: 'STREAK_WEEK', name: '坚守一周', tier: 'SILVER', material: '银质 · 冷灰拉丝', iconKey: 'badge_streak', serialNo: 18, unlockedAt: '2026-12-06T08:00:00+08:00'),
        ],
      };
    }
    final response = await _client.get(_uri('/api/me/badges'), headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '铭牌加载失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// P26：站内消息中心。mock 态提供种子，保证无后端时 UI 可预览。
  List<AppMessage> _mockMessages() => <AppMessage>[
        AppMessage(
          id: 'M-0001', type: 'TERRITORY_LOST', channel: 'INBOX', priority: 1,
          title: '领地保护到期', body: '你的一块领地保护期已结束，现已开放重新圈地。',
          payload: <String, dynamic>{'route': 'territory'}, read: false,
          createdAt: '2026-12-07T12:30:00+08:00',
        ),
        AppMessage(
          id: 'M-0002', type: 'SEASON_REWARD', channel: 'INBOX', priority: 1,
          title: '赛季目标达成', body: '恭喜达成赛季目标！获得 200 积分，限定铭牌已解锁。',
          payload: <String, dynamic>{'route': 'goals'}, read: false,
          createdAt: '2026-12-06T19:12:00+08:00',
        ),
        AppMessage(
          id: 'M-0003', type: 'SYSTEM', channel: 'SYSTEM', priority: 0,
          title: '欢迎来到圈途', body: '用真实轨迹圈出你的城市领地，守护它、和队友一起争夺目标区。',
          payload: <String, dynamic>{}, read: true,
          createdAt: '2026-12-01T09:00:00+08:00',
        ),
      ];

  Future<MessagePage> listMessages({
    String? cursor,
    int limit = 20,
    bool unreadOnly = false,
    String? type,
  }) async {
    if (_config.mockMode) {
      final all = _mockMessages();
      var items = unreadOnly ? all.where((m) => !m.read).toList() : all;
      if (type != null && type.isNotEmpty) {
        items = items.where((m) => m.type == type).toList();
      }
      return MessagePage(
        items: items.take(limit).toList(), nextCursor: '',
        unreadCount: all.where((m) => !m.read).length,
      );
    }
    final query = <String, String>{
      'limit': '$limit',
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      if (unreadOnly) 'unread_only': '1',
      if (type != null && type.isNotEmpty) 'type': type,
    };
    final uri = _uri('/api/messages').replace(queryParameters: query);
    final response = await _client.get(uri, headers: _headers).timeout(
          const Duration(seconds: 15),
        );
    _check(response, fallback: '消息加载失败');
    return MessagePage.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<int> messageUnreadCount() async {
    if (_config.mockMode) {
      return _mockMessages().where((m) => !m.read).length;
    }
    final response = await _client
        .get(_uri('/api/messages/unread-count'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '未读计数失败');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['count'] as num?)?.toInt() ?? 0;
  }

  Future<int> markMessageRead(String id) async {
    if (_config.mockMode) return 1;
    final response = await _client.post(
      _uri('/api/messages/$id/read'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '标记已读失败');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['updated'] as num?)?.toInt() ?? 0;
  }

  Future<int> markAllMessagesRead() async {
    if (_config.mockMode) return 2;
    final response = await _client.post(
      _uri('/api/messages/read-all'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '全部已读失败');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['updated'] as num?)?.toInt() ?? 0;
  }

  Future<void> deleteMessage(String id) async {
    if (_config.mockMode) return;
    final response = await _client.delete(
      _uri('/api/messages/$id'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '删除消息失败');
  }

  /// 注册离线推送令牌（服务商未申请时也可安全调用，服务端按 NOOP 处理）。
  Future<String> registerPushToken({
    required String provider,
    required String platform,
    required String token,
    String deviceId = '',
  }) async {
    if (_config.mockMode) return 'mock-token';
    final response = await _client.post(
      _uri('/api/me/push-token'),
      headers: _headers,
      body: jsonEncode(<String, dynamic>{
        'provider': provider, 'platform': platform,
        'token': token, 'device_id': deviceId,
      }),
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '推送令牌登记失败');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return data['id'] as String? ?? '';
  }

  Future<void> unregisterPushToken(String id) async {
    if (_config.mockMode) return;
    final response = await _client.delete(
      _uri('/api/me/push-token/$id'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '解绑设备失败');
  }

  Future<List<Map<String, dynamic>>> listPushTokens() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/me/push-tokens'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '设备列表失败');
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['items'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// GET /api/me/avatar/upload-token —— V2 上传凭证与限制。
  Future<Map<String, dynamic>> avatarUploadToken() async {
    if (_config.mockMode) {
      return <String, dynamic>{
        'upload_path': '/api/me/avatar/upload',
        'max_bytes': 2097152,
        'types': <String>['image/jpeg', 'image/png'],
      };
    }
    final response = await _client
        .get(_uri('/api/me/avatar/upload-token'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '上传凭证获取失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// POST /api/me/avatar/upload —— multipart 上传，服务端只入审核队列。
  Future<Map<String, dynamic>> uploadAvatar(String filePath, {String label = '我的形象'}) async {
    if (_config.mockMode) {
      return <String, dynamic>{'id': 'avatar-mock', 'status': 'PENDING', 'asset_url': ''};
    }
    final request = http.MultipartRequest('POST', _uri('/api/me/avatar/upload'));
    request.headers.addAll(<String, String>{
      'Accept': 'application/json',
      if (_config.authToken.isNotEmpty) 'Authorization': 'Bearer ${_config.authToken}',
    });
    request.fields['label'] = label;
    request.files.add(await http.MultipartFile.fromPath('file', filePath));
    final streamed = await request.send().timeout(const Duration(seconds: 30));
    final response = await http.Response.fromStream(streamed);
    _check(response, fallback: '形象上传失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// 上传裁剪后的头像 PNG（来自 App 内裁剪页）。
  Future<Map<String, dynamic>> uploadAvatarBytes(Uint8List bytes, {String label = '我的形象'}) async {
    if (_config.mockMode) {
      return <String, dynamic>{'id': 'avatar-mock', 'status': 'PENDING', 'asset_url': ''};
    }
    final request = http.MultipartRequest('POST', _uri('/api/me/avatar/upload'));
    request.headers.addAll(<String, String>{
      'Accept': 'application/json',
      if (_config.authToken.isNotEmpty) 'Authorization': 'Bearer ${_config.authToken}',
    });
    request.fields['label'] = label;
    request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: 'avatar.png'));
    final streamed = await request.send().timeout(const Duration(seconds: 30));
    final response = await http.Response.fromStream(streamed);
    _check(response, fallback: '形象上传失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// GET /api/supply/photo-upload-token —— P23 照片上传约束。
  Future<Map<String, dynamic>> supplyPhotoUploadToken() async {
    if (_config.mockMode) {
      return <String, dynamic>{
        'upload_path': '/api/supply/photos',
        'max_bytes': 2097152,
        'types': <String>['image/jpeg', 'image/png'],
      };
    }
    final response = await _client
        .get(_uri('/api/supply/photo-upload-token'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '照片上传凭证获取失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// POST /api/supply/photos —— 高风险补给品类需照片 + 人工复核。
  Future<Map<String, dynamic>> uploadSupplyPhoto({
    required String filePath,
    required String categoryCode,
    required String runId,
    required double lng,
    required double lat,
    required double accuracyM,
  }) async {
    if (_config.mockMode) {
      return <String, dynamic>{
        'id': 'supply-photo-mock',
        'spot_id': 'spot-mock',
        'status': 'PENDING',
        'points_delta': 0,
        'message': '照片已提交（演示模式）',
      };
    }
    final request = http.MultipartRequest('POST', _uri('/api/supply/photos'));
    request.headers.addAll(<String, String>{
      'Accept': 'application/json',
      if (_config.authToken.isNotEmpty) 'Authorization': 'Bearer ${_config.authToken}',
    });
    request.fields.addAll(<String, String>{
      'category_code': categoryCode,
      'run_id': runId,
      'lng': lng.toStringAsFixed(6),
      'lat': lat.toStringAsFixed(6),
      'accuracy_m': accuracyM.toStringAsFixed(2),
    });
    request.files.add(await http.MultipartFile.fromPath('file', filePath));
    final streamed = await request.send().timeout(const Duration(seconds: 30));
    final response = await http.Response.fromStream(streamed);
    _check(response, fallback: '补给照片上传失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// GET /api/me/avatar-risk —— P24 机器扫描状态与人工复审提示。
  Future<Map<String, dynamic>> getMyAvatarRisk() async {
    if (_config.mockMode) {
      return <String, dynamic>{'has_upload': false, 'note': '演示模式：上传形象需人工审核后启用。'};
    }
    final response = await _client
        .get(_uri('/api/me/avatar-risk'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '形象扫描状态获取失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// POST /api/territories/{id}/relay —— 队友接力守护，归属不变。
  Future<RelayResult> relayGuard(String territoryId, String runId) async {
    if (_config.mockMode) {
      return RelayResult(
        territoryId: territoryId, accepted: true, seq: 1,
        requiredKm: 3, actualKm: 4.2, pointsDelta: 30,
      );
    }
    final response = await _client.post(
      _uri('/api/territories/$territoryId/relay'),
      headers: _headers,
      body: jsonEncode(<String, String>{'run_id': runId}),
    ).timeout(const Duration(seconds: 20));
    _check(response, fallback: '接力守护失败');
    return RelayResult.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// POST /api/events/{id}/register —— 赛事报名（幂等）。
  Future<void> registerEvent(String id) async {
    if (_config.mockMode) return;
    final response = await _client.post(
      _uri('/api/events/$id/register'), headers: _headers,
    ).timeout(const Duration(seconds: 15));
    _check(response, fallback: '赛事报名失败');
  }

  static List<Territory> _mockTerritories() {
    return <Territory>[
      Territory(
        id: 't-mock-chengdu-1',
        geom: <String, dynamic>{
          'type': 'Polygon',
          'coordinates': <dynamic>[
            <dynamic>[
              <dynamic>[104.045, 30.665],
              <dynamic>[104.072, 30.662],
              <dynamic>[104.078, 30.683],
              <dynamic>[104.052, 30.690],
              <dynamic>[104.045, 30.665],
            ],
          ],
        },
        status: 'PROTECTED',
        version: 3,
        areaM2: 182000,
        ownerCode: 'R-0001',
        badgeTier: 'SILVER',
        protectedUntil: '2026-12-08T10:00:00Z',
      ),
      Territory(
        id: 't-mock-chengdu-2',
        geom: <String, dynamic>{
          'type': 'Polygon',
          'coordinates': <dynamic>[
            <dynamic>[
              <dynamic>[104.095, 30.645],
              <dynamic>[104.122, 30.650],
              <dynamic>[104.118, 30.668],
              <dynamic>[104.090, 30.664],
              <dynamic>[104.095, 30.645],
            ],
          ],
        },
        status: 'OPEN',
        version: 1,
        areaM2: 96000,
        ownerCode: 'R-0042',
        badgeTier: 'NONE',
      ),
    ];
  }

  /// GET /api/cities —— 已开通城市列表（定位失败时手动选择用）。
  /// 只返回 ACTIVE 且配置了中心点的城市；中心点用于移动地图视野。
  Future<List<OpenCity>> openCities() async {
    if (_config.mockMode) {
      return const <OpenCity>[
        OpenCity(id: 'chengdu', name: '成都', province: '四川', status: 'ACTIVE', lng: 104.0675, lat: 30.6570),
        OpenCity(id: 'chaozhou', name: '潮州', province: '广东', status: 'ACTIVE', lng: 116.6209, lat: 23.6616),
      ];
    }
    final response = await _client
        .get(_uri('/api/cities'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _check(response, fallback: '城市列表加载失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final raw = body['items'] as List<dynamic>? ?? const <dynamic>[];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(OpenCity.fromJson)
        .where((c) => c.isSelectable)
        .toList();
  }

  /// GET /api/cities/near?lng=&lat= —— 按坐标反查最近城市 + 开通状态。
  /// 204（无城市/坐标非法）时返回 null，调用方回退"当前位置"。
  Future<CityLookup?> nearestCity(double lng, double lat) async {
    if (_config.mockMode) return null;
    final response = await _client
        .get(_uri('/api/cities/near?lng=$lng&lat=$lat'), headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 204) return null;
    _check(response, fallback: '城市反查失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return CityLookup.fromJson(body);
  }

  /// P49：生成领地分享海报，返回可直接访问的完整图片 URL。
  /// distanceM 由 App 传入（territories 表无 origin_run_id），面积/几何/城市由服务端取。
  Future<String?> createSharePoster(String territoryId, {double distanceM = 0}) async {
    if (_config.mockMode) return null;
    try {
      final body = <String, dynamic>{'distance_m': distanceM};
      final response = await _client
          .post(_uri('/api/territories/$territoryId/share-poster'),
              headers: _headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 25));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final url = decoded['url'] as String? ?? '';
      if (url.isEmpty) return null;
      return url.startsWith('http') ? url : '${_config.baseUrl}$url';
    } catch (_) {
      return null;
    }
  }

  /// P49：拉取客户端开关（定位兜底时效、海报开关等），后端可配。
  Future<Map<String, dynamic>> fetchAppConfig() async {
    if (_config.mockMode) return <String, dynamic>{};
    try {
      final response = await _client
          .get(_uri('/api/app-config'), headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (response.statusCode < 200 || response.statusCode >= 300) return <String, dynamic>{};
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return (decoded['config'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// G1：领地每日积分产出 —— GET /api/me/territory-yield。
  Future<Map<String, dynamic>> getMyTerritoryYield({String? date}) async {
    if (_config.mockMode) {
      return <String, dynamic>{'points': 0, 'territories': 0, 'items': <dynamic>[], 'trend': <dynamic>[]};
    }
    try {
      final uri = _uri('/api/me/territory-yield');
      if (date != null && date.isNotEmpty) {
        uri.queryParameters['date'] = date;
      }
      final response = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
      _check(response, fallback: '领地产出加载失败');
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return <String, dynamic>{'points': 0, 'territories': 0, 'items': <dynamic>[], 'trend': <dynamic>[]};
    }
  }

  /// T3：我的页成就数据 —— GET /api/me/stats?period=week|month|year。
  /// 服务端返回 current/previous 两组聚合，环比由客户端计算。
  Future<Map<String, dynamic>> getMyStats(String period) async {
    if (_config.mockMode) {
      return <String, dynamic>{
        'period': period,
        'current': <String, dynamic>{
          'distance_m': 12400, 'valid_runs': 6, 'territories': 2,
          'area_m2': 18500, 'points_earned': 860,
        },
        'previous': <String, dynamic>{
          'distance_m': 10100, 'valid_runs': 5, 'territories': 1,
          'area_m2': 12000, 'points_earned': 640,
        },
      };
    }
    try {
      final uri = _uri('/api/me/stats')..queryParameters['period'] = period;
      final response = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
      _check(response, fallback: '成就数据加载失败');
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return <String, dynamic>{
        'period': period,
        'current': <String, dynamic>{},
        'previous': <String, dynamic>{},
      };
    }
  }

  /// G1：单块领地产出明细 —— GET /api/territories/{id}/yield。
  Future<Map<String, dynamic>> getTerritoryYield(String territoryId, {int days = 7}) async {
    if (_config.mockMode) return <String, dynamic>{'items': <dynamic>[]};
    try {
      final uri = _uri('/api/territories/$territoryId/yield')
        ..queryParameters['days'] = '$days';
      final response = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
      _check(response, fallback: '领地产出明细加载失败');
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      // 降级返回带 load_failed 标记，避免调用方把"加载失败"误判为"预估为0"。
      return <String, dynamic>{
        'items': <dynamic>[], 'est_today': 0, 'est_full': 0, 'load_failed': true,
      };
    }
  }

  /// P49 定位兜底 L2：GET /api/cities/from-ip —— 按请求 IP 推测城市（仅展示）。
  /// 不写账号、不用于占领判定。未开通/查不到时 found=false。
  Future<IpCity?> cityFromIP() async {
    if (_config.mockMode) return null;
    try {
      final response = await _client
          .get(_uri('/api/cities/from-ip'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return IpCity.fromJson(body);
    } catch (_) {
      return null;
    }
  }

  void _check(http.Response response, {required String fallback}) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    String code = 'HTTP_${response.statusCode}';
    String message = fallback;
    String? traceId;
    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      code = body['code'] as String? ?? code;
      message = body['message'] as String? ?? message;
      traceId = body['trace_id'] as String?;
    } catch (_) {
      // 非 JSON 错误体，沿用默认文案。
    }
    final retryAfter = int.tryParse(response.headers['retry-after'] ?? '');
    throw ApiException(
      code,
      message,
      statusCode: response.statusCode,
      traceId: traceId,
      retryAfterSeconds: retryAfter,
    );
  }

  // ---- 签到 / 道具背包 / 积分商城 ----
  Future<Map<String, dynamic>> getCheckinStatus() async {
    if (_config.mockMode) {
      return <String, dynamic>{
        'today_checked': false, 'streak_days': 0, 'month_full': false,
        'makeup_card_qty': 1, 'makeup_used_month': 0, 'makeup_limit_month': 4,
        'makeup_window_days': 7, 'can_makeup': false,
        'makeup_dates': <String>[], 'calendar': <dynamic>[],
        'next_milestone': <String, dynamic>{'days_to_7': 7, 'days_to_15': 15},
      };
    }
    final response = await _client
        .get(_uri('/api/checkin/status'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取签到状态失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> doCheckin() async {
    if (_config.mockMode) return <String, dynamic>{'ok': true, 'streak_days': 1};
    final response = await _client
        .post(_uri('/api/checkin'), headers: _headers, body: '{}')
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '签到失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> makeupCheckin(String date) async {
    if (_config.mockMode) return <String, dynamic>{'ok': true};
    final response = await _client
        .post(_uri('/api/checkin/makeup'), headers: _headers,
              body: jsonEncode(<String, dynamic>{'date': date}))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '补签失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> listMyItems() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/items'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取背包失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listShopItems() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/shop/items'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取商品失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<Map<String, dynamic>> exchangeItem(String itemId, {String? addressId}) async {
    if (_config.mockMode) return <String, dynamic>{'ok': true};
    final requestId = 'ex-${DateTime.now().microsecondsSinceEpoch}';
    final response = await _client
        .post(_uri('/api/shop/exchange'), headers: _headers,
              body: jsonEncode(<String, dynamic>{
                'item_id': itemId,
                'request_id': requestId,
                if (addressId != null) 'address_id': addressId,
              }))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '兑换失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> listMyOrders() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/shop/orders'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取兑换记录失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> cancelOrder(String id) async {
    if (_config.mockMode) return;
    final response = await _client
        .post(_uri('/api/shop/orders/$id/cancel'), headers: _headers, body: '{}')
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '取消订单失败');
  }

  // ---- P7-C 默认收货地址与实物奖励履约 ----
  Future<List<Map<String, dynamic>>> listMyAddresses() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/me/addresses'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取地址失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> createAddress(Map<String, dynamic> body) async {
    if (_config.mockMode) return;
    final response = await _client
        .post(_uri('/api/me/addresses'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '保存地址失败');
  }

  Future<void> updateAddress(String id, Map<String, dynamic> body) async {
    if (_config.mockMode) return;
    final response = await _client
        .put(_uri('/api/me/addresses/$id'), headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '修改地址失败');
  }

  Future<void> setDefaultAddress(String id) async {
    if (_config.mockMode) return;
    final response = await _client
        .put(_uri('/api/me/addresses/$id/default'), headers: _headers, body: jsonEncode(<String, dynamic>{}))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '设置默认地址失败');
  }

  Future<void> deleteAddress(String id) async {
    if (_config.mockMode) return;
    final response = await _client
        .delete(_uri('/api/me/addresses/$id'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '删除地址失败');
  }

  Future<List<Map<String, dynamic>>> listMyRewards() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/me/rewards'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取奖励失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> claimReward(String rewardId, String addressId) async {
    if (_config.mockMode) return;
    final response = await _client
        .post(_uri('/api/me/rewards/$rewardId/claim'), headers: _headers,
              body: jsonEncode(<String, dynamic>{'address_id': addressId}))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '领取奖励失败');
  }

  // ---------- F4 阵营玩法 ----------

  /// GET /api/factions/config —— 全部展示数值来自服务端，前端零硬编码。
  Future<Map<String, dynamic>> getFactionConfig() async {
    if (_config.mockMode) return <String, dynamic>{};
    final response = await _client
        .get(_uri('/api/factions/config'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    _check(response, fallback: '读取阵营配置失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return Map<String, dynamic>.from(body['config'] as Map? ?? <String, dynamic>{});
  }

  /// GET /api/factions/{id}/dashboard?period=week|total
  Future<Map<String, dynamic>> getFactionDashboard(String factionId, {String period = 'week'}) async {
    if (_config.mockMode) return <String, dynamic>{'board': <dynamic>[]};
    final response = await _client
        .get(_uri('/api/factions/$factionId/dashboard?period=$period'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取阵营看板失败');
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// GET /api/faction-matches —— 约赛列表。
  Future<List<Map<String, dynamic>>> listMatches() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/faction-matches'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取约赛列表失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List? ?? <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// POST /api/faction-matches —— 发起约赛（奖励包从后台商品库选）。
  Future<void> createMatch(Map<String, dynamic> payload) async {
    if (_config.mockMode) return;
    final response = await _client
        .post(_uri('/api/faction-matches'), headers: _headers, body: jsonEncode(payload))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '发起约赛失败');
  }

  /// GET /api/factions/{id}/chat?cursor=... —— 聊天消息（游标分页）。
  Future<List<Map<String, dynamic>>> listChat(String factionId, {String? cursor}) async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final uri = cursor == null
        ? _uri('/api/factions/$factionId/chat')
        : _uri('/api/factions/$factionId/chat?cursor=$cursor');
    final response = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取聊天失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List? ?? <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// POST /api/factions/{id}/chat —— 发聊天消息。
  Future<void> sendChat(String factionId, String content) async {
    if (_config.mockMode) return;
    final response = await _client
        .post(_uri('/api/factions/$factionId/chat'), headers: _headers,
              body: jsonEncode(<String, dynamic>{'content': content}))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '发送消息失败');
  }

  /// POST /api/factions/transfer —— 转移阵营。
  Future<void> transferFaction(String toFactionId) async {
    if (_config.mockMode) return;
    final response = await _client
        .post(_uri('/api/factions/transfer'), headers: _headers,
              body: jsonEncode(<String, dynamic>{'to_faction_id': toFactionId}))
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '转移阵营失败');
  }

  /// GET /api/me/faction-distributions —— 我的周分配记录。
  Future<List<Map<String, dynamic>>> listMyDistributions() async {
    if (_config.mockMode) return const <Map<String, dynamic>>[];
    final response = await _client
        .get(_uri('/api/me/faction-distributions'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    _check(response, fallback: '读取分配记录失败');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return (body['items'] as List? ?? <dynamic>[])
        .map((dynamic e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  void dispose() => _client.close();
}

/// 已开通城市：定位失败时供用户手动选择，中心点用于移动地图视野。
class OpenCity {
  const OpenCity({
    required this.id,
    required this.name,
    required this.province,
    required this.status,
    required this.lng,
    required this.lat,
    this.serviceKm = 50,
  });

  final String id;
  final String name;
  final String province;
  final String status;
  final double? lng;
  final double? lat;
  final double serviceKm;

  bool get isSelectable => status == 'ACTIVE' && lng != null && lat != null;

  String get displayName => province.isEmpty ? name : '$province · $name';

  factory OpenCity.fromJson(Map<String, dynamic> json) {
    return OpenCity(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      province: json['province'] as String? ?? '',
      status: json['status'] as String? ?? '',
      lng: (json['center_lng'] as num?)?.toDouble(),
      lat: (json['center_lat'] as num?)?.toDouble(),
      serviceKm: (json['service_radius_km'] as num?)?.toDouble() ?? 50,
    );
  }
}

/// 城市反查结果：包含名字与是否开通，供 App 决定"可占领"/"暂未开通"。
class CityLookup {
  const CityLookup({
    required this.id,
    required this.name,
    required this.province,
    required this.status,
    required this.active,
    required this.inRange,
    required this.distanceKm,
  });

  final String id;
  final String name;
  final String province;
  final String status;
  final bool active;
  final bool inRange;
  final double distanceKm;

  /// 只有在服务半径内且状态为 ACTIVE 的城市才允许圈地。
  bool get isOpen => active && inRange;

  factory CityLookup.fromJson(Map<String, dynamic> json) {
    return CityLookup(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      province: json['province'] as String? ?? '',
      status: json['status'] as String? ?? '',
      active: json['active'] as bool? ?? false,
      inRange: json['in_range'] as bool? ?? false,
      distanceKm: (json['distance_km'] as num?)?.toDouble() ?? 9999,
    );
  }
}

/// P49 定位兜底 L2：IP 推测城市（仅展示，不写账号、不判占领）。
class IpCity {
  const IpCity({
    required this.found,
    required this.open,
    this.name = '',
    this.label = '',
    this.province = '',
    this.cityId = '',
    this.confidence = '',
  });

  final bool found;
  final bool open;
  final String name;
  final String label;
  final String province;
  final String cityId;
  final String confidence;

  factory IpCity.fromJson(Map<String, dynamic> json) {
    return IpCity(
      found: json['found'] as bool? ?? false,
      open: json['open'] as bool? ?? false,
      name: json['name'] as String? ?? '',
      label: json['label'] as String? ?? '',
      province: json['province'] as String? ?? '',
      cityId: json['city_id'] as String? ?? '',
      confidence: json['confidence'] as String? ?? '',
    );
  }
}

/// 供 UI 展示的 mock 请求预览（JSON 字符串）。
String prettyJson(Map<String, dynamic> data) =>
    const JsonEncoder.withIndent('  ').convert(data);
