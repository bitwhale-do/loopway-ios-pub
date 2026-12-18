// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../theme/loopway_theme.dart';

/// 账号入口：手机号+密码注册/登录，验证码登录即注册，本机体验用户。
class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.api, required this.onDone});

  final ApiClient api;
  final VoidCallback onDone;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  late final AuthService _auth;
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _code = TextEditingController();
  int _mode = 0;
  bool _busy = false;
  String _message = '';
  String _devCode = '';

  @override
  void initState() {
    super.initState();
    _auth = AuthService(widget.api);
  }

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      await action();
      if (mounted) widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _register() => _run(() async {
        final phone = _phone.text.trim();
        final password = _password.text;
        final deviceId = await _auth.deviceId();
        // P49：读取邀请码（海报二维码 deep link 缓存），随注册提交。
        String? inviteCode;
        try {
          final prefs = await SharedPreferences.getInstance();
          inviteCode = prefs.getString('pending_invite_code');
        } catch (_) {}
        late final Map<String, dynamic> result;
        try {
          result = await widget.api.registerWithPassword(
            phone: phone,
            password: password,
            deviceId: deviceId,
            inviteCode: inviteCode,
          );
        } on ApiException catch (e) {
          if (e.code != 'PHONE_EXISTS') rethrow;
          // 已注册账号不再报"已注册"阻断：用同一密码直接登录。
          // 服务端也已做幂等注册（密码正确直接签发 token），这里兼容旧服务端。
          try {
            result = await widget.api.loginWithPassword(
              phone: phone,
              password: password,
              deviceId: deviceId,
            );
          } on ApiException {
            throw const ApiException(
              'PHONE_EXISTS',
              '手机号已注册，但密码不正确，请点「已有账号，密码登录」重试',
            );
          }
        }
        await _auth.saveAuth(result);
        // 注册成功后清除待用邀请码，避免下次注册误带。
        if (inviteCode != null && inviteCode.isNotEmpty) {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.remove('pending_invite_code');
          } catch (_) {}
        }
      });

  Future<void> _passwordLogin() => _run(() async {
        final result = await widget.api.loginWithPassword(
          phone: _phone.text.trim(),
          password: _password.text,
          deviceId: await _auth.deviceId(),
        );
        await _auth.saveAuth(result);
      });

  Future<void> _sendCode() async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final result = await widget.api.sendSmsCode(_phone.text.trim());
      if (!mounted) return;
      final dev = result['dev_code'] as String? ?? '';
      setState(() {
        _devCode = dev;
        _message = dev.isEmpty ? '验证码已发送' : '测试验证码：$dev';
      });
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _codeLogin() => _run(() async {
        final result = await widget.api.loginWithCode(
          phone: _phone.text.trim(),
          code: _code.text.trim(),
          deviceId: await _auth.deviceId(),
        );
        await _auth.saveAuth(result);
      });

  Future<void> _guest() => _run(() async {
        final result = await widget.api.deviceAuth(await _auth.deviceId());
        await _auth.saveAuth(result);
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Icon(Icons.directions_run, color: LoopwayColors.lime, size: 54),
                const SizedBox(height: 12),
                const Text(
                  '欢迎来到圈途',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  '手机号注册并登录；已注册账号输入密码会直接登录。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 22),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: <Widget>[
                      _modeButton(0, '密码注册/登录'),
                      _modeButton(1, '验证码登录'),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _field(_phone, '手机号', keyboard: TextInputType.phone),
                const SizedBox(height: 12),
                if (_mode == 0)
                  _field(_password, '密码（至少 8 位）', obscure: true)
                else
                  Row(
                    children: <Widget>[
                      Expanded(child: _field(_code, '验证码', keyboard: TextInputType.number)),
                      const SizedBox(width: 10),
                      FilledButton.tonal(
                        onPressed: _busy ? null : _sendCode,
                        child: const Text('发送验证码'),
                      ),
                    ],
                  ),
                if (_devCode.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      '测试验证码 $_devCode（生产短信接通后不再显示）',
                      style: const TextStyle(color: LoopwayColors.cyan, fontSize: 11),
                    ),
                  ),
                const SizedBox(height: 18),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime),
                  onPressed: _busy
                      ? null
                      : (_mode == 0 ? _register : _codeLogin),
                  child: Text(
                    _mode == 0 ? '注册并登录' : '验证码登录 / 注册',
                    style: const TextStyle(color: LoopwayColors.page, fontWeight: FontWeight.bold),
                  ),
                ),
                if (_mode == 0) ...<Widget>[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _busy ? null : _passwordLogin,
                    child: const Text('已有账号，密码登录'),
                  ),
                ],
                const SizedBox(height: 18),
                TextButton(
                  onPressed: _busy ? null : _guest,
                  child: const Text('不注册，继续使用本机体验', style: TextStyle(color: Colors.white70)),
                ),
                if (_message.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: LoopwayColors.danger, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeButton(int value, String label) {
    final selected = _mode == value;
    return Expanded(
      child: GestureDetector(
        onTap: _busy ? null : () => setState(() => _mode = value),
        child: Container(
          margin: const EdgeInsets.all(4),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? LoopwayColors.lime : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? LoopwayColors.page : Colors.white70,
              fontSize: 12,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label, {TextInputType? keyboard, bool obscure = false}) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      obscureText: obscure,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white54),
        filled: true,
        fillColor: Colors.white10,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      ),
    );
  }
}
