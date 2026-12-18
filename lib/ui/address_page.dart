import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../theme/loopway_theme.dart';

/// P7-C 收货地址页：最多 5 条、默认地址、手机号与详细地址脱敏展示。
class AddressPage extends StatefulWidget {
  const AddressPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<AddressPage> createState() => _AddressPageState();
}

class _AddressPageState extends State<AddressPage> {
  List<Map<String, dynamic>> _items = const <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.api.listMyAddresses();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _edit(Map<String, dynamic>? item) async {
    final receiver = TextEditingController(text: item?['receiver'] as String? ?? '');
    final phone = TextEditingController(text: item?['phone'] as String? ?? '');
    final address = TextEditingController(text: item?['address'] as String? ?? '');
    bool isDefault = item?['is_default'] as bool? ?? false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF121820),
          title: Text(item == null ? '新增收货地址' : '编辑收货地址',
              style: const TextStyle(color: Colors.white, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _field('收件人', receiver),
                _field('电话', phone, keyboard: TextInputType.phone),
                _field('地址', address),
                CheckboxListTile(
                  value: isDefault,
                  onChanged: (bool? v) => setDialogState(() => isDefault = v ?? false),
                  title: const Text('设为默认地址', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  activeColor: LoopwayColors.lime,
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('地址仅用于实物奖励邮寄，不进入统计与日志。',
                      style: TextStyle(color: Colors.white38, fontSize: 10)),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存', style: TextStyle(color: LoopwayColors.lime)),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;

    final body = <String, dynamic>{
      'receiver': receiver.text.trim(),
      'phone': phone.text.trim(),
      'address': address.text.trim(),
      'is_default': isDefault,
    };
    if (body['receiver'].toString().isEmpty ||
        body['phone'].toString().isEmpty ||
        body['address'].toString().isEmpty) {
      _toast('收件人、电话、地址三项必填');
      return;
    }
    try {
      final id = item?['id'] as String?;
      if (id == null) {
        await widget.api.createAddress(body);
      } else {
        await widget.api.updateAddress(id, body);
      }
      await _load();
      _toast(id == null ? '地址已新增' : '地址已更新');
    } catch (e) {
      _toast('保存失败：$e');
    }
  }

  Widget _field(String label, TextEditingController controller, {TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
          enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
          focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: LoopwayColors.lime)),
        ),
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0F14),
        title: const Text('收货地址', style: TextStyle(color: Colors.white, fontSize: 16)),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: <Widget>[
          if (_items.length < 5)
            IconButton(
              icon: const Icon(Icons.add, color: LoopwayColors.lime),
              onPressed: () => unawaited(_edit(null)),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: LoopwayColors.lime))
          : _error != null
              ? Center(child: Text('读取失败：$_error', style: const TextStyle(color: Colors.white54, fontSize: 12)))
              : _items.isEmpty
                  ? const Center(
                      child: Text('暂无收货地址，中奖后需填写地址才能邮寄实物奖励。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, fontSize: 12)))
                  : ListView.builder(
                      padding: const EdgeInsets.all(14),
                      itemCount: _items.length,
                      itemBuilder: (BuildContext ctx, int index) {
                        final item = _items[index];
                        final isDefault = item['is_default'] as bool? ?? false;
                        return Card(
                          color: const Color(0xFF121820),
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            title: Row(
                              children: <Widget>[
                                Text('${item['receiver'] ?? ''}  ${item['phone'] ?? ''}',
                                    style: const TextStyle(color: Colors.white, fontSize: 13)),
                                if (isDefault)
                                  const Padding(
                                    padding: EdgeInsets.only(left: 6),
                                    child: Chip(
                                      label: Text('默认', style: TextStyle(fontSize: 9, color: Colors.black)),
                                      backgroundColor: LoopwayColors.lime,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '${item['address'] ?? ''}',
                                style: const TextStyle(color: Colors.white54, fontSize: 11),
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert, color: Colors.white54, size: 18),
                              onSelected: (String value) async {
                                if (value == 'edit') {
                                  await _edit(item);
                                } else if (value == 'default') {
                                  await widget.api.setDefaultAddress(item['id'] as String);
                                  await _load();
                                } else if (value == 'delete') {
                                  await widget.api.deleteAddress(item['id'] as String);
                                  await _load();
                                }
                              },
                              itemBuilder: (BuildContext ctx) => <PopupMenuEntry<String>>[
                                const PopupMenuItem<String>(value: 'edit', child: Text('编辑')),
                                if (!isDefault)
                                  const PopupMenuItem<String>(value: 'default', child: Text('设为默认')),
                                const PopupMenuItem<String>(value: 'delete', child: Text('删除')),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
