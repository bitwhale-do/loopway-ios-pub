# 圈途 LOOPWAY · Flutter Android MVP（P2 真联调就绪）

对应 `圈途_MVP细化技术方案.html` 的 P0→P2 阶段：P0/P1 可交互外壳先走 mock，P2 已接真接口并加入 WebSocket 领地增量推送。

## 1. 项目结构

```
loopway-app/
├── lib/
│   ├── main.dart                       # 初始化 Store / LocationSource / ApiClient / Pipeline
│   ├── app.dart                        # MaterialApp + 深色霓虹主题
│   ├── config/app_config.dart          # 接口地址、mock 开关、采样/上传参数（--dart-define）
│   ├── models/
│   │   ├── track_point.dart            # TrackPoint：严格对齐 openapi.yaml
│   │   ├── track_upload.dart           # TrackUploadRequest / Response
│   │   ├── run_finish.dart             # RunFinishRequest / Response / RunValidity
│   │   ├── territory.dart              # P2：Territory / TerritoryList（领地增量同步）
│   │   ├── territory_detail.dart       # P2：A5 领地详情 + 续期门槛
│   │   └── profile.dart                # P2：A7 资料 / 积分流水 / 等级称号
│   ├── data/track_store.dart           # sqflite 本地缓冲（未确认点可续传）
│   ├── services/
│   │   ├── location_service.dart       # geolocator 前台定位 + MockLocationSource
│   │   ├── api_client.dart             # 轨迹/结算/领地/详情/积分/资料/续期 7+ 接口
│   │   ├── track_pipeline.dart         # 采样→落盘→30s 上传→结束结算
│   │   ├── ws_client.dart              # P2：WS 领地事件订阅 + seq/version 去重 + 断线重连
│   │   └── map_service.dart            # 百度地图 SDK 初始化（AK 未配置则跳过）
│   ├── theme/loopway_theme.dart        # HiFi 配色（--page / --lime / --cyan / --violet）
│   ├── ui/home_shell.dart              # 领地/目标/中央圈地/队伍/我的 导航外壳
│   ├── ui/territory_home_page.dart     # A1 领地首页（真实多边形 + WS 增量 + 失守提醒）
│   ├── ui/territory_detail_sheet.dart  # A5 领地详情 + 去续期
│   ├── ui/profile_page.dart            # A7 我的：身份/等级/积分流水
│   ├── ui/run_page.dart                # A3 跑步页 + A4 结算弹层 + 续期提交
│   ├── widgets/loopway_map_view.dart   # 地图抽象层：百度 SDK / CustomPainter 双通道
│   ├── widgets/territory_map_painter.dart # A1 占位多边形绘制
│   ├── widgets/track_map_painter.dart  # A3 占位轨迹绘制
│   └── utils/
│       ├── geo.dart                    # Haversine、配速格式化、track_hash、run_id
│       └── coord.dart                  # WGS84 → BD09LL（百度覆盖物上图前转换）
└── android/
    ├── app/src/main/AndroidManifest.xml # 百度 AK meta-data + 权限 + Application
    ├── app/src/main/java/.../LoopwayApplication.java
    ├── app/loopway-release.jks         # 本地发布签名（正式上架请替换）
    └── gradle.properties               # loopwayBaiduAk + 签名配置
```

契约基线在 `../loopway-contract/`（只读，未修改）。字段与 `.KEY` 均已对齐：
`seq / lng / lat / accuracy_m / speed_mps / recorded_at`；
`run_id / last_seq / points`；`run_id / started_at / ended_at / distance_m / track_hash`。

## 2. 运行

本机 SDK 路径：`../tools/flutter`（Flutter 3.50.2 / Dart 3.14.2）。若 `flutter` 不在 PATH：

```bash
export PATH="/d/workbuddy workspace/2026-12-06-10-20-02/tools/flutter/bin:$PATH"
export FLUTTER_STORAGE_BASE_URL="https://storage.flutter-io.cn"
export PUB_HOSTED_URL="https://pub.flutter-io.cn"
```

