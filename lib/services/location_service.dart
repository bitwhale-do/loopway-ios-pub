import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../utils/geo.dart';

/// 定位采样来源的统一抽象，便于 mock 模式替换真实 GPS。
class PositionSample {
  const PositionSample({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.speedMps,
    required this.recordedAt,
    this.isMock = false,
    this.provider,
  });

  final double lat;
  final double lng;
  final double accuracyM;
  final double speedMps;
  final DateTime recordedAt;
  final bool isMock;
  final String? provider;
}

abstract class LocationSource {
  /// 权限与服务检查；失败抛异常，由 pipeline 反馈到 UI。
  Future<void> ensureReady();

  /// 持续位置流。真实源由 geolocator 提供；"2s 或 5m 取或"在 pipeline 去重。
  Stream<PositionSample> watch();

  /// 定时兜底采样：静止时位置流不触发，仍需按 2s 记录一点。
  Future<PositionSample> current();

  void dispose();
}

/// 真实前台定位（MVP 仅 Android 前台；V1 才接后台常驻）。
class GeolocatorLocationSource implements LocationSource {
  GeolocatorLocationSource();

  // 国行 MIUI / 无 GMS 设备必须强制系统 LocationManager，
  // 否则 FusedLocationProviderClient 会一直拿不到坐标。
  LocationSettings get _settings => AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        forceLocationManager: true,
      );

  @override
  Future<void> ensureReady() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw StateError('系统定位未开启，请先打开 GPS');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw StateError('定位权限被拒绝，无法记录轨迹');
    }
  }

  @override
  Stream<PositionSample> watch() {
    return Geolocator.getPositionStream(locationSettings: _settings).map(
      (p) => PositionSample(
        lat: p.latitude,
        lng: p.longitude,
        accuracyM: p.accuracy,
        speedMps: p.speed,
        recordedAt: p.timestamp.toUtc(),
        isMock: p.isMocked,
        provider: null,
      ),
    );
  }

  @override
  Future<PositionSample> current() async {
    final p = await Geolocator.getCurrentPosition(locationSettings: _settings);
    return PositionSample(
      lat: p.latitude,
      lng: p.longitude,
      accuracyM: p.accuracy,
      speedMps: p.speed,
      recordedAt: p.timestamp.toUtc(),
    );
  }

  @override
  void dispose() {}
}

/// Mock 定位源：沿成都一块模拟绿道闭环匀速跑，精度 8–14m，
/// 便于无真机 / 无后端时完整演示 A3 与结算链路。
class MockLocationSource implements LocationSource {
  MockLocationSource({this.tick = const Duration(milliseconds: 500)});

  final Duration tick;

  static const List<List<double>> _waypoints = <List<double>>[
    <double>[104.0700, 30.6600],
    <double>[104.0712, 30.6601],
    <double>[104.0722, 30.6609],
    <double>[104.0723, 30.6619],
    <double>[104.0713, 30.6626],
    <double>[104.0701, 30.6625],
    <double>[104.0694, 30.6615],
    <double>[104.0695, 30.6606],
    <double>[104.0700, 30.6600],
  ];

  static const double _speedMps = 2.8;

  List<double> _cumulativeM = const <double>[];

  double _progressM = 0;
  int _sequence = 0;

  void _prepare() {
    // ignore: prefer_final_locals
    var acc = 0.0;
    _cumulativeM = <double>[0];
    for (var i = 1; i < _waypoints.length; i++) {
      final a = _waypoints[i - 1];
      final b = _waypoints[i];
      acc += haversineMeters(a[0], a[1], b[0], b[1]);
      _cumulativeM.add(acc);
    }
  }

  PositionSample _sampleAt(double progressM) {
    final total = _cumulativeM.last;
    final distance = progressM % total;
    var i = 1;
    while (i < _cumulativeM.length - 1 && _cumulativeM[i] < distance) {
      i++;
    }
    final start = _cumulativeM[i - 1];
    final end = _cumulativeM[i];
    final t = end == start ? 0.0 : (distance - start) / (end - start);
    final a = _waypoints[i - 1];
    final b = _waypoints[i];
    return PositionSample(
      lng: a[0] + (b[0] - a[0]) * t,
      lat: a[1] + (b[1] - a[1]) * t,
      accuracyM: 8 + (_sequence % 7),
      speedMps: _speedMps,
      recordedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<void> ensureReady() async {
    _prepare();
  }

  @override
  Stream<PositionSample> watch() async* {
    _prepare();
    while (true) {
      await Future<void>.delayed(tick);
      _progressM += _speedMps * tick.inMilliseconds / 1000;
      _sequence++;
      yield _sampleAt(_progressM);
    }
  }

  @override
  Future<PositionSample> current() async {
    _prepare();
    return _sampleAt(_progressM);
  }

  @override
  void dispose() {}
}
