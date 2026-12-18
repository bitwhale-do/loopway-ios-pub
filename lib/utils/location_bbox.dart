import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../services/api_client.dart';

/// 启动时获取真实定位，生成地图视野与城市显示名。
///
/// 关键时序：必须在 runApp 之后、首帧渲染完成后调用 [LocationBootstrap.apply]，
/// 否则 Android Activity 尚未 attach，Geolocator 的权限请求 Future 会永久挂起
/// （表现为 "future not completed" / 定位失败回退默认成都）。
///
/// 关键机型：国行 MIUI（红米 K20 Pro 等）无 Google Play 服务，
/// geolocator 默认走 FusedLocationProviderClient 会一直失败/超时。
/// 所有定位调用必须用 [AndroidSettings(forceLocationManager:true)] 走系统定位。
///
/// 定位策略：
///  1. 缓存位置只用于诊断，绝不反查城市名；
///  2. 系统 LocationManager 高精度定位，失败后网络定位，再失败延长重试；
///  3. 通过服务端 /api/cities/near 按坐标反查真实城市名（如"潮州"）。
/// 任何一步失败都不抛异常，只更新 config.locationStatus 供 UI 显示。
class LocationBootstrap {
  static const Duration _cacheTimeout = Duration(seconds: 4);
  static const Duration _preciseTimeout = Duration(seconds: 15);
  static const double _halfSpanDeg = 0.011; // 约 1.2km

  /// 国行 MIUI 必须强制系统 LocationManager，绕过缺失的 Google Play 服务。
  static LocationSettings _settings(LocationAccuracy accuracy, {int timeLimitSec = 12}) =>
      AndroidSettings(
        accuracy: accuracy,
        forceLocationManager: true,
        timeLimit: Duration(seconds: timeLimitSec),
      );

  /// 首帧后调用。原地更新 config 的视野/城市名，并通过 locationRevision 通知 UI。
  static Future<void> apply(AppConfig config, {ApiClient? api}) async {
    if (config.mockMode) return; // mock 模式沿用演示视野
    config.markLocating();

    // 1) 缓存定位只用于诊断记录，绝不发布为城市名。
    //    红米 / MIUI 的 getLastKnownPosition 经常返回旧的成都坐标；
    //    一旦用它反查城市，权限失败时界面就会错误地显示"成都 · 附近"。
    Position? cached;
    try {
      cached = await _withTimeout<Position?>(
        Geolocator.getLastKnownPosition(),
        _cacheTimeout,
      );
    } catch (_) {
      cached = null;
    }
    final bool hasCached =
        cached != null && _valid(cached.longitude, cached.latitude);
    String diag = hasCached
        ? '缓存坐标：${cached.latitude.toStringAsFixed(4)}, '
            '${cached.longitude.toStringAsFixed(4)}（仅诊断，不作为城市）'
        : '缓存坐标：无';

    // 2) 服务与权限检查（首帧后调用，Activity 已 attach）。
    try {
      final service = await Geolocator.isLocationServiceEnabled();
      diag += '\n系统定位：${service ? '已开启' : '未开启'}';
      if (!service) {
        config.markLocationFailed(
          '系统定位未开启，请打开定位并切换为「高精度」',
          diagnostic: '$diag\n处理：系统设置 → 定位 → 开启 + 高精度',
        );
        return;
      }
      var permission = await Geolocator.checkPermission();
      diag += '\n权限状态：${permission.name}';
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        diag += '\n申请后权限：${permission.name}';
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        config.markLocationFailed(
          '定位权限被拒绝，请允许「圈途」使用位置信息',
          diagnostic: '$diag\n处理：设置 → 应用管理 → 圈途 → 权限 → 位置信息 → 仅在使用中允许',
        );
        return;
      }
    } catch (e) {
      config.markLocationFailed(
        '定位权限检查失败：$e',
        diagnostic: '$diag\n异常：$e',
      );
      return;
    }

