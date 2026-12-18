import 'dart:async';

// ignore: deprecated_member_use // Flutter 3.50 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/challenge.dart';
import '../services/api_client.dart';
import '../theme/loopway_theme.dart';

/// 赛事详情页：规则、奖励、赞助商与报名入口。
class EventDetailPage extends StatefulWidget {
  const EventDetailPage({super.key, required this.api, required this.event});

  final ApiClient api;
  final EventItem event;

  @override
  State<EventDetailPage> createState() => _EventDetailPageState();
}

class _EventDetailPageState extends State<EventDetailPage> {
  late EventItem _event;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _event = widget.event;
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      final fresh = await widget.api.getEvent(_event.id);
      if (mounted) setState(() => _event = fresh);
    } catch (_) {
      // 列表数据已可用，详情刷新失败不阻塞展示。
    }
  }

  Future<void> _register() async {
    if (_event.registered || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.registerEvent(_event.id);
      final fresh = await widget.api.getEvent(_event.id);
      if (!mounted) return;
      setState(() {
        _event = fresh;
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('报名成功')));
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tags = _event.tags;
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      appBar: AppBar(
        backgroundColor: LoopwayColors.page,
        elevation: 0,
        title: Text('赛事详情', style: TextStyle(color: LoopwayColors.ink, fontSize: 16, fontWeight: FontWeight.w700)),
        iconTheme: IconThemeData(color: LoopwayColors.ink),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
        children: <Widget>[
          _Hero(event: _event),
          const SizedBox(height: 14),
          if (tags.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: tags.map((tag) => _Tag(label: tag)).toList(growable: false),
            ),
          if (tags.isNotEmpty) const SizedBox(height: 16),
          _Section(
            title: '赛事信息',
            children: <Widget>[
              _Line(label: '时间', value: '${_event.shortStart} — ${_event.shortEnd}'),
              _Line(label: '参与', value: _event.participationText),
              _Line(label: '门槛', value: 'Lv.${_event.minLevel}${_event.maxParticipants == null ? '' : ' · 上限 ${_event.maxParticipants} 人'}'),
              _Line(label: '已报名', value: '${_event.registrations} 人'),
            ],
          ),
          _Section(
            title: '玩法规则',
            children: _event.rules.isEmpty
                ? <Widget>[const _Empty(text: '主办方暂未填写详细规则')]
                : _event.rules.entries
                    .map((e) => _Line(label: _ruleLabel(e.key), value: e.value.toString()))
                    .toList(growable: false),
          ),
          _Section(
            title: '奖励说明',
            children: <Widget>[
              _Line(label: '积分池', value: '${_event.rewardPool} 分'),
              if (_event.reward.isEmpty)
                const _Empty(text: '完成参与即可计入赛事贡献')
              else
                ..._event.reward.entries.map((e) => _Line(label: _rewardLabel(e.key), value: e.value.toString())),
            ],
          ),
          if (_event.sponsors.isNotEmpty)
            _Section(
              title: '赞助支持',
              children: _event.sponsors
                  .map((s) => _Line(label: s['name']?.toString() ?? '赞助商', value: s['url']?.toString() ?? '—'))
                  .toList(growable: false),
            ),
          if (_event.detail.isNotEmpty)
            _Section(
              title: '详细说明',
              children: _event.detail.entries
                  .map((e) => _Paragraph(text: '${e.key}：${e.value}'))
                  .toList(growable: false),
            ),
          if (_event.description.isNotEmpty) _Section(title: '简介', children: <Widget>[_Paragraph(text: _event.description)]),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: LoopwayColors.coral, fontSize: 12)),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
        decoration: BoxDecoration(
          color: LoopwayColors.page,
          border: Border(top: BorderSide(color: LoopwayColors.line)),
        ),
        child: SizedBox(
          height: 46,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _event.registered ? LoopwayColors.glass2 : LoopwayColors.lime,
              foregroundColor: _event.registered ? LoopwayColors.muted : LoopwayColors.page,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _event.registered || _busy ? null : _register,
            child: Text(
              _busy ? '报名中…' : (_event.registered ? '已报名' : '立即报名'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
    );
  }

  String _ruleLabel(String key) => switch (key) {
        'distance_km' => '里程目标',
        'period' => '判定周期',
        'territory' => '圈地目标',
        'relay' => '接力目标',
        _ => key,
      };

  String _rewardLabel(String key) => switch (key) {
        'participation' => '参与奖',
        'rank1' => '第一名',
        'rank2' => '第二名',
        'rank3' => '第三名',
        'badge' => '限定铭牌',
        _ => key,
      };
}

class _Hero extends StatelessWidget {
  const _Hero({required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: <Color>[
            LoopwayColors.cyan.withValues(alpha: 0.32),
            LoopwayColors.lime.withValues(alpha: 0.18),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: LoopwayColors.cyan.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(event.typeText, style: TextStyle(color: LoopwayColors.cyan, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 8),
              Text('积分池 ${event.rewardPool}', style: TextStyle(color: LoopwayColors.lime, fontSize: 11, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          Text(event.name, style: TextStyle(color: LoopwayColors.ink, fontSize: 20, fontWeight: FontWeight.w900)),
          if (event.subtitle.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(event.subtitle, style: TextStyle(color: LoopwayColors.ink.withValues(alpha: 0.78), fontSize: 13)),
          ],
          if (event.titleSponsor.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text('冠名 · ${event.titleSponsor}', style: TextStyle(color: LoopwayColors.amber, fontSize: 11, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: LoopwayColors.glass2,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Text(label, style: TextStyle(color: LoopwayColors.muted, fontSize: 11)),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: LoopwayColors.glass2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: TextStyle(color: LoopwayColors.ink, fontSize: 14, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 66, child: Text(label, style: TextStyle(color: LoopwayColors.muted, fontSize: 11))),
          Expanded(child: Text(value, style: TextStyle(color: LoopwayColors.ink, fontSize: 12))),
        ],
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: TextStyle(color: LoopwayColors.ink.withValues(alpha: 0.82), fontSize: 12, height: 1.5)),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: TextStyle(color: LoopwayColors.muted, fontSize: 11));
  }
}
