// 语栈工作台外壳：固定顶栏 + 可收起左导航（无底栏），核心区按模块自适应
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/message.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../widgets/yz_avatar.dart';
import 'chat_page.dart';
import 'contacts_page.dart';
import 'library_page.dart';
import 'todo_page.dart';
import 'analytics_page.dart';
import 'export_page.dart';
import 'settings_page.dart';
import 'about_page.dart';
import 'setup_wizard_page.dart';

const _kNavMain = <YzModule>[
  YzModule.chat,
  YzModule.contacts,
  YzModule.library,
  YzModule.todo,
  YzModule.analytics,
  YzModule.exportLog,
];

const _kNavBottom = <YzModule>[
  YzModule.about,
];

const _kNicknamePrefKey = 'yuzhan_display_nickname';

class YuzhanShell extends StatefulWidget {
  const YuzhanShell({super.key});

  @override
  State<YuzhanShell> createState() => _YuzhanShellState();
}

class _YuzhanShellState extends State<YuzhanShell> {
  YuzhanController get _controller => context.read<YuzhanController>();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final LayerLink _searchLink = LayerLink();

  bool _searchOpen = false;
  bool _scopeMenuOpen = false;
  bool _composing = false;
  String _customNickname = '';
  String _realNickname = '';
  String _lastModule = '';

  /// 显示昵称优先用户自定义，默认使用微信真实昵称
  String _effectiveNickname(YuzhanController c) {
    if (_customNickname.isNotEmpty) return _customNickname;
    if (c.selfNickname.isNotEmpty) return c.selfNickname;
    return _realNickname.isNotEmpty ? _realNickname : '我的微信';
  }

  @override
  void initState() {
    super.initState();
    _loadNickname();
    _checkFirstRunSetup();
  }

  /// 全新安装首次进入软件：自动弹出内置初始化向导，由用户自己完成绑定
  Future<void> _checkFirstRunSetup() async {
    try {
      final configured = await _controller.appState.configService.isConfigured();
      if (configured || !mounted) return;
      await YzSetupWizard.show(context, controller: _controller, allowSkip: true);
    } catch (_) {}
  }

  Future<void> _openSetupWizard(BuildContext context, YuzhanController c) async {
    final ok = await YzSetupWizard.show(context, controller: c, allowSkip: true);
    if (ok == true && mounted) {
      yzToast(context, '已连接本机微信记录，正在加载好友与聊天内容');
    }
  }

