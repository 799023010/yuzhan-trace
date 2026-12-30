// 统一搜索结果与会话日期/成员浏览（D3/D5）：不自带搜索输入框，
// 顶栏唯一搜索由 shell.dart 承担；本文件提供可直接复用的结果列表与日期/群成员浏览弹窗。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/message.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/file_art.dart';
import 'date_picker.dart';

/// 顶栏唯一搜索的统一结果列表：直接渲染 controller.globalResults()，不重复输入框。
class YzGlobalSearchResults extends StatelessWidget {
  const YzGlobalSearchResults({
    super.key,
    required this.controller,
    this.maxResults = 30,
    this.onOpened,
  });

  final YuzhanController controller;
  final int maxResults;
  final VoidCallback? onOpened;

  static Future<void> openResult(
      BuildContext context, YuzhanController c, YzGlobalSearchResult r) async {
    final sessionId = r.sessionId;
    switch (r.scope) {
      case YzSearchScope.contacts:
        c.contactQuery = r.title;
        c.setModule(YzModule.contacts);
        return;
      case YzSearchScope.library:
        if (r.libraryItemId != null && r.libraryItemId!.isNotEmpty) {
          c.selectedLibraryId = r.libraryItemId!;
        }
        c.setModule(YzModule.library);
        return;
      case YzSearchScope.sessions:
      case YzSearchScope.currentSession:
        if (sessionId != null && sessionId.isNotEmpty) {
          await c.selectSession(sessionId);
        }
        c.setModule(YzModule.chat);
        return;
      case YzSearchScope.all:
        if (r.messageId != null && sessionId != null && sessionId.isNotEmpty) {
          final target = await _findMessage(c, sessionId, r.messageId!);
          if (target != null) {
            await c.locateMessage(target, sessionId);
            return;
          }
          await c.selectSession(sessionId);
          c.setModule(YzModule.chat);
          return;
        }
        if (r.contactKey != null && r.contactKey!.isNotEmpty) {
          c.contactQuery = r.title;
          c.setModule(YzModule.contacts);
          return;
        }
        if (r.libraryItemId != null && r.libraryItemId!.isNotEmpty) {
          c.selectedLibraryId = r.libraryItemId!;
          c.setModule(YzModule.library);
          return;
        }
        c.setModule(YzModule.chat);
    }
  }

