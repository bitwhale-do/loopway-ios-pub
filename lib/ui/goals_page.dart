import 'dart:async';

// ignore: deprecated_member_use // Flutter 3.50 沿用 SDK 内置 Material
import 'package:flutter/material.dart';

import '../models/challenge.dart';
import '../models/season.dart';
import '../models/social.dart';
import '../services/api_client.dart';
import '../theme/loopway_theme.dart';
import '../models/zone.dart';
import '../widgets/celebration_overlay.dart';
import 'event_detail_page.dart';

/// A10 目标页：本周进度从服务端真实聚合，奖励发放标注 V1 开启。
class GoalsPage extends StatefulWidget {
  const GoalsPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  GoalList? _goals;
  FactionItem? _mine;
  FactionGoalList? _factionGoals;
  List<ChallengeItem>? _challenges;
  List<EventItem>? _events;
  List<ZoneItem>? _zones;
  List<Season>? _seasons;
  List<LeaderboardItem>? _leaderboard;
  ClubLedger? _clubLedger;
  String? _error;

  /// 效果图 02：目标分类 Tab（全部/跑步/领地/阵营/赛季）。
  String _goalCategory = '全部';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final goals = await widget.api.getGoals();
      if (!mounted) return;
      setState(() => _goals = goals);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
      return;
    }
    // 阵营目标失败不影响个人目标展示。
    FactionItem? mine;
    FactionGoalList? factionGoals;
    try {
      final factions = await widget.api.listFactions();
      mine = factions.mine;
      if (mine != null) factionGoals = await widget.api.getFactionGoals(mine.id);
    } catch (_) {
      // 忽略：下方给出轻量提示。
    }
    List<ChallengeItem>? challenges;
    List<EventItem>? events;
    List<ZoneItem>? zones;
    List<Season>? seasons;
    List<LeaderboardItem>? leaderboard;
    ClubLedger? clubLedger;
    try {
      challenges = await widget.api.listChallenges();
      events = await widget.api.listEvents();
      zones = await widget.api.listZones();
      seasons = await widget.api.listSeasons();
      leaderboard = await widget.api.listLeaderboard();
      clubLedger = await widget.api.getClubLedger();
    } catch (_) {
      // 挑战/赛事/目标区/赛季/榜单失败不影响个人与队伍目标。
    }
    if (!mounted) return;
    setState(() {
      _mine = mine;
      _factionGoals = factionGoals;
      _challenges = challenges;
      _events = events;
      _zones = zones;
      _seasons = seasons;
      _leaderboard = leaderboard;
      _clubLedger = clubLedger;
    });
  }

  Future<void> _createChallenge() async {
    final controller = TextEditingController(text: '本周 3km × 7 天');
    final target = TextEditingController(text: '3');
    final days = TextEditingController(text: '7');
    final opponent = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: LoopwayColors.page2,
        title: const Text('发起挑战', style: TextStyle(color: LoopwayColors.ink, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(controller: controller, decoration: const InputDecoration(labelText: '标题')),
              TextField(controller: target, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '每日目标 km')),
              TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '天数')),
              TextField(controller: opponent, decoration: const InputDecoration(labelText: '对手编号（留空公开）')),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime, foregroundColor: LoopwayColors.page),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('发起'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.createChallenge(
        title: controller.text.trim(),
        dailyTargetKm: double.tryParse(target.text) ?? 3,
        days: int.tryParse(days.text) ?? 7,
        opponentCode: opponent.text.trim(),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('发起失败：$error')));
      }
    }
  }

  Future<void> _actOnChallenge(ChallengeItem item, String action) async {
    try {
      if (action == 'accept') {
        await widget.api.acceptChallenge(item.id);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已接受挑战，计时开始')),
          );
        }
      } else {
        final settled = await widget.api.settleChallenge(item.id);
        if (!mounted) return;
        final bool isCreator = settled.creator.userCode == settled.viewerCode;
        final ChallengeParty mine = isCreator
            ? settled.creator
            : (settled.opponent ?? settled.creator);
        await showCelebration(
          context,
          title: '挑战结算完成',
          subtitle: '${item.title} · ${mine.result ?? '已结算'}',
          points: mine.points ?? 0,
          badgeLabel: mine.result == 'WIN' ? '竞速铭牌进度 +1' : null,
          icon: Icons.emoji_events_outlined,
          accent: mine.result == 'WIN' ? LoopwayColors.amber : LoopwayColors.cyan,
        );
      }
      if (!mounted) return;
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    }
  }

  Future<void> _registerEvent(EventItem event) async {
    try {
      await widget.api.registerEvent(event.id);
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('报名失败：$error')));
      }
    }
  }

  Future<void> _openEvent(EventItem event) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => EventDetailPage(api: widget.api, event: event),
      ),
    );
    if (changed == true) await _load();
  }

  Future<void> _joinSeason(Season season) async {
    try {
      await widget.api.joinSeason(season.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已加入本赛季目标，限定铭牌可领取')),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('加入失败：$error')));
      }
    }
  }

  Future<void> _claimSeasonGoal(SeasonGoal goal) async {
    try {
      final result = await widget.api.claimSeasonGoal(goal.id);
      if (!mounted) return;
      await showCelebration(
        context,
        title: '赛季目标达成',
        subtitle: '${goal.typeLabel} ${goal.progress}/${goal.target} · 限定铭牌已解锁',
        points: (result['awarded_points'] as num?)?.toInt() ?? goal.points,
        badgeLabel: goal.badgeName.isNotEmpty ? goal.badgeName : null,
        icon: Icons.military_tech_outlined,
        accent: LoopwayColors.amber,
      );
      if (!mounted) return;
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('领取失败：$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final goals = _goals;
    return Scaffold(
      backgroundColor: LoopwayColors.page,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          color: LoopwayColors.lime,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 32),
            children: <Widget>[
              _GoalHeader(
                category: _goalCategory,
                onCategory: (c) => setState(() => _goalCategory = c),
                doneCount: goals?.items.where((g) => g.progress >= 1).length ?? 0,
                totalCount: goals?.items.length ?? 0,
              ),
              const SizedBox(height: 14),
              if (_error != null)
                _ErrorState(error: _error!, onRetry: () => unawaited(_load()))
              else if (goals == null)
                const _Skeleton()
              else
                ...goals.items.map((g) => _GoalCard(goal: g)),
              if (goals != null) ...<Widget>[
                const SizedBox(height: 6),
                _Note(text: goals.note),
              ],
              const SizedBox(height: 18),
              if (_mine != null)
                _SectionTitle(title: '${_mine!.name} · 队伍目标', color: _mine!.color),
              if (_factionGoals != null) ...<Widget>[
                ..._factionGoals!.items.map((g) => _FactionGoalCard(goal: g)),
                _Note(text: _factionGoals!.note),
              ] else if (_mine != null)
                const _Note(text: '阵营目标暂时无法加载，下拉可重试。'),
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  const Expanded(
                    child: _SectionTitle(title: '挑战赛 · 7 天里程', color: '#ffb86b'),
                  ),
                  InkWell(
                    onTap: () => unawaited(_createChallenge()),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Icon(Icons.add_circle_outline, color: LoopwayColors.amber, size: 20),
                    ),
                  ),
                ],
              ),
              if (_challenges != null && _challenges!.isNotEmpty)
                ..._challenges!.map((c) => _ChallengeCard(
                      challenge: c,
                      onAccept: () => unawaited(_actOnChallenge(c, 'accept')),
                      onSettle: () => unawaited(_actOnChallenge(c, 'settle')),
                    ))
              else
                const _Note(text: '暂无挑战。发起一场 7 天里程 PK，胜者 +100 分、败者 +20 分。'),
              const SizedBox(height: 18),
              const _SectionTitle(title: '赛事活动', color: '#45e0ff'),
              if (_events != null && _events!.isNotEmpty)
                ..._events!.map((e) => _EventCard(
                      event: e,
                      onOpen: () => unawaited(_openEvent(e)),
                      onRegister: () => unawaited(_registerEvent(e)),
                    ))
              else
                const _Note(text: '当前城市暂无进行中的赛事。'),
              const SizedBox(height: 18),
              const _SectionTitle(title: '城市赛季 · 限定铭牌', color: '#ffd479'),
              if (_seasons != null && _seasons!.isNotEmpty)
                ..._seasons!.map((s) => _SeasonCard(
                      season: s,
                      onJoin: () => unawaited(_joinSeason(s)),
                      onClaim: (g) => unawaited(_claimSeasonGoal(g)),
                    ))
              else
                const _Note(text: '当前城市暂无开放赛季。'),
              const SizedBox(height: 18),
              const _SectionTitle(title: '目标区争夺', color: '#b8ff5c'),
              if (_zones != null && _zones!.isNotEmpty)
                ..._zones!.map((z) => _ZoneCard(zone: z))
              else
                const _Note(text: '当前城市暂无开放的目标区。'),
              const SizedBox(height: 18),
              const _SectionTitle(title: '周联赛 · 城市跑者榜', color: '#9fd8ff'),
              if (_leaderboard != null && _leaderboard!.isNotEmpty)
                ..._leaderboard!.take(10).map((r) => _LeaderboardRow(item: r))
              else
                const _Note(text: '本周榜单暂未刷新，完成跑步后下一个刷新周期即可看到。'),
              if (_clubLedger != null) ...<Widget>[
                const SizedBox(height: 14),
                _SectionTitle(
                  title: _clubLedger!.clubName.isNotEmpty
                      ? '${_clubLedger!.clubName} · 领地台账'
                      : '俱乐部 · 领地台账',
                  color: '#b8ff5c',
                ),
                if (_clubLedger!.items.isNotEmpty)
                  ..._clubLedger!.items.take(8).map((e) => _LedgerRow(item: e))
                else
                  const _Note(text: '俱乐部暂无领地变动记录。'),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SeasonCard extends StatelessWidget {
  const _SeasonCard({
    required this.season,
    required this.onJoin,
    required this.onClaim,
  });

  final Season season;
  final VoidCallback onJoin;
  final ValueChanged<SeasonGoal> onClaim;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: LoopwayColors.page2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(season.name,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
                    const SizedBox(height: 3),
                    Text('${season.startsAt} – ${season.endsAt} · ${season.code}',
                        style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                  ],
                ),
              ),
              if (!season.joined)
                TextButton(onPressed: onJoin, child: const Text('加入赛季'))
              else
                const Text('已参与', style: TextStyle(fontSize: 11, color: LoopwayColors.lime)),
            ],
          ),
          if (season.coverUrl.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                season.coverUrl,
                height: 96,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(height: 0),
              ),
            ),
          ],
          if (season.intro.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(season.intro,
                style: const TextStyle(fontSize: 11, color: LoopwayColors.muted, height: 1.5)),
          ],
          const SizedBox(height: 10),
          ...season.goals.map((g) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${g.typeLabel} ${g.progress}${g.unit} / ${g.target}${g.unit} · +${g.points} 分 · ${g.badgeName}',
                            style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
                          ),
                        ),
                        if (g.claimable)
                          TextButton(
                            onPressed: () => onClaim(g),
                            child: const Text('领取'),
                          )
                        else if (g.status == 'SETTLED')
                          const Text('已领取', style: TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: g.ratio,
                      minHeight: 4,
                      backgroundColor: LoopwayColors.line,
                      color: g.claimable ? LoopwayColors.amber : LoopwayColors.lime,
                    ),
                    if (g.description.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 5),
                      Text(g.description,
                          style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                    ],
                    if (g.rewardImageUrl.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          g.rewardImageUrl,
                          height: 64,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox(height: 0),
                        ),
                      ),
                    ],
                  ],
                ),
              )),
        ],
      ),
    );
  }
}

