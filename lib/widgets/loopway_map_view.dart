import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart';
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';

import '../config/app_config.dart';
import '../models/presence.dart';
import '../models/territory.dart';
import '../models/track_point.dart';
import '../theme/loopway_theme.dart';
import '../utils/coord.dart';
import '../utils/geo.dart' as geo_util;
import 'presence_painter.dart';
import 'territory_map_painter.dart';
import 'track_map_painter.dart';

/// 地图上的补给标记点：标记成功后立即落在真实 GPS 坐标上。
class SupplyMapPin {
  const SupplyMapPin({
    required this.lng,
    required this.lat,
    required this.name,
    required this.points,
    this.pending = false,
  });

  final double lng;
  final double lat;
  final String name;
  final int points;
  final bool pending;
}

/// 地图抽象层：配置百度地图后用真实底图绘制领地与轨迹，
/// 否则回退到 CustomPainter 占位层（不需要任何 API Key）。
class LoopwayMapView extends StatefulWidget {
  const LoopwayMapView({
    super.key,
    required this.config,
    required this.bbox,
    required this.territories,
    required this.points,
    this.selectedId,
    this.highlightId,
    this.dashPhase = 0,
    this.showStaticTerritories = true,
    this.runners = const <RunnerDot>[],
    this.overflow = 0,
    this.supplyPins = const <SupplyMapPin>[],
    this.claimLabel,
    this.onClaimTap,
    this.onTerritoryTap,
    this.onFallbackTap,
  });

  final AppConfig config;
  final List<double> bbox;
  final List<Territory> territories;
  final List<TrackPoint> points;
  final String? selectedId;
  final String? highlightId;
  final double dashPhase;
  final bool showStaticTerritories;
  final List<RunnerDot> runners;
  final int overflow;
  final List<SupplyMapPin> supplyPins;

  /// 圈地成功后的领地标签（如"我的领地"），落在轨迹质心，点击查看详情。
  final String? claimLabel;
  final VoidCallback? onClaimTap;
  final void Function(String territoryId)? onTerritoryTap;
  final void Function(Offset localPosition)? onFallbackTap;

  @override
  State<LoopwayMapView> createState() => _LoopwayMapViewState();
}

class _LoopwayMapViewState extends State<LoopwayMapView> {
  BMFMapController? _controller;
  final List<String> _overlayIds = <String>[];
  /// Marker 必须用对象删除（removeMarker 传 toMap），removeOverlay(id) 对 marker 无效，
  /// 旧实现只存 id 导致每次渲染累积一个跑者图标。
  final List<BMFMarker> _markers = <BMFMarker>[];
  final Map<String, String> _overlayToTerritory = <String, String>{};
  /// P58：marker 点击回调传回的 identifier -> 领地 id。
  /// 铭牌是 marker，不走 overlay 点击回调；用 identifier 精确反查，避免依赖 SDK 内部 id。
  final Map<String, String> _markerIdentifierToTerritory = <String, String>{};

  bool get _useBaidu => widget.config.baiduMapEnabled;

  /// 已定稿的 AI 跑者图标缓存；每个新采样点都会重新落图，
  /// 因此小人会沿真实 GPS 轨迹移动。
  Uint8List? _runnerIconBytes;

  /// 定位完成后 AppConfig 原地更新并广播 revision。地图必须自己监听，
  /// 因为领地页的 _load 只刷新领地数据，不会让本组件的覆盖层条件成立。
  int _locationTick = -1;

  /// 已按定位坐标回中过的位置。用于消除"定位完成"与"地图 controller 就绪"
  /// 的竞态：任何一端晚到时都会用最新定位坐标补一次回中，且不重复回中。
  List<double>? _centeredLocation;

  /// 覆盖层渲染串行化：定位广播、轨迹采样、tab 重建可能同时触发，
  /// 并发 add/removeOverlay 会互相踩掉，曾导致"标记一直不出现"。
  Future<void> _renderChain = Future<void>.value();

  /// 用户是否手动缩放过地图。一旦手动缩放，运动中只平移不重置缩放，
  /// 否则每次采样都会把地图拉回自动级别，用户放大后立刻被缩回去。
  bool _userZoomed = false;
  double? _lastAutoZoom;

  @override
  void initState() {
    super.initState();
    _locationTick = widget.config.locationRevision.value;
    widget.config.locationRevision.addListener(_onLocationRevision);
  }

  void _onLocationRevision() {
    if (!mounted) return;
    final tick = widget.config.locationRevision.value;
    if (tick == _locationTick) return;
    _locationTick = tick;
    // 首帧真实定位 / 手动选城市 / 定位失败都要重新落标记并回中。
    setState(() {});
    unawaited(_renderOverlays());
    unawaited(_centerOnLocation());
  }

