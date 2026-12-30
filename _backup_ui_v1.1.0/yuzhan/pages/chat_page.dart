// 聊天页：会话列表 + 聊天记录 + 消息详情（D3 顶栏唯一搜索，D5 日期/成员浏览，F-38 图片上限）
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/message.dart';
import '../../core/message_locator.dart';
import '../models.dart';
import '../services/file_preview_service.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/file_art.dart';
import '../widgets/chat_history_search.dart';
import '../widgets/contact_card.dart';
import '../widgets/file_preview.dart';

const _kImageExts = <String>{
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
  'heic',
  'svg',
};

bool _isImageMessage(Message m) {
  if (m.isImageMessage) return true;
  return _kImageExts.contains(_extOf(_messageFileName(m)));
}

bool _isPreviewable(Message m) =>
    _isImageMessage(m) ||
    m.isVoiceMessage ||
    m.isVideoMessage ||
    m.displayContent.startsWith('[文件]');

String _extOf(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

String _messageFileName(Message m) {
  final xml =
      m.compressContent.isNotEmpty ? m.compressContent : m.messageContent;
  String xmlValue(String tag) {
    final match = RegExp('<$tag[^>]*>([\\s\\S]*?)</$tag>',
            caseSensitive: false)
        .firstMatch(xml);
    return match == null
        ? ''
        : match.group(1)!
            .replaceAll('<![CDATA[', '')
            .replaceAll(']]>', '')
            .trim();
  }

  final title = xmlValue('title');
  if (title.isNotEmpty) {
    final ext = xmlValue('fileext');
    if (ext.isNotEmpty && _extOf(title).isEmpty) return '$title.$ext';
    return title;
  }
  final display = m.displayContent.trim();
  if (display.startsWith('[文件]')) {
    final n = display.substring(4).trim();
    if (n.isNotEmpty && !n.endsWith(']')) return n;
  }
  if (m.isImageMessage) {
    final md5 = m.imageMd5;
    return '图片_${(md5 != null && md5.length >= 8 ? md5.substring(0, 8) : m.localId)}.jpg';
  }
  if (m.isVoiceMessage) return '语音消息_${m.localId}.silk';
  if (m.isVideoMessage) return '视频_${m.localId}.mp4';
  return '';
}

class YzChatPage extends StatefulWidget {
  const YzChatPage({super.key});

  @override
  State<YzChatPage> createState() => _YzChatPageState();
}

class _YzChatPageState extends State<YzChatPage> {
  final ScrollController _listController = ScrollController();
  final ScrollController _msgController = ScrollController();
  final Map<String, String> _imagePaths = {};
  final Set<String> _resolving = {};
  String _lastSession = '';
  bool _showInspector = true;
  Message? _selected;
  bool _editingNote = false;
  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _tagsCtrl = TextEditingController();
  int _lastHighlightSeq = 0;

  @override
  void initState() {
    super.initState();
    _msgController.addListener(_onMessageScroll);
  }

  @override
  void dispose() {
    _listController.dispose();
    _msgController.dispose();
    _noteCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  void _onMessageScroll() {
    final c = context.read<YuzhanController>();
    if (!_msgController.hasClients || c.loadingOlder) return;
    if (_msgController.position.pixels <= 60 &&
        c.messages.length < c.totalMessages) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder() async {
    final c = context.read<YuzhanController>();
    final pos = _msgController.position;
    final oldMax = pos.maxScrollExtent;
    final oldPixels = pos.pixels;
    final added = await c.loadOlderMessages();
    if (added > 0 && _msgController.hasClients) {
      final delta =
          _msgController.position.maxScrollExtent - oldMax;
      _msgController.jumpTo(
          (oldPixels + delta).clamp(0.0, _msgController.position.maxScrollExtent));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final session = c.selectedSession;

    if (session != null && session.username != _lastSession) {
      _lastSession = session.username;
      _selected = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_msgController.hasClients) {
          _msgController
              .jumpTo(_msgController.position.maxScrollExtent);
        }
      });
    }
    if (c.pendingHighlightSeq != _lastHighlightSeq) {
      _lastHighlightSeq = c.pendingHighlightSeq;
      final targetKey = c.pendingHighlightKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (targetKey == null || !mounted) return;
        final canonical = MessageLocator.parse(targetKey);
        final wantedLegacy = canonical?.legacyKey ?? targetKey;
        Message? hit;
        for (final m in c.messages) {
          if (_messageKey(c, m) == wantedLegacy) {
            hit = m;
            break;
          }
        }
        setState(() => _selected = hit);
        if (hit != null && _msgController.hasClients) {
          final idx = c.messages.indexOf(hit);
          final offset = (idx / (c.messages.isEmpty ? 1 : c.messages.length)) *
              _msgController.position.maxScrollExtent;
          _msgController.jumpTo(offset.clamp(0.0, _msgController.position.maxScrollExtent));
        }
      });
    }

    return Row(
      children: [
        SizedBox(
          width: 300,
          child: Column(
            children: [
              // D3：搜索输入由顶栏统一承担；会话区沿用 shadcn sidebar 底色与 48px 标题栏
              SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Text('会话',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600, color: p.fg0)),
                      const SizedBox(width: 8),
                      YzBadge('${c.sessions.length}'),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: p.line),
              Expanded(
                child: Container(
                  color: p.sessionBg,
                  child: ListView.builder(
                  controller: _listController,
                  itemCount: c.sessions.length,
                  itemBuilder: (_, i) {
                    final s = c.sessions[i];
                    final q = c.sessionFilter.trim();
                    if (q.isNotEmpty &&
                        !(c.contactDisplayName(s.username) + s.displaySummary)
                            .contains(q)) {
                      return const SizedBox.shrink();
                    }
                    final active = s.username == c.selectedSessionId;
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      child: Stack(
                        children: [
                          Material(
                            color: active
                                ? p.sessionSelected
                                : Colors.transparent,
                            borderRadius:
                                BorderRadius.circular(p.radiusXs),
                            child: InkWell(
                              borderRadius:
                                  BorderRadius.circular(p.radiusXs),
                              onTap: () => c.selectSession(s.username),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                    14, 10, 12, 10),
                                child: Row(
                                  children: [
                                    _avatar(
                                        c.contactDisplayName(s.username), p),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            c.contactDisplayName(s.username),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            s.displaySummary,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11, color: p.fg1),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      s.formattedLastTime,
                                      style: TextStyle(
                                          fontSize: 10, color: p.fg2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (active)
                            Positioned(
                              left: 0,
                              top: 8,
                              bottom: 8,
                              width: 2,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: p.brand,
                                  borderRadius: BorderRadius.circular(1),
                                ),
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
        ),
        VerticalDivider(width: 1, color: p.line),
        Expanded(
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.sessionTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                      YzIconButton(
                        tooltip: '存好这段聊天',
                        icon: Icons.archive_outlined,
                        onPressed: session == null
                            ? null
                            : () async {
                                final ok = await c.saveCurrentSession();
                                if (context.mounted) {
                                  yzToast(context, ok
                                      ? '这段聊天和原件已存好，微信里的不动'
                                      : '这次没能存好，可以稍后重试');
                                }
                              },
                      ),
                      YzIconButton(
                        tooltip: '按日期找',
                        icon: Icons.calendar_today_outlined,
                        onPressed: session == null
                            ? null
                            : () => YuzhanChatHistorySearch.show(
                                  context,
                                  controller: c,
                                  sessionId: session.username,
                                ),
                      ),
                      YzIconButton(
                        tooltip: _showInspector ? '隐藏详情' : '显示详情',
                        icon: _showInspector
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        onPressed: () =>
                            setState(() => _showInspector = !_showInspector),
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: p.line),
              Expanded(
                child: Container(
                  color: p.msgBg,
                  child: c.messages.isEmpty
                      ? YzEmpty('还没有加载聊天记录',
                          desc: '选一个会话，或先连接本机记录。',
                          icon: Icons.chat_bubble_outline)
                      : ListView.builder(
                          controller: _msgController,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          itemCount: c.messages.length + 2,
                          itemBuilder: (_, i) {
                            if (i == 0) {
                              if (c.messages.length >= c.totalMessages) {
                                return const SizedBox(height: 4);
                              }
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                child: Center(
                                  child: YzButton(
                                    c.loadingOlder
                                        ? '正在加载更早的 50 条…'
                                        : '加载更早的 50 条',
                                    variant: YzButtonVariant.secondary,
                                    size: YzButtonSize.sm,
                                    onPressed: c.loadingOlder ? null : _loadOlder,
                                  ),
                                ),
                              );
                            }
                            if (i == c.messages.length + 1) {
                              return const SizedBox(height: 8);
                            }
                            final m = c.messages[i - 1];
                            return _messageRow(
                                context, c, m, session?.isGroup ?? false);
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
        if (_showInspector) ...[
          VerticalDivider(width: 1, color: p.line),
          SizedBox(
            width: 300,
            child: Column(
              children: [
                SizedBox(
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        const Text('消息详情',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        YzIconButton(
                          tooltip: '关闭详情',
                          icon: Icons.close,
                          size: 16,
                          onPressed: () =>
                              setState(() => _showInspector = false),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: p.line),
                Expanded(
                  child: _selected == null
                      ? YzEmpty('点一条消息看详情',
                          desc: '这里显示发送人、时间、收藏和原件信息。',
                          icon: Icons.info_outline)
                      : _inspector(context, c, _selected!),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _messageRow(
      BuildContext context, YuzhanController c, Message m, bool isGroup) {
    final p = context.yz;
    final mine = m.isSend == 1;
    final sender = mine ? '我' : c.contactDisplayName(m.senderUsername ?? '');
    final key = _messageKey(c, m);
    final query = c.globalQuery.trim().toLowerCase();
    final pending = c.pendingHighlightKey;
    final wantedLegacy =
        pending == null ? '' : (MessageLocator.parse(pending)?.legacyKey ?? pending);
    final highlighted = (query.isNotEmpty &&
            m.displayContent.toLowerCase().contains(query)) ||
        (wantedLegacy.isNotEmpty && key == wantedLegacy);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(p.radiusSm),
            onTap: () {
              final info = c.contacts[m.senderUsername ?? ''];
              if (info != null) {
                final box = context.findRenderObject() as RenderBox?;
                YzContactPopover.show(
                  context,
                  anchor:
                      box?.localToGlobal(Offset.zero) ?? const Offset(200, 100),
                  contact: info,
                  controller: c,
                );
              }
            },
            child: _avatar(sender, p, size: 34),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment:
                  mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                if (!mine && isGroup)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: InkWell(
                      onTap: () {
                        final info = c.contacts[m.senderUsername ?? ''];
                        if (info != null) {
                          YzContactDetailDialog.show(
                              context, contact: info, controller: c);
                        }
                      },
                      child: Text(sender,
                          style: TextStyle(fontSize: 11, color: p.fg1)),
                    ),
                  ),
                _MessageBubble(
                  key: ValueKey(key),
                  controller: c,
                  message: m,
                  messageKey: key,
                  mine: mine,
                  selected: _selected?.localId == m.localId &&
                      _selected?.createTime == m.createTime,
                  highlighted: highlighted,
                  imagePath: _isImageMessage(m) ? _imagePaths[key] : null,
                  onSelect: (msg) => setState(() => _selected = msg),
                  onPreview: (msg) => _preview(context, c, msg),
                  onEnsureImage: () => _ensureImageResolved(c, m, key),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 图片原件异步解析并缓存（只读定位，不改写微信缓存）
  void _ensureImageResolved(
      YuzhanController c, Message m, String key) {
    if (_imagePaths.containsKey(key) || _resolving.contains(key)) return;
    _resolving.add(key);
    final item = _libraryItem(c, m, key);
    unawaited(() async {
      try {
        final target =
            await c.previewService.resolve(item, c.profileId);
        if (!mounted) return;
        setState(() {
          _resolving.remove(key);
          _imagePaths[key] = target.path;
        });
      } catch (_) {
        if (mounted) {
          setState(() => _resolving.remove(key));
        }
      }
    }());
  }

  Widget _inspector(BuildContext context, YuzhanController c, Message m) {
    final p = context.yz;
    final key = _messageKey(c, m);
    final item = _libraryItem(c, m, key);
    final previewable = _isPreviewable(m);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        YzCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('这条消息',
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600, color: p.fg0)),
              const SizedBox(height: 10),
              Text(m.displayContent,
                  style: TextStyle(fontSize: 12, color: p.fg0, height: 1.6)),
              const SizedBox(height: 14),
              _kv(context, '发送人', item.sender),
              _kv(context, '会话', item.session),
              _kv(context, '时间', item.time),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (previewable) ...[
          YzButton(
            '预览原件',
            icon: Icons.visibility_outlined,
            variant: YzButtonVariant.outline,
            fullWidth: true,
            onPressed: () => _preview(context, c, m),
          ),
          const SizedBox(height: 8),
          YzButton(
            c.isSaved(key) ? '已存好' : '存好原件',
            icon: Icons.archive_outlined,
            variant: YzButtonVariant.outline,
            fullWidth: true,
            onPressed: () async {
              final target =
                  await c.previewService.resolve(item, c.profileId);
              final ok = await c.saveOriginalTarget(target);
              if (context.mounted) {
                yzToast(context, ok
                    ? '已存好，放在本机语栈档案里'
                    : '这份原件还没找到，先查看原消息试试');
              }
            },
          ),
          const SizedBox(height: 8),
        ],
        YzButton(
          c.isFavorite(key) ? '已收藏' : '收藏这条',
          icon: c.isFavorite(key) ? Icons.star : Icons.star_border,
          variant: YzButtonVariant.outline,
          fullWidth: true,
          onPressed: () => c.toggleFavorite(key),
        ),
        const SizedBox(height: 8),
        Text('收藏只方便以后搜索，不会出现在资料库默认列表里。',
            style: TextStyle(fontSize: 11, color: p.fg2, height: 1.5)),
        const SizedBox(height: 14),
        Divider(height: 1, color: p.line),
        const SizedBox(height: 12),
        YzCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('我记的备注',
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600, color: p.fg0)),
              const SizedBox(height: 6),
              if (c.annotationNote(key).isNotEmpty)
                Text(c.annotationNote(key),
                    style: TextStyle(fontSize: 12, color: p.fg0, height: 1.5)),
              if (c.annotationTags(key).isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  children: [for (final t in c.annotationTags(key)) YzTag(t)],
                ),
              ],
              const SizedBox(height: 8),
              if (!_editingNote)
                YzButton(
                  '写备注 / 标签',
                  icon: Icons.edit_note_outlined,
                  variant: YzButtonVariant.outline,
                  onPressed: () {
                    _noteCtrl.text = c.annotationNote(key);
                    _tagsCtrl.text = c.annotationTags(key).join(' ');
                    setState(() => _editingNote = true);
                  },
                )
              else ...[
                TextField(
                  controller: _noteCtrl,
                  decoration: yzInputDecoration(p,
                      hintText: '给这条消息写一句备注'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _tagsCtrl,
                  decoration: yzInputDecoration(p, hintText: '标签，用空格分开'),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    YzButton(
                      '取消',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => setState(() => _editingNote = false),
                    ),
                    const SizedBox(width: 6),
                    YzButton(
                      '保存',
                      size: YzButtonSize.sm,
                      onPressed: () async {
                        await c.setMessageNote(key, _noteCtrl.text);
                        await c.setMessageTags(
                            key, _tagsCtrl.text.trim().split(RegExp(r'\s+')));
                        if (context.mounted) {
                          setState(() => _editingNote = false);
                          yzToast(context, '已记好，只在这台电脑上生效');
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('不会改动原始消息，也不会写回微信。',
                    style: TextStyle(fontSize: 11, color: p.fg2)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
              width: 48,
              child: Text(k, style: TextStyle(fontSize: 11, color: p.fg2))),
          Expanded(
              child: Text(v,
                  style: TextStyle(fontSize: 11, color: p.fg0))),
        ],
      ),
    );
  }

  void _preview(BuildContext context, YuzhanController c, Message m) {
    final key = _messageKey(c, m);
    YuzhanFilePreview.show(
      context,
      item: _libraryItem(c, m, key),
      controller: c,
    );
  }

  static String _messageKey(YuzhanController c, Message m) =>
      'msg_${c.selectedSessionId}_${m.localId}_${m.createTime}';

  YzLibraryItem _libraryItem(
      YuzhanController c, Message m, String key) {
    final dt = DateTime.fromMillisecondsSinceEpoch(m.createTime * 1000);
    final name = _messageFileName(m);
    final kind = m.isImageMessage
        ? 'image'
        : m.isVoiceMessage
            ? 'voice'
            : m.isVideoMessage || name.isNotEmpty
                ? 'file'
                : 'message';
    return YzLibraryItem(
      id: key,
      kind: kind,
      name: name.isNotEmpty ? name : m.displayContent,
      text: m.displayContent,
      sender: m.isSend == 1 ? '我' : c.contactDisplayName(m.senderUsername ?? ''),
      session: c.sessionTitle,
      sessionId: c.selectedSessionId,
      time: '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
      message: m,
    );
  }

  Widget _avatar(String name, YuzhanPalette p, {double size = 36}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.brand10,
        borderRadius: BorderRadius.circular(p.radiusSm),
      ),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.substring(0, 1),
        style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.w600,
            color: p.brandFunc),
      ),
    );
  }
}

/// 消息气泡：12px 圆角 + 4px 尖角 + 24px 行距；hover/聚焦/选中浅绿边，
/// 选中 1px 外边框 + 1px 内描边，搜索回跳 2px 浅绿外环；无行右侧外挂操作槽。
class _MessageBubble extends StatefulWidget {
  const _MessageBubble({
    super.key,
    required this.controller,
    required this.message,
    required this.messageKey,
    required this.mine,
    required this.selected,
    required this.highlighted,
    required this.imagePath,
    required this.onSelect,
    required this.onPreview,
    required this.onEnsureImage,
  });

  final YuzhanController controller;
  final Message message;
  final String messageKey;
  final bool mine;
  final bool selected;
  final bool highlighted;
  final String? imagePath;
  final ValueChanged<Message> onSelect;
  final ValueChanged<Message> onPreview;
  final VoidCallback onEnsureImage;

  @override
  State<_MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<_MessageBubble> {
  final FocusNode _focus = FocusNode();
  bool _hovering = false;
  bool _pressed = false;
  bool _focusVisible = false;
  bool _pointerDown = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
    if (_isImageMessage(widget.message)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onEnsureImage();
      });
    }
  }

  @override
  void didUpdateWidget(covariant _MessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imagePath == null &&
        widget.imagePath == null &&
        _isImageMessage(widget.message)) {
      widget.onEnsureImage();
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!mounted) return;
    setState(() {
      _focusVisible = _focus.hasFocus && !_pointerDown;
    });
  }

  BorderRadius _radius(double extra) => BorderRadius.only(
        topLeft: Radius.circular(10 + extra),
        topRight: Radius.circular(10 + extra),
        bottomLeft: Radius.circular((widget.mine ? 10 : 3) + extra),
        bottomRight: Radius.circular((widget.mine ? 3 : 10) + extra),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = widget.controller;
    final m = widget.message;
    final isImage = _isImageMessage(m);
    final hasMedia = _isPreviewable(m);
    final edge = widget.mine ? p.bubbleEdgeMine : p.bubbleEdge;
    final activeEdge =
        widget.selected || _hovering || _focus.hasFocus;
    final showRing = widget.highlighted || _focusVisible;
    final radius = _radius(0);
    final inner = Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: isImage
          ? const EdgeInsets.all(4)
          : const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: widget.mine ? p.mineBubble : p.bg2,
        borderRadius: widget.selected ? _radius(-1) : radius,
        border: widget.selected
            ? Border.all(color: edge.withValues(alpha: .55), width: 1)
            : activeEdge
                ? Border.all(color: edge, width: 1)
                : widget.mine
                    ? null
                    : Border.all(color: p.line),
      ),
      child: isImage
          ? _imageContent(context, c, m, widget.imagePath, p)
          : hasMedia
              ? _mediaContent(context, c, m, p)
              : Text(
                  m.displayContent,
                  style: TextStyle(
                    fontSize: 13,
                    color: p.fg0,
                    height: 24 / 13,
                  ),
                ),
    );
    final bubble = Container(
      padding: widget.selected ? const EdgeInsets.all(1) : EdgeInsets.zero,
      decoration: widget.selected
          ? BoxDecoration(
              border: Border.all(color: edge, width: 1),
              borderRadius: radius,
            )
          : null,
      child: inner,
    );
    final ringed = showRing
        ? Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: p.brand10,
              border: Border.all(color: p.brandSafe, width: 1),
              borderRadius: _radius(2),
            ),
            child: bubble,
          )
        : bubble;

    return AnimatedScale(
      scale: _pressed ? 0.995 : 1.0,
      duration: const Duration(milliseconds: 90),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          focusNode: _focus,
          borderRadius: radius,
          onHover: (v) => setState(() => _hovering = v),
          onTapDown: (_) => setState(() {
            _pointerDown = true;
            _pressed = true;
          }),
          onTapUp: (_) => setState(() {
            _pointerDown = false;
            _pressed = false;
          }),
          onTapCancel: () => setState(() {
            _pointerDown = false;
            _pressed = false;
          }),
          onTap: () {
            widget.onSelect(m);
            if (hasMedia) widget.onPreview(m);
          },
          child: ringed,
        ),
      ),
    );
  }

  Widget _imageContent(BuildContext context, YuzhanController c,
      Message m, String? path, YuzhanPalette p) {
    final saved = c.isSaved(widget.messageKey);
    return Column(
      crossAxisAlignment:
          widget.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (path != null && path.isNotEmpty && File(path).existsSync())
          _InlinePhoto(file: File(path), name: _messageFileName(m))
        else
          SizedBox(
            width: 120,
            height: 90,
            child: Center(
              child: YzFileArt(
                _messageFileName(m),
                kind: 'image',
                ext: YzFileArt.keyFor(_messageFileName(m), 'image'),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          saved ? '已存好' : '正在整理',
          style: TextStyle(fontSize: 11, color: p.fg1),
        ),
      ],
    );
  }

  Widget _mediaContent(
      BuildContext context, YuzhanController c, Message m, YuzhanPalette p) {
    final name = _messageFileName(m);
    final kind = m.isImageMessage
        ? 'image'
        : m.isVoiceMessage
            ? 'voice'
            : m.isVideoMessage
                ? 'video'
                : 'file';
    final artKey = YzFileArt.keyFor(name, kind);
    return Column(
      crossAxisAlignment:
          widget.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 44,
              height: 50,
              child: FittedBox(
                fit: BoxFit.contain,
                child: YzFileArt(name, kind: kind, ext: artKey),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(m.displayContent,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          c.isSaved(widget.messageKey) ? '已存好' : '正在整理',
          style: TextStyle(fontSize: 11, color: p.fg1),
        ),
      ],
    );
  }
}

/// F-38：横图 ≤268×180、竖图 ≤180×240，等比不裁切不拉伸。
class _InlinePhoto extends StatefulWidget {
  const _InlinePhoto({required this.file, required this.name});

  final File file;
  final String name;

  @override
  State<_InlinePhoto> createState() => _InlinePhotoState();
}

class _InlinePhotoState extends State<_InlinePhoto> {
  Size? _intrinsic;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(covariant _InlinePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _intrinsic = null;
      _measure();
    }
  }

  Future<void> _measure() async {
    try {
      final provider = FileImage(widget.file);
      final stream = provider.resolve(ImageConfiguration.empty);
      final completer = Completer<void>();
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          if (!mounted) return;
          setState(() {
            _intrinsic = Size(
              info.image.width.toDouble(),
              info.image.height.toDouble(),
            );
          });
          if (!completer.isCompleted) completer.complete();
        },
        onError: (_, __) {
          if (!completer.isCompleted) completer.complete();
        },
      );
      stream.addListener(listener);
      await completer.future;
      if (mounted) stream.removeListener(listener);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        _intrinsic == null || _intrinsic!.width >= _intrinsic!.height;
    final maxW = landscape
        ? YzPhotoLimits.landscapeMaxW
        : YzPhotoLimits.portraitMaxW;
    final maxH = landscape
        ? YzPhotoLimits.landscapeMaxH
        : YzPhotoLimits.portraitMaxH;
    return LayoutBuilder(
      builder: (context, constraints) {
        final widthLimit =
            maxW < constraints.maxWidth ? maxW : constraints.maxWidth;
        return ConstrainedBox(
          constraints:
              BoxConstraints(maxWidth: widthLimit, maxHeight: maxH),
          child: Image.file(
            widget.file,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => SizedBox(
              width: 120,
              height: 90,
              child: Center(
                child: YzFileArt(
                  widget.name,
                  kind: 'image',
                  ext: YzFileArt.keyFor(widget.name, 'image'),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
