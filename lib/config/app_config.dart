import 'package:flutter/foundation.dart' show ValueNotifier;

/// 客户端配置。
///
/// 数值默认值镜像 `loopway-contract/config-keys.md` 的 P0 键：
///  - track.sample.interval_s = 2
///  - track.sample.distance_m = 5
///  - track.upload.batch_s = 30
///  - track.clean.accuracy_max_m = 30
///  - track.clean.speed_max_kmh = 20
///  - track.close.gap_max_m = 20
///  - track.close.adaptive_factor = 2.0（P0 几何原型新增；实际判定在服务端）
///
/// 按契约约定，这些值运行时以服务端 config 表为准；MVP 阶段通过
/// `--dart-define` 注入，P2 联调时改为启动时拉取并缓存。客户端不自行判定
/// 圈地是否成功，只做清洗与上传。
class AppConfig {
  AppConfig({
    required this.baseUrl,
    required this.mockMode,
    required this.sampleIntervalSeconds,
    required this.sampleDistanceMeters,
    required this.uploadBatchSeconds,
    required this.accuracyMaxMeters,
    required this.speedMaxKmh,
    required this.closeGapMaxMeters,
    required this.authToken,
    this.wsUrlOverride,
    this.baiduMapEnabled = false,
    this.baiduIosAk = '',
    this.mapStyleId = '',
    this.mapStyleAsset = '',
    this.map3dEnabled = false,
    List<double>? liveBbox,
    String? cityName,
  })  : liveBbox = liveBbox ?? defaultBbox,
        cityName = cityName ?? defaultCityName;

  /// 定位结果通知。定位在首帧后异步完成，UI 监听此值刷新城市名/地图视野。
  final ValueNotifier<int> locationRevision = ValueNotifier<int>(0);

  /// 个人资料变更通知（昵称/形象）。改昵称后领地铭牌需按新昵称重载。
  final ValueNotifier<int> profileRevision = ValueNotifier<int>(0);

  /// 登录态变更通知（登录/刷新成功/退出/强制失效）。
  /// HomeShell 监听后重建，确保 token 失效时能立刻回到登录页。
  final ValueNotifier<int> authRevision = ValueNotifier<int>(0);

  void markAuthChanged() => authRevision.value++;

  /// 当前定位坐标（由首个真实定位写入；未定位成功时为 null）。
  double? currentLng;
  double? currentLat;

  /// 定位状态：idle / locating / ready / unavailable / failed。
  /// unavailable 表示定位成功但当前城市未开通；failed 表示拿不到坐标。
  String locationStatus = 'idle';

  /// 定位失败原因（ready 时为空）。
  String? locationError;

  /// 定位诊断明细：服务开关、权限状态、缓存坐标、失败原因。
  /// 供首页城市标签点击后的诊断弹窗展示，便于 MIUI 等定制 ROM 自助排查。
  String? locationDiagnostic;

  /// 当前城市是否允许占领。未定位/未开通一律 false，避免误圈地。
  bool cityOpen = false;

  /// 当前城市状态：ACTIVE / DISABLED / PAUSED / ''。
  String cityStatus = '';

  /// 是否手动选择的城市（非实时定位）。UI 必须明确标注，避免误认为真实定位。
  bool manualCity = false;

  /// 定位失败时手动选择已开通城市：切换地图视野与城市状态，允许进入体验。
  /// 占领仍由服务端按实际跑步轨迹判定，此处只解决"定位不到就没法用"的问题。
  void applyManualCity(
    String name,
    double lng,
    double lat, {
    String province = '',
  }) {
    const halfSpan = 0.011; // 约 1.2km，与真实定位生成的 bbox 一致
    liveBbox = <double>[
      lng - halfSpan,
      lat - halfSpan,
      lng + halfSpan,
      lat + halfSpan,
    ];
    final region = province.isEmpty ? name : '$province · $name';
    cityName = '$region · 手动';
    currentLng = lng;
    currentLat = lat;
    cityOpen = true;
    cityStatus = 'ACTIVE';
    manualCity = true;
    locationStatus = 'manual';
    locationError = null;
    locationDiagnostic = '已手动选择 $region（非实时定位）；占领仍以实际跑步轨迹为准';
    locationRevision.value++;
  }

