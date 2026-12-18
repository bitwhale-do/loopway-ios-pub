import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../theme/loopway_theme.dart';
import 'address_page.dart';

/// P7-C 我的奖励：实物奖励领取、默认地址引用、物流进度。
class RewardsPage extends StatefulWidget {
  const RewardsPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<RewardsPage> createState() => _RewardsPageState();
}

class _RewardsPageState extends State<RewardsPage> {
  List<Map<String, dynamic>> _items = const <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _addresses = const <Map<String, dynamic>>[];
  bool _loading = true;

  static const Map<String, String> _statusText = <String, String>{
    'PENDING_CLAIM': '待领取',
    'PENDING_ADDRESS': '待填地址',
    'PENDING_SHIP': '待发货',
    'SHIPPED': '已发货',
    'COMPLETED': '已完成',
    'VOID': '已作废',
    'EXPIRED': '已过期',
  };

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait(<Future<dynamic>>[
        widget.api.listMyRewards(),
        widget.api.listMyAddresses(),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<Map<String, dynamic>>;
        _addresses = results[1] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _claim(Map<String, dynamic> item) async {
    final defaultAddress = _addresses.where((Map<String, dynamic> a) => a['is_default'] == true).toList();
    if (_addresses.isEmpty || defaultAddress.isEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          backgroundColor: const Color(0xFF121820),
          title: const Text('需要收货地址', style: TextStyle(color: Colors.white, fontSize: 15)),
          content: const Text('领取实物奖励需要先设置默认收货地址。',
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
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(builder: (BuildContext ctx) => AddressPage(api: widget.api)),
        );
        await _load();
      }
      return;
    }
    try {
      await widget.api.claimReward(item['id'] as String, defaultAddress.first['id'] as String);
      await _load();
      _toast('已提交领取，等待发货');
    } catch (e) {
      _toast('领取失败：$e');
    }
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
        title: const Text('我的奖励', style: TextStyle(color: Colors.white, fontSize: 16)),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.location_on_outlined, color: LoopwayColors.lime),
            tooltip: '收货地址',
            onPressed: () async {
              await Navigator.push<void>(
                context,
                MaterialPageRoute<void>(builder: (BuildContext ctx) => AddressPage(api: widget.api)),
              );
              await _load();
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: LoopwayColors.lime))
          : _items.isEmpty
              ? const Center(
                  child: Text('暂无奖励记录。参与赛事、赛季或全城目标后可获得奖励。',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54, fontSize: 12)))
              : ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: _items.length,
                  itemBuilder: (BuildContext ctx, int index) {
                    final item = _items[index];
                    final status = item['status'] as String? ?? '';
                    return Card(
                      color: const Color(0xFF121820),
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                Text('${item['reward_name'] ?? '实物奖励'}',
                                    style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                                Chip(
                                  label: Text(_statusText[status] ?? status,
                                      style: const TextStyle(fontSize: 10, color: Colors.black)),
                                  backgroundColor: status == 'COMPLETED'
                                      ? LoopwayColors.lime
                                      : status == 'VOID' || status == 'EXPIRED'
                                          ? LoopwayColors.coral
                                          : LoopwayColors.cyan,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text('来源：${item['source_type'] ?? ''} · 创建于 ${item['created_at'] ?? ''}',
                                style: const TextStyle(color: Colors.white38, fontSize: 10)),
                            if (status == 'SHIPPED' || status == 'COMPLETED') ...<Widget>[
                              const SizedBox(height: 8),
                              Text('快递：${item['carrier'] ?? ''} · 运单号：${item['tracking_no'] ?? ''}',
                                  style: const TextStyle(color: LoopwayColors.cyan, fontSize: 11)),
                            ],
                            if (status == 'PENDING_CLAIM' || status == 'PENDING_ADDRESS') ...<Widget>[
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerRight,
                                child: ElevatedButton(
                                  onPressed: () => unawaited(_claim(item)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: LoopwayColors.lime,
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                                  ),
                                  child: const Text('确认领取', style: TextStyle(fontSize: 11)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