  Future<void> _loadNickname() async {
    String saved = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      saved = prefs.getString(_kNicknamePrefKey)?.trim() ?? '';
    } catch (_) {}
    var real = _controller.selfNickname;
    if (real.isEmpty) {
      try {
        final db = _controller.appState.databaseService;
        if (db.isConnected) {
          final profile = await db.getSelfProfile();
          real = profile.nickname;
          if (profile.nickname.isNotEmpty) {
            _controller.selfNickname = profile.nickname;
          }
          if (profile.avatarUrl.isNotEmpty && _controller.selfAvatarUrl.isEmpty) {
            _controller.selfAvatarUrl = profile.avatarUrl;
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _customNickname = saved;
      _realNickname = real;
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _commitQuery(String text) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _searchOpen = true;
        _controller.setGlobalQuery(text, composing: false);
      });
    });
  }

  void _openSearch() {
    if (!_searchOpen) setState(() => _searchOpen = true);
  }

  void _closeSearch() {
    if (!mounted) return;
    setState(() {
      _searchOpen = false;
      _scopeMenuOpen = false;
    });
    _searchFocus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<YuzhanController>.value(
      value: _controller,
      child: Consumer<YuzhanController>(
        builder: (context, c, _) {
          return Theme(
            data: yuzhanTheme(c.brightness),
            child: Builder(
              builder: (context) {
                final p = context.yz;
                return CallbackShortcuts(
                  bindings: <ShortcutActivator, VoidCallback>{
                    const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
                      _openSearch();
                      _searchFocus.requestFocus();
                    },
                    const SingleActivator(LogicalKeyboardKey.escape): _closeSearch,
                  },
                  child: Focus(
                    autofocus: true,
                    child: Scaffold(
                      backgroundColor: p.canvas,
                      body: Stack(
                        children: [
                          Row(
                            children: [
                              _sidebar(context, c),
                              Expanded(
                                child: Column(
                                  children: [
                                    _headerBar(context, c),
                                    if (!c.connected) _connectionBanner(context, c),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                        child: _moduleFrame(context, c),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (_searchOpen) ...[
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: _closeSearch,
                              ),
                            ),
                            Positioned.fill(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(0, 64, 0, 0),
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: CompositedTransformFollower(
                                    link: _searchLink,
                                    showWhenUnlinked: false,
                                    targetAnchor: Alignment.bottomLeft,
                                    followerAnchor: Alignment.topLeft,
                                    offset: const Offset(0, 6),
                                    child: SizedBox(
                                      width: 400,
                                      child: _searchDropdown(context, c),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _connectionBanner(BuildContext context, YuzhanController c) {
    final p = context.yz;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: p.brand10,
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 15, color: p.brandFunc),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '还没连上本机微信记录，点右侧按钮打开初始化向导完成定位与解密。',
              style: TextStyle(fontSize: 11, color: p.fg1),
            ),
          ),
          YzButton('打开向导',
              variant: YzButtonVariant.outline,
              size: YzButtonSize.sm,
              onPressed: () => _openSetupWizard(context, c)),
        ],
      ),
    );
  }

  Widget _moduleFrame(BuildContext context, YuzhanController c) {
    final p = context.yz;
    if (c.connected && c.module == YzModule.chat) {
      return _moduleView(context, c);
    }
    return YzCard(
      radius: p.radiusMd,
      color: p.bg1,
      clipBehavior: Clip.antiAlias,
      child: _moduleView(context, c),
    );
  }

  Widget _headerBar(BuildContext context, YuzhanController c) {
    final p = context.yz;
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Text('语栈工作台',
                style: TextStyle(fontSize: 13, color: p.fg1)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.chevron_right, size: 15, color: p.fg2),
            ),
            Text(c.module.label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.fg0)),
            if (c.module == YzModule.chat && c.sessions.isNotEmpty) ...[
              const SizedBox(width: 8),
              YzBadge('${c.sessions.length} 个会话', variant: YzBadgeVariant.outline),
            ],
            const Spacer(),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: SizedBox(
                  width: double.infinity,
                  height: 36,
                  child: CompositedTransformTarget(
                    link: _searchLink,
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      onTap: _openSearch,
                      onSubmitted: (q) {
                        if (_composing) return;
                        _controller.setGlobalQuery(q, composing: false);
                        if (q.trim().isNotEmpty) _closeSearch();
                      },
                      inputFormatters: [
                        _YzCompositionGuard(
                          onComposingChanged: (v) => _composing = v,
                          onCommitted: _commitQuery,
                        ),
                      ],
                      style: TextStyle(fontSize: 12, color: p.fg0),
                      decoration: yzInputDecoration(
                        p,
                        hintText: '搜索消息、文件和好友…',
                        prefixIcon: Icon(Icons.search, size: 16, color: p.fg1),
                        suffixIcon: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _searchController,
                          builder: (_, val, _) {
                            if (val.text.isNotEmpty) {
                              return Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: GestureDetector(
                                    onTap: () {
                                      _searchController.clear();
                                      _commitQuery('');
                                      _searchFocus.requestFocus();
                                    },
                                    child: Icon(Icons.close,
                                        size: 14, color: p.fg1),
                                  ),
                                ),
                              );
                            }
                            return Align(
                              alignment: Alignment.centerRight,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: p.bg3,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: p.line),
                                  ),
                                  child: Text('Ctrl K',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: p.fg1,
                                          height: 1.1)),
                                ),
                              ),
                            );
                          },
                        ),
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 0),
                      ).copyWith(
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 32, maxWidth: 32),
                        suffixIconConstraints:
                            const BoxConstraints(minWidth: 48, maxWidth: 56),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            YzIconButton(
              tooltip: c.brightness == Brightness.light ? '切换深色' : '切换浅色',
              onPressed: c.toggleTheme,
              icon: c.brightness == Brightness.light
                  ? Icons.dark_mode_outlined
                  : Icons.light_mode_outlined,
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }

  Widget _searchDropdown(BuildContext context, YuzhanController c) {
    final p = context.yz;
    final scopes = <YzSearchScope>[
      YzSearchScope.all,
      if (c.module == YzModule.chat) YzSearchScope.currentSession,
      YzSearchScope.sessions,
      YzSearchScope.contacts,
      YzSearchScope.library,
    ];
    final scope = scopes.contains(c.globalScope) ? c.globalScope : YzSearchScope.all;
    final query = c.globalQuery.trim();
    final results = query.isEmpty
        ? const <YzGlobalSearchResult>[]
        : c.globalResults();
    final listMaxH = 440.0 -
        44 -
        (_scopeMenuOpen ? 40.0 * scopes.length : 0) -
        1;

    return Material(
      color: p.bg2,
      borderRadius: BorderRadius.circular(p.radiusMd),
      child: Container(
        width: 400,
        constraints: const BoxConstraints(maxHeight: 440),
        decoration: BoxDecoration(
          color: p.bg2,
          borderRadius: BorderRadius.circular(p.radiusMd),
          border: Border.all(color: p.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 44,
              child: InkWell(
                onTap: () =>
                    setState(() => _scopeMenuOpen = !_scopeMenuOpen),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                  children: [
                    Text(
                      '搜索范围',
                      style: TextStyle(fontSize: 12, color: p.fg1),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _scopeLabel(scope),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.brandFunc,
                      ),
                    ),
                    const Spacer(),
                    if (c.globalSearching)
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5, color: p.brandFunc,
                        ),
                      ),
                    Icon(
                      _scopeMenuOpen
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 18,
                      color: p.fg1,
                    ),
                  ],
                  ),
                ),
              ),
            ),
            if (_scopeMenuOpen)
              for (final s in scopes)
                SizedBox(
                  height: 40,
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        c.globalScope = s;
                        _scopeMenuOpen = false;
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _scopeLabel(s),
                            style: TextStyle(
                              fontSize: 12,
                              color: s == scope ? p.brandFunc : p.fg0,
                              fontWeight:
                                  s == scope ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                        ),
                        if (s == scope)
                          Icon(Icons.check, size: 16, color: p.brandFunc),
                      ],
                      ),
                    ),
                  ),
                ),
            Divider(height: 1, color: p.line),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listMaxH),
              child: SingleChildScrollView(
                child: query.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 18),
                        child: Text(
                          '输入关键词，搜聊天、文件、好友…',
                          style: TextStyle(fontSize: 12, color: p.fg2),
                        ),
                      )
                    : results.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 18),
                            child: Text(
                              '没找到相关内容，换个词试试',
                              style: TextStyle(fontSize: 12, color: p.fg2),
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final r in results.take(30))
                                SizedBox(
                                  height: 48,
                                  child: InkWell(
                                    onTap: () => _openResult(c, r),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14),
                                      child: Row(
                                      children: [
                                        Icon(
                                          _scopeIcon(r.scope),
                                          size: 17,
                                          color: p.fg1,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                r.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 12, color: p.fg0),
                                              ),
                                              if (r.subtitle.isNotEmpty) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  r.subtitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      color: p.fg1),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          _scopeLabel(r.scope),
                                          style: TextStyle(
                                              fontSize: 10, color: p.fg2),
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
      ),
    );
  }

  String _scopeLabel(YzSearchScope s) {
    switch (s) {
      case YzSearchScope.all:
        return '全部';
      case YzSearchScope.currentSession:
        return '当前会话';
      case YzSearchScope.sessions:
        return '会话';
      case YzSearchScope.contacts:
        return '联系人';
      case YzSearchScope.library:
        return '资料库';
    }
  }

  IconData _scopeIcon(YzSearchScope s) {
    switch (s) {
      case YzSearchScope.currentSession:
      case YzSearchScope.sessions:
        return Icons.chat_bubble_outline;
      case YzSearchScope.contacts:
        return Icons.person_outline;
      case YzSearchScope.library:
        return Icons.folder_open_outlined;
      case YzSearchScope.all:
        return Icons.search;
    }
  }

  Future<void> _openResult(
      YuzhanController c, YzGlobalSearchResult r) async {
    _closeSearch();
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
        if (r.messageId != null) {
          final parsed = _parseMessageKey(r.messageId!);
          final seen = <String>{};
          final candidates = <String>[
            if (sessionId != null && sessionId.isNotEmpty) sessionId,
            if (parsed != null && parsed.sessionId.isNotEmpty) parsed.sessionId,
            if (c.selectedSessionId.isNotEmpty) c.selectedSessionId,
          ];
          for (final sid in candidates) {
            if (!seen.add(sid)) continue;
            final target = await _findMessage(c, sid, r.messageId!);
            if (target != null) {
              await c.locateMessage(target, sid);
              return;
            }
          }
          // 全库检索结果可能不带会话归属，按最近会话做有界只读回溯定位
          if (parsed != null) {
            for (final s in c.sessions.take(12)) {
              if (!seen.add(s.username)) continue;
              final target = await _findMessage(c, s.username, r.messageId!);
              if (target != null) {
                await c.locateMessage(target, s.username);
                return;
              }
            }
          }
          if (sessionId != null && sessionId.isNotEmpty) {
            await c.selectSession(sessionId);
          }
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

  ({String sessionId, int localId, int createTime})? _parseMessageKey(
      String key) {
    final parts = key.split('_');
    if (parts.length < 3 || parts.first != 'msg') return null;
    final localId = int.tryParse(parts[parts.length - 2]);
    final createTime = int.tryParse(parts.last);
    if (localId == null || createTime == null) return null;
    final sid = parts.length >= 4
        ? parts.sublist(1, parts.length - 2).join('_')
        : '';
    return (sessionId: sid, localId: localId, createTime: createTime);
  }

  Future<Message?> _findMessage(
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
          'msg_${m.localId}_${m.createTime}',
          'msg_${sessionId}_${m.localId}_${m.createTime}',
          '${sessionId}_${m.localId}_${m.createTime}',
          '${sessionId}_${m.localId}',
        };
        if (keys.contains(messageId)) return m;
      }
    } catch (_) {}
    return null;
  }

  Widget _sidebar(BuildContext context, YuzhanController c) {
    final p = context.yz;
    final collapsed = c.navCollapsed;
    final me = c.appState.databaseService.currentAccountWxid;
    final effectiveNick = _effectiveNickname(c);
    return Container(
      width: collapsed ? 68.0 : 224.0,
      decoration: BoxDecoration(
        color: p.sidebar,
        border: Border(right: BorderSide(color: p.line)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 64,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: collapsed ? 17 : 14),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset('assets/yz_logo.png',
                        width: 32, height: 32, fit: BoxFit.cover),
                  ),
                  if (!collapsed) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('语栈·Trace',
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                  color: p.fg0)),
                          Text('本地微信资料库',
                              style: TextStyle(fontSize: 11, color: p.fg2)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _navGroupLabel(context, '消息与整理', collapsed),
                  for (final m in _kNavMain.take(4))
                    _navItem(context, c, m),
                  const SizedBox(height: 14),
                  _navGroupLabel(context, '分析与导出', collapsed),
                  for (final m in _kNavMain.skip(4))
                    _navItem(context, c, m),
                  const SizedBox(height: 14),
                  _navGroupLabel(context, '系统', collapsed),
                  for (final m in _kNavBottom)
                    _navItem(context, c, m),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
                collapsed ? 10 : 12, 4, collapsed ? 10 : 12, 10),
            child: Column(
              children: [
                Tooltip(
                  message: '打开设置',
                  child: Material(
                    color: collapsed ? Colors.transparent : p.bg2,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => c.setModule(YzModule.settings),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: collapsed ? 0 : 10, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: collapsed
                              ? null
                              : Border.all(color: p.line),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            YzAvatar(
                              bytes: c.avatarBytesFor(me),
                              imageUrl: c.selfAvatarUrl.isNotEmpty
                                  ? c.selfAvatarUrl
                                  : c.avatarUrlFor(me),
                              name: effectiveNick,
                              size: 28,
                              radius: 14,
                            ),
                            if (!collapsed) ...[
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      effectiveNick,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: p.fg0),
                                    ),
                                    Row(
                                      children: [
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: p.brand,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text('本地只读已连接',
                                            style: TextStyle(
                                                fontSize: 10, color: p.fg1)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded,
                                  size: 16, color: p.fg2),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                _YzNavItem(
                  controller: c,
                  module: null,
                  icon: collapsed
                      ? Icons.keyboard_double_arrow_right
                      : Icons.keyboard_double_arrow_left,
                  label: collapsed ? '展开侧边栏' : '收起侧边栏',
                  onTap: c.toggleNav,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navGroupLabel(BuildContext context, String text, bool collapsed) {
    final p = context.yz;
    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Divider(
            indent: 16, endIndent: 16, height: 1, color: p.line),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 12, 6),
      child: Text(
        text,
        style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: p.fg2,
            letterSpacing: 0.3),
      ),
    );
  }

  Widget _navItem(
    BuildContext context,
    YuzhanController c,
    YzModule? m, {
    IconData? icon,
    String? label,
    VoidCallback? onTap,
  }) {
    return _YzNavItem(
      controller: c,
      module: m,
      icon: icon,
      label: label,
      onTap: onTap,
    );
  }

  Widget _moduleView(BuildContext context, YuzhanController c) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 设置页改完显示昵称后，切回其他模块时同步顶栏头像 tooltip
      if (_lastModule != c.module.toString()) {
        _lastModule = c.module.toString();
        _loadNickname();
      }
      if (c.globalScope == YzSearchScope.currentSession &&
          c.module != YzModule.chat) {
        c.globalScope = YzSearchScope.all;
      }
    });
    if (c.notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        yzToast(context, c.notice!);
        c.clearNotice();
      });
    }
    if (!c.connected && c.module != YzModule.settings && c.module != YzModule.about) {
      return _setupHint(context, c);
    }
    switch (c.module) {
      case YzModule.chat:
        return const YzChatPage();
      case YzModule.contacts:
        return const YzContactsPage();
      case YzModule.library:
        return const YzLibraryPage();
      case YzModule.todo:
        return const YzTodoPage();
      case YzModule.analytics:
        return const YzAnalyticsPage();
      case YzModule.exportLog:
        return const YzExportPage();
      case YzModule.settings:
        return const YzSettingsPage();
      case YzModule.about:
        return const YzAboutPage();
    }
  }

  Widget _setupHint(BuildContext context, YuzhanController c) {
    final p = context.yz;
    return Center(
      child: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_open_outlined, size: 52, color: p.fg2),
            const SizedBox(height: 14),
            const Text('先把本机微信记录接进来',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(
              '跟着初始化向导选好微信文件位置、账号和密钥，语栈就能在本机把聊天、图片和文件整理出来。\n只看，不会改动你的微信记录。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.fg1, height: 1.7),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                YzButton('打开初始化向导',
                    icon: Icons.manage_accounts_outlined,
                    onPressed: () => _openSetupWizard(context, c)),
                const SizedBox(width: 10),
                YzButton('直接连接记录',
                    variant: YzButtonVariant.outline,
                    onPressed: c.busy ? null : c.connect),
                const SizedBox(width: 10),
                YzButton('打开设置',
                    variant: YzButtonVariant.ghost,
                    onPressed: () => c.setModule(YzModule.settings)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 中文输入法组合期间不提交搜索，等候选词确认后再更新查询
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

/// shadcn 侧边栏导航项：胶囊圆角选中态，无左侧竖条
class _YzNavItem extends StatefulWidget {
  const _YzNavItem({
    required this.controller,
    required this.module,
    this.icon,
    this.label,
    this.onTap,
  });

  final YuzhanController controller;
  final YzModule? module;
  final IconData? icon;
  final String? label;
  final VoidCallback? onTap;

  @override
  State<_YzNavItem> createState() => _YzNavItemState();
}

class _YzNavItemState extends State<_YzNavItem> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = widget.controller;
    final m = widget.module;
    final active = m != null && c.module == m;
    final candidateCount = m == YzModule.todo
        ? c.todos.where((t) => t.status == YzTodoStatus.candidate).length
        : 0;
    final iconColor = active
        ? p.brandFunc
        : _hovering
            ? p.fg0
            : p.fg1;
    final textColor = active
        ? p.brandFunc
        : _hovering
            ? p.fg0
            : p.fg1;
    final bg = active
        ? p.brand10
        : _hovering
            ? p.navHover
            : Colors.transparent;

    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: c.navCollapsed ? 12 : 10, vertical: 2),
      child: Tooltip(
        message: c.navCollapsed
            ? (widget.label ?? m!.label)
            : (candidateCount > 0 ? '待审核 $candidateCount 条' : ''),
        child: SizedBox(
          height: 36,
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(p.radiusSm),
            child: InkWell(
              borderRadius: BorderRadius.circular(p.radiusSm),
              onHover: (v) => setState(() => _hovering = v),
              onTap: widget.onTap ?? () => c.setModule(m!),
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: c.navCollapsed ? 0 : 10),
                child: Row(
                  mainAxisAlignment: c.navCollapsed
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(widget.icon ?? m!.icon, size: 18, color: iconColor),
                        if (c.navCollapsed && candidateCount > 0)
                          Positioned(
                            right: -5,
                            top: -5,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: p.orange,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (!c.navCollapsed) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.label ?? m!.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                active ? FontWeight.w600 : FontWeight.w400,
                            color: textColor,
                          ),
                        ),
                      ),
                      if (candidateCount > 0)
                        YzBadge('$candidateCount',
                            variant: YzBadgeVariant.orange),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