```bash
cd loopway-app
flutter pub get
flutter analyze
flutter test

# 默认 mock：不需要后端、不需要真机
flutter run

# 真机 + 本地后端
flutter run --dart-define=LOOPWAY_MOCK=false \
            --dart-define=LOOPWAY_API_BASE=http://127.0.0.1:8080
```

Android 真机调试需开启 USB 调试；`flutter run` 会自动申请定位权限。进入底部中央「圈地」按钮开始跑步，A1 领地首页可查看真实多边形与失守提醒。

### 配置参数（全部有默认值）

| dart-define | 默认 | 对应 config key |
|---|---|---|
| `LOOPWAY_MOCK` | `true` | —（mock 开关） |
| `LOOPWAY_API_BASE` | `http://127.0.0.1:8080` | — |
| `LOOPWAY_SAMPLE_S` | `2` | `track.sample.interval_s` |
| `LOOPWAY_SAMPLE_M` | `5` | `track.sample.distance_m` |
| `LOOPWAY_UPLOAD_S` | `30` | `track.upload.batch_s` |
| `LOOPWAY_ACCURACY_MAX_M` | `30` | `track.clean.accuracy_max_m` |
| `LOOPWAY_SPEED_MAX_KMH` | `20` | `track.clean.speed_max_kmh` |
| `LOOPWAY_CLOSE_GAP_M` | `20` | `track.close.gap_max_m`（下限） |
| `LOOPWAY_TOKEN` | 空 | Bearer JWT（联调时填） |
| `LOOPWAY_WS_URL` | 由 API Base 派生 | WS 增量端点，如 `ws://127.0.0.1:8080/ws/territory` |
| `LOOPWAY_BAIDU_MAP` | `false` | 是否启用百度地图；AK 另在 `android/gradle.properties` 配置 |

> 契约规定这些值运行时以服务端 `config` 表为准，客户端当前通过 `--dart-define` 注入；P2 联调改为启动时拉取并缓存。判定逻辑一律留服务端。
>
> **P0 几何原型修订**（见 `../loopway-geo/README.md`）：服务端新增 `track.close.adaptive_factor`（默认 2.0），闭合阈值改为 `max(20m, 2×平均精度)`；速度判定优先用设备上报的 `speed_mps`（客户端已在 `_onSample` 使用），位置差分仅作回退。客户端不自行判定闭合，仅按上报参数采样与清洗。

## 2.1 百度地图 AK：需要提交给百度的信息

百度开放平台创建应用时按下面填写，应用类型选 **Android SDK**：

| 字段 | 值 |
|---|---|
| 应用名称 | 圈途 LOOPWAY |
| 程序包名 | `net.loopway.loopway_app` |
| 开发版 SHA1 | `EB:6A:CB:61:05:6E:EA:46:B2:34:BB:12:60:B0:12:7B:93:81:6F:68` |
| 发布版 SHA1 | `B5:07:FB:B9:7C:8C:01:C4:C4:FD:8F:26:53:9D:83:15:17:ED:97:45` |
| 启用服务 | 保持默认全选即可；若后续用同一 AK 做定位，需勾选定位相关服务 |

两个 SHA1 来自本机 keystore：

- 开发版：`~/.android/debug.keystore`（alias `androiddebugkey`，密码 `android`）。
- 发布版：`android/app/loopway-release.jks`（alias `loopway`，密码见 `android/gradle.properties`）。**这是本地开发用占位证书，正式上架请换成团队保管的生产 keystore，并重新计算 SHA1 更新百度后台。**

拿到 AK 后：

1. 打开 `android/gradle.properties`，把 `loopwayBaiduAk=` 填为百度给的 AK 字符串（不要带引号）。
2. 构建/运行时加 `--dart-define=LOOPWAY_BAIDU_MAP=true`，例如：

```bash
flutter run --dart-define=LOOPWAY_BAIDU_MAP=true \
            --dart-define=LOOPWAY_MOCK=false \
            --dart-define=LOOPWAY_API_BASE=http://127.0.0.1:8080
```

