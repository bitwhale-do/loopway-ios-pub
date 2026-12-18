import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';

/// 设备身份与登录态持久化。
/// 一台设备一个 GUEST 用户；手机号注册/登录后 token 覆盖本机 token。
class AuthService {
  AuthService(this._api);

  final ApiClient _api;

  static const deviceKey = 'loopway.device_id';
  static const accessKey = 'loopway.access_token';
  static const refreshKey = 'loopway.refresh_token';

  Future<String> deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(deviceKey);
    if (saved != null && saved.length >= 8) return saved;
    final random = Random();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final suffix = List<int>.generate(20, (_) => random.nextInt(chars.length))
        .map((i) => chars[i])
        .join();
    final id = 'lw-$suffix';
    await prefs.setString(deviceKey, id);
    return id;
  }

  Future<void> saveAuth(Map<String, dynamic> result) async {
    final token = result['access_token'] as String? ?? '';
    if (token.isEmpty) return;
    _api.applyAuthResult(result);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(accessKey, token);
    final refresh = result['refresh_token'] as String?;
    if (refresh != null && refresh.isNotEmpty) {
      await prefs.setString(refreshKey, refresh);
    }
    // 登录成功后补写定位城市：定位可能早于登录完成（token 当时为空被跳过），
    // 这里用已知的真实坐标再写一次，根治后台城市显示成都占位。失败不影响登录。
    final lng = _api.config.currentLng;
    final lat = _api.config.currentLat;
    if (lng != null && lat != null) {
      await _api.updateMyCity(lng: lng, lat: lat);
    }
  }

  /// 只恢复本机已保存的登录态；没有登录态时保持 token 为空，
  /// 由首页显示登录窗口，不再静默创建 GUEST 账号。
  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(accessKey) ?? '';
    if (token.isNotEmpty) _api.config.authToken = token;
  }

  /// 兼容旧调用：显式换取设备体验号，仅在用户主动选择「体验」时使用。
  Future<void> bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(accessKey) ?? '';
    if (token.isNotEmpty) {
      _api.config.authToken = token;
      return;
    }
    final result = await _api.deviceAuth(await deviceId());
    await saveAuth(result);
  }

  Future<void> logout() async {
    _api.config.authToken = '';
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(accessKey);
    await prefs.remove(refreshKey);
  }
}