  /// 当前位置：运动中取最后一个真实轨迹点；静止/领地页取全局定位坐标。
  /// 领地页 points 恒为空，旧实现只认 points，因此永远不显示"我的位置"。
  List<double>? _me() => _meOf(widget);

  List<double>? _meOf(LoopwayMapView view) {
    if (view.points.isNotEmpty) {
      final p = view.points.last;
      return <double>[p.lng, p.lat];
    }
    final lng = view.config.currentLng;
    final lat = view.config.currentLat;
    if (lng == null || lat == null) return null;
    return <double>[lng, lat];
  }

  bool _sameLocation(List<double>? a, List<double>? b) {
    if (a == null || b == null) return a == null && b == null;
    return a[0] == b[0] && a[1] == b[1];
  }

  @override
  void didUpdateWidget(covariant LoopwayMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = _controller;
    if (_useBaidu && controller != null) {
      // 首帧定位完成后 bbox 切到真实坐标；运动中最后一个真实采样点即当前位置，
      // 地图必须持续跟随并自动缩放，否则轨迹会跑出视野、看起来像"没有轨迹"。
      final bboxChanged = oldWidget.bbox[0] != widget.bbox[0] ||
          oldWidget.bbox[1] != widget.bbox[1];
      final meChanged =
          !_sameLocation(_meOf(oldWidget), _meOf(widget));
      final lastChanged = widget.points.isNotEmpty &&
          (oldWidget.points.isEmpty ||
              oldWidget.points.last.lng != widget.points.last.lng ||
              oldWidget.points.last.lat != widget.points.last.lat);
      if (oldWidget.claimLabel != widget.claimLabel) {
        unawaited(_renderOverlays());
      }
      if (bboxChanged || lastChanged || meChanged) {
        // 用户手动缩放后，运动中只把视野平移到当前位置，绝不重置 zoom。
        // 否则每 2 秒一次采样都会把地图拉回自动级别，放大后立刻被缩回去。
        if (_userZoomed) {
          unawaited(_panToMe(animate: lastChanged));
        } else {
          unawaited(_centerOnMe(animate: lastChanged || meChanged));
        }
      }
    }
    if (_useBaidu &&
        (oldWidget.territories != widget.territories ||
            oldWidget.points != widget.points ||
            oldWidget.selectedId != widget.selectedId ||
            oldWidget.highlightId != widget.highlightId ||
            oldWidget.runners != widget.runners ||
            oldWidget.overflow != widget.overflow ||
            oldWidget.supplyPins != widget.supplyPins ||
            !_sameLocation(_meOf(oldWidget), _meOf(widget)))) {
      unawaited(_renderOverlays());
    }
  }

  /// 根据真实轨迹跨度自动选缩放级别，保证轨迹与当前位置同屏可见。
  double _zoomForTrack() {
    final pts = widget.points;
    if (pts.length < 2) return 17;
    var minLng = pts.first.lng;
    var maxLng = pts.first.lng;
    var minLat = pts.first.lat;
    var maxLat = pts.first.lat;
    for (final p in pts) {
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
    }
    final midLat = (minLat + maxLat) / 2;
    final lngSpanM =
        (maxLng - minLng) * 111320 * math.cos(midLat * math.pi / 180).abs();
    final latSpanM = (maxLat - minLat) * 111320;
    final span = math.max(lngSpanM, latSpanM);
    if (span < 80) return 18;
    if (span < 200) return 17;
    if (span < 500) return 16;
    if (span < 1200) return 15;
    if (span < 2600) return 14;
    if (span < 5500) return 13;
    return 12;
  }

