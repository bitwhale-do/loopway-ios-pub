import 'dart:async';
import 'dart:ui' as ui;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../config/app_config.dart';
import '../models/presence.dart';
import '../models/territory.dart';
import '../models/track_point.dart';
import '../services/api_client.dart';
import '../services/presence_client.dart';
import '../services/ws_client.dart';
import '../utils/location_bbox.dart';
import '../theme/loopway_theme.dart';
import '../widgets/loopway_map_view.dart';

/// A1 领地首页：真实多边形地图 + 领地列表 + WS 增量 + 失守提醒。
class TerritoryHomePage extends StatefulWidget {
  const TerritoryHomePage({
    super.key,
    required this.api,
    required this.config,
    required this.ws,
    required this.onOpenDetail,
    required this.onGoRun,
    this.presence,
  });

  final ApiClient api;
  final AppConfig config;
  final TerritoryWsClient ws;
  final void Function(Territory territory) onOpenDetail;
  final VoidCallback onGoRun;
  final PresenceClient? presence;

  @override
  State<TerritoryHomePage> createState() => _TerritoryHomePageState();
}

class _TerritoryHomePageState extends State<TerritoryHomePage> {
  List<Territory> _territories = const <Territory>[];
  int _version = 0;
  bool _loading = true;
  String? _error;
  String? _selectedId;
  TerritoryEvent? _lostEvent;
  WsStatus _wsStatus = WsStatus.disconnected;
  StreamSubscription<TerritoryEvent>? _eventSub;
  StreamSubscription<WsStatus>? _statusSub;
  StreamSubscription<List<RunnerDot>>? _presenceSub;
  List<RunnerDot> _runners = const <RunnerDot>[];
  int _overflow = 0;

  /// 附近领地面板展开态（效果图：默认折叠成顶部小胶囊，不压屏幕中央）。
  bool _nearbyExpanded = false;
  // 底部领地统计条默认收起，把地图领地区域露出来；点击胶囊展开。
  bool _legendExpanded = false;

  @override
  void initState() {
    super.initState();
    _wsStatus = widget.ws.currentStatus;
    _statusSub = widget.ws.status.listen((status) {
      if (mounted) setState(() => _wsStatus = status);
    });
    _eventSub = widget.ws.events.listen(_applyEvent);
    final presence = widget.presence;
    if (presence != null) {
      _presenceSub = presence.dots.listen((dots) {
        if (!mounted) return;
        setState(() {
          _runners = dots;
          _overflow = presence.overflow;
        });
      });
    }
    widget.ws.onReconnect = () => unawaited(_load(incremental: true));
    unawaited(_load());
    // 首帧定位成功后 bbox 由默认成都切到真实坐标，需按新视野重载领地。
    widget.config.locationRevision.addListener(_onLocationChanged);
    // 昵称在「我的」页修改后，按新昵称重载领地铭牌。
    widget.config.profileRevision.addListener(_onProfileChanged);
    if (widget.ws.currentStatus == WsStatus.disconnected) {
      unawaited(widget.ws.connect());
    }
  }

  void _onLocationChanged() {
    if (!mounted) return;
    unawaited(_load());
  }

  void _onProfileChanged() {
    if (!mounted) return;
    unawaited(_load());
  }

  /// 领地查询视野：以定位点为中心扩到约 ±6.6km，覆盖同一城市内相隔数公里的领地。
  /// 定位 bbox 原本只有 ±1.2km，会漏掉 1~5km 外的领地（滑动地图也看不到）。
  List<double> get _territoryBbox {
    final b = widget.config.liveBbox;
    final centerLng = (b[0] + b[2]) / 2;
    final centerLat = (b[1] + b[3]) / 2;
    const span = 0.06; // 约 6.6km，覆盖服务半径内实际领地分布
    return <double>[
      centerLng - span,
      centerLat - span,
      centerLng + span,
      centerLat + span,
    ];
  }