3. 不填 AK 或不加 dart-define 时，App 自动使用 `CustomPainter` 占位地图，功能不受影响。

坐标注意：设备与后端都是 WGS84，百度地图覆盖物需要 BD09LL，`lib/utils/coord.dart` 在绘制前逐点转换；不要改成全局 `setCoordType(GPS)`，百度 SDK 不支持。

## 2.2 公网预览（NUC）

当前下载包已按以下参数构建，安装后直接连 NUC 公网服务：

- API Base：`https://loopway.net`（`/api/*`、`/ws/*` 由 Cloudflare Tunnel 转到 NUC 4184）
- 百度地图：开启（`LOOPWAY_BAIDU_MAP=true`，AK 在 `android/gradle.properties`）
- Mock：关闭
- 访问令牌：构建时通过 `LOOPWAY_TOKEN` 注入，有效期 1 年；令牌不在仓库保存。正式上线应改为登录下发并按用户签发。

后台预览：`https://loopway.net/admin/`（目前为 mock 数据 + 前端 RBAC，未接服务端鉴权，勿当作生产后台）。

## 3. mock 模式如何切真实接口

1. 默认 `LOOPWAY_MOCK=true`：`MockLocationSource` 在成都一块模拟绿道上匀速跑，接口回执由 `ApiClient` 本地构造；结算返回 `VALID / +120 分 / 一条模拟领地`。
2. 切真实：`--dart-define=LOOPWAY_MOCK=false`，接口走 `LOOPWAY_API_BASE`；定位走 `geolocator` 真实 GPS（前台）。
3. 真机连本地后端时 Android 需要明文流量，已在 `AndroidManifest.xml` 打开 `usesCleartextTraffic="true"`；**生产必须改 HTTPS 并移除该属性**。
4. `ApiException` 解析 `Error{code,message,trace_id}`，UI 以中文文案展示。

## 4. 采样管线实现要点

1. **采样**：位置流 + 2s 定时器双通道（静止时位置流不触发，定时器兜底）。精度 >30m、速度 >20km/h 的点直接丢弃；`2s 或 5m 取或` 去重（`track_pipeline.dart:_onSample`）。
2. **落盘**：`sqflite` 表 `track_points(run_id, seq)`，未确认点 `uploaded=0`，断网保留。
3. **上传**：每 30s 取 `seq > last_seq` 的未确认点，POST `/api/tracks`；成功后回写 `last_seq` 并标记 `uploaded=1`；失败不丢点，下轮补传。
4. **结算**：结束时先 flush 终态，再构造 `RunFinishRequest`（`track_hash` 用 FNV-1a 对点序列做稳定哈希），POST `/api/runs/finish`；结算弹层可查看/复制请求 JSON。
5. **状态**：UI 只展示里程、时长、配速、采样点、闭合距离、RUNNING/PAUSED 与 `last_seq`；**是否圈地成功完全由服务端判定**。

## 5. P2 真联调：WebSocket 领地增量

- **链路**：`TerritoryWsClient` 由导航外壳统一创建，连 `ws://<host>/ws/territory?city=chengdu`（token 走 query，兼容 WS 无 Header）；A1/A3 顶部徽标实时显示 `LIVE / LINK… / RETRY / MOCK`，不再重复建连。
- **去重**：全局 `seq` 单调 + 同领地 `version` 递增，两者任一不满足即丢弃；`mock=true` 时不建连。
- **断线**：指数退避重连（500ms→15s）；A1 挂接 `onReconnect`，重连成功后用 `ApiClient.listTerritories(bbox:, version:)` 拉增量并与本地按 `id + version` 合并，避免断线期漏事件。
- **事件**：`territory.updated`（结算/续期）更新 A1 地图与列表；`territory.lost`（保护到期）在 A1 顶部显示可关闭的失守横幅并高亮对应领地；`renewal.ready`（下一档门槛）在 A3 底部卡片显示。
- **续期**：A5 详情展示 `next_required_km`，点「去跑步续期」切到 A3 并记录目标领地；结算弹层新增「用本次轨迹提交续期」，调用 `POST /api/renewals` 后展示受理结果与积分。
- **验证**：`flutter test` 覆盖 WS 握手、seq/version 去重、mock 不建连、wsUrl 派生及 A1/A5/A7 mock 接口；真服务端到端见 `../loopway-server/ws_e2e_test.py`。