  @override
  Widget build(BuildContext context) {
    if (_useBaidu) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          BMFMapWidget(
            onBMFMapCreated: _onMapCreated,
            mapOptions: _mapOptions(),
          ),
          // 领地页与圈地页共用：用户手动拖动地图后一键回到真实位置。
          Positioned(
            right: 14,
            top: 96,
            child: _recenterButton(),
          ),
        ],
      );
    }
    return GestureDetector(
      onTapDown: widget.onFallbackTap == null
          ? null
          : (details) => widget.onFallbackTap!(details.localPosition),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          CustomPaint(
            painter: widget.points.isEmpty
                ? TerritoryMapPainter(
                    bbox: widget.bbox,
                    territories: widget.territories,
                    selectedId: widget.selectedId,
                    highlightId: widget.highlightId,
                    dashPhase: widget.dashPhase,
                  )
                : TrackMapPainter(
                    points: widget.points,
                    dashPhase: widget.dashPhase,
                    isClosed: widget.highlightId == 'closed',
                    showStaticTerritories: widget.showStaticTerritories,
                  ),
            child: const SizedBox.expand(),
          ),
          IgnorePointer(
            child: CustomPaint(
              painter: PresencePainter(
                dots: widget.runners,
                bbox: widget.bbox,
                points: widget.points,
                overflow: widget.overflow,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }

  BMFMapOptions _mapOptions() {
    final bbox = widget.bbox;
    final me = _me();
    final double lng = me?[0] ?? (bbox[0] + bbox[2]) / 2;
    final double lat = me?[1] ?? (bbox[1] + bbox[3]) / 2;
    final center = LoopwayCoord.wgs84ToBd09(lng, lat);
    return BMFMapOptions(
      mapType: BMFMapType.Standard,
      // 有真实坐标时直接放大到街道级，用户打开地图即可看到自己所在位置。
      zoomLevel: me != null ? 18 : 13,
      center: BMFCoordinate(center.lat, center.lng),
      mapPadding: BMFEdgeInsets(top: 0, left: 0, right: 0, bottom: 0),
    );
  }

  /// 悬浮回中按钮：滑动/缩放后重新定位到"我"。
  Widget _recenterButton() {
    final hasFix = _me() != null;
    return GestureDetector(
      onTap: () async {
        await _centerOnMe(animate: true);
        // 回中时补一次落图，防止早期 marker 因地图未就绪而丢失。
        await _renderOverlays();
      },
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: LoopwayColors.glass2,
          shape: BoxShape.circle,
          border: Border.all(
            color: hasFix
                ? LoopwayColors.lime.withValues(alpha: 0.75)
                : LoopwayColors.line,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: hasFix
                  ? LoopwayColors.lime.withValues(alpha: 0.22)
                  : Colors.black.withValues(alpha: 0.2),
              blurRadius: 14,
            ),
          ],
        ),
        child: Icon(
          hasFix ? Icons.my_location : Icons.location_searching,
          color: hasFix ? LoopwayColors.lime : LoopwayColors.muted,
          size: 21,
        ),
      ),
    );
  }

  /// 按"定位坐标"（config.currentLng/Lat）回中，而非轨迹点。
  /// 首屏竞态：定位广播可能早于地图 controller 就绪，也可能晚于。
  /// 这里配合 _onMapCreated 的兜底，保证两端任一晚到都会补一次回中；
  /// 且只在目标坐标变化时回中，避免定位心跳频繁重置视野。
  Future<void> _centerOnLocation({bool force = false}) async {
    final me = _me();
    if (me == null) return;
    if (!force && _sameLocation(_centeredLocation, me)) return;
    _centeredLocation = <double>[me[0], me[1]];
    await _centerOnMe(animate: true);
  }

  /// 把视野拉回当前真实位置；无定位时退回城市 bbox 中心。
  Future<void> _centerOnMe({required bool animate}) async {
    final controller = _controller;
    if (controller == null) return;
    final me = _me();
    final double lng;
    final double lat;
    if (me != null) {
      lng = me[0];
      lat = me[1];
    } else {
      lng = (widget.bbox[0] + widget.bbox[2]) / 2;
      lat = (widget.bbox[1] + widget.bbox[3]) / 2;
    }
    final bd = LoopwayCoord.wgs84ToBd09(lng, lat);
    // 默认放大一档：街道级 18，能看清跑的路线，小人不再是一坨。
    final zoom = me != null && widget.points.isEmpty
        ? 18.0
        : (_zoomForTrack() + 1).clamp(0.0, 20.0).toDouble();
    _lastAutoZoom = zoom;
    await controller.setNewLatLngZoom(
      coordinate: BMFCoordinate(bd.lat, bd.lng),
      zoom: zoom,
      animateDurationMs: animate ? 300 : null,
    );
  }

  /// 只平移视野，保持用户手动设定的缩放级别。
  Future<void> _panToMe({required bool animate}) async {
    final controller = _controller;
    if (controller == null) return;
    final me = _me();
    if (me == null) return;
    final bd = LoopwayCoord.wgs84ToBd09(me[0], me[1]);
    await controller.setCenterCoordinate(
      BMFCoordinate(bd.lat, bd.lng),
      animate,
    );
  }

  /// 检测用户是否手动缩放：当前缩放与上次自动设置值不同即判定为手动。
  Future<void> _detectUserZoom() async {
    final controller = _controller;
    if (controller == null || _userZoomed) return;
    final zoom = await controller.getZoomLevel();
    final auto = _lastAutoZoom;
    if (zoom != null && auto != null && (zoom - auto).abs() > 0.3) {
      _userZoomed = true;
    }
  }

  /// P58：统一处理地图图元点击。marker 铭牌/多边形都能打开领地详情。
  void _handleOverlayTap(String? key) {
    if (key == null || key.isEmpty) return;
    if (key == '__claim__') {
      widget.onClaimTap?.call();
      return;
    }
    widget.onTerritoryTap?.call(key);
  }

  void _onMapCreated(BMFMapController controller) {
    _controller = controller;
    // 多边形点击：蓝色/彩色圈体本身。
    controller.setMapOnClickedOverlayCallback(callback: (BMFOverlay overlay) {
      _handleOverlayTap(_overlayToTerritory[overlay.id]);
    });
    // P58：铭牌是 marker，必须单独注册点击回调，否则点名字无反应。
    // 用 identifier（owner-tag-<territoryId> / loopway-claim-tag）精确解析。
    controller.setMapClickedMarkerCallback(callback: (BMFMarker marker) {
      final ident = marker.identifier ?? '';
      if (ident == 'loopway-claim-tag') {
        _handleOverlayTap('__claim__');
        return;
      }
      final tid = _markerIdentifierToTerritory[ident];
      if (tid != null) {
        _handleOverlayTap(tid);
        return;
      }
      // identifier 缺失时退回 marker.id 映射（兼容 SDK 只回传 id 的情形）。
      _handleOverlayTap(_overlayToTerritory[marker.id]);
    });
    // 用户双击/点击地图后检测缩放是否已被手动改变。
    controller.setMapOnDoubleClickCallback(callback: (_) => unawaited(_detectUserZoom()));
    controller.setMapOnLongClickCallback(callback: (_) => unawaited(_detectUserZoom()));
    unawaited(_renderOverlays());
    // controller 一就绪就按定位坐标回中：若定位广播早于地图创建，这里补上，
    // 避免视野停在初始 bbox（成都）而顶栏已是真实位置（潮州）。
    unawaited(_centerOnLocation());
    // 原生地图首帧未 ready 时第一批 marker / setCenter 可能被丢弃，延迟补落一次。
    // 个性化降噪样式同样需要地图 ready 后再设，失败只告警不影响底图。
    unawaited(Future<void>.delayed(const Duration(milliseconds: 600), () async {
      if (!mounted || _controller != controller) return;
      await _applyMapStyle(controller);
      await _renderOverlays();
      // force：即使此前已按相同坐标回中过，也要在首帧 ready 后强制重设一次，
      // 覆盖 controller 刚创建时 setCenter 被 SDK 丢弃的情形。
      await _centerOnLocation(force: true);
    }));
  }

  /// 应用百度个性化地图样式（降噪底图）。
  /// 默认两个开关都为空 → 完全不生效，与未接入前行为一致。
  /// 优先级：本地 .sty 文件 > 在线样式 ID。任何失败都被吞掉只打日志，
  /// 保证样式异常时仍回退普通地图，不影响领地/轨迹等核心功能。
  Future<void> _applyMapStyle(BMFMapController controller) async {
    final asset = widget.config.mapStyleAsset;
    final styleId = widget.config.mapStyleId;
    if (asset.isEmpty && styleId.isEmpty) return;
    try {
      bool ok = false;
      if (asset.isNotEmpty) {
        // mode=0：加载本地样式文件（路径为 assets 内相对路径）。
        ok = await controller.setCustomMapStyle(asset, 0);
        debugPrint('[loopway-map] 本地降噪样式 $asset => $ok');
      }
      if (!ok && styleId.isNotEmpty) {
        ok = await controller.setCustomMapStyleWithOptionPath(
          customMapStyleOption: BMFCustomMapStyleOption(
            customMapStyleID: styleId,
          ),
          preload: (_) {},
          success: (_) {},
          error: (code, path) {
            debugPrint('[loopway-map] 在线降噪样式加载失败 code=$code path=$path');
          },
        );
        debugPrint('[loopway-map] 在线降噪样式 $styleId => $ok');
      }
      if (ok) {
        await controller.setCustomMapStyleEnable(true);
      }
    } catch (e) {
      debugPrint('[loopway-map] 个性化样式应用异常（已忽略）: $e');
    }
  }

  Future<void> _renderOverlays() {
    final job = _renderChain.then((_) => _renderOverlaysNow());
    _renderChain = job.catchError((_) {});
    return job;
  }

  /// 单条覆盖层失败不能拖垮整批：v28 就是 addPolyline 抛一次异常，
  /// 导致后面的跑者 marker 没落图，用户看到"轨迹和小人一起消失"。
  Future<void> _safe(String label, Future<void> Function() job) async {
    try {
      await job();
    } catch (error) {
      debugPrint('[loopway-map] $label 失败: $error');
    }
  }

  Future<void> _renderOverlaysNow() async {
    final controller = _controller;
    if (controller == null) return;
    for (final id in _overlayIds) {
      await _safe('removeOverlay $id', () => controller.removeOverlay(id));
    }
    for (final marker in _markers) {
      await _safe('removeMarker', () => controller.removeMarker(marker));
    }
    _overlayIds.clear();
    _markers.clear();
    _overlayToTerritory.clear();
    _markerIdentifierToTerritory.clear();

    final closed = widget.highlightId == 'closed';
    // 仅渲染层消除 GPS 回摆尖刺（走出又折回的小折线）；
    // 采集/上传/结算仍用原始点，保证反作弊证据链完整。
    final renderPoints = _despikeForRender(widget.points);
    final lineCoords = renderPoints
        .map((p) {
          final bd = LoopwayCoord.wgs84ToBd09(p.lng, p.lat);
          return BMFCoordinate(bd.lat, bd.lng);
        })
        .toList(growable: false);

    // 1) 已有领地多边形（静态数据）
    for (final territory in widget.territories) {
      final coords = _ringOf(territory.geom);
      if (coords.length < 4) continue;
      final selected = territory.id == widget.selectedId;
      final lost = territory.id == widget.highlightId;
      // F4：阵营色优先；T1 无阵营按 id 哈希取低饱和色板，形成多色拼块（不再统一状态色）。
      final factionColor = _parseHexColor(territory.factionColor);
      final color = lost
          ? LoopwayColors.coral
          : factionColor ?? _paletteColorFor(territory.id);
      final polygon = BMFPolygon(
        coordinates: coords,
        strokeColor: color,
        width: lost ? 4 : selected ? 3 : 2,
        clickable: true,
        // 填充更透、边界更清楚：常态 0.18；选中 0.32 高亮。
        fillColor: color.withValues(alpha: selected ? 0.32 : 0.18),
      );
      await _safe('addPolygon ${territory.id}', () async {
        await controller.addPolygon(polygon);
        _overlayIds.add(polygon.id);
        _overlayToTerritory[polygon.id] = territory.id;
      });

      // T4-B：3D 领地棱柱（BMFPrismOverlay），形状用同一份真实几何。
      // 默认关闭；开启时叠加在 2D 面之上，高度按面积开方缩放，失败只跳过不影响 2D。
      if (widget.config.map3dEnabled && coords.length > 3 && !lost) {
        final heightM = (math.sqrt((territory.areaM2 ?? 1000) / 1000.0) * 8)
            .clamp(40.0, 200.0)
            .round();
        final prism = BMFPrismOverlay.colorPrismOverlay(
          coordinates: coords,
          topFaceColor: color.withValues(alpha: 0.85),
          sideFaceColor: color.withValues(alpha: 0.55),
          height: heightM,
          zIndex: 3,
        );
        await _safe('addPrism ${territory.id}', () async {
          final ok = await controller.addPrismOverlay(prism);
          if (ok) _overlayIds.add(prism.id);
        });
      }

      // 领地铭牌：锚定几何中心，随地图滑动/缩放永远贴合领地（不用屏幕悬浮层）。
      if (widget.showStaticTerritories) {
        final center = _geomCenterWgs84(territory.geom);
        if (center != null) {
          // P58：到期领地铭牌显示"无主 · 可占领"，不暴露原归属。
          final owner = territory.isClaimable
              ? '无主 · 可占领'
              : (territory.ownerNickname ?? territory.ownerCode ?? '无主');
          final short = owner.length > 8 ? '${owner.substring(0, 8)}…' : owner;
          // T1：阵营简称 + 等级头衔（服务端下发），简化标示为「阵营·头衔 昵称」。
          // 无阵营/无头衔时自动省略对应段，铭牌始终简短可读。
          final parts = <String>[];
          if (territory.factionShort.isNotEmpty) parts.add(territory.factionShort);
          if (territory.badgeTier.isNotEmpty && territory.badgeTier != 'NONE') {
            parts.add(territory.badgeTier);
          }
          final badge = parts.isEmpty ? '' : '[${parts.join('·')}] ';
          final tagLabel = '$badge$short的领地';
          final cBd = LoopwayCoord.wgs84ToBd09(center[0], center[1]);
          final tag = BMFMarker.iconData(
            position: BMFCoordinate(cBd.lat, cBd.lng),
            iconData: await _claimTagIcon(label: tagLabel, accent: color),
            identifier: 'owner-tag-${territory.id}',
            title: tagLabel,
            canShowCallout: false,
            enabled: true,
          );
          await _safe('addMarker owner-tag ${territory.id}', () async {
            await controller.addMarker(tag);
            _markers.add(tag);
            _overlayToTerritory[tag.id] = territory.id;
            // P58：IDENTIFIER 持久化反查，SDK 回调只保证回传 identifier 稳定。
            _markerIdentifierToTerritory['owner-tag-${territory.id}'] = territory.id;
          });
        }
      }
    }

    // 2) 闭合领地半透明遮罩
    if (closed && lineCoords.length >= 3) {
      final fill = BMFPolygon(
        coordinates: lineCoords,
        strokeColor: LoopwayColors.lime.withValues(alpha: 0.0),
        width: 0,
        fillColor: LoopwayColors.lime.withValues(alpha: 0.12),
        clickable: false,
      );
      await _safe('addPolygon claim-fill', () async {
        await controller.addPolygon(fill);
        _overlayIds.add(fill.id);
      });
    }

    // 3) Marker 优先落图：领地铭牌 + 跑者 + 补给 + 同场光点。
    //    即使折线失败，用户也一定能看到"我在这儿"和可点击铭牌。
    if (closed && widget.claimLabel != null && widget.claimLabel!.isNotEmpty) {
      double sumLng = 0;
      double sumLat = 0;
      for (final p in renderPoints) {
        sumLng += p.lng;
        sumLat += p.lat;
      }
      final cBd = LoopwayCoord.wgs84ToBd09(
        sumLng / renderPoints.length,
        sumLat / renderPoints.length,
      );
      final tag = BMFMarker.iconData(
        position: BMFCoordinate(cBd.lat, cBd.lng),
        iconData: await _claimTagIcon(),
        identifier: 'loopway-claim-tag',
        title: widget.claimLabel!,
        canShowCallout: true,
        enabled: true,
      );
      await _safe('addMarker claim-tag', () async {
        await controller.addMarker(tag);
        _markers.add(tag);
        _overlayToTerritory[tag.id] = '__claim__';
      });
    }

    final me = _me();
    if (me != null) {
      final runnerBytes = await _runnerIcon();
      final meBd = LoopwayCoord.wgs84ToBd09(me[0], me[1]);
      final marker = BMFMarker.iconData(
        position: BMFCoordinate(meBd.lat, meBd.lng),
        iconData: runnerBytes,
        identifier: 'loopway-current-location',
        title: '当前位置',
        canShowCallout: true,
        enabled: true,
      );
      await _safe('addMarker runner', () async {
        await controller.addMarker(marker);
        _markers.add(marker);
      });
    }

    for (final pin in widget.supplyPins) {
      final bd = LoopwayCoord.wgs84ToBd09(pin.lng, pin.lat);
      final marker = BMFMarker.iconData(
        position: BMFCoordinate(bd.lat, bd.lng),
        iconData: await _supplyIcon(pin.pending),
        identifier: 'supply-${pin.lng.toStringAsFixed(6)}-${pin.lat.toStringAsFixed(6)}-${pin.name}',
        title: pin.pending ? '${pin.name} · 待复核' : '${pin.name} +${pin.points}',
        canShowCallout: true,
      );
      await _safe('addMarker supply', () async {
        await controller.addMarker(marker);
        _markers.add(marker);
      });
    }

    for (final dot in widget.runners) {
      final color = dot.isSelf
          ? LoopwayColors.lime
          : dot.isTeammate
              ? LoopwayColors.cyan
              : LoopwayColors.amber;
      final bd = LoopwayCoord.wgs84ToBd09(dot.lng, dot.lat);
      final marker = BMFMarker.iconData(
        position: BMFCoordinate(bd.lat, bd.lng),
        iconData: await _dotIcon(color),
        identifier: dot.dotCode,
        title: dot.displayName,
        canShowCallout: false,
        enabled: false,
      );
      await _safe('addMarker dot', () async {
        await controller.addMarker(marker);
        _markers.add(marker);
      });
    }

    // 4) 实时轨迹：硬校验 >=2 点。百度 SDK 在 release 下不执行 Dart assert，
    //    1 个点会直接抛 BDMapSDKException，曾导致整批覆盖层丢失。
    // 轨迹带：百度 4.0.3 的 BMFPolyline 在本环境稳定抛
    // "must at least supply 2 points"（Dart 侧坐标数正确，原生解析丢失），
    // 因此改用已验证可渲染的 BMFPolygon 画等宽细带，视觉上就是连续实线。
    if (lineCoords.length >= 2) {
      final glowRing = _trackRibbon(lineCoords, 2.8);
      if (glowRing.length >= 3) {
        final band = BMFPolygon(
          coordinates: glowRing,
          strokeColor: Colors.transparent,
          width: 0,
          fillColor: (closed ? LoopwayColors.lime : LoopwayColors.cyan)
              .withValues(alpha: 0.16),
          clickable: false,
        );
        await _safe('addTrackGlow', () async {
          await controller.addPolygon(band);
          _overlayIds.add(band.id);
        });
      }
      final coreRing = _trackRibbon(lineCoords, 1.0);
      if (coreRing.length >= 3) {
        final band = BMFPolygon(
          coordinates: coreRing,
          strokeColor: closed ? LoopwayColors.lime : LoopwayColors.cyan,
          width: 1,
          fillColor: closed ? LoopwayColors.lime : LoopwayColors.cyan,
          clickable: false,
        );
        await _safe('addTrackCore', () async {
          await controller.addPolygon(band);
          _overlayIds.add(band.id);
        });
      }
    }
  }

  /// 渲染层消除 GPS 回摆尖刺：A→B→C 在 B 处几乎原路折回
  /// （夹角 > 120° 且 A→C 净位移 < 8m）时剔除 B，把锯齿抹平。
  /// 只作用于屏幕上的轨迹带，不改采集/上传/结算原始数据。
  List<TrackPoint> _despikeForRender(List<TrackPoint> pts) {
    if (pts.length < 3) return pts;
    final out = <TrackPoint>[pts.first];
    TrackPoint a = pts.first;
    for (var i = 1; i < pts.length - 1; i++) {
      final b = pts[i];
      final c = pts[i + 1];
      final angle = geo_util.turnAngleDeg(a.lng, a.lat, b.lng, b.lat, c.lng, c.lat);
      final netM = geo_util.haversineMeters(a.lng, a.lat, c.lng, c.lat);
      if (angle > 120 && netM < 8) {
        // 回摆尖刺：跳过 B，直接把 A 连到 C；a 保持不变继续比较。
        continue;
      }
      out.add(b);
      a = b;
    }
    out.add(pts.last);
    return List<TrackPoint>.unmodifiable(out);
  }

  /// 把折线坐标扩成一条等宽多边形带（米），规避 BMFPolyline 原生缺陷。
  List<BMFCoordinate> _trackRibbon(List<BMFCoordinate> pts, double halfWidthM) {
    if (pts.length < 2) return const <BMFCoordinate>[];
    final left = <BMFCoordinate>[];
    final right = <BMFCoordinate>[];
    for (var i = 0; i < pts.length; i++) {
      final prev = pts[i == 0 ? 0 : i - 1];
      final next = pts[i == pts.length - 1 ? i : i + 1];
      final cosLat = math.cos(pts[i].latitude * math.pi / 180).abs();
      final dx = (next.longitude - prev.longitude) * 111320 * cosLat;
      final dy = (next.latitude - prev.latitude) * 111320;
      final len = math.sqrt(dx * dx + dy * dy);
      final nx = len == 0 ? 0.0 : -dy / len;
      final ny = len == 0 ? 0.0 : dx / len;
      final dLng = (nx * halfWidthM) / (111320 * (cosLat == 0 ? 0.00001 : cosLat));
      final dLat = (ny * halfWidthM) / 111320;
      left.add(BMFCoordinate(pts[i].latitude + dLat, pts[i].longitude + dLng));
      right.add(BMFCoordinate(pts[i].latitude - dLat, pts[i].longitude - dLng));
    }
    return <BMFCoordinate>[...left, ...right.reversed];
  }

  Future<Uint8List> _dotIcon(Color color) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawCircle(const Offset(16, 16), 14, Paint()..color = color.withValues(alpha: 0.22));
    canvas.drawCircle(const Offset(16, 16), 7, Paint()..color = color);
    final image = await recorder.endRecording().toImage(32, 32);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  /// 跑者图标：用系统 emoji 🏃 绘制到发光底上，跟随最新采样点移动。
  /// 矢量文字绘制，缩放不糊；不再依赖位图资源。
  Future<Uint8List> _runnerIcon() async {
    final cached = _runnerIconBytes;
    if (cached != null) return cached;
    const size = 96.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final c = size / 2;
    canvas.drawCircle(
      Offset(c, c),
      42,
      Paint()..color = LoopwayColors.lime.withValues(alpha: 0.18),
    );
    canvas.drawCircle(
      Offset(c, c),
      30,
      Paint()..color = LoopwayColors.page2.withValues(alpha: 0.92),
    );
    final painter = TextPainter(
      text: const TextSpan(text: '🏃', style: TextStyle(fontSize: 46)),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(c - painter.width / 2, c - painter.height / 2));
    final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    _runnerIconBytes = bytes!.buffer.asUint8List();
    return _runnerIconBytes!;
  }

  /// 解析服务端下发的阵营色（#RRGGBB）；无效返回 null。
  Color? _parseHexColor(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final value = int.tryParse(hex.replaceAll('#', ''), radix: 16);
    if (value == null) return null;
    return Color(0xFF000000 | value);
  }

  /// T1：无阵营领地按 id 稳定哈希分配低饱和色板，让整片领地形成多色拼块。
  /// 同一 id 恒定同色（刷新/翻页不跳色），与降噪底图保持对比但不刺眼。
  static const List<Color> _territoryPalette = <Color>[
    Color(0xFF4DE3D0), // 青
    Color(0xFF8B7CFF), // 紫
    Color(0xFFF2B544), // 琥珀
    Color(0xFFFF7B9C), // 玫红
    Color(0xFF5AA9FF), // 蓝
    Color(0xFFB8FF5C), // 青柠
    Color(0xFFFF9075), // 珊瑚
  ];

  Color _paletteColorFor(String id) {
    var h = 0;
    for (final codeUnit in id.codeUnits) {
      h = (h * 31 + codeUnit) & 0x7FFFFFFF;
    }
    return _territoryPalette[h % _territoryPalette.length];
  }

  /// 领地铭牌通用图标：所属人名称 + 向下指针，锚定在领地几何中心。
  /// 用于「刚占领」（claimLabel）与「领地地图已有领地」（各领地 owner）两种场景。
  Future<Uint8List> _claimTagIcon({String? label, Color? accent}) async {
    const w = 340.0;
    const h = 132.0;
    const bodyH = 104.0;
    final color = accent ?? LoopwayColors.lime;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // 指针：指向领地几何中心，强化"这是这块地的牌子"。
    final pointer = Path()
      ..moveTo(w / 2 - 16, bodyH - 2)
      ..lineTo(w / 2, h - 4)
      ..lineTo(w / 2 + 16, bodyH - 2)
      ..close();
    canvas.drawPath(pointer, Paint()..color = LoopwayColors.page2);

    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(8, 8, w - 16, bodyH - 16),
      const Radius.circular(22),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawRRect(body, Paint()..color = LoopwayColors.page2);
    canvas.drawRRect(
      body,
      Paint()
        ..color = color.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    final owner = TextPainter(
      text: TextSpan(
        text: label ?? widget.claimLabel ?? '我的领地',
        style: TextStyle(
          color: color,
          fontSize: 28,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w - 44);
    owner.paint(canvas, Offset((w - owner.width) / 2, 16));

    final hint = TextPainter(
      text: const TextSpan(
        text: '点击铭牌查看详情  ›',
        style: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w - 44);
    hint.paint(canvas, Offset((w - hint.width) / 2, 58));

    final image = await recorder.endRecording().toImage(w.toInt(), h.toInt());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  /// 补给标记图标：已发分为青柠，待照片复核为琥珀。
  Future<Uint8List> _supplyIcon(bool pending) async {
    final color = pending ? LoopwayColors.amber : LoopwayColors.lime;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawCircle(
      const Offset(18, 18),
      17,
      Paint()..color = color.withValues(alpha: 0.20),
    );
    canvas.drawCircle(const Offset(18, 18), 12, Paint()..color = color);
    canvas.drawCircle(const Offset(18, 18), 5, Paint()..color = LoopwayColors.page);
    final image = await recorder.endRecording().toImage(36, 36);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  /// 领地几何质心（WGS84 [lng, lat]），用于把铭牌锚定在领地中心。
  List<double>? _geomCenterWgs84(Map<String, dynamic> geom) {
    final coords = geom['coordinates'];
    if (coords is! List || coords.isEmpty) return null;
    final ring = coords.first;
    if (ring is! List) return null;
    var sumLng = 0.0;
    var sumLat = 0.0;
    var n = 0;
    for (final p in ring) {
      if (p is! List || p.length < 2) continue;
      final lng = (p[0] as num?)?.toDouble();
      final lat = (p[1] as num?)?.toDouble();
      if (lng == null || lat == null) continue;
      sumLng += lng;
      sumLat += lat;
      n++;
    }
    if (n == 0) return null;
    return <double>[sumLng / n, sumLat / n];
  }

  List<BMFCoordinate> _ringOf(Map<String, dynamic> geom) {
    final coords = geom['coordinates'];
    if (coords is! List || coords.isEmpty) return const <BMFCoordinate>[];
    final ring = coords.first;
    if (ring is! List) return const <BMFCoordinate>[];
    final result = <BMFCoordinate>[];
    for (final p in ring) {
      if (p is! List || p.length < 2) continue;
      final lng = (p[0] as num?)?.toDouble();
      final lat = (p[1] as num?)?.toDouble();
      if (lng == null || lat == null) continue;
      final bd = LoopwayCoord.wgs84ToBd09(lng, lat);
      result.add(BMFCoordinate(bd.lat, bd.lng));
    }
    return result;
  }

  @override
  void dispose() {
    widget.config.locationRevision.removeListener(_onLocationRevision);
    _controller = null;
    super.dispose();
  }
}