    // 3) 只有精确/网络定位成功才允许发布真实城市名。
    //    全部使用 forceLocationManager:true，兼容无 GMS 的国行 MIUI。
    Position? precise;
    try {
      precise = await _withTimeout(
        Geolocator.getCurrentPosition(
          locationSettings: _settings(LocationAccuracy.high),
        ),
        _preciseTimeout,
      );
      diag += '\n高精度定位：${precise == null ? "超时/失败" : "成功"}';
    } catch (e) {
      diag += '\n高精度定位异常：$e';
      precise = null;
    }
    // 3b) 室内 GPS 冷启动经常超时，再用网络定位兜底（medium，12s）。
    if (precise == null || !_valid(precise.longitude, precise.latitude)) {
      try {
        precise = await _withTimeout(
          Geolocator.getCurrentPosition(
            locationSettings: _settings(LocationAccuracy.medium, timeLimitSec: 10),
          ),
          const Duration(seconds: 13),
        );
        diag += '\n网络定位：${precise == null ? "超时/失败" : "成功"}';
      } catch (e) {
        diag += '\n网络定位异常：$e';
        precise = null;
      }
    }
    // 3c) 低精度兜底：仍失败时用 lowest 再试一次，尽量拿到一个真实坐标。
    if (precise == null || !_valid(precise.longitude, precise.latitude)) {
      try {
        precise = await _withTimeout(
          Geolocator.getCurrentPosition(
            locationSettings: _settings(LocationAccuracy.low, timeLimitSec: 8),
          ),
          const Duration(seconds: 10),
        );
        diag += '\n低精度兜底：${precise == null ? "超时/失败" : "成功"}';
      } catch (e) {
        diag += '\n低精度兜底异常：$e';
        precise = null;
      }
    }
    if (precise != null && _valid(precise.longitude, precise.latitude)) {
      diag += '\n真实定位：${precise.latitude.toStringAsFixed(4)}, '
          '${precise.longitude.toStringAsFixed(4)} ±${precise.accuracy.toStringAsFixed(0)}m';
      config.locationDiagnostic = diag;
      _publish(config, precise, api, precise: true);
      return;
    }

    // 4) 实时定位全失败 → P49 兜底：L1 上次成功位置 → L2 IP 推测。
    //    注意：系统缓存坐标（getLastKnownPosition）永不参与兜底，避免回退旧成都。
    diag += '\n实时定位均失败/超时，尝试兜底';
    final usedFallback = await _tryFallback(config, api, diag);
    if (usedFallback) return;