## 6. MVP 与 V1 边界

- **MVP（已实现）**：A1 领地首页、A3 跑步页、A4 结算弹层、A5 领地详情与续期、A6 失守提醒、A7 我的；前台定位、本地缓冲、批量上传、真接口结算、WS 领地增量；Android 清单只申请 `INTERNET / ACCESS_FINE_LOCATION / ACCESS_COARSE_LOCATION / FOREGROUND_SERVICE`。
- **V1 预留（未实现）**：后台定位（Health Connect / HealthKit）、虚拟形象上传与内容安全审核。目标/队伍在 P4 已接入真实数据：目标页展示本周圈地/续期/里程进度，队伍页展示阵营成员与加入入口；补给站标记与阵营目标达标自动发分已在 P7 实现；同场 Presence 已在 P8 实现。
- **地图能力**：已接入百度地图 Flutter SDK 作为真实底图（A1 领地多边形、A3 实时轨迹折线）；未配置 AK 时自动回退到 `CustomPainter` 占位层。国内生产使用有资质服务商，不接任何需 API Key 的境外底图。
- 文案口径沿用"守护/挑战/队伍/主理人"，不使用涉军涉政或强对抗表述。

## P4 新增

- `models/social.dart` + `services/api_client.dart`：目标/阵营/成员/补给品类/标记回执模型与接口。
- `ui/goals_page.dart`：A10 目标页，本周进度从服务端聚合，下拉刷新。
- `ui/team_page.dart`：A11 队伍页，我的阵营、成员列表、切换/加入阵营。
- `ui/run_page.dart`：跑步中右侧悬浮补给按钮，按当前 GPS 点标记便利店/洗手间/饮水点，服务端去重与发分。
- 验证：`flutter analyze` No issues、`flutter test` 14/14、`flutter build apk --debug` 成功（百度地图启用 + 公网 API base）。

## 7. 验证记录

