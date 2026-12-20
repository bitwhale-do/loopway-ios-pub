import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../config/app_config.dart';
import '../models/presence.dart';
import '../models/run_finish.dart';
import '../models/social.dart';
import '../models/territory.dart';
import '../services/api_client.dart';
import '../services/presence_client.dart';
import '../services/track_pipeline.dart';
import '../services/ws_client.dart';
import '../theme/loopway_theme.dart';
import '../utils/geo.dart';
import '../widgets/celebration_overlay.dart';
import '../widgets/loopway_map_view.dart';

/// A3 跑步中页面（HiFi 深色霓虹风格）。
/// 地图层为 CustomPainter 占位，不引入需 API Key 的地图 SDK。
class RunPage extends StatefulWidget {
  const RunPage({
    super.key,
    required this.pipeline,
    required this.config,
    this.ws,
    this.presence,
    this.renewalTargetId,
  });

  final TrackPipeline pipeline;
  final AppConfig config;

  /// 由导航外壳传入的共享 WS 客户端；为空时本页自管一条连接（独立使用）。
  final TerritoryWsClient? ws;

  /// V1 同场 Presence；由导航外壳注入共享实例，独立使用时可为空。
  final PresenceClient? presence;

  /// A5 设置的续期目标；结算后可用本次轨迹提交续期。
  final String? renewalTargetId;

  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> with SingleTickerProviderStateMixin {
  late final AnimationController _dashController;
  StreamSubscription<RunSnapshot>? _subscription;
  StreamSubscription<WsStatus>? _wsStatusSub;
  StreamSubscription<TerritoryEvent>? _wsEventSub;
  late RunSnapshot _snapshot;
  String? _actionError;
  // 本次跑步面板默认收起，避免遮挡轨迹；点击展开明细。
  bool _sheetCollapsed = true;

  // P2：领地增量 WS 链路。mock 模式自动 disabled，不建连。
  late final TerritoryWsClient _ws;
  late final bool _ownsWs;
  WsStatus _wsStatus = WsStatus.disabled;
  String? _latestEvent;
  int _wsSeq = 0;

  // P4：补给站 UGC 标记。
  List<SupplyCategory> _supplyCategories = const <SupplyCategory>[];
  SupplyMarkResult? _lastMark;
  bool _marking = false;
  /// 本次跑步的补给标记，实时落到地图真实 GPS 坐标上。
  List<SupplyMapPin> _supplyPins = const <SupplyMapPin>[];

  // 圈地成功后的领地信息：地图上落标签，点击查看详情。
  RunFinishResponse? _claimedTerritory;
  /// 领地铭牌上的所属人；昵称加载失败时回退为「我」。
  String _ownerName = '我';

  // V1：同场光点与隐私开关。
  late final PresenceClient _presence;
  late final bool _ownsPresence;
  StreamSubscription<List<RunnerDot>>? _presenceSub;
  StreamSubscription<String>? _presenceNoticeSub;
  List<RunnerDot> _runners = const <RunnerDot>[];
  int _overflow = 0;
  String? _presenceNotice;
  String? _boundRunId;

  @override
  void initState() {
    super.initState();
    widget.config.locationRevision.addListener(_onLocationChanged);
    _dashController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _snapshot = widget.pipeline.snapshot;
    _subscription = widget.pipeline.snapshots.listen((snapshot) {
      if (!mounted) return;
      // 跑步开始后绑定 run_id；采样点变化按节流频率发心跳。
      final runId = snapshot.runId;
      if (runId != null && runId != _boundRunId) {
        _boundRunId = runId;
        _presence.setRun(runId);
      }
      if (runId != null && snapshot.points.isNotEmpty) {
        _presence.updatePoint(snapshot.points.last);
      }
      setState(() => _snapshot = snapshot);
    });

    _ownsPresence = widget.presence == null;
    _presence = widget.presence ?? PresenceClient(config: widget.config, api: widget.pipeline.api);
    if (_ownsPresence) unawaited(_presence.connect());
    _presenceSub = _presence.dots.listen((dots) {
      if (!mounted) return;
      setState(() {
        _runners = dots;
        _overflow = _presence.overflow;
      });
    });
    _presenceNoticeSub = _presence.notices.listen((notice) {
      if (mounted) setState(() => _presenceNotice = notice);
    });

    _ownsWs = widget.ws == null;
    _ws = widget.ws ?? TerritoryWsClient(config: widget.config);
    _wsStatus = _ws.currentStatus;
    _wsStatusSub = _ws.status.listen((status) {
      if (mounted) setState(() => _wsStatus = status);
    });
    _wsEventSub = _ws.events.listen((event) {
      if (!mounted) return;
      setState(() {
        _wsSeq = event.seq;
        _latestEvent = switch (event.event) {
          'territory.updated' => '领地更新 · v${event.version}',
          'territory.lost' => '保护到期 · 可争夺',
          'renewal.ready' => '续期门槛 ${event.data['required_km']}km',
          _ => event.event,
        };
      });
    });
    if (_ownsWs) unawaited(_ws.connect());
    unawaited(_loadSupplyCategories());
    unawaited(_loadOwnerName());
  }

  Future<void> _loadOwnerName() async {
    try {
      final profile = await widget.pipeline.api.getMyProfile();
      if (!mounted || profile.nickname.isEmpty) return;
      setState(() => _ownerName = profile.nickname);
    } catch (_) {
      // 昵称只影响展示，不阻断圈地。
    }
  }

  Future<void> _loadSupplyCategories() async {
    try {
      final categories = await widget.pipeline.api.listSupplyCategories();
      if (!mounted) return;
      setState(() => _supplyCategories = categories.where((c) => c.enabled).toList());
    } catch (_) {
      // 补给品类加载失败不影响圈地主流程，入口会显示空态。
    }
  }

  /// 用当前最新 GPS 点标记补给站；服务端负责 80m 去重、冷却与积分。
  Future<void> _markSupply(SupplyCategory category) async {
    if (category.photoRequired) {
      await _markSupplyWithPhoto(category);
      return;
    }
    final point = _snapshot.points.isEmpty ? null : _snapshot.points.last;
    final runId = _snapshot.runId;
    if (point == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('尚未获取定位，请稍后再试')),
        );
      }
      return;
    }
    if (runId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('尚未开始圈地，请先点「开始圈地」')),
        );
      }
      return;
    }
    if (_marking) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('正在提交上一个标记，请稍候')),
        );
      }
      return;
    }
    final coordText = '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}';
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('正在提交${category.name}标记 · $coordText'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    setState(() => _marking = true);
    try {
      final result = await widget.pipeline.api.createSupplyMark(
        categoryCode: category.code,
        runId: runId,
        lng: point.lng,
        lat: point.lat,
        accuracyM: point.accuracyM,
      );
      if (!mounted) return;
      setState(() {
        _lastMark = result;
        _supplyPins = <SupplyMapPin>[
          ..._supplyPins,
          SupplyMapPin(
            lng: point.lng,
            lat: point.lat,
            name: category.name,
            points: result.pointsDelta,
            pending: !result.accepted,
          ),
        ];
      });
      // 刷新品类不阻塞提示：网络慢时也不能让用户以为"卡死"。
      unawaited(_loadSupplyCategories());
      if (mounted) {
        final updated = _supplyCategories
            .where((c) => c.code == category.code)
            .firstOrNull;
        final remaining = updated?.remaining ?? category.remaining;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.accepted
                  ? '${category.name} +${result.pointsDelta} 分 · 已标注在地图 · $coordText · 今日还可标记 $remaining 次'
                  : '${category.name}未通过：${result.message}',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('标记失败：$error'), duration: const Duration(seconds: 4)),
        );
      }
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  /// P23：高风险品类先拍照，再提交人工审核；通过后才发分。
  Future<void> _markSupplyWithPhoto(SupplyCategory category) async {
    final point = _snapshot.points.isEmpty ? null : _snapshot.points.last;
    final runId = _snapshot.runId;
    if (point == null || runId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('尚未获取定位，请稍后再试')),
        );
      }
      return;
    }
    if (_marking) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('正在提交上一个标记，请稍候')),
        );
      }
      return;
    }
    final coordText = '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}';
    final picker = ImagePicker();
    final XFile? photo = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 82,
      maxWidth: 2048,
    );
    if (photo == null) return;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('正在上传${category.name}照片 · $coordText'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    setState(() => _marking = true);
    try {
      final result = await widget.pipeline.api.uploadSupplyPhoto(
        filePath: photo.path,
        categoryCode: category.code,
        runId: runId,
        lng: point.lng,
        lat: point.lat,
        accuracyM: point.accuracyM,
      );
      if (!mounted) return;
      setState(() {
        _supplyPins = <SupplyMapPin>[
          ..._supplyPins,
          SupplyMapPin(
            lng: point.lng,
            lat: point.lat,
            name: category.name,
            points: 0,
            pending: true,
          ),
        ];
      });
      unawaited(_loadSupplyCategories());
      if (!mounted) return;
      final message = (result['message'] as String?) ?? '照片已提交，等待人工复核';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$message · 已在地图标注 · $coordText'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('照片提交失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  Future<void> _showSupplySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: LoopwayColors.page2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Row(
                  children: <Widget>[
                    Icon(Icons.local_shipping_outlined, size: 17, color: LoopwayColors.amber),
                    SizedBox(width: 8),
                    Text('标记补给站', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
                  ],
                ),
                const SizedBox(height: 6),
                const Text('普通品类自动发分；急救/售货等需照片复核', style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
                if (_snapshot.points.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      const Icon(Icons.my_location, size: 13, color: LoopwayColors.cyan),
                      const SizedBox(width: 5),
                      Text(
                        '当前位置 ${_snapshot.points.last.lat.toStringAsFixed(5)}, ${_snapshot.points.last.lng.toStringAsFixed(5)} · 标记后落在地图',
                        style: const TextStyle(fontSize: 10, color: LoopwayColors.cyan),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                if (_supplyCategories.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: Text('当前城市暂未开放补给品类', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: LoopwayColors.muted)),
                  )
                else
                  ..._supplyCategories.map((c) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: LoopwayColors.amber.withValues(alpha: 0.14),
                      child: const Icon(Icons.place_outlined, size: 17, color: LoopwayColors.amber),
                    ),
                    title: Text(c.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
                    subtitle: Text(
                      '${c.photoRequired ? '需照片复核 · ' : ''}+${c.points} 分 · 今日 ${c.markedToday}/${c.dailyCap} · ${c.cooldownMin} 分钟冷却',
                      style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
                    ),
                    trailing: c.remaining > 0
                        ? Icon(c.photoRequired ? Icons.photo_camera_outlined : Icons.add_circle_outline,
                            color: c.photoRequired ? LoopwayColors.amber : LoopwayColors.lime, size: 20)
                        : const Text('已达上限', style: TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                    onTap: c.remaining > 0
                        ? () {
                            Navigator.of(context).pop();
                            unawaited(_markSupply(c));
                          }
                        : null,
                  )),
              ],
            ),
          ),
        );
      },
    );
  }

  void _onLocationChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.config.locationRevision.removeListener(_onLocationChanged);
    _subscription?.cancel();
    _wsStatusSub?.cancel();
    _wsEventSub?.cancel();
    _presenceSub?.cancel();
    _presenceNoticeSub?.cancel();
    if (_ownsWs) _ws.dispose();
    if (_ownsPresence) _presence.dispose();
    _dashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _snapshot;
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned.fill(child: _buildMap(s)),
            _buildTopHud(s),
            _buildClaimHint(s),
            _buildGapPill(s),
            _buildSupplyButton(s),
            _buildVisibilityButton(s),
            _buildBottomSheet(s),
          ],
        ),
      ),
    );
  }

  /// 百度原生地图绝不能放在 AnimatedBuilder 里：虚线相位动画会以 60fps
  /// 重建 PlatformView，覆盖层反复 add/remove，表现为轨迹闪烁、小人丢失。
  /// 动画只用于自绘兜底地图。
  Widget _buildMap(RunSnapshot s) {
    final view = LoopwayMapView(
      config: widget.config,
      bbox: widget.config.liveBbox,
      territories: const <Territory>[],
      points: s.points,
      dashPhase: 0,
      highlightId: s.isClosed ? 'closed' : null,
      showStaticTerritories: true,
      runners: _runners,
      overflow: _overflow,
      supplyPins: _supplyPins,
      claimLabel: _claimedTerritory == null
          ? null
          : '$_ownerName 的领地',
      onClaimTap: _claimedTerritory == null ? null : _showClaimDetail,
    );
    if (widget.config.baiduMapEnabled) return view;
    return AnimatedBuilder(
      animation: _dashController,
      builder: (BuildContext context, Widget? child) {
        return LoopwayMapView(
          config: widget.config,
          bbox: widget.config.liveBbox,
          territories: const <Territory>[],
          points: s.points,
          dashPhase: _dashController.value * 30,
          highlightId: s.isClosed ? 'closed' : null,
          showStaticTerritories: true,
          runners: _runners,
          overflow: _overflow,
          supplyPins: _supplyPins,
          claimLabel: _claimedTerritory == null ? null : '$_ownerName 的领地',
          onClaimTap: _claimedTerritory == null ? null : _showClaimDetail,
        );
      },
    );
  }

  /// 顶部轻提示：明确告诉用户领地铭牌可以点，避免"能点但没人知道"。
  Widget _buildClaimHint(RunSnapshot s) {
    if (_claimedTerritory == null) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      top: 56,
      child: IgnorePointer(
        child: Center(
          child: _glass(
            radius: BorderRadius.circular(999),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: const <Widget>[
                Icon(Icons.touch_app, size: 13, color: LoopwayColors.lime),
                SizedBox(width: 5),
                Text(
                  '点击地图上的领地铭牌查看详情',
                  style: TextStyle(fontSize: 10, color: LoopwayColors.lime),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopHud(RunSnapshot s) {
    final running = s.status == RunStatus.running;
    return Positioned(
      top: 12,
      left: 14,
      right: 14,
      child: Row(
        children: <Widget>[
          _glass(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: running ? LoopwayColors.coral : LoopwayColors.muted,
                    shape: BoxShape.circle,
                    boxShadow: running
                        ? <BoxShadow>[
                            BoxShadow(
                              color: LoopwayColors.coral.withValues(alpha: 0.8),
                              blurRadius: 10,
                            ),
                          ]
                        : null,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatDuration(Duration(seconds: s.elapsedSeconds)),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: LoopwayColors.ink,
                    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  s.statusLabel,
                  style: const TextStyle(
                    fontSize: 10,
                    color: LoopwayColors.muted,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          _glass(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _wsStatusColor,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '$_wsStatusLabel · 同场 ${_runners.length}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: _wsStatusColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGapPill(RunSnapshot s) {
    // 顶栏已常驻「GPS 信号良好 · 轨迹实时记录」，不再在地图中间重复
    // 弹「等待首个 GPS 点」大胶囊；仅在已有采样点后显示一行紧凑状态。
    if (s.points.isEmpty) return const SizedBox.shrink();
    String text;
    Color color;
    if (s.isClosed) {
      // 只承诺「已形成环」，占领仍由服务端按面积/自交/反作弊最终判定，
      // 避免旧文案「已闭合·提交占领」让用户误以为必定成功。
      text = '已形成闭环 · 可提交结算';
      color = LoopwayColors.lime;
    } else {
      // T2：不再只催「回起点」——跑出交叉环也可占领，服务端按真实判定。
      text = '未成环 · 回起点或跑出交叉环';
      color = LoopwayColors.amber;
    }
    return Positioned(
      right: 12,
      top: 104,
      child: _glass(
        radius: BorderRadius.circular(999),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 9, color: color),
        ),
      ),
    );
  }

  /// 右侧悬浮补给按钮：只在跑步中/暂停时出现，避免遮挡底部操作区。
  Widget _buildSupplyButton(RunSnapshot s) {
    if (s.status == RunStatus.idle || _supplyCategories.isEmpty) {
      return const SizedBox.shrink();
    }
    return Positioned(
      right: 14,
      top: 150,
      child: GestureDetector(
        onTap: () => unawaited(_showSupplySheet()),
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: LoopwayColors.glass2,
            shape: BoxShape.circle,
            border: Border.all(color: LoopwayColors.amber.withValues(alpha: 0.55)),
            boxShadow: <BoxShadow>[
              BoxShadow(color: LoopwayColors.amber.withValues(alpha: 0.18), blurRadius: 14),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(Icons.local_shipping_outlined, color: LoopwayColors.amber, size: 18),
              const SizedBox(height: 1),
              Text(
                _lastMark != null && _lastMark!.accepted ? '+${_lastMark!.pointsDelta}' : '补给',
                style: const TextStyle(fontSize: 8, color: LoopwayColors.amber, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 右侧隐私开关：OFF（完全隐身）→ TEAM_ONLY（默认）→ CITY（同城匿名）。
  Widget _buildVisibilityButton(RunSnapshot s) {
    if (s.status == RunStatus.idle) return const SizedBox.shrink();
    final visibility = _presence.visibility;
    final label = switch (visibility) {
      'OFF' => '隐身',
      'CITY' => '同城',
      _ => '队友',
    };
    final color = switch (visibility) {
      'OFF' => LoopwayColors.muted,
      'CITY' => LoopwayColors.amber,
      _ => LoopwayColors.cyan,
    };
    final icon = switch (visibility) {
      'OFF' => Icons.visibility_off_outlined,
      'CITY' => Icons.public,
      _ => Icons.groups_outlined,
    };
    return Positioned(
      right: 14,
      top: 210,
      child: GestureDetector(
        onTap: () {
          final next = switch (visibility) {
            'OFF' => 'TEAM_ONLY',
            'TEAM_ONLY' => 'CITY',
            _ => 'OFF',
          };
          unawaited(_presence.setVisibility(next));
        },
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: LoopwayColors.glass2,
            shape: BoxShape.circle,
            border: Border.all(color: color.withValues(alpha: 0.55)),
            boxShadow: <BoxShadow>[
              BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 14),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, color: color, size: 17),
              const SizedBox(height: 1),
              Text(label, style: TextStyle(fontSize: 8, color: color, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomSheet(RunSnapshot s) {
    if (_sheetCollapsed) return _buildCollapsedSheet(s);
    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: _glass(
        radius: BorderRadius.circular(24),
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                const Text(
                  '本次跑步',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: LoopwayColors.ink,
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _sheetCollapsed = true),
                  child: const Row(
                    children: <Widget>[
                      Text('收起', style: TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                      Icon(Icons.keyboard_arrow_down, size: 14, color: LoopwayColors.muted),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                _stat('公里', formatDistance(s.distanceM), accent: true),
                _stat('配速', formatPace(s.distanceM, s.elapsedSeconds)),
                _stat('采样点', '${s.sampleCount}'),
                _stat('时长', formatDuration(Duration(seconds: s.elapsedSeconds))),
              ],
            ),
            const SizedBox(height: 8),
            // 运动传感器（步数 / 步频 / 心率）与前台保活状态
            Row(
              children: <Widget>[
                _stat('步数', '${s.motion.steps}'),
                _stat('步频', s.motion.cadenceLabel),
                _stat('心率', s.motion.heartLabel),
                _stat('锁屏采集', s.foregroundActive ? '开启' : '关闭'),
              ],
            ),
            const SizedBox(height: 11),
            Wrap(
              spacing: 8,
              children: <Widget>[
                _pill(
                  s.isClosed ? '轨迹闭合' : '未闭合',
                  s.isClosed ? LoopwayColors.lime : LoopwayColors.amber,
                ),
                _pill(
                  s.status == RunStatus.paused ? '已暂停' : '轨迹吸附中',
                  LoopwayColors.cyan,
                ),
              ],
            ),
            if (_latestEvent != null) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Icon(Icons.bolt, size: 12, color: LoopwayColors.cyan),
                  const SizedBox(width: 4),
                  Text(
                    '#$_wsSeq $_latestEvent',
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.cyan),
                  ),
                ],
              ),
            ],
            if (_presenceNotice != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _presenceNotice!,
                style: const TextStyle(fontSize: 10, color: LoopwayColors.amber),
              ),
            ],
            if (s.message != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                s.message!,
                style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (_actionError != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                _actionError!,
                style: const TextStyle(fontSize: 10, color: LoopwayColors.danger),
              ),
            ],
            const SizedBox(height: 12),
            _buildActions(s),
          ],
        ),
      ),
    );
  }

  /// 收起态：只保留关键数字 + 展开箭头 + 主操作按钮，尽量让出地图看轨迹。
  Widget _buildCollapsedSheet(RunSnapshot s) {
    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: _glass(
        radius: BorderRadius.circular(20),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            GestureDetector(
              onTap: () => setState(() => _sheetCollapsed = false),
              child: Row(
                children: <Widget>[
                  Text(
                    formatDistance(s.distanceM),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: LoopwayColors.lime,
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Text('公里', style: TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                  const SizedBox(width: 12),
                  Text(
                    '${s.sampleCount} 点',
                    style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    formatDuration(Duration(seconds: s.elapsedSeconds)),
                    style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatPace(s.distanceM, s.elapsedSeconds),
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.cyan),
                  ),
                  const Spacer(),
                  const Text('展开', style: TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                  const Icon(Icons.keyboard_arrow_up, size: 14, color: LoopwayColors.muted),
                ],
              ),
            ),
            if (_actionError != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                _actionError!,
                style: const TextStyle(fontSize: 10, color: LoopwayColors.danger),
              ),
            ],
            const SizedBox(height: 8),
            _buildActions(s),
          ],
        ),
      ),
    );
  }

  /// 用户可见的定位自检：明确告诉用户是 GPS 未开、权限被拒，还是拿到了坐标。
  Future<void> _checkLocation() async {
    setState(() => _actionError = null);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => _actionError = '系统定位未开启，请在系统设置打开 GPS');
        await Geolocator.openLocationSettings();
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        setState(() => _actionError = '定位权限被永久拒绝，请到应用设置重新允许');
        await Geolocator.openAppSettings();
        return;
      }
      if (permission == LocationPermission.denied) {
        setState(() => _actionError = '定位权限被拒绝，无法记录轨迹');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '定位正常：${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)} · ±${pos.accuracy.toStringAsFixed(0)}m',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = '定位失败：$error');
    }
  }

  Widget _buildActions(RunSnapshot s) {
    if (s.busy) {
      return const SizedBox(
        height: 44,
        child: Center(child: CircularProgressIndicator(color: LoopwayColors.lime)),
      );
    }
    if (s.status == RunStatus.idle) {
      return Column(
        children: <Widget>[
          _primaryButton(
            label: widget.config.cityOpen ? '开始圈地' : '当前城市暂未开通',
            color: widget.config.cityOpen ? LoopwayColors.lime : LoopwayColors.muted,
            onPressed: () async {
              setState(() => _actionError = null);
              if (!widget.config.cityOpen) {
                setState(() => _actionError = '当前城市暂未开通，无法占领');
                return;
              }
              await widget.pipeline.start();
            },
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: _checkLocation,
              icon: const Icon(Icons.gps_fixed, size: 14),
              label: const Text('检查定位'),
            ),
          ),
        ],
      );
    }
    return Row(
      children: <Widget>[
        // 放弃：退出圈地计算并恢复初始状态（带二次确认，防误触丢轨迹）。
        SizedBox(
          width: 76,
          child: _dangerButton(
            label: '放弃',
            icon: Icons.close,
            onPressed: _confirmAbandon,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _secondaryButton(
            label: s.status == RunStatus.paused ? '继续' : '暂停',
            icon: s.status == RunStatus.paused ? Icons.play_arrow : Icons.pause,
            onPressed: () {
              setState(() => _actionError = null);
              if (s.status == RunStatus.paused) {
                widget.pipeline.resume();
              } else {
                widget.pipeline.pause();
              }
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _primaryButton(
            label: s.isClosed ? '提交占领' : '结束并结算',
            icon: s.isClosed ? Icons.flag : Icons.check,
            color: s.isClosed ? LoopwayColors.lime : LoopwayColors.cyan,
            onPressed: () => _finish(),
          ),
        ),
      ],
    );
  }

  /// 放弃圈地二次确认：明确告知会清空本次轨迹且不可恢复。
  Future<void> _confirmAbandon() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: LoopwayColors.page2,
        title: const Text('放弃本次圈地？', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
        content: const Text(
          '已记录的轨迹会被清空，本次圈地不计入结算，且不可恢复。',
          style: TextStyle(color: LoopwayColors.muted, fontSize: 13),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('继续圈地'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认放弃', style: TextStyle(color: LoopwayColors.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.pipeline.abandon();
    _presence.stopRun();
    if (!mounted) return;
    setState(() => _actionError = null);
  }

  Future<void> _finish() async {
    setState(() => _actionError = null);
    // 采样点不足时服务端 tracks 表无记录，会返回 RUN_NOT_FOUND；
    // 在客户端提前拦截并给明确指引，避免抛技术错误。
    if (_snapshot.sampleCount < 4) {
      setState(() => _actionError = '轨迹点不足（至少 4 个），请到户外移动采样后再结算');
      return;
    }
    try {
      final response = await widget.pipeline.finish();
      if (!mounted) return;
      if (response.validity == RunValidity.valid) {
        _presence.stopRun();
        setState(() => _claimedTerritory = response);
        await showCelebration(
          context,
          title: '恭喜拿下领地',
          subtitle: '轨迹已通过校验 · 领地保护已开启',
          points: response.pointsDelta,
          badgeLabel: response.territoryIds.isNotEmpty ? '初占铭牌已解锁' : null,
          icon: Icons.emoji_events_rounded,
        );
      }
      if (!mounted) return;
      await _showSettlement(response);
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = '结算失败：$error');
    }
  }

  /// 分享海报仅在非 mock 或已启用百度地图时提供（mock 演示没有服务端出图）。
  bool get _canSharePoster =>
      widget.config.baiduMapEnabled || !widget.config.mockMode;

  /// 点击地图上"我的领地"标签，弹出占领详情。
  void _showClaimDetail() {
    final claim = _claimedTerritory;
    if (claim == null || !mounted) return;
    final area = claim.areaM2;
    final captured = claim.claimedAt;
    String timeText = '刚刚';
    if (captured != null) {
      final parsed = DateTime.tryParse(captured)?.toLocal();
      if (parsed != null) {
        timeText = '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-'
            '${parsed.day.toString().padLeft(2, '0')} '
            '${parsed.hour.toString().padLeft(2, '0')}:'
            '${parsed.minute.toString().padLeft(2, '0')}';
      }
    }
    final areaText = area == null
        ? '以服务端结算为准'
        : '${(area / 10000).toStringAsFixed(3)} 公顷（$area ㎡）';
    final distText = claim.distanceM == null
        ? '—'
        : '${(claim.distanceM! / 1000).toStringAsFixed(2)} km';
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: LoopwayColors.page2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: <Widget>[
            const Icon(Icons.flag_rounded, color: LoopwayColors.lime, size: 20),
            const SizedBox(width: 8),
            const Text('我的领地', style: TextStyle(color: LoopwayColors.ink)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _claimRow('占领时间', timeText),
            const SizedBox(height: 10),
            _claimRow('领地面积', areaText),
            const SizedBox(height: 10),
            _claimRow('本次轨迹', distText),
            const SizedBox(height: 10),
            _claimRow('获得积分', '+${claim.pointsDelta}'),
            const SizedBox(height: 10),
            _claimRow('保护时长', '72 小时'),
          ],
        ),
        actions: <Widget>[
          if (_canSharePoster)
            TextButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                unawaited(_shareClaimPoster(claim));
              },
              icon: const Icon(Icons.share, size: 16),
              label: const Text('分享海报'),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了', style: TextStyle(color: LoopwayColors.lime)),
          ),
        ],
      ),
    );
  }

  Widget _claimRow(String label, String value) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 68,
          child: Text(label, style: const TextStyle(fontSize: 12, color: LoopwayColors.muted)),
        ),
        Expanded(
          child: Text(value, style: const TextStyle(fontSize: 13, color: LoopwayColors.ink)),
        ),
      ],
    );
  }

  /// P49：占领分享海报。先弹位置风险提示（用户确认后才生成），再下载 PNG 走系统分享。
  Future<void> _shareClaimPoster(RunFinishResponse claim) async {
    if (claim.territoryIds.isEmpty || !mounted) return;
    // 位置风险提示（用户拍板必须保留：分享时告知可能暴露大致位置）。
    final agreed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: LoopwayColors.page2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('分享位置提示', style: TextStyle(color: LoopwayColors.ink, fontSize: 17)),
        content: const Text(
          '分享地图可能暴露你的大致位置，请酌情分享。海报仅显示领地周边，已对其它区域模糊处理。',
          style: TextStyle(color: LoopwayColors.muted, fontSize: 13, height: 1.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', style: TextStyle(color: LoopwayColors.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认分享', style: TextStyle(color: LoopwayColors.lime)),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;

    // 显示生成中。
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: LoopwayColors.lime),
      ),
    );
    try {
      final tid = claim.territoryIds.first;
      final url = await widget.pipeline.api.createSharePoster(
        tid,
        distanceM: claim.distanceM ?? 0,
      );
      if (url == null || url.isEmpty) throw Exception('海报生成失败');
      final resp = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) throw Exception('海报下载失败');
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/loopway_poster_$tid.png');
      await file.writeAsBytes(resp.bodyBytes);
      if (!mounted) return;
      Navigator.of(context).pop(); // 关闭 loading
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path)],
          text: '我在圈途上占领了一块领地，你也来玩吧！',
        ),
      );
    } catch (e) {
      if (mounted) Navigator.of(context).pop(); // 关闭 loading
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('分享失败：$e')),
        );
      }
    }
  }

  Future<void> _showSettlement(RunFinishResponse response) async {
    final request = widget.pipeline.lastFinishRequest;
    if (request == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: LoopwayColors.page2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: response.validity == RunValidity.valid
                        ? LoopwayColors.lime.withValues(alpha: 0.12)
                        : LoopwayColors.coral.withValues(alpha: 0.12),
                    border: Border.all(
                      color: response.validity == RunValidity.valid
                          ? LoopwayColors.lime
                          : LoopwayColors.coral,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      response.validity == RunValidity.valid
                          ? Icons.check
                          : Icons.close,
                      color: response.validity == RunValidity.valid
                          ? LoopwayColors.lime
                          : LoopwayColors.coral,
                      size: 30,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  response.validity.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: response.validity == RunValidity.valid
                        ? LoopwayColors.lime
                        : LoopwayColors.coral,
                  ),
                ),
                const SizedBox(height: 16),
                _detailRow(
                  '里程',
                  '${formatDistance((response.distanceM ?? 0) > 0 ? response.distanceM! : request.distanceM)} km',
                ),
                _detailRow('积分', '+${response.pointsDelta}'),
                _detailRow(
                  '领地',
                  response.territoryIds.isEmpty ? '—' : response.territoryIds.join(', '),
                ),
                _detailRow('reason_code', response.reasonCode ?? response.validity.code),
                if (response.validity != RunValidity.valid) ...<Widget>[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: LoopwayColors.amber.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: LoopwayColors.amber.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      response.validity == RunValidity.noClose
                          ? '尚未形成有效环：可回到起点附近闭合，或跑出轨迹交叉环（不必回起点）。补足后再结算，或终止本次圈地。'
                          : '${response.validity.label}。可返回继续采集真实轨迹，或终止本次圈地。',
                      style: const TextStyle(
                        fontSize: 11,
                        color: LoopwayColors.amber,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text(
                    'RunFinishRequest · P0 契约',
                    style: TextStyle(fontSize: 12, color: LoopwayColors.cyan),
                  ),
                  children: <Widget>[
                    SelectableText(
                      prettyJson(request.toJson()),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        color: LoopwayColors.ink,
                      ),
                    ),
                  ],
                ),
                if (widget.renewalTargetId != null) ...<Widget>[
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: LoopwayColors.cyan,
                      foregroundColor: LoopwayColors.page,
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      unawaited(_submitRenewal(widget.renewalTargetId!, response.runId));
                    },
                    child: const Text('用本次轨迹提交续期'),
                  ),
                ],
                const SizedBox(height: 12),
                if (response.validity != RunValidity.valid) ...<Widget>[
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: LoopwayColors.lime,
                      foregroundColor: LoopwayColors.page,
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      unawaited(widget.pipeline.resumeAfterFailedFinish());
                      final newId = widget.pipeline.snapshot.runId;
                      if (newId != null) _presence.setRun(newId);
                    },
                    child: const Text('返回继续圈地'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: LoopwayColors.coral,
                      side: const BorderSide(color: LoopwayColors.coral),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      unawaited(widget.pipeline.abandon());
                      _presence.stopRun();
                    },
                    child: const Text('终止本次圈地'),
                  ),
                ] else ...<Widget>[
                  if (_canSharePoster && response.territoryIds.isNotEmpty) ...<Widget>[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: LoopwayColors.lime,
                        foregroundColor: LoopwayColors.page,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () {
                        Navigator.of(context).pop();
                        unawaited(_shareClaimPoster(response));
                      },
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text(
                        '分享战绩海报',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: LoopwayColors.cyan,
                        foregroundColor: LoopwayColors.page,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('完成'),
                    ),
                  ),
                ],
                TextButton(
                  onPressed: () {
                    unawaited(Clipboard.setData(
                      ClipboardData(text: prettyJson(request.toJson())),
                    ));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('请求体已复制，可用于排障')),
                      );
                    }
                  },
                  child: const Text(
                    '复制请求体（排障）',
                    style: TextStyle(fontSize: 11, color: LoopwayColors.muted),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _submitRenewal(String territoryId, String runId) async {
    try {
      final result = await widget.pipeline.api.createRenewal(
        territoryId: territoryId,
        runId: runId,
      );
      if (!mounted) return;
      final accepted = result.accepted;
      if (accepted) {
        await showCelebration(
          context,
          title: '守护成功',
          subtitle: '第 ${result.seq} 次续期 · 领地保护已延长',
          points: result.pointsDelta,
          badgeLabel: result.seq >= 3 ? '坚守铭牌进度 +1' : null,
          icon: Icons.route_outlined,
        );
        return;
      }
      showDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          backgroundColor: LoopwayColors.page2,
          title: Text(
            accepted ? '续期成功' : '续期未通过',
            style: TextStyle(
              color: accepted ? LoopwayColors.lime : LoopwayColors.coral,
            ),
          ),
          content: Text(
            accepted
                ? '第 ${result.seq} 次续期 · +${result.pointsDelta} 积分 · 保护期重置 72 小时'
                : '原因：${result.rejectReason ?? "未知"} · 实际 ${result.actualKm.toStringAsFixed(1)}km / 门槛 ${result.requiredKm.toStringAsFixed(1)}km',
            style: const TextStyle(fontSize: 12, color: LoopwayColors.ink),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了', style: TextStyle(color: LoopwayColors.cyan)),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = '续期失败：$error');
    }
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: const TextStyle(fontSize: 12, color: LoopwayColors.muted)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: LoopwayColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, {bool accent = false}) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 7),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Column(
          children: <Widget>[
            FittedBox(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: accent ? LoopwayColors.lime : LoopwayColors.ink,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
          ],
        ),
      ),
    );
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(text, style: TextStyle(fontSize: 10, color: color)),
    );
  }

  /// 图标 + 小字按钮内容：传 icon 时上下排列，不传时退回纯文字。
  Widget _buttonChild(String label, IconData? icon, TextStyle textStyle) {
    if (icon == null) return Text(label, style: textStyle);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(icon, size: 20),
        const SizedBox(height: 2),
        Text(label, style: textStyle.copyWith(fontSize: 11)),
      ],
    );
  }

  Widget _primaryButton({
    required String label,
    required Color color,
    required VoidCallback onPressed,
    IconData? icon,
  }) {
    return SizedBox(
      height: icon == null ? 44 : 56,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: LoopwayColors.page,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
        onPressed: onPressed,
        child: _buttonChild(
          label,
          icon,
          const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }

  Widget _secondaryButton({
    required String label,
    required VoidCallback onPressed,
    IconData? icon,
  }) {
    return SizedBox(
      height: icon == null ? 44 : 56,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: LoopwayColors.ink,
          side: const BorderSide(color: LoopwayColors.line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
        onPressed: onPressed,
        child: _buttonChild(
          label,
          icon,
          const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  /// 放弃按钮：警示色描边，与暂停/结算区分，避免误触。
  Widget _dangerButton({
    required String label,
    required VoidCallback onPressed,
    IconData? icon,
  }) {
    return SizedBox(
      height: icon == null ? 44 : 56,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: LoopwayColors.coral,
          side: const BorderSide(color: LoopwayColors.coral),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
        onPressed: onPressed,
        child: _buttonChild(
          label,
          icon,
          const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  String get _wsStatusLabel {
    return switch (_wsStatus) {
      WsStatus.connected => 'LIVE',
      WsStatus.connecting => 'LINK…',
      WsStatus.disconnected => 'RETRY',
      WsStatus.disabled => 'MOCK',
    };
  }

  Color get _wsStatusColor {
    return switch (_wsStatus) {
      WsStatus.connected => LoopwayColors.cyan,
      WsStatus.connecting => LoopwayColors.amber,
      WsStatus.disconnected => LoopwayColors.danger,
      WsStatus.disabled => LoopwayColors.amber,
    };
  }

  Widget _glass({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(12),
    BorderRadius radius = const BorderRadius.all(Radius.circular(16)),
  }) {
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: LoopwayColors.glass2,
            borderRadius: radius,
            border: Border.all(color: LoopwayColors.line),
          ),
          child: child,
        ),
      ),
    );
  }
}