/// 效果图 02 头部：7 日日历 + 本周完成度进度条 + 分类 Tab。
class _GoalHeader extends StatelessWidget {
  const _GoalHeader({
    required this.category,
    required this.onCategory,
    required this.doneCount,
    required this.totalCount,
  });

  final String category;
  final ValueChanged<String> onCategory;
  final int doneCount;
  final int totalCount;

  static const _categories = <String>['全部', '跑步', '领地', '阵营', '赛季'];
  static const _week = <String>['一', '二', '三', '四', '五', '六', '日'];

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final monday = now.subtract(Duration(days: now.weekday - 1));
    final todayIndex = now.weekday - 1;
    final pct = totalCount == 0 ? 0.0 : (doneCount / totalCount).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // 7 日日历。
        Row(
          children: <Widget>[
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Container(
                  margin: EdgeInsets.only(right: i < 6 ? 5 : 0),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: i == todayIndex
                        ? LoopwayColors.lime.withValues(alpha: 0.14)
                        : Colors.white.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: i == todayIndex
                          ? LoopwayColors.lime.withValues(alpha: 0.5)
                          : LoopwayColors.line,
                    ),
                  ),
                  child: Column(
                    children: <Widget>[
                      Text(
                        _week[i],
                        style: TextStyle(
                          fontSize: 9,
                          color: i == todayIndex ? LoopwayColors.lime : LoopwayColors.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${monday.add(Duration(days: i)).day}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: i == todayIndex ? LoopwayColors.lime : LoopwayColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        // 本周完成度进度卡。
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: LoopwayColors.glass,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: LoopwayColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.calendar_month_outlined, size: 15, color: LoopwayColors.lime),
                  const SizedBox(width: 7),
                  const Text(
                    '本周完成度',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: LoopwayColors.ink),
                  ),
                  const Spacer(),
                  Text(
                    '$doneCount / $totalCount 项',
                    style: const TextStyle(fontSize: 11, color: LoopwayColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: pct,
                  minHeight: 6,
                  backgroundColor: Colors.white.withValues(alpha: 0.09),
                  color: LoopwayColors.lime,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    pct >= 1 ? '本周目标已全部完成' : '继续完成目标解锁周铭牌',
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
                  ),
                  const Text(
                    '+600 分',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: LoopwayColors.amber),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 分类 Tab。
        SizedBox(
          height: 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final c = _categories[i];
              final on = c == category;
              return GestureDetector(
                onTap: () => onCategory(c),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: on ? LoopwayColors.lime.withValues(alpha: 0.12) : Colors.transparent,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: on ? LoopwayColors.lime.withValues(alpha: 0.4) : LoopwayColors.line,
                    ),
                  ),
                  child: Text(
                    c,
                    style: TextStyle(
                      fontSize: 11,
                      color: on ? LoopwayColors.lime : LoopwayColors.muted,
                      fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({required this.goal});

  final GoalItem goal;

  @override
  Widget build(BuildContext context) {
    final pct = (goal.progress * 100).round();
    final current = goal.unit == 'km' ? goal.current.toStringAsFixed(1) : '${goal.current.round()}';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(goal.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: goal.claimable
                      ? LoopwayColors.lime.withValues(alpha: 0.16)
                      : LoopwayColors.page2,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  goal.claimable ? '可领取' : '$pct%',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: goal.claimable ? LoopwayColors.lime : LoopwayColors.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(goal.subtitle, style: const TextStyle(fontSize: 11, color: LoopwayColors.muted)),
          const SizedBox(height: 15),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: goal.progress,
              minHeight: 7,
              backgroundColor: LoopwayColors.line,
              valueColor: const AlwaysStoppedAnimation<Color>(LoopwayColors.lime),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Text('$current / ${goal.target}${goal.unit}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
              const Spacer(),
              Icon(Icons.card_giftcard_outlined, size: 13, color: LoopwayColors.amber),
              const SizedBox(width: 4),
              Text('+${goal.reward} 分 · V1', style: const TextStyle(fontSize: 11, color: LoopwayColors.amber)),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.color});

  final String title;
  final String color;

  @override
  Widget build(BuildContext context) {
    Color accent;
    try {
      accent = Color(int.parse(color.replaceFirst('#', 'FF'), radix: 16));
    } catch (_) {
      accent = LoopwayColors.lime;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
      child: Row(
        children: <Widget>[
          Container(width: 4, height: 17, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 9),
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
        ],
      ),
    );
  }
}

class _FactionGoalCard extends StatelessWidget {
  const _FactionGoalCard({required this.goal});

  final FactionGoalItem goal;

  @override
  Widget build(BuildContext context) {
    final pct = (goal.progress * 100).round();
    final current = goal.unit == 'km' ? goal.current.toStringAsFixed(1) : '${goal.current.round()}';
    final mine = goal.myContribution == goal.myContribution.roundToDouble()
        ? '${goal.myContribution.round()}'
        : goal.myContribution.toStringAsFixed(1);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LoopwayColors.glass2,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(goal.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: goal.settled
                      ? LoopwayColors.amber.withValues(alpha: 0.16)
                      : LoopwayColors.page2,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  goal.settled ? '已达标' : '$pct%',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: goal.settled ? LoopwayColors.amber : LoopwayColors.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: goal.progress,
              minHeight: 7,
              backgroundColor: LoopwayColors.line,
              valueColor: AlwaysStoppedAnimation<Color>(LoopwayColors.cyan),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Text('队伍 $current / ${goal.target}${goal.unit}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
              const Spacer(),
              Text('我贡献 $mine${goal.unit}',
                  style: const TextStyle(fontSize: 11, color: LoopwayColors.muted)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Icon(Icons.card_giftcard_outlined, size: 13, color: LoopwayColors.amber),
              const SizedBox(width: 4),
              Text(
                goal.rewarded
                    ? '已到账 +${goal.rewardedPoints} 分${goal.myRank > 0 ? ' · 第 ${goal.myRank} 名' : ''}'
                    : '达标自动发分，首名 +${goal.firstReward} 分',
                style: const TextStyle(fontSize: 11, color: LoopwayColors.amber),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({
    required this.challenge,
    required this.onAccept,
    required this.onSettle,
  });

  final ChallengeItem challenge;
  final VoidCallback onAccept;
  final VoidCallback onSettle;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(c.title,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: c.settled
                      ? LoopwayColors.amber.withValues(alpha: 0.16)
                      : LoopwayColors.page2,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(c.statusLabel,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: c.settled ? LoopwayColors.amber : LoopwayColors.muted)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('${c.dailyTargetKm.toStringAsFixed(1)} km/天 × ${c.days} 天 · ${c.startOn} 起',
              style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
          const SizedBox(height: 12),
          _party('发起', c.creator, c.creatorProgress, c.dailyTargetKm, LoopwayColors.lime),
          const SizedBox(height: 9),
          if (c.opponent != null)
            _party('对手', c.opponent!, c.opponentProgress, c.dailyTargetKm, LoopwayColors.cyan)
          else
            const Text('等待对手接受 · 接受后开始计时',
                style: TextStyle(fontSize: 11, color: LoopwayColors.muted)),
          if (c.settled) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                const Icon(Icons.emoji_events_outlined, size: 13, color: LoopwayColors.amber),
                const SizedBox(width: 5),
                Text(
                  '${c.creator.userCode} ${c.creator.result ?? '—'} +${c.creator.points ?? 0} · '
                  '${c.opponent?.userCode ?? '—'} ${c.opponent?.result ?? '—'} +${c.opponent?.points ?? 0} 分',
                  style: const TextStyle(fontSize: 10, color: LoopwayColors.amber),
                ),
              ],
            ),
          ],
          if (c.canAccept || c.canSettle) ...<Widget>[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 36,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.canAccept ? LoopwayColors.amber : LoopwayColors.cyan,
                  foregroundColor: LoopwayColors.page,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: c.canAccept ? onAccept : onSettle,
                child: Text(c.canAccept ? '接受挑战' : '结算并到账',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _party(String label, ChallengeParty party, double progress, double target, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(label, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
            const SizedBox(width: 6),
            Text(party.userCode.isEmpty ? '—' : party.userCode,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: LoopwayColors.ink)),
            const Spacer(),
            Text('达标 ${party.daysMet} 天 · ${party.km.toStringAsFixed(1)} km',
                style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 5,
            backgroundColor: LoopwayColors.line,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, required this.onOpen, required this.onRegister});

  final EventItem event;
  final VoidCallback onOpen;
  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: LoopwayColors.glass2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: LoopwayColors.line),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: LoopwayColors.cyan.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(Icons.event_outlined, color: LoopwayColors.cyan, size: 19),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(event.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: LoopwayColors.ink)),
                      ),
                      if (event.titleSponsor.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 6),
                        Text(event.titleSponsor,
                            style: TextStyle(fontSize: 9, color: LoopwayColors.amber, fontWeight: FontWeight.w700)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  if (event.subtitle.isNotEmpty)
                    Text(event.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: LoopwayColors.ink.withValues(alpha: 0.78))),
                  const SizedBox(height: 3),
                  Text('奖池 ${event.rewardPool} 分 · ${event.shortStart} · ${event.participationText}',
                      style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (event.registered)
              const Text('已报名', style: TextStyle(fontSize: 10, color: LoopwayColors.lime))
            else
              TextButton(
                onPressed: onRegister,
                child: const Text('报名', style: TextStyle(fontSize: 11, color: LoopwayColors.cyan)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Text(text, style: const TextStyle(fontSize: 10, color: LoopwayColors.muted)),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List<Widget>.generate(
        3,
        (_) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          height: 124,
          decoration: BoxDecoration(
            color: LoopwayColors.glass,
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: <Widget>[
          Text(error, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: LoopwayColors.danger)),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: LoopwayColors.lime),
            onPressed: onRetry,
            child: const Text('重试', style: TextStyle(color: LoopwayColors.page)),
          ),
        ],
      ),
    );
  }
}

class _ZoneCard extends StatelessWidget {
  const _ZoneCard({required this.zone});

  final ZoneItem zone;

  @override
  Widget build(BuildContext context) {
    final accent = zone.isLive ? LoopwayColors.lime : LoopwayColors.muted;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LoopwayColors.glass,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.4)),
                ),
                child: Icon(Icons.my_location, color: accent, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      zone.name,
                      style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w800, color: LoopwayColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${zone.statusText} · ${_shortTime(zone.windowStart)} — ${_shortTime(zone.windowEnd)}',
                      style: const TextStyle(fontSize: 10, color: LoopwayColors.muted),
                    ),
                  ],
                ),
              ),
              if (zone.myRank > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: LoopwayColors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '第 ${zone.myRank} 名',
                    style: const TextStyle(fontSize: 10, color: LoopwayColors.amber),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              _chip('我的贡献', zone.myScore.toStringAsFixed(1), LoopwayColors.cyan),
              const SizedBox(width: 10),
              _chip('参与跑者', '${zone.contributorCount}', LoopwayColors.violet),
              const SizedBox(width: 10),
              _chip('冠军加成', '+${zone.rankBonus}', LoopwayColors.amber),
            ],
          ),
          if (zone.scores.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            ...zone.scores.take(3).map((s) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 22,
                        child: Text(
                          '${s.rank}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: s.rank == 1 ? LoopwayColors.amber : LoopwayColors.muted,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          s.name,
                          style: const TextStyle(fontSize: 11, color: LoopwayColors.ink),
                        ),
                      ),
                      Text(
                        '${s.score.toStringAsFixed(1)} 分',
                        style: const TextStyle(fontSize: 11, color: LoopwayColors.muted),
                      ),
                    ],
                  ),
                )),
          ],
          const SizedBox(height: 10),
          const Text(
            '窗口内完成圈地、续期或接力守护，按贡献计入阵营排名；结算由平台积分池发放。',
            style: TextStyle(fontSize: 10, color: LoopwayColors.muted, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.24)),
        ),
        child: Column(
          children: <Widget>[
            Text(label, style: const TextStyle(fontSize: 9, color: LoopwayColors.muted)),
            const SizedBox(height: 3),
            Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      ),
    );
  }

  String _shortTime(String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw.isEmpty ? '—' : raw;
    return '${parsed.month.toString().padLeft(2, '0')}/${parsed.day.toString().padLeft(2, '0')} '
        '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
  }
}

class _LeaderboardRow extends StatelessWidget {
  const _LeaderboardRow({required this.item});

  final LeaderboardItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: LoopwayColors.page2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 26,
            child: Text(
              '${item.rank}',
              style: TextStyle(
                color: item.rank <= 3 ? LoopwayColors.amber : LoopwayColors.muted,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          Expanded(child: Text(item.name, style: const TextStyle(color: LoopwayColors.ink, fontSize: 13))),
          Text(
            '${item.score.toStringAsFixed(1)} ${item.metric}',
            style: const TextStyle(color: LoopwayColors.lime, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({required this.item});

  final LedgerItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: LoopwayColors.page2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LoopwayColors.line),
      ),
      child: Row(
        children: <Widget>[
          _pill(item.actionLabel, item.action == 'LOSE' ? LoopwayColors.coral : LoopwayColors.lime),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${item.user.isEmpty ? '队员' : item.user} · ${(item.areaM2 / 10000).toStringAsFixed(2)} 公顷',
              style: const TextStyle(color: LoopwayColors.ink, fontSize: 12),
            ),
          ),
          Text('+${item.points}', style: const TextStyle(color: LoopwayColors.amber, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 11)),
    );
  }
}
