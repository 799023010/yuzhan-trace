// 统一搜索结果与会话查找弹窗：微信式筛选（文件 / 图片与视频 / 链接 / 日期 / 群成员）
// 顶栏唯一搜索由 shell.dart 承担；本文件提供结果列表与会话查找弹窗。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/message.dart';
import '../models.dart';
import '../services/standalone_preview_launcher.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/file_art.dart';
import 'contact_card.dart';
import 'date_picker.dart';
import 'yz_avatar.dart';
import '../theme/dialogs.dart';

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

class _YzHistoryRow {
  const _YzHistoryRow(this.item, this.category);
  final YzLibraryItem item;
  final String category; // file / media / link / message
}

/// 聊天页「查找」弹窗：微信式筛选（文件、图片与视频、链接、日期、群成员）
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
    return yzShowDialog<void>(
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
  String _query = '';
  List<_YzHistoryRow> _results = [];
  final Set<DateTime> _activeDates = {};
  final TextEditingController _queryCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  static String _xmlValue(String xml, String tag) {
    final m = RegExp('<$tag[^>]*>([\\s\\S]*?)</$tag>', caseSensitive: false)
        .firstMatch(xml);
    return m?.group(1)?.trim() ?? '';
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final c = widget.controller;
    final sid = widget.sessionId;
    _activeDates
      ..clear()
      ..addAll(c.activeDates.map((d) => DateTime(d.year, d.month, d.day)));
    final items = <_YzHistoryRow>[];
    try {
      final msgs = await c.appState.databaseService.getMessages(sid, limit: 1000);
      for (final m in msgs) {
        if (m.isSystemLike) continue;
        final dt = DateTime.fromMillisecondsSinceEpoch(m.createTime * 1000);
        _activeDates.add(DateTime(dt.year, dt.month, dt.day));
        final xml = m.compressContent.isNotEmpty ? m.compressContent : m.messageContent;
        final appType = _xmlValue(xml, 'type');
        final xmlTitle = _xmlValue(xml, 'title');
        final xmlUrl = _xmlValue(xml, 'url');
        final lib = c.libraryItems
            .where((it) => it.message?.localId == m.localId && it.sessionId == sid)
            .firstOrNull;
        final name = (lib?.name ?? '').isNotEmpty
            ? lib!.name
            : xmlTitle.isNotEmpty
                ? xmlTitle
                : m.displayContent.startsWith('[文件]')
                    ? m.displayContent.substring(4).trim()
                    : '';

        String category = 'message';
        String kind = 'message';
        if (m.isImageMessage) {
          category = 'media';
          kind = 'image';
        } else if (m.isVideoMessage) {
          category = 'media';
          kind = 'video';
        } else if (m.displayContent.startsWith('[文件]') ||
            (appType == '6' && name.isNotEmpty) ||
            (lib != null && ['file', 'pdf', 'office', 'zip', 'text', 'voice'].contains(lib.kind))) {
          category = 'file';
          kind = lib?.kind ?? 'file';
          if (kind == 'message' || kind == 'link') kind = 'file';
        } else if (xmlUrl.isNotEmpty ||
            appType == '5' ||
            m.displayContent.contains('http://') ||
            m.displayContent.contains('https://')) {
          category = 'link';
          kind = 'link';
        }
        final displayText = category == 'link' && xmlUrl.isNotEmpty
            ? (xmlTitle.isNotEmpty ? '$xmlTitle\n$xmlUrl' : xmlUrl)
            : m.displayContent;
        items.add(_YzHistoryRow(
          YzLibraryItem(
            id: 'msg_${sid}_${m.localId}_${m.createTime}',
            kind: kind,
            name: name,
            text: displayText,
            sender:
                m.isSend == 1 ? '我' : c.contactDisplayName(m.senderUsername ?? ''),
            contactKey: m.isSend == 1
                ? (m.myWxid ?? '')
                : (m.senderUsername ?? ''),
            senderUsername: m.isSend == 1
                ? (m.myWxid ?? '')
                : (m.senderUsername ?? ''),
            session: c.contactDisplayName(sid),
            sessionId: sid,
            time: _fmt(dt),
            message: m,
          ),
          category,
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

  List<_YzHistoryRow> _filtered() {
    final q = _query.trim().toLowerCase();
    return _results.where((r) {
      final it = r.item;
      if (['file', 'media', 'link'].contains(_tab) && r.category != _tab) {
        return false;
      }
      if (_day.isNotEmpty && !it.time.startsWith(_day)) return false;
      if (_sender.isNotEmpty && it.sender != _sender) return false;
      if (q.isNotEmpty &&
          !(it.name + it.text + it.sender).toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.item.time.compareTo(a.item.time));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final tabs = <List<String>>[
      ['file', '文件'],
      ['media', '图片与视频'],
      ['link', '链接'],
      ['date', '日期'],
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
                        '「${widget.controller.sessionTitle}」的聊天记录(${_results.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: p.fg0),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _queryCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(fontSize: 12, color: p.fg0),
                decoration: yzInputDecoration(
                  p,
                  hintText: '搜索聊天记录',
                  prefixIcon: Icon(Icons.search, size: 15, color: p.fg2),
                  suffixIcon: _queryCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: Icon(Icons.close, size: 13, color: p.fg2),
                          tooltip: '清空',
                          onPressed: () => setState(() {
                            _queryCtrl.clear();
                            _query = '';
                          }),
                        ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 6),
                ),
              ),
            ),
            SizedBox(
              height: 38,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: tabs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) => YzFilterChip(tabs[i][1],
                    selected: _tab == tabs[i][0],
                    onSelected: (_) => setState(() {
                      _tab = tabs[i][0];
                      _day = '';
                      _sender = '';
                    })),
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
                      : _tab == 'member'
                          ? '选一位成员，看看 TA 说过什么。'
                          : '点开一条即可回到聊天里对应的位置。',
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
    if (_tab == 'member' && _sender.isEmpty) return _memberTab(context);
    if (_tab == 'date' && _day.isEmpty) return _dateTab(context);
    return _resultList(context);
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
                  '没有找到匹配的聊天记录',
                  desc: '换个筛选条件，或清掉关键词再看看。',
                  icon: Icons.search_off_outlined,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: list.length,
                  itemBuilder: (_, i) => _resultRow(context, list, i),
                ),
        ),
      ],
    );
  }

  Widget _resultRow(BuildContext context, List<_YzHistoryRow> list, int i) {
    final p = context.yz;
    final r = list[i];
    final it = r.item;
    final previewable = r.category == 'file' || r.category == 'media';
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
            YzAvatar(
              bytes: widget.controller.avatarBytesFor(it.senderKey),
              imageUrl: widget.controller.avatarUrlFor(it.senderKey),
              name: it.sender,
              size: 30,
              radius: 15,
              onTap: it.senderKey.isEmpty
                  ? null
                  : () => YzContactCardLauncher.openByUsername(
                        context,
                        controller: widget.controller,
                        username: it.senderKey,
                        fallbackName: it.sender,
                      ),
              tooltip: '查看发送人好友卡片',
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (it.senderKey.isNotEmpty)
                        InkWell(
                          onTap: () => YzContactCardLauncher.openByUsername(
                                context,
                                controller: widget.controller,
                                username: it.senderKey,
                                fallbackName: it.sender,
                              ),
                          child: Text(it.sender,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.brandFunc)),
                        )
                      else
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
            if (previewable) ...[
              const SizedBox(width: 8),
              YzIconButton(
                icon: Icons.visibility_outlined,
                tooltip: '独立窗口预览',
                size: 16,
                onPressed: () => YzStandalonePreviewLauncher.openItems(
                  widget.controller,
                  items: list
                      .where((x) =>
                          x.category == 'file' || x.category == 'media')
                      .map((x) => x.item)
                      .toList(),
                  startIndex: list
                      .where((x) => x.category == 'file' || x.category == 'media')
                      .toList()
                      .indexWhere((x) => x.item.id == it.id)
                      .clamp(0, 9999),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dateTab(BuildContext context) {
    final p = context.yz;
    final counts = <String, int>{};
    for (final r in _results) {
      final q = _query.trim().toLowerCase();
      if (q.isNotEmpty &&
          !(r.item.name + r.item.text + r.item.sender)
              .toLowerCase()
              .contains(q)) {
        continue;
      }
      if (r.item.time.length >= 10) {
        final d = r.item.time.substring(0, 10);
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
    for (final r in _results) {
      counts[r.item.sender] = (counts[r.item.sender] ?? 0) + 1;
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
          }),
        );
      },
    );
  }
}