  /// 首帧后定位成功时原地更新，避免 copyWith 生成新对象导致各页持有旧引用。
  void applyLocation(
    List<double> bbox,
    String name,
    double lng,
    double lat, {
    bool cityOpen = false,
    String cityStatus = '',
  }) {
    liveBbox = bbox;
    cityName = name;
    currentLng = lng;
    currentLat = lat;
    this.cityOpen = cityOpen;
    this.cityStatus = cityStatus;
    // 坐标占位时仍是 ready；城市未开通由 _resolveCityName 改为 unavailable。
    locationStatus = 'ready';
    locationError = null;
    locationDiagnostic = null;
    manualCity = false;
    locationRevision.value++;
  }

  void markLocating() {
    locationStatus = 'locating';
    locationDiagnostic = null;
    cityOpen = false;
    manualCity = false;
    locationRevision.value++;
  }

  void markLocationFailed(String message, {String? diagnostic}) {
    locationStatus = 'failed';
    locationError = message;
    locationDiagnostic = diagnostic ?? message;
    cityOpen = false;
    manualCity = false;
    locationRevision.value++;
  }

  /// 定位成功但城市未开通：保留真实坐标与城市名，但禁止占领。
  void markCityUnavailable() {
    locationStatus = 'unavailable';
    locationError = null;
    cityOpen = false;
    manualCity = false;
    locationRevision.value++;
  }

  /// 接口根地址，默认本地开发服务器。生产地址：
  /// --dart-define=LOOPWAY_API_BASE=https://api.loopway.net
  final String baseUrl;

  /// mock 模式：true 时定位源与接口全部走本地模拟，方便无设备/无后端演示。
  final bool mockMode;

  final int sampleIntervalSeconds;
  final int sampleDistanceMeters;
  final int uploadBatchSeconds;
  final int accuracyMaxMeters;
  final int speedMaxKmh;
  final int closeGapMaxMeters;

  /// Bearer token；登录后运行时更新，mock 模式留空即可。
  String authToken;

  /// P2：WS 地址实例级覆盖（仅测试/特殊部署使用，正常由 wsUrl 派生）。
  final String? wsUrlOverride;

  /// 是否启用百度地图 SDK。AK 由 android/gradle.properties 的
  /// loopwayBaiduAk 提供，此处用 --dart-define=LOOPWAY_BAIDU_MAP=true 打开。
  /// 未打开时使用 CustomPainter 占位地图（无 API Key 依赖）。
  final bool baiduMapEnabled;

  /// iOS 百度地图 AK：iOS SDK 无 AndroidManifest 注入，需 Dart 侧显式 setApiKey。
  /// 通过 --dart-define=LOOPWAY_IOS_BAIDU_AK 注入，密钥不写入源码仓库。
  final String baiduIosAk;

  /// 百度个性化地图：在线样式 ID（百度开放平台发布的样式 ID）。
  /// 通过 --dart-define=LOOPWAY_MAP_STYLE_ID=xxx 注入。留空则不启用。
  final String mapStyleId;

  /// 百度个性化地图：本地样式文件在 assets 中的相对路径，如
  /// 'assets/map/loopway_clean.sty'。与 mapStyleId 二选一，本地优先。
  /// 通过 --dart-define=LOOPWAY_MAP_STYLE_ASSET=xxx 注入。留空则不启用。
  final String mapStyleAsset;

  /// T4-B：领地 3D 棱柱模型（百度 SDK BMFPrismOverlay）。
  /// 通过 --dart-define=LOOPWAY_MAP_3D=true 注入；默认 false 用 2D 多边形。
  /// 需百度地图已启用（baiduMapEnabled），非百度地图忽略此开关。
  final bool map3dEnabled;

  /// P2：WS 增量推送地址，默认由 baseUrl 派生（http→ws / https→wss）。
  /// 可用 --dart-define=LOOPWAY_WS_URL=ws://127.0.0.1:8080/ws/territory 覆盖。
  String get wsUrl {
    if (wsUrlOverride != null && wsUrlOverride!.isNotEmpty) return wsUrlOverride!;
    const override = String.fromEnvironment('LOOPWAY_WS_URL');
    if (override.isNotEmpty) return override;
    final uri = Uri.parse(baseUrl);
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    return '$scheme://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}/ws/territory';
  }