  static Future<Message?> _findMessage(
      YuzhanController c, String sessionId, String messageId) async {
    try {
      final msgs = await c.appState.databaseService.getMessages(
        sessionId,
        limit: 200,
        offset: 0,
      );
      for (final m in msgs) {
        final keys = <String>{
          '${m.localId}',
          '${m.localId}_${m.createTime}',
          'msg_${sessionId}_${m.localId}_${m.createTime}',
          '${sessionId}_${m.localId}_${m.createTime}',
          '${sessionId}_${m.localId}',
        };
        if (keys.contains(messageId)) return m;
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final query = controller.globalQuery.trim();
    if (query.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        child: Text(
          '输入关键词，搜聊天、文件、好友…',
          style: TextStyle(fontSize: 12, color: p.fg2),
        ),
      );
    }
    if (controller.globalSearching) {
      return const Padding(
        padding: EdgeInsets.all(18),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final results = controller.globalResults();
    if (results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        child: Text(
          '没找到相关内容，换个词试试',
          style: TextStyle(fontSize: 12, color: p.fg2),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final r in results.take(maxResults))
          SizedBox(
            height: 48,
            child: InkWell(
              borderRadius: BorderRadius.circular(p.radiusSm),
              onTap: () async {
                onOpened?.call();
                if (context.mounted) {
                  await openResult(context, controller, r);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Icon(_scopeIcon(r.scope), size: 17, color: p.fg1),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: p.fg0),
                          ),
                          if (r.subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              r.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: p.fg1),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      r.scope.label,
                      style: TextStyle(fontSize: 10, color: p.fg2),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  IconData _scopeIcon(YzSearchScope s) {
    switch (s) {
      case YzSearchScope.currentSession:
      case YzSearchScope.sessions:
        return Icons.chat_bubble_outlined;
      case YzSearchScope.contacts:
        return Icons.person_outline;
      case YzSearchScope.library:
        return Icons.folder_open_outlined;
      case YzSearchScope.all:
        return Icons.search;
    }
  }
}

/// 可选的复用搜索框（中文输入法组合期不误提交）；shell 已内联顶栏搜索时无需再加。
class YzGlobalSearchField extends StatefulWidget {
  const YzGlobalSearchField({
    super.key,
    required this.controller,
    this.autofocus = false,
  });

  final YuzhanController controller;
  final bool autofocus;

  @override
  State<YzGlobalSearchField> createState() => _YzGlobalSearchFieldState();
}

class _YzGlobalSearchFieldState extends State<YzGlobalSearchField> {
  final TextEditingController _text = TextEditingController();
  bool _composing = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return TextField(
      controller: _text,
      autofocus: widget.autofocus,
      onSubmitted: (q) {
        if (!_composing) widget.controller.setGlobalQuery(q);
      },
      inputFormatters: [
        _YzCompositionGuard(
          onComposingChanged: (v) => _composing = v,
          onCommitted: (q) => widget.controller.setGlobalQuery(q, composing: _composing),
        ),
      ],
      style: TextStyle(fontSize: 12, color: p.fg0),
      decoration: yzInputDecoration(
        p,
        hintText: '搜聊天、文件、好友…',
        prefixIcon: const Icon(Icons.search, size: 16),
        suffixIcon: _text.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close, size: 14),
                tooltip: '清空',
                onPressed: () {
                  _text.clear();
                  widget.controller.setGlobalQuery('');
                },
              ),
      ),
    );
  }
}

class _YzCompositionGuard extends TextInputFormatter {
  _YzCompositionGuard({
    required this.onComposingChanged,
    required this.onCommitted,
  });

  final ValueChanged<bool> onComposingChanged;
  final ValueChanged<String> onCommitted;

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final composing =
        newValue.composing.isValid && !newValue.composing.isCollapsed;
    onComposingChanged(composing);
    if (!composing) onCommitted(newValue.text);
    return newValue;
  }
}

/// 聊天页会话详情：按日期、群成员完整浏览（D5），不提供独立搜索输入框。
class YuzhanChatHistorySearch extends StatefulWidget {
  const YuzhanChatHistorySearch({
    super.key,
    required this.controller,
    required this.sessionId,
  });

  final YuzhanController controller;
  final String sessionId;

  static Future<void> show(
    BuildContext context, {
    required YuzhanController controller,
    required String sessionId,
  }) {
    final p = context.yz;
    return showDialog<void>(
      context: context,
      barrierColor: p.overlay,
      builder: (_) => YuzhanChatHistorySearch(
        controller: controller,
        sessionId: sessionId,
      ),
    );
  }

  @override
  State<YuzhanChatHistorySearch> createState() =>
      _YuzhanChatHistorySearchState();
}

class _YuzhanChatHistorySearchState extends State<YuzhanChatHistorySearch> {
  bool _loading = true;
  String _tab = 'date';
  String _day = '';
  String _sender = '';
  List<YzLibraryItem> _results = [];
  final Set<DateTime> _activeDates = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final c = widget.controller;
    final sid = widget.sessionId;
    _activeDates
      ..clear()
      ..addAll(c.activeDates.map((d) => DateTime(d.year, d.month, d.day)));
    final items = <YzLibraryItem>[];
    try {
      final msgs = await c.appState.databaseService.getMessages(sid, limit: 1000);
      for (final m in msgs) {
        if (m.isSystemLike) continue;
        final dt = DateTime.fromMillisecondsSinceEpoch(m.createTime * 1000);
        _activeDates.add(DateTime(dt.year, dt.month, dt.day));
        final name = c.libraryItems
            .where((it) =>
                it.message?.localId == m.localId && it.sessionId == sid)
            .map((it) => it.name)
            .firstWhere((x) => x.isNotEmpty, orElse: () => '');
        final kind = m.isImageMessage
            ? 'image'
            : m.isVoiceMessage
                ? 'voice'
                : m.isVideoMessage
                    ? 'video'
                    : name.isNotEmpty
                        ? 'file'
                        : 'message';
        items.add(YzLibraryItem(
          id: 'msg_${sid}_${m.localId}_${m.createTime}',
          kind: kind,
          name: name,
          text: m.displayContent,
          sender:
              m.isSend == 1 ? '我' : c.contactDisplayName(m.senderUsername ?? ''),
          session: c.contactDisplayName(sid),
          sessionId: sid,
          time: _fmt(dt),
          message: m,
        ));
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _results = items;
      _loading = false;
    });
  }

  String _fmt(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  bool get _isGroup => widget.controller.sessions
      .where((s) => s.username == widget.sessionId)
      .any((s) => s.isGroup);

  List<YzLibraryItem> _filtered() {
    return _results.where((it) {
      if (_day.isNotEmpty && !it.time.startsWith(_day)) return false;
      if (_sender.isNotEmpty && it.sender != _sender) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.time.compareTo(a.time));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final tabs = <List<String>>[
      ['date', '按日期看'],
      if (_isGroup) ['member', '群成员'],
    ];
    return Dialog(
      backgroundColor: p.bg2,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radiusLg)),
      child: SizedBox(
        width: 720,
        height: 720,
        child: Column(
          children: [
            SizedBox(
              height: 52,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '「${widget.controller.sessionTitle}」的聊天记录',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    YzIconButton(
                      icon: Icons.close,
                      tooltip: '关闭',
                      size: 18,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 42,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: tabs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) => YzFilterChip(tabs[i][1],
                    selected: _tab == tabs[i][0],
                    onSelected: (_) => setState(() => _tab = tabs[i][0])),
              ),
            ),
            Divider(height: 1, color: p.line),
            Expanded(child: _buildBody(context)),
            Divider(height: 1, color: p.line),
            SizedBox(
              height: 36,
              child: Center(
                child: Text(
                  _tab == 'date'
                      ? '选一个日期，看看那天聊了什么、发了什么。'
                      : '选一位成员，看看 TA 说过什么。',
                  style: TextStyle(fontSize: 11, color: p.fg2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_tab == 'member') return _memberTab(context);
    if (_day.isNotEmpty || _sender.isNotEmpty) return _resultList(context);
    return _dateTab(context);
  }

  Widget _resultList(BuildContext context) {
    final list = _filtered();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(
            spacing: 6,
            children: [
              if (_day.isNotEmpty)
                ActionChip(
                  label: Text('$_day 清除'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _day = ''),
                ),
              if (_sender.isNotEmpty)
                ActionChip(
                  label: Text('$_sender 清除'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _sender = ''),
                ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? YzEmpty(
                  '那天没有找到聊天记录',
                  desc: '换一天，或清掉筛选再看看。',
                  icon: Icons.search_off_outlined,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: list.length,
                  itemBuilder: (_, i) => _resultRow(context, list[i]),
                ),
        ),
      ],
    );
  }

  Widget _resultRow(BuildContext context, YzLibraryItem it) {
    final p = context.yz;
    final previewable = it.kind != 'message';
    return InkWell(
      borderRadius: BorderRadius.circular(p.radiusSm),
      onTap: () {
        Navigator.of(context).pop();
        if (it.message != null) {
          widget.controller.locateMessage(it.message!, it.sessionId);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: p.bg3,
              child: Text(it.sender.isEmpty ? '?' : it.sender.substring(0, 1),
                  style: TextStyle(fontSize: 12, color: p.fg0)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(it.sender,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text(it.time.length >= 16 ? it.time.substring(5, 16) : it.time,
                          style: TextStyle(fontSize: 11, color: p.fg2)),
                    ],
                  ),
                  const SizedBox(height: 5),
                  if (previewable)
                    Row(
                      children: [
                        SizedBox(
                          width: 26,
                          height: 30,
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: YzFileArt(
                              it.name,
                              kind: it.kind,
                              ext: YzFileArt.keyFor(it.name, it.kind),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                              it.name.isNotEmpty ? it.name : it.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12)),
                        ),
                      ],
                    )
                  else
                    Text(it.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.fg0, height: 1.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dateTab(BuildContext context) {
    final p = context.yz;
    final counts = <String, int>{};
    for (final it in _results) {
      if (it.time.length >= 10) {
        final d = it.time.substring(0, 10);
        counts[d] = (counts[d] ?? 0) + 1;
      }
    }
    final days = counts.keys.toList()..sort((a, b) => b.compareTo(a));
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Center(
          child: Column(
            children: [
              const Text('选择发送日期',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              YzButton('打开日历',
                icon: Icons.calendar_month_outlined,
                onPressed: () async {
                  final picked = await YuzhanDatePicker.show(
                    context,
                    activeDates: _activeDates,
                    initial: _day.isEmpty ? null : DateTime.tryParse(_day),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _day =
                          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                    });
                  }
                },
              ),
              const SizedBox(height: 6),
              Text('加粗的日子里有聊天记录',
                  style: TextStyle(fontSize: 11, color: p.fg2)),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          color: p.bg1,
          child: Text('有记录的日期',
              style: TextStyle(
                  fontSize: 11, color: p.fg1, fontWeight: FontWeight.w600)),
        ),
        if (days.isEmpty)
          Padding(
            padding: const EdgeInsets.all(28),
            child: Text('这个会话还没有聊天记录',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: p.fg2)),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisExtent: 62,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: days.length,
            itemBuilder: (_, i) {
              final d = days[i];
              return InkWell(
                onTap: () => setState(() => _day = d),
                borderRadius: BorderRadius.circular(p.radiusSm),
                child: Container(
                  decoration: BoxDecoration(
                    color: p.bg1,
                    border: Border.all(color: p.line),
                    borderRadius: BorderRadius.circular(p.radiusSm),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${int.parse(d.substring(5, 7))}月${int.parse(d.substring(8))}日',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text('${counts[d]} 条记录',
                          style: TextStyle(fontSize: 11, color: p.fg1)),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _memberTab(BuildContext context) {
    final counts = <String, int>{};
    for (final it in _results) {
      counts[it.sender] = (counts[it.sender] ?? 0) + 1;
    }
    final names = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final p = context.yz;
    return ListView.separated(
      itemCount: names.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
      itemBuilder: (_, i) {
        final n = names[i];
        return ListTile(
          dense: true,
          leading: CircleAvatar(
            radius: 16,
            backgroundColor: p.bg3,
            child: Text(n.isEmpty ? '?' : n.substring(0, 1),
                style: TextStyle(fontSize: 12, color: p.fg0)),
          ),
          title: Text(n, style: const TextStyle(fontSize: 13)),
          subtitle: Text('发过 ${counts[n]} 条记录',
              style: TextStyle(fontSize: 11, color: p.fg1)),
          trailing: Icon(Icons.chevron_right, size: 16, color: p.fg2),
          onTap: () => setState(() {
            _sender = n;
            _tab = 'date';
          }),
        );
      },
    );
  }
}
