import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../theme/loopway_theme.dart';
import 'address_page.dart';

/// 积分商城：虚拟 / 道具 / 实物兑换，固定 1 积分 = 0.01 元。
class ShopPage extends StatefulWidget {
  const ShopPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  static const Map<String, String> _kindText = <String, String>{
    'VIRTUAL': '虚拟', 'ITEM': '道具', 'PHYSICAL': '实物',
  };
  static const Map<String, String> _orderText = <String, String>{
    'PAID': '待处理', 'FULFILLING': '待发货', 'SHIPPED': '已发货',
    'COMPLETED': '已完成', 'CANCELLED': '已取消',
  };

  List<Map<String, dynamic>> _items = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _orders = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _addresses = const <Map<String, dynamic>>[];
  String _filter = 'ALL';
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait(<Future<dynamic>>[
        widget.api.listShopItems(),
        widget.api.listMyAddresses(),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<Map<String, dynamic>>;
        _addresses = results[1] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String? _defaultAddressId() {
    for (final a in _addresses) {
      if (a['is_default'] == true) return a['id'] as String?;
    }
    return _addresses.isEmpty ? null : _addresses.first['id'] as String?;
  }

  Future<void> _exchange(Map<String, dynamic> item) async {
    if (_busy) return;
    final kind = item['kind'] as String? ?? '';
    String? addressId;
    if (kind == 'PHYSICAL') {
      addressId = _defaultAddressId();
      if (addressId == null) {
        final go = await showDialog<bool>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
            backgroundColor: const Color(0xFF121820),
            title: const Text('需要收货地址', style: TextStyle(color: Colors.white, fontSize: 15)),
            content: const Text('实物兑换需要先设置默认收货地址（姓名 / 地址 / 电话）。',
                style: TextStyle(color: Colors.white70, fontSize: 12)),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('去设置', style: TextStyle(color: LoopwayColors.lime)),
              ),
            ],
          ),
        );
        if (go == true && mounted) {
          await Navigator.push<void>(context, MaterialPageRoute<void>(
            builder: (BuildContext ctx) => AddressPage(api: widget.api),
          ));
          await _load();
        }
        return;
      }
    }
    final price = item['price_points'] as int? ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121820),
        title: const Text('确认兑换', style: TextStyle(color: Colors.white, fontSize: 15)),
        content: Text('「${item['name']}」需要 $price 积分。\n固定比例 100 积分 = 1 元。',
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认兑换', style: TextStyle(color: LoopwayColors.lime)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await widget.api.exchangeItem(item['id'] as String, addressId: addressId);
      _toast('兑换成功');
      await _load();
    } catch (e) {
      _toast('兑换失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showOrders() async {
    try {
      _orders = await widget.api.listMyOrders();
    } catch (_) {
      _toast('读取兑换记录失败');
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF121820),
      builder: (BuildContext ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('兑换记录', style: TextStyle(color: Colors.white, fontSize: 15)),
              const SizedBox(height: 10),
              if (_orders.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('暂无兑换记录', style: TextStyle(color: Colors.white54, fontSize: 12)),
                )
              else
                SizedBox(
                  height: 320,
                  child: ListView.builder(
                    itemCount: _orders.length,
                    itemBuilder: (BuildContext ctx, int i) {
                      final o = _orders[i];
                      final tracking = o['tracking_no'] as String? ?? '';
                      return ListTile(
                        title: Text('${o['name']} · ${o['price_points']} 分',
                            style: const TextStyle(color: Colors.white, fontSize: 12)),
                        subtitle: Text(
                          '${_orderText[o['status']] ?? o['status']}${tracking.isNotEmpty ? ' · $tracking' : ''}',
                          style: const TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                        trailing: o['status'] == 'PAID'
                            ? TextButton(
                                onPressed: () async {
                                  try {
                                    await widget.api.cancelOrder(o['id'] as String);
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    await _load();
                                    _toast('已取消，积分已退回');
                                  } catch (e) {
                                    _toast('取消失败：$e');
                                  }
                                },
                                child: const Text('取消', style: TextStyle(color: LoopwayColors.coral)),
                              )
                            : null,
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filter == 'ALL'
        ? _items
        : _items.where((Map<String, dynamic> e) => e['kind'] == _filter).toList();
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(
        backgroundColor: LoopwayColors.page,
        title: const Text('积分兑换', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
        iconTheme: const IconThemeData(color: LoopwayColors.ink),
        actions: <Widget>[
          TextButton(onPressed: () => unawaited(_showOrders()),
              child: const Text('兑换记录', style: TextStyle(color: LoopwayColors.lime, fontSize: 12))),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(
              children: <Widget>[
                for (final f in <String>['ALL', 'VIRTUAL', 'ITEM', 'PHYSICAL'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f == 'ALL' ? '全部' : _kindText[f] ?? f,
                          style: TextStyle(fontSize: 11, color: _filter == f ? Colors.black : LoopwayColors.ink)),
                      selected: _filter == f,
                      selectedColor: LoopwayColors.lime,
                      backgroundColor: LoopwayColors.page2,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('固定比例：100 积分 = 1 元 · 实物由平台自营邮寄',
                  style: TextStyle(color: LoopwayColors.muted, fontSize: 10)),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: LoopwayColors.lime))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                      itemCount: filtered.length,
                      itemBuilder: (BuildContext ctx, int i) {
                        final it = filtered[i];
                        final stock = it['stock'] as int? ?? -1;
                        final exchanged = it['exchanged'] as int? ?? 0;
                        final limit = it['per_user_limit'] as int? ?? 1;
                        final soldOut = stock == 0 || exchanged >= limit;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: LoopwayColors.glass,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: LoopwayColors.line),
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 56, height: 56,
                                decoration: BoxDecoration(
                                  color: LoopwayColors.page2,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: (it['image_url'] as String? ?? '').isNotEmpty
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.network(it['image_url'] as String,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard,
                                                color: LoopwayColors.lime)),
                                      )
                                    : const Icon(Icons.card_giftcard, color: LoopwayColors.lime),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Expanded(
                                          child: Text('${it['name']}',
                                              style: const TextStyle(color: LoopwayColors.ink,
                                                  fontSize: 13, fontWeight: FontWeight.w700)),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: LoopwayColors.page2,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(_kindText[it['kind']] ?? '',
                                              style: const TextStyle(color: LoopwayColors.muted, fontSize: 9)),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text('${it['description'] ?? ''}',
                                        style: const TextStyle(color: LoopwayColors.muted, fontSize: 10),
                                        maxLines: 2, overflow: TextOverflow.ellipsis),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: <Widget>[
                                        Text('${it['price_points']} 分',
                                            style: const TextStyle(color: LoopwayColors.lime,
                                                fontSize: 14, fontWeight: FontWeight.w800)),
                                        Text('已兑 $exchanged/$limit${stock < 0 ? '' : ' · 库存 $stock'}',
                                            style: const TextStyle(color: LoopwayColors.muted, fontSize: 10)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 64,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: soldOut ? LoopwayColors.page2 : LoopwayColors.lime,
                                    foregroundColor: soldOut ? LoopwayColors.muted : Colors.black,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  onPressed: soldOut || _busy ? null : () => unawaited(_exchange(it)),
                                  child: Text(soldOut ? '已兑完' : '兑换',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
