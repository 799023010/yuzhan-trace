// 数据分析：保留原有只读统计能力，套语栈视觉与「说人话」文案
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../widgets/analytics_charts.dart';
import '../widgets/analytics_kpi_card.dart';
import '../widgets/yz_avatar.dart';
import 'analytics_m4_sections.dart';
import '../../models/analytics_data.dart';
import '../../services/analytics_cache_service.dart';
import '../../services/analytics_service.dart';
import '../../services/database_service.dart';
import '../theme/dialogs.dart';

const double _rXs = 6;

/// 兼容 state.dart 尚未加入 globalQuery 的阶段；加入后自动生效
String _globalQueryOf(YuzhanController c) {
  try {
    return ((c as dynamic).globalQuery as String? ?? '').trim().toLowerCase();
  } catch (_) {
    return '';
  }
}

class YzAnalyticsPage extends StatefulWidget {
  const YzAnalyticsPage({super.key});

  @override
  State<YzAnalyticsPage> createState() => _YzAnalyticsPageState();
}

class _YzAnalyticsPageState extends State<YzAnalyticsPage> {
  ChatStatistics? _stats;
  List<ContactRanking> _rankings = [];
  Set<String> _excluded = {};
  bool _loading = true;
  String _status = '';
  int _topN = 10;
  bool _showAllTypes = false;
  bool _busy = false;
  AnalyticsService? _service;
  AnalyticsTimeline? _timeline;
  int? _hoveredTypeIndex;
  String? _hoveredRank;
  int _listRevision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepare());
  }

  Future<void> _prepare() async {
    if (!mounted) return;
    final c = context.read<YuzhanController>();
    final cfg = c.appState.configService;
    final hasStored = await cfg.hasAnalyticsExcludedUsernames();
    final excluded = (await cfg.getAnalyticsExcludedUsernames())
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toSet();
    if (!hasStored) {
      excluded.add('filehelper');
      final me = c.appState.databaseService.currentAccountWxid ??
          await cfg.getManualWxid();
      if (me != null && me.isNotEmpty) excluded.add(me.toLowerCase());
    }
    if (!mounted) return;
    setState(() => _excluded = excluded);
    if (!hasStored) {
      await cfg.saveAnalyticsExcludedUsernames(excluded.toList());
    }
    await _load();
  }

  Future<void> _load() async {
    if (!mounted || _busy) return;
    final db = context.read<YuzhanController>().appState.databaseService;
    if (!db.isConnected) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    _busy = true;
    if (mounted) setState(() => _loading = true);
    try {
      _service = AnalyticsService(db, excludedUsernames: _excluded);
      final cache = AnalyticsCacheService.instance;
      final cached = await cache.loadBasicAnalytics();
      int? modified;
      final path = db.dbPath;
      if (path != null) {
        final file = File(path);
        if (await file.exists()) {
          modified = (await file.stat()).modified.millisecondsSinceEpoch;
        }
      }
      final cachedExcluded = (cached?['excludedUsernames'] as List?)
              ?.map((e) => e.toString().toLowerCase())
              .toSet() ??
          <String>{};
      final listChanged =
          cachedExcluded.length != _excluded.length ||
              !cachedExcluded.containsAll(_excluded);
      final dbChanged =
          modified == null || await cache.isDatabaseChanged(modified);

      if (cached != null &&
          !listChanged &&
          !dbChanged &&
          cached['overallStats'] is ChatStatistics) {
        if (!mounted) return;
        setState(() {
          _stats = cached['overallStats'] as ChatStatistics;
          _rankings = (cached['contactRankings'] as List?)
                  ?.whereType<ContactRanking>()
                  .toList() ??
              <ContactRanking>[];
          _loading = false;
        });
        unawaited(_loadTimeline());
        return;
      }
      await _analyze(db, modified ?? DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    } finally {
      _busy = false;
    }
  }

  Future<void> _analyze(DatabaseService db, int modified) async {
    if (!mounted) return;
    final service = _service ?? AnalyticsService(db, excludedUsernames: _excluded);
    setState(() => _status = '正在整理聊天记录…');
    final stats = await service.analyzeAllPrivateChats();
    if (!mounted) return;
    setState(() => _status = '正在数一数聊得最多的会话…');
    final rankings = await _loadRankings(db);
    await AnalyticsCacheService.instance.saveBasicAnalytics(
      overallStats: stats,
      contactRankings: rankings,
      excludedUsernames: _excluded.toList(),
      dbModifiedTime: modified,
    );
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _rankings = rankings;
      _status = '';
      _loading = false;
    });
    unawaited(_loadTimeline());
  }

  /// 异步加载按天/按小时时间线，用于 KPI 迷你趋势带与行为洞察
  Future<void> _loadTimeline() async {
    if (!mounted) return;
    final db = context.read<YuzhanController>().appState.databaseService;
    if (!db.isConnected) return;
    try {
      final tl = await db.getAnalyticsTimeline(excludedUsernames: _excluded);
      if (mounted) setState(() => _timeline = tl);
    } catch (_) {}
  }

  Future<List<ContactRanking>> _loadRankings(DatabaseService db) async {
    final c = context.read<YuzhanController>();
    final sessions = await db.getSessions();
    final private = sessions.where((s) => !s.isGroup).toList();
    final names = await db.getDisplayNames(
      private.map((s) => s.username).toList(),
    );
    final result = <ContactRanking>[];
    for (final s in private) {
      if (!mounted) break;
      if (_excluded.contains(s.username.toLowerCase())) continue;
      try {
        final stat = await db.getSessionMessageStats(s.username);
        final count = stat['total'] as int;
        if (count <= 0) continue;
        final range = await db.getSessionTimeRange(s.username);
        result.add(ContactRanking(
          username: s.username,
          displayName: _displayName(c, names[s.username] ?? '', s.username),
          messageCount: count,
          sentCount: stat['sent'] as int,
          receivedCount: stat['received'] as int,
          lastMessageTime: range['last'] != null
              ? DateTime.fromMillisecondsSinceEpoch(range['last']! * 1000)
              : null,
        ));
      } catch (_) {}
    }
    result.sort((a, b) => b.messageCount.compareTo(a.messageCount));
    return result;
  }

  String _displayName(YuzhanController c, String fallback, String username) {
    final known = c.contactDisplayName(username);
    final value = known.isNotEmpty && known != username ? known : fallback;
    final cleaned = value.replaceAll(RegExp(r'[\x00-\x1F\u200B-\u200F]'), '').trim();
    return cleaned.isEmpty ? '未备注的会话' : cleaned;
  }

  Future<void> _pickExcluded() async {
    if (!mounted) return;
    final db = context.read<YuzhanController>().appState.databaseService;
    final sessions = await db.getSessions();
    final names = await db.getDisplayNames(
      sessions.where((s) => !s.isGroup).map((s) => s.username).toList(),
    );
    if (!mounted) return;
    final c = context.read<YuzhanController>();
    final entries = <MapEntry<String, String>>[];
    final seen = <String>{};
    for (final s in sessions) {
      if (s.isGroup) continue;
      final key = s.username.toLowerCase();
      if (!seen.add(key)) continue;
      entries.add(MapEntry(key, _displayName(c, names[s.username] ?? '', s.username)));
    }
    entries.sort((a, b) => a.value.compareTo(b.value));
    final picked = Set<String>.from(_excluded);
    final result = await yzShowDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final p = context.yz;
          return AlertDialog(
            backgroundColor: p.bg2,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(p.radiusMd)),
            title: const Text('不想统计的会话',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            content: SizedBox(
              width: 380,
              height: 420,
              child: ListView(
                children: [
                  for (final e in entries)
                    CheckboxListTile(
                      dense: true,
                      value: picked.contains(e.key),
                      onChanged: (v) => setDialogState(() {
                        if (v == true) {
                          picked.add(e.key);
                        } else {
                          picked.remove(e.key);
                        }
                      }),
                      title: Text(e.value,
                          style: const TextStyle(fontSize: 13)),
                      activeColor: p.brandSafe,
                    ),
                ],
              ),
            ),
            actions: [
              YzButton('取消',
                  variant: YzButtonVariant.ghost,
                  onPressed: () => Navigator.pop(context)),
              YzButton('全部统计',
                  variant: YzButtonVariant.ghost,
                  onPressed: () => Navigator.pop(context, <String>{})),
              YzButton('保存', onPressed: () => Navigator.pop(context, picked)),
            ],
          );
        },
      ),
    );
    if (result == null) return;
    final cfg = c.appState.configService;
    await cfg.saveAnalyticsExcludedUsernames(result.toList());
    await AnalyticsCacheService.instance.clearBasicCache();
    if (!mounted) return;
    setState(() => _excluded = result);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final query = _globalQueryOf(c);
    return Container(
      color: p.bg1,
      child: _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: p.brandSafe,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(_status.isEmpty ? '正在整理聊天记录…' : _status,
                      style: TextStyle(fontSize: 12, color: p.fg1)),
                ],
              ),
            )
          : _stats == null
              ? YzEmpty('暂时算不出统计',
                  desc: '先把本机记录连好，再来看看这些年聊了些什么。',
                  icon: Icons.bar_chart_outlined)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 48),
                  children: [
                    _header(context, p),
                    const SizedBox(height: 20),
                    _kpiGrid(context, p, _stats!),
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (ctx, box) {
                        final typeC = _typeCard(context, p, _stats!);
                        final srC = _sendReceiveCard(context, p, _stats!);
                        if (box.maxWidth < 880) {
                          return Column(children: [
                            typeC,
                            const SizedBox(height: 16),
                            srC,
                          ]);
                        }
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 3, child: typeC),
                              const SizedBox(width: 16),
                              Expanded(flex: 2, child: srC),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    _rankingCard(context, p, c, query),
                    const SizedBox(height: 16),
                    const YzAnalyticsInsightsSection(),
                  ],
                ),
    );
  }

  Widget _header(BuildContext context, YuzhanPalette p) {
    return YzPageHeader(
      title: '数据分析',
      subtitle: '看看这些年都聊了些什么',
      trailing: [
        YzButton('不想统计的会话',
            icon: Icons.tune_outlined,
            variant: YzButtonVariant.outline,
            onPressed: _pickExcluded),
        YzButton('重新统计',
            icon: Icons.refresh,
            variant: YzButtonVariant.secondary,
            onPressed: _busy ? null : _load),
      ],
    );
  }

  Widget _kpiGrid(BuildContext context, YuzhanPalette p, ChatStatistics s) {
    final footStart = s.firstMessageTime != null
        ? '始于 ${_date(s.firstMessageTime!)}'
        : '最早记录';
    final tl = _timeline;
    final months = tl != null ? _recentMonths(tl, 12) : <_MonthBucket>[];
    final last30 = tl != null ? _lastNDays(tl, 30) : <double>[];
    final last7 = tl != null ? _lastNDays(tl, 7) : <double>[];
    final cards = [
      YzAnalyticsKpiCard(
        label: '总消息数',
        value: '${s.totalMessages}',
        icon: Icons.chat_bubble_outline,
        statusText: '已整理',
        footnote: '覆盖 ${s.chatDurationDays} 天',
        sparkline: months.isEmpty
            ? const SizedBox(height: 30)
            : YzMiniMonthBars(
                values: months.map((e) => e.total).toList(),
                labels: months.map((e) => e.label).toList(),
              ),
      ),
      YzAnalyticsKpiCard(
        label: '有聊天的天数',
        value: '${s.activeDays}',
        icon: Icons.calendar_month_outlined,
        footnote: '天有聊天记录',
        sparkline: months.isEmpty
            ? const SizedBox(height: 30)
            : YzMiniActiveDots(
                activeDays: months.map((e) => e.activeDays).toList(),
                monthLengths: months.map((e) => e.length).toList(),
                labels: months.map((e) => e.label).toList(),
              ),
      ),
      YzAnalyticsKpiCard(
        label: '平均每天',
        value: s.averageMessagesPerDay.toStringAsFixed(1),
        icon: Icons.trending_up,
        footnote: '条消息 / 天',
        sparkline: last30.isEmpty
            ? const SizedBox(height: 30)
            : YzMiniLineArea(
                values: last30,
                labels: _dayLabels(30),
              ),
      ),
      YzAnalyticsKpiCard(
        label: '最近活跃时间轴',
        value: s.lastMessageTime != null ? _date(s.lastMessageTime!) : '—',
        icon: Icons.schedule_outlined,
        footnote: footStart,
        sparkline: last7.isEmpty
            ? const SizedBox(height: 30)
            : YzMiniWeekDots(
                active: last7.map((v) => v > 0).toList(),
                labels: _dayLabels(7),
              ),
      ),
    ];
    return LayoutBuilder(builder: (ctx, box) {
      if (box.maxWidth < 860) {
        return Column(children: [
          Row(children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 12),
            Expanded(child: cards[1])
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: cards[2]),
            const SizedBox(width: 12),
            Expanded(child: cards[3])
          ]),
        ]);
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        ),
      );
    });
  }

  Widget _card(YuzhanPalette p, Widget child) {
    return YzCard(padding: const EdgeInsets.all(20), child: child);
  }

  Widget _title(YuzhanPalette p, String text, {String? hint}) {
    return Row(
      children: [
        Text(text,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        if (hint != null) ...[
          const SizedBox(width: 8),
          YzBadge(hint, variant: YzBadgeVariant.outline),
        ],
      ],
    );
  }

  Widget _typeCard(BuildContext context, YuzhanPalette p, ChatStatistics s) {
    final dist = s.messageTypeDistribution;
    final sorted = dist.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = dist.values.fold<int>(0, (sum, v) => sum + v);
    final first = sorted.take(5).toList();
    final extra = sorted.length > 5 ? sorted.sublist(5) : <MapEntry<String, int>>[];
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(p, '都聊了些什么', hint: '共 $total 条'),
        const SizedBox(height: 12),
        for (int i = 0; i < first.length; i++)
          _barRow(
            p, first[i].key, first[i].value, total,
            index: i,
            color: _barColors(p, i),
            hovered: _hoveredTypeIndex == i,
            dimmed: _hoveredTypeIndex != null && _hoveredTypeIndex != i,
          ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_showAllTypes)
                for (int i = 0; i < extra.length; i++)
                  _barRow(
                    p, extra[i].key, extra[i].value, total,
                    index: i + 5,
                    color: _barColors(p, i + 5),
                    hovered: _hoveredTypeIndex == i + 5,
                    dimmed:
                        _hoveredTypeIndex != null && _hoveredTypeIndex != i + 5,
                  ),
            ],
          ),
        ),
        const Spacer(),
        if (extra.isNotEmpty) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => setState(() => _showAllTypes = !_showAllTypes),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showAllTypes
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 16,
                      color: p.brandFunc,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      _showAllTypes ? '收起' : '展开更多',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: p.brandFunc),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    ));
  }

  Widget _sendReceiveCard(
      BuildContext context, YuzhanPalette p, ChatStatistics s) {
    final mine = s.sentMessages;
    final theirs = s.receivedMessages;
    final total = mine + theirs;
    final mineColor = _mineColor(p);
    final theirColor = _theirColor(p);
    final tl = _timeline;
    final peakHour = tl != null ? _peakHour(tl) : null;
    final peakDay = tl != null ? _peakDay(tl) : null;
    final streak = tl != null ? _longestStreak(tl) : 0;
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(p, '我说得多，还是对方说得多'),
        const SizedBox(height: 8),
        YzSendReceiveGauge(
          mineCount: mine,
          theirCount: theirs,
          mineColor: mineColor,
          theirColor: theirColor,
        ),
        const SizedBox(height: 10),
        _compareRow(p, '我发的', mine, total, mineColor),
        const SizedBox(height: 6),
        _compareRow(p, '对方发的', theirs, total, theirColor),
        const Spacer(),
        const SizedBox(height: 12),
        Text('聊天习惯',
            style: TextStyle(
                fontSize: 11.5, fontWeight: FontWeight.w600, color: p.fg2)),
        const SizedBox(height: 7),
        YzAnalyticsInsightTile(
          icon: Icons.schedule_outlined,
          label: '最活跃时段',
          value: peakHour == null
              ? '整理中…'
              : '${peakHour.hour.toString().padLeft(2, '0')}:00–${((peakHour.hour + 1) % 24).toString().padLeft(2, '0')}:00',
          color: mineColor,
        ),
        const SizedBox(height: 6),
        YzAnalyticsInsightTile(
          icon: Icons.local_fire_department_outlined,
          label: '单日最高',
          value: peakDay == null
              ? '整理中…'
              : '${peakDay.count} 条（${_date(peakDay.day).substring(5)}）',
          color: mineColor,
        ),
        const SizedBox(height: 6),
        YzAnalyticsInsightTile(
          icon: Icons.auto_awesome_outlined,
          label: '连续聊天最长',
          value: tl == null ? '整理中…' : '$streak 天',
          color: mineColor,
        ),
      ],
    ));
  }

  Widget _compareRow(
      YuzhanPalette p, String label, int count, int total, Color color) {
    final ratio = total > 0 ? count / total : 0.0;
    final pct = total > 0 ? (ratio * 100).toStringAsFixed(1) : '0.0';
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        SizedBox(
            width: 62,
            child: Text(label,
                style: TextStyle(fontSize: 12, color: p.fg1))),
        Expanded(
          child: Container(
            height: 7,
            decoration: BoxDecoration(
              color: p.bg3,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: ratio),
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeOutCubic,
                builder: (_, value, __) => FractionallySizedBox(
                  widthFactor: value,
                  child: Container(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 94,
          child: Text('$count 条 ($pct%)',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11.5, color: p.fg2)),
        ),
      ],
    );
  }

  Widget _rankingCard(
      BuildContext context,
      YuzhanPalette p,
      YuzhanController c,
      String query) {
    final visible = _rankings.where((r) {
      if (_excluded.contains(r.username.toLowerCase())) return false;
      if (query.isEmpty) return true;
      return _displayName(c, r.displayName, r.username)
          .toLowerCase()
          .contains(query);
    }).toList();
    final top = query.isEmpty ? visible.take(_topN).toList() : visible;
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _title(p, '聊得最多的会话',
                hint: query.isEmpty
                    ? '共 ${_rankings.length} 位'
                    : '找到 ${top.length} 位'),
            const Spacer(),
            if (query.isEmpty) ...[
              for (final n in [10, 20, 50]) ...[
                const SizedBox(width: 6),
                YzFilterChip('前 $n',
                    selected: _topN == n,
                    onSelected: (_) {
                      if (_topN == n) return;
                      setState(() {
                        _topN = n;
                        _listRevision++;
                      });
                    }),
              ],
            ],
          ],
        ),
        const SizedBox(height: 12),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: top.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                      child: Text('没有符合条件的会话',
                          style: TextStyle(fontSize: 13, color: p.fg2))),
                )
              : Column(
                  children: [
                    for (var i = 0; i < top.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: p.line),
                      _animatedRankItem(p, c, top[i], i + 1, i),
                    ],
                  ],
                ),
        ),
      ],
    ));
  }

  Widget _animatedRankItem(YuzhanPalette p, YuzhanController c,
      ContactRanking r, int rank, int index) {
    final start = (index * 0.022).clamp(0.0, 0.42);
    return TweenAnimationBuilder<double>(
      key: ValueKey('${_listRevision}_${r.username}'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Interval(start, 1.0, curve: Curves.easeOutCubic),
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 5),
          child: child,
        ),
      ),
      child: _rankRow(
        p,
        c,
        r,
        rank,
        onExclude: () => _excludeOne(r.username),
      ),
    );
  }

  Future<void> _excludeOne(String username) async {
    final c = context.read<YuzhanController>();
    final key = username.toLowerCase();
    final next = {..._excluded, key};
    if (!mounted) return;
    setState(() {
      _excluded = next;
      _hoveredRank = null;
      _listRevision++;
    });
    try {
      await c.appState.configService
          .saveAnalyticsExcludedUsernames(next.toList());
      await AnalyticsCacheService.instance.clearBasicCache();
      await _load();
      if (mounted) yzToast(context, '已不统计该会话，可在「不想统计的会话」恢复');
    } catch (_) {}
  }

  Widget _rankRow(
      YuzhanPalette p, YuzhanController c, ContactRanking r, int rank,
      {required VoidCallback onExclude}) {
    final name = _displayName(c, r.displayName, r.username);
    final hovered = _hoveredRank == r.username;
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredRank = r.username),
      onExit: (_) => setState(() {
        if (_hoveredRank == r.username) _hoveredRank = null;
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(hovered ? 2 : 0, 0, 0),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: hovered ? p.bg3.withValues(alpha: 0.65) : Colors.transparent,
          borderRadius: BorderRadius.circular(p.radiusXs),
          border: Border.all(
              color: hovered ? p.line : Colors.transparent, width: 1),
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: rank <= 3 ? p.brand10 : p.bg3,
                borderRadius: BorderRadius.circular(7),
              ),
              alignment: Alignment.center,
              child: Text('$rank',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: rank <= 3 ? p.brandFunc : p.fg1)),
            ),
            const SizedBox(width: 9),
            YzAvatar(
              bytes: c.avatarBytesFor(r.username),
              imageUrl: c.avatarUrlFor(r.username),
              name: name,
              size: 32,
              radius: 8,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.fg0)),
                  const SizedBox(height: 3),
                  Text('我发的 ${r.sentCount} · 收到的 ${r.receivedCount}',
                      style: TextStyle(fontSize: 11.5, color: p.fg2)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _stackedRatioBar(p, r),
            const SizedBox(width: 10),
            SizedBox(
              width: 76,
              child: Text('共 ${r.messageCount} 条',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 12.5, color: p.fg1)),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              child: hovered
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 4),
                        _rankAction(
                          icon: Icons.open_in_new,
                          tooltip: '查看详情',
                          color: p.brandFunc,
                          onTap: () => c.openContactChat(r.username),
                        ),
                        _rankAction(
                          icon: Icons.visibility_off_outlined,
                          tooltip: '不统计',
                          color: p.fg1,
                          onTap: onExclude,
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rankAction({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }

  /// 我发（深绿）vs 收到（浅绿）迷你堆叠比例条
  Widget _stackedRatioBar(YuzhanPalette p, ContactRanking r) {
    final mine = r.messageCount > 0
        ? (r.sentCount / r.messageCount).clamp(0.0, 1.0)
        : 0.0;
    return Tooltip(
      message: '我发 ${r.sentCount} 条 · 收到 ${r.receivedCount} 条',
      child: Container(
        width: 64,
        height: 6,
        decoration: BoxDecoration(
          color: p.bg3,
          borderRadius: BorderRadius.circular(99),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
                child: Container(color: _theirColor(p))),
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: mine,
                child: Container(color: _mineColor(p)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 双方配色：我发深绿 #16A34A，对方浅绿 #86EFAC（深色模式提亮保证对比）
  Color _mineColor(YuzhanPalette p) =>
      p.bright ? const Color(0xFF16A34A) : const Color(0xFF22C55E);

  Color _theirColor(YuzhanPalette p) =>
      p.bright ? const Color(0xFF86EFAC) : const Color(0xFF4ADE80);

  /// 消息类型同色系不同明度（深绿 → 低饱和绿），不混入纯黑/橙色
  Color _barColors(YuzhanPalette p, int i) {
    final t = (i % 7) / 7 * 0.62;
    return Color.lerp(p.brandSafe, p.bg3, t) ?? p.brandSafe;
  }

  Widget _barRow(YuzhanPalette p, String label, int count, int total,
      {required int index,
      Color? color,
      bool hovered = false,
      bool dimmed = false}) {
    final percent =
        total > 0 ? (count / total * 100).toStringAsFixed(1) : '0.0';
    final barColor = color ?? p.brandSafe;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: dimmed ? 0.5 : 1.0,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hoveredTypeIndex = index),
        onExit: (_) => setState(() {
          if (_hoveredTypeIndex == index) _hoveredTypeIndex = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: hovered ? p.bg3.withValues(alpha: 0.7) : Colors.transparent,
            borderRadius: BorderRadius.circular(p.radiusXs),
          ),
          child: Row(
            children: [
              SizedBox(
                  width: 62,
                  child: Text(label,
                      style: TextStyle(fontSize: 12.5, color: p.fg1))),
              Expanded(
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: p.bg3,
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: [
                      BoxShadow(
                        color: p.fg0.withValues(alpha: 0.03),
                        offset: const Offset(0, 1),
                        blurRadius: 1,
                      ),
                    ],
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(
                        begin: 0,
                        end: total > 0 ? (count / total).clamp(0.0, 1.0) : 0,
                      ),
                      duration: Duration(milliseconds: 480 + index * 35),
                      curve: Curves.easeOutCubic,
                      builder: (context, factor, _) => FractionallySizedBox(
                        widthFactor: factor,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              barColor.withValues(alpha: 0.78),
                              barColor,
                            ]),
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: [
                              BoxShadow(
                                color: barColor.withValues(alpha: 0.12),
                                offset: const Offset(0, 1),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              SizedBox(
                width: 104,
                child: Text(
                  '$count 条 ($percent%)',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: hovered ? FontWeight.w700 : FontWeight.w500,
                    color: hovered ? p.fg0 : p.fg2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _dateKey(DateTime d) => _date(d);

  List<_MonthBucket> _recentMonths(AnalyticsTimeline tl, int count) {
    final now = DateTime.now();
    final out = <_MonthBucket>[];
    for (int i = count - 1; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i, 1);
      final next = DateTime(m.year, m.month + 1, 1);
      final prefix = '${m.year}-${m.month.toString().padLeft(2, '0')}-';
      var total = 0;
      var active = 0;
      for (final entry in tl.daily.entries) {
        if (!entry.key.startsWith(prefix)) continue;
        final dayTotal = entry.value.sent + entry.value.received;
        total += dayTotal;
        if (dayTotal > 0) active++;
      }
      out.add(_MonthBucket(
        label: '${m.year}-${m.month.toString().padLeft(2, '0')}',
        total: total,
        activeDays: active,
        length: next.difference(m).inDays,
      ));
    }
    return out;
  }

  List<double> _lastNDays(AnalyticsTimeline tl, int n) =>
      _lastNDaysSplit(tl, n)
          .map((e) => (e.sent + e.received).toDouble())
          .toList();

  List<({int sent, int received})> _lastNDaysSplit(
      AnalyticsTimeline tl, int n) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return List.generate(n, (i) {
      final key = _dateKey(today.subtract(Duration(days: n - 1 - i)));
      return tl.daily[key] ?? (sent: 0, received: 0);
    });
  }

  List<String> _dayLabels(int n) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return List.generate(n, (i) {
      final d = today.subtract(Duration(days: n - 1 - i));
      return '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    });
  }

  ({int hour, int count})? _peakHour(AnalyticsTimeline tl) {
    int? bestHour;
    var best = 0;
    for (final entry in tl.hourly.entries) {
      if (entry.value > best) {
        best = entry.value;
        bestHour = entry.key;
      }
    }
    return bestHour == null ? null : (hour: bestHour, count: best);
  }

  ({DateTime day, int count})? _peakDay(AnalyticsTimeline tl) {
    DateTime? bestDay;
    var best = 0;
    for (final entry in tl.daily.entries) {
      final total = entry.value.sent + entry.value.received;
      if (total > best) {
        best = total;
        bestDay = DateTime.tryParse(entry.key);
      }
    }
    return bestDay == null ? null : (day: bestDay!, count: best);
  }

  int _longestStreak(AnalyticsTimeline tl) {
    final dates = tl.daily.entries
        .where((e) => (e.value.sent + e.value.received) > 0)
        .map((e) => DateTime.tryParse(e.key))
        .whereType<DateTime>()
        .toList()
      ..sort();
    if (dates.isEmpty) return 0;
    var longest = 1;
    var current = 1;
    for (int i = 1; i < dates.length; i++) {
      final diff = dates[i].difference(dates[i - 1]).inDays;
      if (diff == 1) {
        current++;
      } else if (diff > 1) {
        current = 1;
      }
      if (current > longest) longest = current;
    }
    return longest;
  }
}

class _MonthBucket {
  const _MonthBucket({
    required this.label,
    required this.total,
    required this.activeDays,
    required this.length,
  });

  final String label;
  final int total;
  final int activeDays;
  final int length;
}