- `flutter --version`：Flutter 3.50.2 / Dart 3.14.2，通过。
- `flutter doctor -v`：Flutter、Android toolchain（SDK 36 / JDK 17）、Chrome、网络资源均 OK；Windows Version 与 Connected device 两项因沙箱策略拦截 `wmic.exe` / `reg.exe` 崩溃，Visual Studio 未安装（Android 优先，不影响本项目）。
- `flutter analyze`：**No issues found**。
- `flutter test`：**14 个用例全部通过**（TrackPoint JSON、track_hash 稳定性、RunValidity 码表；P2 WS 握手、seq/version 去重、mock 不建连、wsUrl 派生；A1/A5/A7 mock 接口与等级映射；WGS84→BD09LL 坐标转换 3 例）。
- `flutter build apk --debug --dart-define=LOOPWAY_BAIDU_MAP=true`：**构建成功**，产物 `build/app/outputs/flutter-apk/app-debug.apk`；已核对合并后的 Manifest 中 `com.baidu.lbsapi.API_KEY` 与 `android/gradle.properties` 的 Android AK 一致。未加 dart-define 时仍走占位地图分支。
  - Windows 沙箱下 Kotlin 增量缓存会锁定 `.tab` 文件，已设 `kotlin.incremental=false`。
  - Gradle 拉 `flutter_embedding_debug` 需设 `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`，否则 Google 存储源会被重置。
  - 百度插件 4.0.3 声明了 `android.arch.lifecycle:extensions:1.1.1`，其 `ProcessLifecycleOwnerInitializer` 会查找 `android.support.v4.app.FragmentManager$FragmentLifecycleCallbacks`，全局只排除 `com.android.support` 会导致**启动即闪退**。已改为精确排除该无用依赖（字节码扫描确认百度 SDK 自身不引用 lifecycle/support）；`flutter_plugin_android_lifecycle` 固定为 2.0.21（插件自身按 compileSdk 35 构建，新版 lifecycle 要求 36）。
  - Release 的 R8 会裁掉百度 SDK 通过 JNI 按字符串加载的类（如 `com.baidu.platform.comjni.tools.ParcelItem`），已新增 `android/app/proguard-rules.pro` 并整包保留 `com.baidu.**`。
  - 2026-12-06：构建 `--release --split-per-abi` 产出 arm64 / armv7 / x86_64 三包；在雷电 9（Android 9, x86_64）实测 x86_64 原生包与 arm64 包均可启动、百度地图正常加载、无 FATAL EXCEPTION。
  - 2026-12-07：按统一单包要求，`defaultConfig.ndk.abiFilters` 固定为 `arm64-v8a / armeabi-v7a / x86_64`，用 `flutter build apk --release`（不加 `--split-per-abi`）产出单个 `app-release.apk`（约 128MB），已静态确认三架构 native 库、正式签名与目标 SDK 34；官网曾以 `loopway-android-v3.apk` 单包发布。
  - 2026-12-07 BUG 修复：`v3` 统一包 `versionCode=1`，而历史分架构包带 ABI 后缀（x86_64=4001 / arm64=2001 / armeabi-v7a=3001），在雷电覆盖安装时报 `INSTALL_FAILED_VERSION_DOWNGRADE`。`pubspec.yaml` 升至 `0.1.1+10001`，`android/app/build.gradle.kts` 增加 `MIN_UNIVERSAL_VERSION_CODE=10000` 下限；重建 `loopway-android-v4.apk` 并在雷电 9（Android 9, x86_64）从 `versionCode=2001` 覆盖安装成功，启动无 FATAL，官网下载已切到 v4。
  - 公网体验态：服务端开启 `LOOPWAY_DEMO_AUTH=true` 后，App 无需 token 即可访问全部业务接口与 WS；后台接口仍返回 403。正式短信登录上线后关闭该开关。
- `python ws_e2e_test.py`（后端目录）：5 步全过，事件 seq 单调、城市隔离；本轮测试数据已清理。
- Flutter 3.50 将 `package:flutter/material.dart` 标记为 deprecated（建议迁往 `material_ui` pub 包）；MVP 沿用 SDK 内置 Material，在 5 处 import 上加了定点 `// ignore: deprecated_member_use`，后续统一迁移。

## P7 阵营目标

- `models/social.dart` 新增 `FactionGoalItem / FactionGoalList`，`ApiClient.getFactionGoals(factionId)` 接入 `GET /api/factions/{id}/goals`。
- A10 目标页在个人目标下方新增「队伍目标」区：队伍总进度、我的贡献、奖励到账状态与排名；个人目标失败不影响阵营目标加载，反之亦然。
- 达标奖励由服务端在贡献写入事务内自动发放，客户端只展示结果，不做本地发分判断。
- 验证：`flutter analyze` 无问题，`flutter test` 17/17 通过。

## P8 V1 同场 Presence

- `models/presence.dart` / `services/presence_client.dart`：WS `/ws/presence` + HTTP 快照，5s 心跳、本地 20s TTL 淘汰、200 光点上限与聚合人数。
- A1 领地首页与 A3 跑步页地图叠加光点：队友/自己显示 user_code 与阵营色，其他阵营只显示匿名光点；百度地图用动态生成的小圆点 Marker，占位地图用 `PresencePainter` 叠加层。
- 跑步页右侧新增隐私开关：OFF（隐身）/ TEAM_ONLY（默认，队友可见）/ CITY（同城匿名），点击即调 `PUT /api/presence/visibility`，服务端立即生效。
- 服务端拒绝速度异常心跳时，`presence.rejected` 在跑步页底部提示，不打断圈地。
- 验证：`flutter analyze` 无问题，`flutter test` 17/17 通过；服务端集成用例覆盖首包、切换、速度拒绝、OFF 清除、TTL 扫描。

## P9 挑战赛与赛事活动

