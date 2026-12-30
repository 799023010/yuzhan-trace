// 聊天页：会话列表 + 聊天记录 + 消息详情（D3 顶栏唯一搜索，D5 日期/成员浏览，F-38 图片上限）
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/chat_session.dart';
import '../../models/message.dart';
import '../../core/message_locator.dart';
import '../models.dart';
import '../services/file_preview_service.dart';
import '../services/standalone_preview_launcher.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/file_art.dart';
import '../widgets/chat_history_search.dart';
import '../widgets/contact_card.dart';
import '../widgets/yz_avatar.dart';
import '../theme/dialogs.dart';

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
  // 反向列表：pixels=0 即最新消息吸底，新会话首帧硬切无跳动
  ScrollController _msgController = ScrollController();
  String _msgControllerSession = '';
  final Map<String, String> _imagePaths = {};
  final Set<String> _resolving = {};
  String _lastSession = '';
  bool _showInspector = false;
  final TextEditingController _sessionFilterCtrl = TextEditingController();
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
    _sessionFilterCtrl.dispose();
    _noteCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  void _ensureMsgController(String sessionId) {
    if (_msgControllerSession == sessionId) return;
    _msgController.removeListener(_onMessageScroll);
    _msgController.dispose();
    _msgController = ScrollController();
    _msgController.addListener(_onMessageScroll);
    _msgControllerSession = sessionId;
  }

  void _onMessageScroll() {
    final ctrl = _msgController;
    final c = context.read<YuzhanController>();
    if (!ctrl.hasClients || c.loadingOlder) return;
    // 反向列表：pixels=0 是底部（最新），pixels 增大表示向上翻看更早记录
    if (ctrl.position.pixels >= ctrl.position.maxScrollExtent - 60 &&
        c.messages.length < c.totalMessages) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder() async {
    final c = context.read<YuzhanController>();
    // 反向列表在头部插入更早消息时 pixels 不变，视口自动保持在原消息位置
    await c.loadOlderMessages();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final session = c.selectedSession;

    if (session != null && session.username != _lastSession) {
      _lastSession = session.username;
      _selected = null;
    }
    _ensureMsgController(session?.username ?? '');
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
          final reverseIdx = c.messages.length - 1 - idx;
          final offset =
              (reverseIdx / (c.messages.isEmpty ? 1 : c.messages.length)) *
                  _msgController.position.maxScrollExtent;
          _msgController.jumpTo(
              offset.clamp(0.0, _msgController.position.maxScrollExtent));
        }
      });
    }

    return Row(
      children: [
        SizedBox(
          width: 276,
          child: YzCard(
            clipBehavior: Clip.antiAlias,
            color: p.sessionBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text('会话',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.fg0)),
                      const SizedBox(width: 6),
                      YzBadge('${c.sessions.length}',
                          variant: YzBadgeVariant.neutral),
                      const Spacer(),
                      SizedBox(
                        width: 152,
                        child: TextField(
                          controller: _sessionFilterCtrl,
                          onChanged: (v) => setState(() => c.sessionFilter = v),
                          style: TextStyle(fontSize: 12, color: p.fg0),
                          decoration: yzInputDecoration(
                            p,
                            hintText: '筛选会话…',
                            prefixIcon:
                                Icon(Icons.search, size: 14, color: p.fg2),
                            suffixIcon: _sessionFilterCtrl.text.isEmpty
                                ? null
                                : GestureDetector(
                                    onTap: () => setState(() {
                                      _sessionFilterCtrl.clear();
                                      c.sessionFilter = '';
                                    }),
                                    child: Icon(Icons.close,
                                        size: 13, color: p.fg2),
                                  ),
                            // 与「会话」二字上下居中，高度略高于文字（约 28px）
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 6),
                          ).copyWith(
                            prefixIconConstraints:
                                const BoxConstraints(minWidth: 26, maxWidth: 26),
                            suffixIconConstraints:
                                const BoxConstraints(minWidth: 24, maxWidth: 28),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.line),
                Expanded(
                  child: ListView.builder(
                    controller: _listController,
                    padding: const EdgeInsets.all(8),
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
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Material(
                          color: active ? p.sessionSelected : Colors.transparent,
                          borderRadius: BorderRadius.circular(p.radiusSm),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(p.radiusSm),
                            onTap: () => c.selectSession(s.username),
                            onSecondaryTapUp: (d) => _showSessionMenu(
                                context, c, s, d.globalPosition),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 9),
                              child: Row(
                                children: [
                                  YzAvatar(
                                    bytes: c.avatarBytesFor(s.username),
                                    imageUrl: c.avatarUrlFor(s.username),
                                    name: c.contactDisplayName(s.username),
                                    onTap: () =>
                                        YzContactCardLauncher.openByUsername(
                                      context,
                                      controller: c,
                                      username: s.username,
                                      fallbackName:
                                          c.contactDisplayName(s.username),
                                    ),
                                    tooltip: '查看好友卡片',
                                  ),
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
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: active
                                                ? p.brandFunc
                                                : p.fg0,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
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
                                  const SizedBox(width: 6),
                                  if (c.pinnedSessions.contains(s.username)) ...[
                                    Icon(Icons.push_pin,
                                        size: 11, color: p.brandFunc),
                                    const SizedBox(width: 3),
                                  ],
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
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: YzCard(
            key: ValueKey('yz-chat-right-${session?.username ?? ''}'),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SizedBox(
                  height: 60,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.sessionTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: p.fg0),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                session != null && session.isGroup
                                    ? '微信群 · ${c.groups[session.username]?.memberCount ?? 0} 位成员 · 共 ${c.totalMessages} 条消息'
                                    : '共 ${c.totalMessages} 条消息',
                                style: TextStyle(
                                    fontSize: 11, color: p.fg1),
                              ),
                            ],
                          ),
                        ),
                        YzIconButton(
                          tooltip: '查找',
                          icon: Icons.search_outlined,
                          onPressed: session == null
                              ? null
                              : () => YuzhanChatHistorySearch.show(
                                    context,
                                    controller: c,
                                    sessionId: session.username,
                                  ),
                        ),
                        YzIconButton(
                          tooltip: '消息详情',
                          icon: Icons.info_outline,
                          color: _showInspector ? p.brandFunc : null,
                          onPressed: () {
                            if (!_showInspector && _selected == null) {
                              yzToast(context, '先点一条消息气泡，即可查看详情');
                              return;
                            }
                            setState(() => _showInspector = !_showInspector);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: p.line),
                Expanded(
                  child: Stack(
                    children: [
                      Container(
                        color: p.bg1,
                        child: c.messages.isEmpty
                            ? YzEmpty('还没有加载聊天记录',
                                desc: '选一个会话，或先连接本机记录。',
                                icon: Icons.chat_bubble_outline)
                            : ListView.builder(
                                controller: _msgController,
                                reverse: true,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 12),
                                itemCount: c.messages.length + 1,
                                itemBuilder: (_, i) {
                                  if (i == c.messages.length) {
                                    if (c.messages.length >=
                                        c.totalMessages) {
                                      return const SizedBox(height: 4);
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8),
                                      child: Center(
                                        child: YzButton(
                                          c.loadingOlder
                                              ? '正在加载更早的 50 条…'
                                              : '加载更早的 50 条',
                                          variant: YzButtonVariant.outline,
                                          size: YzButtonSize.sm,
                                          onPressed: c.loadingOlder
                                              ? null
                                              : _loadOlder,
                                        ),
                                      ),
                                    );
                                  }
                                  final m =
                                      c.messages[c.messages.length - 1 - i];
                                  return _messageRow(
                                      context, c, m,
                                      session?.isGroup ?? false);
                                },
                              ),
                      ),
                      if (_showInspector && _selected != null)
                        Positioned(
                          top: 12,
                          right: 12,
                          bottom: 12,
                          width: 300,
                          child: YzCard(
                            radius: p.radiusMd,
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                SizedBox(
                                  height: 44,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    child: Row(
                                      children: [
                                        Text('消息详情',
                                            style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: p.fg0)),
                                        const Spacer(),
                                        YzIconButton(
                                          tooltip: '关闭详情',
                                          icon: Icons.close,
                                          size: 15,
                                          onPressed: () => setState(
                                              () => _showInspector = false),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Divider(height: 1, color: p.line),
                                Expanded(
                                    child: _inspector(context, c, _selected!)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 会话列表右键菜单：置顶、删除、打开卡片、按日期找、存好、复制名称
  Future<void> _showSessionMenu(BuildContext context, YuzhanController c,
      ChatSession s, Offset globalPos) async {
    final pinned = c.pinnedSessions.contains(s.username);
    final title = c.contactDisplayName(s.username);
    final items = <_YzMenuEntry>[
      _YzMenuEntry(Icons.chat_bubble_outlined, '打开会话',
          onTap: () => c.selectSession(s.username)),
      _YzMenuEntry(
          pinned ? Icons.push_pin : Icons.push_pin_outlined,
          pinned ? '取消置顶' : '置顶会话',
          onTap: () => c.setSessionPinned(s.username, !pinned)),
      _YzMenuEntry(
          s.isGroup ? Icons.groups_outlined : Icons.person_outline,
          s.isGroup ? '查看群卡片' : '查看好友卡片',
          onTap: () => YzContactCardLauncher.openByUsername(
                context,
                controller: c,
                username: s.username,
                fallbackName: title,
              )),
      _YzMenuEntry(Icons.search_outlined, '查找聊天记录',
          onTap: () => YuzhanChatHistorySearch.show(
                context,
                controller: c,
                sessionId: s.username,
              )),
      _YzMenuEntry(Icons.archive_outlined, '存好这段聊天', onTap: () async {
        if (c.selectedSessionId != s.username) {
          await c.selectSession(s.username);
        }
        final ok = await c.saveCurrentSession();
        if (context.mounted) {
          yzToast(
              context,
              ok ? '这段聊天和原件已存好，微信里的不动' : '这次没能存好，可以稍后重试');
        }
      }),
      _YzMenuEntry(Icons.copy_outlined, '复制会话名称', onTap: () async {
        await Clipboard.setData(ClipboardData(text: title));
        if (context.mounted) yzToast(context, '已复制会话名称');
      }),
      _YzMenuEntry(Icons.delete_outline, '删除会话',
          danger: true,
          onTap: () => _confirmDeleteSession(context, c, s.username, title)),
    ];
    final screen = MediaQuery.of(context).size;
    const menuW = 186.0;
    const itemH = 36.0;
    final menuH = items.length * itemH + 58;
    final left = globalPos.dx + menuW > screen.width - 8
        ? (globalPos.dx - menuW).clamp(8.0, screen.width - menuW - 8)
        : globalPos.dx.clamp(8.0, screen.width - menuW - 8);
    final top = globalPos.dy + menuH > screen.height - 8
        ? (globalPos.dy - menuH).clamp(8.0, screen.height - menuH - 8)
        : globalPos.dy.clamp(8.0, screen.height - menuH - 8);
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => _YzSessionMenu(
          left: left,
          top: top,
          width: menuW,
          title: title,
          subtitle: s.isGroup
              ? '微信群 · ${c.groups[s.username]?.memberCount ?? 0} 位成员'
              : '单聊会话',
          items: items,
        ),
      ),
    );
  }

  Future<void> _confirmDeleteSession(
      BuildContext context, YuzhanController c, String username, String title) async {
    final p = context.yz;
    final ok = await yzShowDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: p.bg2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.radiusMd)),
        title: Text('删除「$title」？',
            style: TextStyle(fontSize: 14, color: p.fg0)),
        content: Text(
          '只会从语栈的会话列表中移除，随时可在「设置 → 恢复已隐藏会话」找回；'
          '微信里的聊天记录只读，不会被改动或删除。',
          style: TextStyle(fontSize: 12, color: p.fg1, height: 1.6),
        ),
        actions: [
          YzButton('先不删',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.of(d).pop(false)),
          YzButton('删除会话',
              variant: YzButtonVariant.destructive,
              onPressed: () => Navigator.of(d).pop(true)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await c.deleteSession(username);
    if (context.mounted) yzToast(context, '已从语栈移除「$title」，微信原件不变');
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
    final avatarUsername = mine ? (m.myWxid ?? '') : (m.senderUsername ?? '');
    void openSenderCard() => YzContactCardLauncher.openByUsername(
          context,
          controller: c,
          username: avatarUsername,
          fallbackName: sender,
        );
    final avatar = YzAvatar(
      bytes: c.avatarBytesFor(avatarUsername),
      imageUrl: c.avatarUrlFor(avatarUsername),
      name: sender,
      size: 34,
      onTap: openSenderCard,
      tooltip: '查看好友卡片',
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine) ...[
            avatar,
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment:
                  mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                if (!mine && isGroup)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: InkWell(
                      onTap: openSenderCard,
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
                  onSelect: (msg) => setState(() {
                    _selected = msg;
                    _showInspector = true;
                  }),
                  onPreview: (msg) => _preview(context, c, msg),
                  onEnsureImage: () => _ensureImageResolved(c, m, key),
                ),
              ],
            ),
          ),
          if (mine) ...[
            const SizedBox(width: 10),
            avatar,
          ],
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
    void openSenderCard() => YzContactCardLauncher.openByUsername(
          context,
          controller: c,
          username: item.senderKey,
          fallbackName: item.sender,
        );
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
              _kv(context, '发送人', item.sender,
                  leading: YzAvatar(
                    bytes: c.avatarBytesFor(item.senderKey),
                    imageUrl: c.avatarUrlFor(item.senderKey),
                    name: item.sender,
                    size: 22,
                    radius: 4,
                    onTap: openSenderCard,
                  ),
                  onTap: openSenderCard),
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

  Widget _kv(BuildContext context, String k, String v,
      {VoidCallback? onTap, Widget? leading}) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
              width: 48,
              child: Text(k, style: TextStyle(fontSize: 11, color: p.fg2))),
          if (leading != null) ...[
            leading,
            const SizedBox(width: 6),
          ],
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(4),
              child: Text(v,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11,
                      color: onTap != null ? p.brandFunc : p.fg0,
                      decoration: onTap != null
                          ? TextDecoration.underline
                          : null)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _preview(
      BuildContext context, YuzhanController c, Message m) async {
    final key = _messageKey(c, m);
    final items = <YzLibraryItem>[];
    var start = 0;
    for (final msg in c.messages) {
      if (!_isPreviewable(msg)) continue;
      final mk = _messageKey(c, msg);
      if (mk == key) start = items.length;
      items.add(_libraryItem(c, msg, mk));
    }
    final ok = await YzStandalonePreviewLauncher.openItems(
      c,
      items: items,
      startIndex: start,
    );
    if (!ok && context.mounted) {
      yzToast(context, '独立预览窗口启动失败，可稍后重试');
    }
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
      contactKey: m.isSend == 1
          ? (m.myWxid ?? '')
          : (m.senderUsername ?? ''),
      senderUsername: m.isSend == 1
          ? (m.myWxid ?? '')
          : (m.senderUsername ?? ''),
      session: c.sessionTitle,
      sessionId: c.selectedSessionId,
      time: '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
      message: m,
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
        topLeft: Radius.circular(12 + extra),
        topRight: Radius.circular(12 + extra),
        bottomLeft: Radius.circular((widget.mine ? 12 : 4) + extra),
        bottomRight: Radius.circular((widget.mine ? 4 : 12) + extra),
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
      constraints: const BoxConstraints(maxWidth: 440),
      padding: isImage
          ? const EdgeInsets.all(4)
          : const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: widget.mine ? p.mineBubble : p.bg2,
        borderRadius: _radius(-1),
        border: Border.all(
          color: widget.selected
              ? edge.withValues(alpha: .55)
              : activeEdge
                  ? edge
                  : widget.mine
                      ? Colors.transparent
                      : p.line,
          width: 1,
        ),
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
    // 选中 / 悬停 / 高亮只改变颜色，恒定预留外框尺寸，避免撑开下方内容
    final bubble = Container(
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        color: showRing ? p.brand10 : Colors.transparent,
        border: Border.all(
          color: showRing
              ? p.brandSafe
              : widget.selected
                  ? edge
                  : Colors.transparent,
          width: 1,
        ),
        borderRadius: radius,
      ),
      child: inner,
    );

    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        focusNode: _focus,
        borderRadius: radius,
        onHover: (v) => setState(() => _hovering = v),
        onTapDown: (_) => setState(() => _pointerDown = true),
        onTapUp: (_) => setState(() => _pointerDown = false),
        onTapCancel: () => setState(() => _pointerDown = false),
        onTap: () {
          widget.onSelect(m);
          if (hasMedia) widget.onPreview(m);
        },
        child: bubble,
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
          saved ? '已存好' : '未存好',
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
          c.isSaved(widget.messageKey) ? '已存好' : '未存好',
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

class _YzMenuEntry {
  const _YzMenuEntry(this.icon, this.label,
      {required this.onTap, this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
}

/// 会话列表右键菜单（shadcn 风格悬浮卡片 + 点击外部关闭）
class _YzSessionMenu extends StatelessWidget {
  const _YzSessionMenu({
    required this.left,
    required this.top,
    required this.width,
    required this.title,
    required this.subtitle,
    required this.items,
  });

  final double left;
  final double top;
  final double width;
  final String title;
  final String subtitle;
  final List<_YzMenuEntry> items;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => Navigator.of(context).pop(),
      onSecondaryTapDown: (_) => Navigator.of(context).pop(),
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: width,
            child: YzCard(
              color: p.bg2,
              radius: p.radiusSm,
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.fg0)),
                        const SizedBox(height: 2),
                        Text(subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, color: p.fg2)),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: p.line),
                  for (final e in items)
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          Navigator.of(context).pop();
                          e.onTap();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 9),
                          child: Row(
                            children: [
                              Icon(e.icon,
                                  size: 15,
                                  color: e.danger ? p.destructive : p.fg1),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(e.label,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            e.danger ? p.destructive : p.fg0)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
