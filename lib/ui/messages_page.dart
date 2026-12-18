import 'dart:async';

// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/message.dart';
import '../services/api_client.dart';
import '../theme/loopway_theme.dart';

/// P26：站内消息中心。分段「全部 / 未读」，点击详情自动已读。
/// standalone=true 时由顶部铃铛以全屏页打开，显示返回箭头；
/// 默认 false 作为主壳内嵌页（保留兼容）。
class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key, required this.api, this.standalone = false});

  final ApiClient api;
  final bool standalone;

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  List<AppMessage> _items = <AppMessage>[];
  int _unread = 0;
  bool _unreadOnly = false;
  bool _loading = true;
  bool _loadingMore = false;
  String _cursor = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && _cursor.isEmpty) return;
    setState(() {
      if (reset) {
        _loading = true;
        _cursor = '';
      } else {
        _loadingMore = true;
      }
      _error = null;
    });
    try {
      final page = await widget.api.listMessages(
        cursor: reset ? null : _cursor,
        unreadOnly: _unreadOnly,
      );
      if (!mounted) return;
      setState(() {
        _items = reset ? page.items : <AppMessage>[..._items, ...page.items];
        _unread = page.unreadCount;
        _cursor = page.nextCursor;
        _loading = false;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _markAll() async {
    try {
      final n = await widget.api.markAllMessagesRead();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(n > 0 ? '已将 $n 条消息标为已读' : '没有未读消息')),
      );
      await _load(reset: true);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _open(AppMessage message) async {
    final index = _items.indexWhere((m) => m.id == message.id);
    if (index >= 0 && !_items[index].read) {
      setState(() {
        _items[index] = AppMessage(
          id: message.id, type: message.type, channel: message.channel,
          priority: message.priority, title: message.title, body: message.body,
          payload: message.payload, read: true, createdAt: message.createdAt,
          readAt: DateTime.now().toIso8601String(),
        );
        _unread = _unread > 0 ? _unread - 1 : 0;
      });
      unawaited(widget.api.markMessageRead(message.id).catchError((_) => 0));
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: LoopwayColors.glass2,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                _typeTag(message),
                const Spacer(),
                Text(message.displayTime, style: const TextStyle(fontSize: 11, color: LoopwayColors.muted)),
              ],
            ),
            const SizedBox(height: 14),
            Text(message.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
            const SizedBox(height: 12),
            Text(message.body, style: const TextStyle(fontSize: 14, height: 1.6, color: LoopwayColors.ink)),
            const SizedBox(height: 20),
            Row(
              children: <Widget>[
                TextButton.icon(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close, size: 16),
                  label: const Text('关闭'),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await widget.api.deleteMessage(message.id);
                      if (!mounted || !ctx.mounted) return;
                      Navigator.pop(ctx);
                      setState(() => _items.removeWhere((m) => m.id == message.id));
                      messenger.showSnackBar(const SnackBar(content: Text('消息已删除')));
                    } on ApiException catch (e) {
                      if (mounted) {
                        messenger.showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    }
                  },
                  icon: const Icon(Icons.delete_outline, size: 16, color: LoopwayColors.danger),
                  label: const Text('删除', style: TextStyle(color: LoopwayColors.danger)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _typeTag(AppMessage m) {
    final meta = m.meta;
    Color color;
    try {
      color = Color(int.parse(meta.color.replaceFirst('#', '0xFF')));
    } catch (_) {
      color = LoopwayColors.muted;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(meta.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(
        backgroundColor: LoopwayColors.page,
        elevation: 0,
        title: const Text('消息', style: TextStyle(fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
        actions: <Widget>[
          if (_unread > 0)
            TextButton(onPressed: _markAll, child: const Text('全部已读', style: TextStyle(color: LoopwayColors.lime, fontSize: 12))),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Row(
              children: <Widget>[
                _segment('全部', false),
                const SizedBox(width: 8),
                _segment('未读${_unread > 0 ? ' · $_unread' : ''}', true),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: LoopwayColors.lime))
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(_error!, style: const TextStyle(color: LoopwayColors.muted, fontSize: 13)),
                            const SizedBox(height: 12),
                            ElevatedButton(onPressed: () => _load(reset: true), child: const Text('重试')),
                          ],
                        ),
                      )
                    : _items.isEmpty
                        ? const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(Icons.mark_email_read_outlined, size: 52, color: LoopwayColors.muted),
                                SizedBox(height: 12),
                                Text('暂无消息', style: TextStyle(color: LoopwayColors.muted, fontSize: 13)),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: () => _load(reset: true),
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                              itemCount: _items.length + (_cursor.isNotEmpty ? 1 : 0),
                              itemBuilder: (ctx, index) {
                                if (index == _items.length) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 16),
                                    child: Center(
                                      child: _loadingMore
                                          ? const CircularProgressIndicator(color: LoopwayColors.lime)
                                          : TextButton(
                                              onPressed: () => _load(),
                                              child: const Text('加载更多', style: TextStyle(color: LoopwayColors.lime)),
                                            ),
                                    ),
                                  );
                                }
                                return _messageTile(_items[index]);
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _segment(String label, bool unread) {
    final active = _unreadOnly == unread;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          if (_unreadOnly == unread) return;
          setState(() => _unreadOnly = unread);
          _load(reset: true);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? LoopwayColors.lime.withValues(alpha: 0.14) : LoopwayColors.page2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? LoopwayColors.lime.withValues(alpha: 0.5) : LoopwayColors.line,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700,
                color: active ? LoopwayColors.lime : LoopwayColors.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _messageTile(AppMessage m) {
    final meta = m.meta;
    Color color;
    try {
      color = Color(int.parse(meta.color.replaceFirst('#', '0xFF')));
    } catch (_) {
      color = LoopwayColors.muted;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: m.read ? LoopwayColors.line : color.withValues(alpha: 0.45)),
      ),
      child: ListTile(
        onTap: () => _open(m),
        leading: Container(
          width: 38, height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            m.type == 'TERRITORY_GAINED'
                ? Icons.flag_outlined
                : m.type == 'TERRITORY_LOST'
                    ? Icons.shield_outlined
                    : m.type == 'CHECKIN' || m.type == 'CHECKIN_MAKEUP'
                        ? Icons.calendar_month_outlined
                        : m.type == 'SHOP_EXCHANGE'
                            ? Icons.shopping_bag_outlined
                            : m.type.contains('REWARD') || m.type == 'ZONE_RESULT'
                                ? Icons.emoji_events_outlined
                                : Icons.notifications_none,
            color: color, size: 19,
          ),
        ),
        title: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                m.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13, fontWeight: m.read ? FontWeight.w500 : FontWeight.w800,
                  color: LoopwayColors.ink,
                ),
              ),
            ),
            if (!m.read)
              Container(width: 7, height: 7, decoration: const BoxDecoration(color: LoopwayColors.lime, shape: BoxShape.circle)),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            m.body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: LoopwayColors.muted, height: 1.35),
          ),
        ),
        trailing: Text(m.displayTime, style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
        isThreeLine: true,
      ),
    );
  }
}
