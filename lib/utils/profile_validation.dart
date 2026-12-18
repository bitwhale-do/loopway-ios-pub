/// 昵称客户端预校验。服务端仍有最终强校验，这里只做即时反馈。
class NicknameCheck {
  const NicknameCheck(this.normalized, this.rule);

  final String normalized;
  final String? rule;

  bool get ok => rule == null;
}

final RegExp _phone = RegExp(r'1[3-9]\d{9}');
final RegExp _qq = RegExp(r'(qq|扣扣)\s*[:：]?\s*\d{5,12}', caseSensitive: false);
final RegExp _wechat = RegExp(
  r'(微信|weixin|wx|v信|薇信|威信)\s*[:：]?\s*[a-z0-9_-]{4,20}',
  caseSensitive: false,
);
final RegExp _email = RegExp(
  r'[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}',
  caseSensitive: false,
);
final RegExp _url = RegExp(r'(https?://|www\.|t\.cn|bit\.ly)', caseSensitive: false);
final RegExp _qr = RegExp(r'(二维码|扫码|加微|加v)', caseSensitive: false);

NicknameCheck checkNicknameLocally(
  String raw, {
  int minLen = 2,
  int maxLen = 16,
}) {
  final normalized = normalizeNickname(raw);
  final length = normalized.runes.length;
  if (length < minLen || length > maxLen) {
    return NicknameCheck(normalized, 'nickname.length');
  }

  final compact = normalized.runes
      .where((r) =>
          (r >= 0x30 && r <= 0x39) ||
          (r >= 0x41 && r <= 0x5A) ||
          (r >= 0x61 && r <= 0x7A))
      .map((r) => String.fromCharCode(r))
      .join();

  if (_phone.hasMatch(compact)) return NicknameCheck(normalized, 'contact.phone');
  if (_qq.hasMatch(normalized)) return NicknameCheck(normalized, 'contact.qq');
  if (_wechat.hasMatch(normalized)) return NicknameCheck(normalized, 'contact.wechat');
  if (_email.hasMatch(normalized)) return NicknameCheck(normalized, 'contact.email');
  if (_url.hasMatch(normalized)) return NicknameCheck(normalized, 'contact.url');
  if (_qr.hasMatch(normalized)) return NicknameCheck(normalized, 'contact.qr');
  return NicknameCheck(normalized, null);
}

String normalizeNickname(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.runes) {
    if (rune == 0x200B || rune == 0x200C || rune == 0x200D || rune == 0xFEFF) {
      continue;
    }
    if (rune >= 0xFF01 && rune <= 0xFF5E) {
      buffer.writeCharCode(rune - 0xFEE0);
      continue;
    }
    if (rune == 0x3000) {
      buffer.write(' ');
      continue;
    }
    buffer.writeCharCode(rune);
  }
  return buffer.toString().trim().split(RegExp(r'\s+')).join(' ');
}

String localRuleMessage(String rule) {
  switch (rule) {
    case 'nickname.length':
      return '昵称长度需在 2–16 字之间';
    case 'contact.phone':
      return '昵称不能包含手机号';
    case 'contact.qq':
      return '昵称不能包含 QQ 号';
    case 'contact.wechat':
      return '昵称不能包含微信号';
    case 'contact.email':
      return '昵称不能包含邮箱';
    case 'contact.url':
      return '昵称不能包含网址或短链';
    case 'contact.qr':
      return '昵称不能包含二维码或扫码引导';
    default:
      return '昵称未通过内容安全校验';
  }
}