  @override
  void dispose() {
    widget.config.locationRevision.removeListener(_onLocationChanged);
    widget.config.profileRevision.removeListener(_onProfileChanged);
    _eventSub?.cancel();
    _statusSub?.cancel();
    _presenceSub?.cancel();
    super.dispose();
  }

  Future<void> _load({bool incremental = false}) async {
    if (!mounted) return;
    setState(() {
      if (!incremental) _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.listTerritories(
        bbox: _territoryBbox,
        version: incremental ? _version : 0,
      );
      if (!mounted) return;
      setState(() {
        _version = result.version > _version ? result.version : _version;
        _territories = incremental
            ? _merge(_territories, result.territories)
            : result.territories;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  List<Territory> _merge(List<Territory> old, List<Territory> incoming) {
    final byId = <String, Territory>{for (final t in old) t.id: t};
    for (final t in incoming) {
      final existing = byId[t.id];
      if (existing == null || t.version >= existing.version) byId[t.id] = t;
    }
    final merged = byId.values.toList()
      ..sort((a, b) => (b.areaM2 ?? 0).compareTo(a.areaM2 ?? 0));
    return List<Territory>.unmodifiable(merged);
  }

  void _applyEvent(TerritoryEvent event) {
    if (!mounted) return;
    setState(() {
      if (event.isLost) {
        _lostEvent = event;
      }
      final id = event.territoryId;
      if (id.isEmpty) return;
      final index = _territories.indexWhere((t) => t.id == id);
      if (event.isUpdated) {
        final updated = Territory(
          id: id,
          geom: (event.data['geom'] as Map?)?.cast<String, dynamic>() ??
              <String, dynamic>{},
          status: event.data['status'] as String? ?? 'PROTECTED',
          version: event.version,
          areaM2: (event.data['area_m2'] as num?)?.toInt(),
          ownerCode: event.data['owner_code'] as String?,
          ownerNickname: event.data['owner_nickname'] as String?,
          badgeTier: event.data['badge_tier'] as String? ?? 'NONE',
          protectedUntil: event.data['protected_until'] as String?,
        );
        if (index < 0) {
          _territories = _merge(_territories, <Territory>[updated]);
        } else if (updated.version >= _territories[index].version) {
          final next = List<Territory>.of(_territories)..[index] = updated;
          _territories = List<Territory>.unmodifiable(next);
        }
      } else if (event.isLost && index >= 0) {
        final old = _territories[index];
        final next = List<Territory>.of(_territories)
          ..[index] = Territory(
            id: old.id,
            geom: old.geom,
            status: 'OPEN',
            version: event.version > old.version ? event.version : old.version,
            areaM2: old.areaM2,
            ownerCode: old.ownerCode,
            badgeTier: old.badgeTier,
            protectedUntil: null,
          );
        _territories = List<Territory>.unmodifiable(next);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned.fill(
            child: LoopwayMapView(
              config: widget.config,
              bbox: widget.config.liveBbox,
              territories: _territories,
              points: const <TrackPoint>[],
              selectedId: _selectedId,
              highlightId: _lostEvent?.territoryId,
              runners: _runners,
              overflow: _overflow,
              onTerritoryTap: (id) {
                Territory? hit;
                for (final t in _territories) {
                  if (t.id == id) {
                    hit = t;
                    break;
                  }
                }
                if (hit != null) {
                  setState(() => _selectedId = id);
                  widget.onOpenDetail(hit);
                }
              },
              onFallbackTap: _pickTerritory,
            ),
          ),
          // 占领者铭牌已由地图层按真实经纬度绘制（锚定领地中心，随滑动/缩放贴合）。
          _buildTopBar(),
          if (widget.config.locationStatus == 'unavailable') _buildCityClosedBanner(),
          if (widget.config.locationStatus == 'manual') _buildManualBanner(),
          if (_lostEvent != null) _buildLostBanner(),
          if (_nearbyExpanded) _buildNearbyOverlay(),
          _buildNearbyCapsule(),
          _buildLegendStrip(),
        ],
      ),
    );
  }

  /// 底部统计：默认收成小胶囊（露出地图领地区域），点击展开三块数据。
  Widget _buildLegendStrip() {
    if (!_legendExpanded) {
      return Positioned(
        left: 12,
        bottom: 76,
        child: GestureDetector(
          onTap: () => setState(() => _legendExpanded = true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: LoopwayColors.glass2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.map_outlined, size: 14, color: LoopwayColors.lime),
                const SizedBox(width: 6),
                Text(
                  '我的领地 ${_territories.length} 块',
                  style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.keyboard_arrow_up, size: 14, color: LoopwayColors.muted),
              ],
            ),
          ),
        ),
      );
    }
    return Positioned(
      left: 12,
      right: 12,
      bottom: 76,
      child: GestureDetector(
        onTap: () => setState(() => _legendExpanded = false),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: LoopwayColors.page.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              _legendItem('我的领地', '${_territories.length} 块', LoopwayColors.lime),
              const SizedBox(width: 8),
              _legendItem('本周续航', '6 天', LoopwayColors.cyan),
              const SizedBox(width: 8),
              _legendItem('防守积分', '+240', LoopwayColors.amber),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legendItem(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: LoopwayColors.glass,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: LoopwayColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(label, style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
            const SizedBox(height: 2),
            Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      ),
    );
  }

  /// 附近领地折叠胶囊（默认态，居中偏上，不再压屏幕中间）。
  Widget _buildNearbyCapsule() {
    if (_nearbyExpanded || !widget.config.cityOpen) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      top: 112,
      child: Center(
        child: GestureDetector(
          onTap: () => setState(() => _nearbyExpanded = true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: LoopwayColors.glass2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.location_on_outlined, size: 14, color: LoopwayColors.lime),
                const SizedBox(width: 6),
                Text(
                  '附近领地 ${_territories.length}',
                  style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.keyboard_arrow_down, size: 14, color: LoopwayColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 展开态：顶部下拉卡片列表，地图仍可见。
  Widget _buildNearbyOverlay() {
    return Positioned(
      left: 16,
      right: 16,
      top: 8,
      child: _glass(
        radius: BorderRadius.circular(16),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.location_on_outlined, size: 15, color: LoopwayColors.lime),
                const SizedBox(width: 6),
                const Text(
                  '附近领地',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: LoopwayColors.ink),
                ),
                const Text(
                  ' · 点击查看详情',
                  style: TextStyle(fontSize: 10, color: LoopwayColors.muted),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => setState(() => _nearbyExpanded = false),
                  child: const Icon(Icons.keyboard_arrow_up, size: 16, color: LoopwayColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator(color: LoopwayColors.lime)),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(_error!, style: const TextStyle(fontSize: 11, color: LoopwayColors.danger)),
              )
            else if (_territories.isEmpty)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('附近暂无领地，去圈下第一块吧',
                    style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
              )
            else
              ..._territories.take(5).map((t) => _nearbyRow(t)),
          ],
        ),
      ),
    );
  }

  Widget _nearbyRow(Territory t) {
    final color = t.status == 'OPEN' ? LoopwayColors.coral : LoopwayColors.lime;
    return GestureDetector(
      onTap: () {
        setState(() => _nearbyExpanded = false);
        widget.onOpenDetail(t);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: <Widget>[
            Icon(Icons.blur_circular, size: 13, color: color),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                '${t.ownerNickname ?? t.ownerCode ?? '无主'} 的领地',
                style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
              ),
            ),
            Text(
              '${((t.areaM2 ?? 0) / 10000).toStringAsFixed(1)} 万㎡',
              style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  void _pickTerritory(Offset local) {
    final size = MediaQuery.sizeOf(context);
    if (local.dy > size.height * 0.58) return;
    final bbox = widget.config.liveBbox;
    final lng = bbox[0] + local.dx / size.width * (bbox[2] - bbox[0]);
    final lat = bbox[1] + (1 - local.dy / size.height) * (bbox[3] - bbox[1]);
    Territory? hit;
    for (final t in _territories) {
      final b = _geomBounds(t.geom);
      if (b == null) continue;
      if (lng >= b[0] && lng <= b[2] && lat >= b[1] && lat <= b[3]) {
        hit = t;
        break;
      }
    }
    final selected = hit;
    if (selected != null) {
      setState(() => _selectedId = selected.id);
      widget.onOpenDetail(selected);
    }
  }

  List<double>? _geomBounds(Map<String, dynamic> geom) {
    final coords = geom['coordinates'];
    if (coords is! List || coords.isEmpty) return null;
    final ring = coords.first;
    if (ring is! List || ring.isEmpty) return null;
    var minLng = double.infinity;
    var maxLng = -double.infinity;
    var minLat = double.infinity;
    var maxLat = -double.infinity;
    for (final p in ring) {
      if (p is! List || p.length < 2) continue;
      final lng = (p[0] as num?)?.toDouble();
      final lat = (p[1] as num?)?.toDouble();
      if (lng == null || lat == null) continue;
      minLng = minLng < lng ? minLng : lng;
      maxLng = maxLng > lng ? maxLng : lng;
      minLat = minLat < lat ? minLat : lat;
      maxLat = maxLat > lat ? maxLat : lat;
    }
    if (!minLng.isFinite) return null;
    return <double>[minLng, minLat, maxLng, maxLat];
  }

  /// 地图内城市标签：跟随真实定位状态，不再写死默认城市。
  String _cityLabel() {
    final c = widget.config;
    switch (c.locationStatus) {
      case 'locating':
        return '定位中…';
      case 'failed':
        // 失败态绝不显示 cityName：MIUI 缓存坐标可能是旧的成都。
        return '未定位 · 选城市';
      case 'manual':
        return c.cityName;
      case 'unavailable':
      case 'ready':
      default:
        return c.cityName;
    }
  }

  void _onLocationTap() {
    final status = widget.config.locationStatus;
    if (status == 'manual') {
      unawaited(_showCityPicker());
      return;
    }
    if (status == 'failed' || status == 'unavailable') {
      _showLocationDiagnostic();
      return;
    }
    unawaited(LocationBootstrap.apply(widget.config, api: widget.api));
  }

  void _showLocationDiagnostic() {
    final c = widget.config;
    final coord = c.currentLng == null
        ? '无'
        : '${c.currentLat!.toStringAsFixed(5)}, ${c.currentLng!.toStringAsFixed(5)}';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('定位诊断'),
        content: SingleChildScrollView(
          child: Text(
            '状态：${c.locationStatus}\n'
            '提示：${c.locationError ?? '—'}\n'
            '坐标：$coord\n'
            '明细：${c.locationDiagnostic ?? '—'}\n'
            '定位源：系统 LocationManager（已绕过 Google 服务）\n\n'
            '定位不到可以直接选择已开通城市先体验。\n\n'
            '红米 / MIUI 请依次确认：\n'
            '1. 系统设置 → 定位：开启，模式选「高精度」（GPS + 网络）\n'
            '2. 设置 → 应用设置 → 圈途 → 权限 → 位置信息：选「仅在使用中允许」\n'
            '3. 关闭省电模式，把圈途设为「无限制」\n'
            '4. 到室外或窗边后点「重试」',
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(_showCityPicker());
            },
            child: const Text('选择城市'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(Geolocator.openLocationSettings());
            },
            child: const Text('定位设置'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(Geolocator.openAppSettings());
            },
            child: const Text('权限设置'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(LocationBootstrap.apply(widget.config, api: widget.api));
            },
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  /// 定位失败时的兜底：从服务端已开通城市里手动选一个，立即切换视野。
  Future<void> _showCityPicker() async {
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    List<OpenCity> cities;
    try {
      cities = await widget.api.openCities();
    } catch (e) {
      if (mounted) Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('城市列表加载失败：$e')));
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    if (cities.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('暂无已开通城市，请稍后再试')));
      return;
    }
    final picked = await showDialog<OpenCity>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择已开通城市'),
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 10),
            child: Text(
              '定位不到时可手动切换城市浏览与体验；占领结果仍以实际跑步轨迹为准。',
              style: TextStyle(fontSize: 11, color: LoopwayColors.muted),
            ),
          ),
          ...cities.map(
            (c) => SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(c),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  '${c.displayName}（服务半径 ${c.serviceKm.round()} km）',
                  style: const TextStyle(fontSize: 13, color: LoopwayColors.ink),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (picked == null || picked.lng == null || picked.lat == null) return;
    widget.config.applyManualCity(
      picked.name,
      picked.lng!,
      picked.lat!,
      province: picked.province,
    );
    // 手动选城市同样写回账号，后台按所选已开通城市展示；占领仍按真实轨迹判定。
    unawaited(widget.api.updateMyCity(cityId: picked.id));
    await _load();
  }

  /// 手动选择城市后的醒目提示，明确非实时定位，可随时重新定位。
  Widget _buildManualBanner() {
    return Positioned(
      top: 96,
      left: 14,
      right: 14,
      child: _glass(
        radius: BorderRadius.circular(14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            const Icon(Icons.alt_route, size: 16, color: LoopwayColors.cyan),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '手动选择城市 · 非实时定位',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: LoopwayColors.ink,
                ),
              ),
            ),
            InkWell(
              onTap: () => unawaited(
                LocationBootstrap.apply(widget.config, api: widget.api),
              ),
              child: const Text(
                '重新定位',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: LoopwayColors.lime,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final label = switch (_wsStatus) {
      WsStatus.connected => 'LIVE',
      WsStatus.connecting => 'LINK…',
      WsStatus.disconnected => 'RETRY',
      WsStatus.disabled => 'MOCK',
    };
    return Positioned(
      top: 10,
      left: 14,
      right: 14,
      child: Row(
        children: <Widget>[
          _glass(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.map_outlined, size: 14, color: LoopwayColors.lime),
                const SizedBox(width: 6),
                const Text(
                  '领地地图',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: LoopwayColors.ink,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          // 城市定位标签：点击可重试定位；定位失败不再显示默认"成都"。
          _glass(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            child: InkWell(
              onTap: _onLocationTap,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(Icons.location_city_outlined, size: 13, color: LoopwayColors.cyan),
                  const SizedBox(width: 5),
                  Text(
                    _cityLabel(),
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.ink),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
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
                    color: _wsStatus == WsStatus.connected
                        ? LoopwayColors.cyan
                        : LoopwayColors.amber,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: LoopwayColors.cyan,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _glass(
            padding: const EdgeInsets.all(8),
            child: InkWell(
              onTap: () => unawaited(_load()),
              child: const Icon(Icons.refresh, size: 15, color: LoopwayColors.ink),
            ),
          ),
        ],
      ),
    );
  }

  /// 未开通城市醒目提示：明确定位到了哪里，但当前不能占领。
  Widget _buildCityClosedBanner() {
    return Positioned(
      top: 96,
      left: 14,
      right: 14,
      child: _glass(
        radius: BorderRadius.circular(14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: const Row(
          children: <Widget>[
            Icon(Icons.lock_outline, size: 16, color: LoopwayColors.amber),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '暂未开通，无法占领',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: LoopwayColors.ink,
                ),
              ),
            ),
            Text(
              '可先浏览地图',
              style: TextStyle(fontSize: 10, color: LoopwayColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLostBanner() {
    return Positioned(
      top: 62,
      left: 14,
      right: 14,
      child: _glass(
        radius: BorderRadius.circular(16),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: <Widget>[
            const Icon(Icons.notifications_active, size: 16, color: LoopwayColors.coral),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '一块领地保护到期，已开放重新圈地',
                style: TextStyle(fontSize: 11, color: LoopwayColors.ink),
              ),
            ),
            InkWell(
              onTap: () {
                if (!widget.config.cityOpen) return;
                widget.onGoRun();
              },
              child: const Text(
                '去圈地',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: LoopwayColors.lime,
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => setState(() => _lostEvent = null),
              child: const Icon(Icons.close, size: 14, color: LoopwayColors.muted),
            ),
          ],
        ),
      ),
    );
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
