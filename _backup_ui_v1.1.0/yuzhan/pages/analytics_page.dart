// 数据分析：保留原有只读统计能力，套语栈视觉与「说人话」文案
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import 'analytics_m4_sections.dart';
import '../../models/analytics_data.dart';
import '../../services/analytics_cache_service.dart';
import '../../services/analytics_service.dart';
import '../../services/database_service.dart';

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
    final result = await showDialog<Set<String>>(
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
                    _overallCard(context, p, _stats!),
                    const SizedBox(height: 20),
                    _typeCard(context, p, _stats!),
                    const SizedBox(height: 20),
                    _sendReceiveCard(context, p, _stats!),
                    const SizedBox(height: 20),
                    _rankingCard(context, p, c, query),
                    const SizedBox(height: 20),
                    const YzAnalyticsInsightsSection(),
                  ],
                ),
    );
  }

  Widget _header(BuildContext context, YuzhanPalette p) {
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('数据分析',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text('看看这些年都聊了些什么',
                style: TextStyle(fontSize: 13, color: p.fg1)),
          ],
        ),
        const Spacer(),
        YzButton('不想统计的会话',
            icon: Icons.tune_outlined,
            variant: YzButtonVariant.outline,
            onPressed: _pickExcluded),
        const SizedBox(width: 8),
        YzIconButton(
          icon: Icons.refresh,
          tooltip: '重新统计',
          onPressed: _busy ? null : _load,
        ),
      ],
    );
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

  Widget _overallCard(BuildContext context, YuzhanPalette p, ChatStatistics s) {
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(p, '聊过的日子'),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('${s.totalMessages}',
                style: TextStyle(
                    fontSize: 36, fontWeight: FontWeight.w700, color: p.fg0)),
            const SizedBox(width: 8),
            Text('条消息', style: TextStyle(fontSize: 14, color: p.fg1)),
          ],
        ),
        const SizedBox(height: 16),
        Divider(height: 1, color: p.line),
        const SizedBox(height: 12),
        _row(p, '有聊天的天数', '${s.activeDays} 天'),
        _row(p, '平均每天', '${s.averageMessagesPerDay.toStringAsFixed(1)} 条'),
        _row(p, '聊天跨度', '${s.chatDurationDays} 天'),
        if (s.firstMessageTime != null)
          _row(p, '最早一条', _date(s.firstMessageTime!)),
        if (s.lastMessageTime != null)
          _row(p, '最近一条', _date(s.lastMessageTime!)),
      ],
    ));
  }

  Widget _typeCard(BuildContext context, YuzhanPalette p, ChatStatistics s) {
    final dist = s.messageTypeDistribution;
    final sorted = dist.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = dist.values.fold<int>(0, (sum, v) => sum + v);
    final first = sorted.take(5).toList();
    final extra = sorted.length > 5 ? sorted.sublist(5) : <MapEntry<String, int>>[];
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(p, '都聊了些什么', hint: '共 $total 条'),
        const SizedBox(height: 18),
        for (final e in first) _barRow(p, e.key, e.value, total),
        if (extra.isNotEmpty) ...[
          if (_showAllTypes)
            for (final e in extra) _barRow(p, e.key, e.value, total),
          Align(
            alignment: Alignment.center,
            child: YzButton(_showAllTypes ? '收起' : '展开更多',
                variant: YzButtonVariant.ghost,
                size: YzButtonSize.sm,
                onPressed: () =>
                    setState(() => _showAllTypes = !_showAllTypes)),
          ),
        ],
      ],
    ));
  }

  Widget _sendReceiveCard(
      BuildContext context, YuzhanPalette p, ChatStatistics s) {
    final ratio = s.sendReceiveRatio;
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(p, '我说得多，还是对方说得多'),
        const SizedBox(height: 18),
        ...ratio.entries.map((e) {
          final label = e.key == '发送' ? '我发的' : '对方发的';
          final color = e.key == '发送' ? p.brandSafe : p.brand170;
          final percent = s.totalMessages > 0
              ? (e.value / s.totalMessages * 100).toStringAsFixed(1)
              : '0.0';
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                SizedBox(
                    width: 78,
                    child: Text(label,
                        style: TextStyle(fontSize: 13, color: p.fg1))),
                Expanded(
                  child: Container(
                    height: 9,
                    decoration: BoxDecoration(
                      color: p.bg3,
                      borderRadius: BorderRadius.circular(_rXs),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor:
                            s.totalMessages > 0 ? e.value / s.totalMessages : 0,
                        child: Container(
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(_rXs),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 108,
                  child: Text('${e.value} 条 ($percent%)',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 12, color: p.fg2)),
                ),
              ],
            ),
          );
        }),
      ],
    ));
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _title(p, '聊得最多的会话',
                hint: query.isEmpty ? '共 ${_rankings.length} 位' : '找到 ${top.length} 位'),
            const Spacer(),
            if (query.isEmpty) ...[
              for (final n in [10, 20, 50]) ...[
                const SizedBox(width: 6),
                YzFilterChip('前 $n',
                    selected: _topN == n,
                    onSelected: (_) => setState(() => _topN = n)),
              ],
            ],
          ],
        ),
        const SizedBox(height: 16),
        if (top.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
                child: Text('没有符合条件的会话',
                    style: TextStyle(fontSize: 13, color: p.fg2))),
          )
        else
          for (var i = 0; i < top.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.line),
            _rankRow(p, c, top[i], i + 1),
          ],
      ],
    ));
  }

  Widget _rankRow(
      YuzhanPalette p, YuzhanController c, ContactRanking r, int rank) {
    final name = _displayName(c, r.displayName, r.username);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: rank <= 3 ? p.brand10 : p.bg3,
              borderRadius: BorderRadius.circular(_rXs),
            ),
            alignment: Alignment.center,
            child: Text('$rank',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: rank <= 3 ? p.brandFunc : p.fg1)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('我发的 ${r.sentCount} · 收到的 ${r.receivedCount}',
                    style: TextStyle(fontSize: 12, color: p.fg2)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text('共 ${r.messageCount} 条',
              style: TextStyle(fontSize: 13, color: p.fg1)),
        ],
      ),
    );
  }

  Widget _barRow(YuzhanPalette p, String label, int count, int total) {
    final percent =
        total > 0 ? (count / total * 100).toStringAsFixed(1) : '0.0';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          SizedBox(
              width: 70,
              child: Text(label,
                  style: TextStyle(fontSize: 13, color: p.fg1))),
          Expanded(
            child: Container(
              height: 9,
              decoration: BoxDecoration(
                color: p.bg3,
                borderRadius: BorderRadius.circular(_rXs),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: total > 0 ? count / total : 0,
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.brandSafe,
                      borderRadius: BorderRadius.circular(_rXs),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 108,
            child: Text('$count 条 ($percent%)',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 12, color: p.fg2)),
          ),
        ],
      ),
    );
  }

  Widget _row(YuzhanPalette p, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 13, color: p.fg1)),
          Text(value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