    // 5) 兜底也不可用：显示未定位（绝不回退默认成都），点击进诊断/手动选城。
    config.markLocationFailed(
      '无法获取当前位置，请开启高精度定位后重试',
      diagnostic: '$diag\n兜底：上次位置与 IP 推测均不可用',
    );
  }

  /// P49 兜底链：L1 上次成功位置（7 天内）→ L2 IP 推测城市。
  /// 只影响展示与地图视野，不写账号、不改反作弊。返回是否成功应用了兜底。
  static Future<bool> _tryFallback(
    AppConfig config,
    ApiClient? api,
    String diag,
  ) async {
    // 后台总开关（关闭则不做任何兜底，直接未定位）。
    if (!await fallbackEnabled()) return false;
    // L1：上次成功位置（App 自己持久化的真实定位，非系统缓存）。
    try {
      final prefs = await SharedPreferences.getInstance();
      final lng = prefs.getDouble(_kLastLng);
      final lat = prefs.getDouble(_kLastLat);
      final city = prefs.getString(_kLastCity) ?? '';
      final atMs = prefs.getInt(_kLastAt) ?? 0;
      if (lng != null && lat != null && _valid(lng, lat) && atMs > 0 && city.isNotEmpty) {
        final age = DateTime.now().millisecondsSinceEpoch - atMs;
        // 时效门槛默认 7 天（配置键 location.last_good_max_days，端上取缓存值）。
        final maxDays = prefs.getInt(_kLastMaxDays) ?? 7;
        if (age <= maxDays * 24 * 3600 * 1000) {
          final bbox = <double>[
            lng - _halfSpanDeg, lat - _halfSpanDeg,
            lng + _halfSpanDeg, lat + _halfSpanDeg,
          ];
          config.applyLocation(bbox, '$city · 上次位置（非实时）', lng, lat);
          config.locationDiagnostic = '$diag\n兜底 L1：上次成功位置（$maxDays 天内，非实时）';
          return true;
        }
      }
    } catch (_) {
      // 读取失败则跳到 L2。
    }

    // L2：IP 推测城市（仅展示）。
    if (api != null) {
      final ipCity = await api.cityFromIP();
      if (ipCity != null && ipCity.found) {
        final label = ipCity.open
            ? '${ipCity.name} · IP 推测（可能不准）'
            : '${ipCity.label.isNotEmpty ? ipCity.label : ipCity.province} · IP 推测（未开通）';
        config.applyLocation(config.liveBbox, label, config.currentLng ?? 0, config.currentLat ?? 0);
        config.markCityUnavailable();
        config.locationDiagnostic = '$diag\n兜底 L2：IP 推测 $label（不写账号/不判占领）';
        // IP 推测不打开占领入口；用户可手动选城进入体验。
        return true;
      }
    }
    return false;
  }

  static const _kLastLng = 'last_good_lng';
  static const _kLastLat = 'last_good_lat';
  static const _kLastCity = 'last_good_city_name';
  static const _kLastAt = 'last_good_at_ms';
  static const _kLastMaxDays = 'location_last_good_max_days';
  static const _kFallbackEnabled = 'location_fallback_enabled';

  /// 启动时拉取后端开关缓存到本地，供兜底链与海报入口读取（后台可配）。
  static Future<void> cacheAppConfig(ApiClient api) async {
    final cfg = await api.fetchAppConfig();
    if (cfg.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final maxDays = cfg['location.last_good_max_days'];
      if (maxDays is num) await prefs.setInt(_kLastMaxDays, maxDays.toInt());
      final enabled = cfg['location.fallback.enabled'];
      if (enabled is bool) await prefs.setBool(_kFallbackEnabled, enabled);
    } catch (_) {}
  }

  /// 定位兜底总开关是否被后端关闭。
  static Future<bool> fallbackEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_kFallbackEnabled) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// 实时定位成功时持久化"上次成功位置"（系统缓存坐标永不写入）。
  static Future<void> _saveLastGood(AppConfig config, double lng, double lat) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_kLastLng, lng);
      await prefs.setDouble(_kLastLat, lat);
      await prefs.setString(_kLastCity, config.cityName.replaceAll(' · 附近', ''));
      await prefs.setInt(_kLastAt, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  static void _publish(
    AppConfig config,
    Position position,
    ApiClient? api, {
    required bool precise,
  }) {
    final lng = position.longitude;
    final lat = position.latitude;
    final bbox = <double>[
      lng - _halfSpanDeg,
      lat - _halfSpanDeg,
      lng + _halfSpanDeg,
      lat + _halfSpanDeg,
    ];
    // 先用坐标占位，真实城市名由反查接口异步补上。
    config.applyLocation(bbox, precise ? '定位中 · 附近' : '上次位置 · 附近', lng, lat);
    // 实时定位坐标先存一份（城市名稍后由反查补存）。
    unawaited(_saveLastGood(config, lng, lat));
    if (api != null) {
      unawaited(_resolveCityName(config, api, lng, lat));
    }
  }

  static Future<void> _resolveCityName(
    AppConfig config,
    ApiClient api,
    double lng,
    double lat,
  ) async {
    try {
      final city = await api.nearestCity(lng, lat);
      // 只在坐标未被更新时写入，避免旧请求覆盖新定位。
      if (config.currentLng != lng || config.currentLat != lat) return;
      if (city == null) {
        config.applyLocation(config.liveBbox, '当前位置 · 暂未开通', lng, lat);
        config.markCityUnavailable();
        return;
      }
      if (city.isOpen) {
        config.applyLocation(
          config.liveBbox,
          '${city.name} · 附近',
          lng,
          lat,
          cityOpen: true,
          cityStatus: city.status,
        );
        // 定位成功且城市已开通：把真实城市写回账号，根治后台城市显示成都占位。
        // 未登录时 updateMyCity 会静默跳过，登录成功后由 AuthPage 用坐标补写。
        unawaited(api.updateMyCity(cityId: city.id, lng: lng, lat: lat));
        // 用真实城市名补存上次位置，供 L1 兜底展示。
        unawaited(_saveLastGood(config, lng, lat));
      } else {
        // 超出服务半径时最近城市只是参考点，不要误显示成用户所在城市。
        final label = city.inRange && city.name.isNotEmpty
            ? '${city.name} · 暂未开通'
            : '当前位置 · 暂未开通';
        config.applyLocation(
          config.liveBbox,
          label,
          lng,
          lat,
          cityOpen: false,
          cityStatus: city.status,
        );
        config.markCityUnavailable();
      }
    } catch (_) {
      // 反查失败保留坐标占位名，不影响视野；但不打开占领入口。
    }
  }

  /// 给任意 Future 加超时；超时返回 null 而不抛，避免 Completer 未 complete。
  static Future<T?> _withTimeout<T>(Future<T> future, Duration timeout) async {
    final completer = Completer<T?>();
    var done = false;
    future.then((v) {
      if (!done) {
        done = true;
        if (!completer.isCompleted) completer.complete(v);
      }
    }, onError: (Object e, StackTrace st) {
      if (!done) {
        done = true;
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    final timer = Timer(timeout, () {
      if (!done) {
        done = true;
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    final result = await completer.future;
    timer.cancel();
    return result;
  }

  static bool _valid(double lng, double lat) {
    return lng.isFinite &&
        lat.isFinite &&
        lng >= -180 &&
        lng <= 180 &&
        lat >= -90 &&
        lat <= 90 &&
        !(lng == 0 && lat == 0);
  }
}