  /// 默认城市频道，与服务端 DefaultCity() 一致。
  static const defaultCity = 'chengdu';

  /// A1 领地首页默认视野（成都绕城内的演示 bbox）。
  /// 线上由定位下发，定位失败时回退到此默认值。
  static const List<double> defaultBbox = <double>[104.00, 30.60, 104.15, 30.75];

  /// 默认城市名（定位失败时回退）。
  static const String defaultCityName = '成都 · 绕城';

  /// 当前定位视野 [minLng, minLat, maxLng, maxLat]，由启动定位动态生成。
  /// 可变：首帧定位成功后原地更新，所有持有本 config 引用的页面同步生效。
  List<double> liveBbox;

  /// 当前定位城市显示名，用于顶栏。可变，原因同 liveBbox。
  String cityName;

  factory AppConfig.fromEnvironment() {
    return AppConfig(
      baseUrl: const String.fromEnvironment(
        'LOOPWAY_API_BASE',
        defaultValue: 'http://127.0.0.1:8080',
      ),
      mockMode: const bool.fromEnvironment('LOOPWAY_MOCK', defaultValue: true),
      sampleIntervalSeconds: const int.fromEnvironment(
        'LOOPWAY_SAMPLE_S',
        defaultValue: 2,
      ),
      sampleDistanceMeters: const int.fromEnvironment(
        'LOOPWAY_SAMPLE_M',
        defaultValue: 5,
      ),
      uploadBatchSeconds: const int.fromEnvironment(
        'LOOPWAY_UPLOAD_S',
        defaultValue: 30,
      ),
      accuracyMaxMeters: const int.fromEnvironment(
        'LOOPWAY_ACCURACY_MAX_M',
        defaultValue: 30,
      ),
      speedMaxKmh: const int.fromEnvironment(
        'LOOPWAY_SPEED_MAX_KMH',
        defaultValue: 20,
      ),
      closeGapMaxMeters: const int.fromEnvironment(
        'LOOPWAY_CLOSE_GAP_M',
        defaultValue: 20,
      ),
      authToken: const String.fromEnvironment(
        'LOOPWAY_TOKEN',
        defaultValue: '',
      ),
      baiduMapEnabled: const bool.fromEnvironment(
        'LOOPWAY_BAIDU_MAP',
        defaultValue: false,
      ),
      baiduIosAk: const String.fromEnvironment(
        'LOOPWAY_IOS_BAIDU_AK',
        defaultValue: '',
      ),
      mapStyleId: const String.fromEnvironment(
        'LOOPWAY_MAP_STYLE_ID',
        defaultValue: '',
      ),
      mapStyleAsset: const String.fromEnvironment(
        'LOOPWAY_MAP_STYLE_ASSET',
        defaultValue: '',
      ),
      map3dEnabled: const bool.fromEnvironment(
        'LOOPWAY_MAP_3D',
        defaultValue: false,
      ),
    );
  }

  AppConfig copyWith({
    String? baseUrl,
    bool? mockMode,
    int? sampleIntervalSeconds,
    int? sampleDistanceMeters,
    int? uploadBatchSeconds,
    List<double>? liveBbox,
    String? cityName,
    String? authToken,
  }) {
    return AppConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      mockMode: mockMode ?? this.mockMode,
      sampleIntervalSeconds: sampleIntervalSeconds ?? this.sampleIntervalSeconds,
      sampleDistanceMeters: sampleDistanceMeters ?? this.sampleDistanceMeters,
      uploadBatchSeconds: uploadBatchSeconds ?? this.uploadBatchSeconds,
      accuracyMaxMeters: accuracyMaxMeters,
      speedMaxKmh: speedMaxKmh,
      closeGapMaxMeters: closeGapMaxMeters,
      authToken: authToken ?? this.authToken,
      wsUrlOverride: wsUrlOverride,
      baiduMapEnabled: baiduMapEnabled,
      baiduIosAk: baiduIosAk,
      mapStyleId: mapStyleId,
      mapStyleAsset: mapStyleAsset,
      map3dEnabled: map3dEnabled,
      liveBbox: liveBbox ?? this.liveBbox,
      cityName: cityName ?? this.cityName,
    );
  }
}
