// M4 · F-31：数据分析三维度（按人/群/时间互动、文件类型分布、待办完成情况）
// 每条结论标注来源口径，可由证据键跳回原消息；全程本地只读计算。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/analytics_insights.dart';
import '../../core/message_locator.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';

class YzAnalyticsInsightsSection extends StatefulWidget {
  const YzAnalyticsInsightsSection({super.key});

  @override
  State<YzAnalyticsInsightsSection> createState() =>
      _YzAnalyticsInsightsSectionState();
}

class _YzAnalyticsInsightsSectionState
    extends State<YzAnalyticsInsightsSection> {
  List<YzInsight> _insights = [];
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final c = context.read<YuzhanController>();
      final profileId = c.profileId;
      final annotations = await c.db.getAnnotations(profileId);
      final messages = <Map<String, dynamic>>[];
      final db = c.appState.databaseService;
      for (final s in c.sessions.take(30)) {
        final list = await db.getMessages(s.username, limit: 500, offset: 0);
        final title = c.contactDisplayName(s.username);
        final isGroup = s.username.contains('@chatroom');
        for (final m in list) {
          final loc = MessageLocator.fromMessage(
            m,
            profileId: profileId,
            sessionId: s.username,
          );
          final key = loc.canonicalKey;
          final note = annotations[key] ?? annotations[loc.legacyKey];
          messages.add({
            'session_id': s.username,
            'session_title': title,
            'is_group': isGroup,
            'create_time': m.createTime,
            'locator_key': key,
            'tags': note == null
                ? const []
                : ((note['tags'] as List?) ?? const []),
          });
        }
      }
      final assets = c.libraryItems.map((it) {
        final m = it.message;
        final key = m == null
            ? it.id
            : MessageLocator.fromMessage(
                m,
                profileId: profileId,
                sessionId: it.sessionId,
              ).canonicalKey;
        return {
          'name': it.name,
          'locator_key': key,
          'size_bytes': _sizeBytes(it.size),
        };
      }).toList();
      final todos = c.todos.map((t) {
        return {
          'status': switch (t.status) {
            YzTodoStatus.candidate => 'candidate',
            YzTodoStatus.todo => 'todo',
            YzTodoStatus.done => 'done',
            YzTodoStatus.ignored => 'ignored',
            YzTodoStatus.canceled => 'canceled',
            _ => 'candidate',
          },
          'locator_key': t.locatorKey,
        };
      }).toList();
      final insights = yzAllInsights(
        messages: messages,
        assets: assets,
        todos: todos,
      );
      if (!mounted) return;
      setState(() {
        _insights = insights;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '这些结论暂时算不出来，可以稍后刷新再试。';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    if (_loading) {
      return _card(p, [
        Text('正在按人、文件与待办整理…',
            style: TextStyle(fontSize: 12, color: p.fg2)),
      ]);
    }
    if (_error.isNotEmpty) {
      return _card(p, [
        Text(_error, style: TextStyle(fontSize: 12, color: p.fg2)),
        const SizedBox(height: 8),
        YzButton('再试一次',
            variant: YzButtonVariant.ghost,
            size: YzButtonSize.sm,
            onPressed: _load),
      ]);
    }
    const dimensions = ['按人与群互动', '按时间互动', '文件类型分布', '待办完成情况'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final dim in dimensions) ...[
          Builder(builder: (context) {
            final rows = _insights
                .where((i) => i.dimension == dim)
                .take(dim == '按人与群互动' ? 5 : 8)
                .toList();
            if (rows.isEmpty) return const SizedBox.shrink();
            return _card(p, [
              Row(
                children: [
                  Text(dim,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.fg0)),
                  const Spacer(),
                  const YzBadge('本地只读统计',
                      variant: YzBadgeVariant.outline),
                ],
              ),
              const SizedBox(height: 14),
              for (final insight in rows) ...[
                _insightRow(context, p, insight),
                Divider(height: 1, color: p.line),
              ],
            ]);
          }),
          const SizedBox(height: 20),
        ],
      ],
    );
  }

  Widget _insightRow(BuildContext context, YuzhanPalette p, YzInsight i) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(i.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.fg0)),
              ),
              if (i.evidence.isNotEmpty)
                YzButton('看上下文',
                    variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm,
                    onPressed: () => _locate(context, i.evidence.first)),
            ],
          ),
          const SizedBox(height: 5),
          Text(i.plainText,
              style: TextStyle(fontSize: 13, color: p.fg1, height: 1.5)),
          const SizedBox(height: 5),
          Text('怎么算的：${i.basis}',
              style: TextStyle(fontSize: 11, color: p.fg2, height: 1.5)),
        ],
      ),
    );
  }

  Future<void> _locate(BuildContext context, String key) async {
    final c = context.read<YuzhanController>();
    final ok = await c.locateByKey(key);
    if (!mounted) return;
    if (!ok) yzToast(context, '这条原消息不在当前档案里');
  }

  Widget _card(YuzhanPalette p, List<Widget> children) => YzCard(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
}

int _sizeBytes(String raw) {
  final m = RegExp(r'([\d.]+)\s*(B|KB|MB|GB)?', caseSensitive: false)
      .firstMatch(raw.trim());
  if (m == null) return 0;
  final v = double.tryParse(m.group(1) ?? '') ?? 0;
  final factor = switch ((m.group(2) ?? 'B').toUpperCase()) {
    'KB' => 1024,
    'MB' => 1024 * 1024,
    'GB' => 1024 * 1024 * 1024,
    _ => 1,
  };
  return (v * factor).round();
}
