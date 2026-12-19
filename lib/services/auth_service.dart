import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';

/// 设备身份与登录态持久化。
/// 一台设备一个 GUEST 用户；手机号注册/登录后 token 覆盖本机 token。
class AuthService {
  AuthService(this._api) {
    // ApiClient 遇到 401 时统一走这里刷新；页面层不再各自处理 token 失效。
    _api.tokenRefresher = refreshTokens;
  }

  final ApiClient _api;

  static const deviceKey = 'loopway.device_id';
  static const accessKey = 'loopway.access_token';
  static const refreshKey = 'loopway.refresh_token';

  /// 本地判断 access token 是否即将过期（提前 60 秒刷新）。
  /// 解析失败一律视为过期，交给 refresh_token 兜底。
  bool _accessTokenExpiring(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 2) return true;
      final payload = parts[0].padRight(
        parts[0].length + (4 - parts[0].length % 4) % 4,
        '=',
      );
      final decoded = jsonDecode(utf8.decode(base64Url.decode(payload))) as Map<String, dynamic>;
      final exp = (decoded['exp'] as num?)?.toInt() ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return exp <= now + 60;
    } catch (_) {
      return true;
    }
  }

  Future<void> _storeTokens(Map<String, dynamic> result) async {
    final token = result['access_token'] as String? ?? '';
    if (token.isEmpty) return;
    _api.applyAuthResult(result);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(accessKey, token);
    final refresh = result['refresh_token'] as String? ?? '';
    if (refresh.isNotEmpty) await prefs.setString(refreshKey, refresh);
  }

  Future<void> _clearTokens() async {
    _api.config.authToken = '';
    _api.config.markAuthChanged();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(accessKey);
    await prefs.remove(refreshKey);
  }

  /// 用 refresh_token 换新 token。成功返回 true；失败清登录态，强制回登录页。
  Future<bool> refreshTokens() async {
    final prefs = await SharedPreferences.getInstance();
    final refresh = prefs.getString(refreshKey) ?? '';
    if (refresh.isEmpty) return false;
    try {
      final result = await _api.refreshAccessToken(refresh);
      await _storeTokens(result);
      _api.config.markAuthChanged();
      return true;
    } catch (_) {
      await _clearTokens();
      return false;
    }
  }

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
    await _storeTokens(result);
    _api.config.markAuthChanged();
    // 登录成功后补写定位城市：定位可能早于登录完成（token 当时为空被跳过），
    // 这里用已知的真实坐标再写一次，根治后台城市显示成都占位。失败不影响登录。
    final lng = _api.config.currentLng;
    final lat = _api.config.currentLat;
    if (lng != null && lat != null) {
      await _api.updateMyCity(lng: lng, lat: lat);
    }
  }

  /// 恢复本机登录态：access token 过期或缺失时先用 refresh_token 续期；
  /// 续期失败则清空本地登录态，由首页显示登录窗口。
  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final access = prefs.getString(accessKey) ?? '';
    final refresh = prefs.getString(refreshKey) ?? '';
    if (access.isEmpty && refresh.isEmpty) {
      _api.config.authToken = '';
      return;
    }
    if (access.isNotEmpty) _api.config.authToken = access;
    if (access.isEmpty || _accessTokenExpiring(access)) {
      if (refresh.isNotEmpty && await refreshTokens()) return;
      await _clearTokens();
    }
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
    await _clearTokens();
  }
}
