import 'dart:math' as math;

/// 坐标系转换：后端/设备存的是 WGS84，百度地图覆盖物需要 BD09LL。
/// 百度 SDK 不支持把 WGS84 设为全局坐标类型，因此在上图前逐点转换。
/// 算法采用国内公开标准实现，精度约 1–2 米，足够 MVP 的领地轮廓展示。
abstract final class LoopwayCoord {
  static const double _pi = 3.1415926535897932384626;
  static const double _xPi = _pi * 3000.0 / 180.0;
  static const double _a = 6378245.0;
  static const double _ee = 0.00669342162296594323;

  static bool _outOfChina(double lng, double lat) =>
      lng < 73.66 || lng > 135.05 || lat < 3.86 || lat > 53.55;

  static double _transformLat(double x, double y) {
    var ret = -100.0 +
        2.0 * x +
        3.0 * y +
        0.2 * y * y +
        0.1 * x * y +
        0.2 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * _pi) +
            20.0 * math.sin(2.0 * x * _pi)) *
        2.0 /
        3.0;
    ret += (20.0 * math.sin(y * _pi) +
            40.0 * math.sin(y / 3.0 * _pi)) *
        2.0 /
        3.0;
    ret += (160.0 * math.sin(y / 12.0 * _pi) +
            320.0 * math.sin(y * _pi / 30.0)) *
        2.0 /
        3.0;
    return ret;
  }

  static double _transformLng(double x, double y) {
    var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y +
        0.1 * math.sqrt(x.abs());
    ret += (20.0 * math.sin(6.0 * x * _pi) +
            20.0 * math.sin(2.0 * x * _pi)) *
        2.0 /
        3.0;
    ret += (20.0 * math.sin(x * _pi) +
            40.0 * math.sin(x / 3.0 * _pi)) *
        2.0 /
        3.0;
    ret += (150.0 * math.sin(x / 12.0 * _pi) +
            300.0 * math.sin(x / 30.0 * _pi)) *
        2.0 /
        3.0;
    return ret;
  }

  /// WGS84 → GCJ02。
  static ({double lng, double lat}) wgs84ToGcj02(double lng, double lat) {
    if (_outOfChina(lng, lat)) return (lng: lng, lat: lat);
    double dLat = _transformLat(lng - 105.0, lat - 35.0);
    double dLng = _transformLng(lng - 105.0, lat - 35.0);
    final radLat = lat / 180.0 * _pi;
    var magic = math.sin(radLat);
    magic = 1 - _ee * magic * magic;
    final sqrtMagic = math.sqrt(magic);
    dLat = (dLat * 180.0) /
        ((_a * (1 - _ee)) / (magic * sqrtMagic) * _pi);
    dLng = (dLng * 180.0) / (_a / sqrtMagic * math.cos(radLat) * _pi);
    return (lng: lng + dLng, lat: lat + dLat);
  }

  /// GCJ02 → BD09LL。
  static ({double lng, double lat}) gcj02ToBd09(double lng, double lat) {
    final z = math.sqrt(lng * lng + lat * lat) +
        0.00002 * math.sin(lat * _xPi);
    final theta = math.atan2(lat, lng) + 0.000003 * math.cos(lng * _xPi);
    return (
      lng: z * math.cos(theta) + 0.0065,
      lat: z * math.sin(theta) + 0.006,
    );
  }

  /// WGS84 → BD09LL（百度地图覆盖物使用）。
  static ({double lng, double lat}) wgs84ToBd09(double lng, double lat) {
    if (_outOfChina(lng, lat)) return (lng: lng, lat: lat);
    final gcj = wgs84ToGcj02(lng, lat);
    return gcj02ToBd09(gcj.lng, gcj.lat);
  }
}