- `models/challenge.dart` / `services/api_client.dart`：挑战列表、发起、接受、结算、赛事列表与报名接口。
- A10 目标页新增「挑战赛 · 7 天里程」与「赛事活动」两块：双方逐日达标天数与进度条、结算胜负与积分、赛事报名状态；胜/负/平/双未达标奖励由服务端结算，客户端只展示。
- 验证：`flutter analyze` 无问题，`flutter test` 17/17 通过。

## P10 城市合伙人

- 本迭代为后端与后台能力，客户端无新增页面；合伙人身份只在后台管理，不进入用户端入口。
- 合规边界：不向用户展示加盟/下线/收益承诺，不开放押注或押金入口。

## P11 虚拟形象预设与昵称编辑

- A7 个人页新增「改昵称」「换形象」；形象只从平台 PRESET 图库选择，V1 不开放上传。
- 昵称先走客户端即时预校验（长度、联系方式变体、全角归一化），再以服务端强校验为准；拒绝时显示服务端中文提示并保留编辑态。
- 个人资料模型新增 `avatar_id` / `nickname_status` / `avatar_status` / `version`，展示已生效、审核中或默认状态。
- 验证：`flutter analyze` 无问题，`flutter test` 19/19 通过。

## P13 限流防刷

- `ApiException` 新增 `retryAfterSeconds`；收到 `429 RATE_LIMITED` 时读取 `Retry-After`，按退避策略重试，最多 3 次。
- 客户端不改变限流触发条件，服务端令牌桶是唯一权威。

## P14 V2 目标区与接力守护

- `models/zone.dart`、`ApiClient.listZones/listMyRuns/relayGuard` 接入目标区与接力守护接口。
- A10 目标页新增“目标区争夺”区块；领地详情页新增“队友接力守护”，仅队友可用，本人领地走续期。
- 成功结算使用统一 `showCelebration` 动效：描边成环、中心点亮、粒子扩散、结果卡浮现。

## P15 上传形象审核

- A7 个人页新增“上传形象”，先取上传令牌再 multipart 上传；上传后状态为 PENDING，人工审核通过才启用。

## P17 铭牌等级体系

- `models/badge.dart` 与 `ApiClient.getMyBadges()` 接入铭牌墙；BRONZE / SILVER / GOLD / OBSIDIAN 四档材质视觉。
- 等级规则由服务端配置表下发，客户端只展示，不自行发分或判级。

## P21 品牌收敛与高清图标

- 安装名固定为“圈途”，AndroidManifest 不再显示 `LOOPWAY` 后缀。
- 用户提供高清品牌素材包，已提取至 `../brand-assets/圈途_Loopway_品牌素材包/`；从官方高清原图生成官网横版 Logo、方形 App 图标与 favicon。
- Android mipmap 五档与 adaptive foreground 全部替换；`pubspec.yaml` 升至 `0.1.3+10003`，官网下载包为 `loopway-android-v6.apk`。
- Windows/JDK17 下 `image_picker_android:lintVitalAnalyzeRelease` 的 AGP lint 解析 bug 会在 JavaDoc 上崩溃，已在 `android/build.gradle.kts` 禁用 `lintVital*` 任务；仅跳过静态检查，不影响 APK 产物。
- 验证：`flutter analyze loopway-app` 无问题，`flutter test` 19/19 通过，`aapt dump badging` 确认 `versionCode=10003 / versionName=0.1.3 / application-label='圈途'`。

## P22 V2 治理入口

- `ApiClient.submitTerritoryDispute / listMyDisputes / submitFactionNameRequest` 接入领地申诉与自起阵营名接口。
- 领地详情页新增“申诉复核”，提交理由后进入平台审核；申诉成立由服务端作废领地并冲正积分，客户端不自行改分。
- 队伍页新增“自起阵营名”，2–16 字提交后进入审核；通过后由服务端自动建队，客户端刷新阵营列表即可看到。
- 两类输入都依赖服务端敏感词闸门，客户端只做即时长度反馈，不展示规则细节。
