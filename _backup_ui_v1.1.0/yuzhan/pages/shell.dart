// 语栈工作台外壳：固定顶栏 + 可收起左导航（无底栏），核心区按模块自适应
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/frontend_copy.dart';
import '../../models/message.dart';
import '../../providers/app_state.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import 'chat_page.dart';
import 'contacts_page.dart';
import 'library_page.dart';
import 'todo_page.dart';
import 'analytics_page.dart';
import 'export_page.dart';
import 'settings_page.dart';
import 'about_page.dart';

const _kNavMain = <YzModule>[
  YzModule.chat,
  YzModule.contacts,
  YzModule.library,
  YzModule.todo,
  YzModule.analytics,
  YzModule.exportLog,
];

const _kNavBottom = <YzModule>[
  YzModule.settings,
  YzModule.about,
];

const _kNicknamePrefKey = 'yuzhan_display_nickname';

class YuzhanShell extends StatefulWidget {
  const YuzhanShell({super.key});

  @override
  State<YuzhanShell> createState() => _YuzhanShellState();
}

class _YuzhanShellState extends State<YuzhanShell> {
  late final YuzhanController _controller;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  bool _searchOpen = false;
  bool _scopeMenuOpen = false;
  bool _composing = false;
  String _displayNickname = '我的微信';
  String _lastModule = '';

  @override
  void initState() {
    super.initState();
    _controller = YuzhanController(context.read<AppState>());
    _controller.initialize();
    _loadNickname();
  }

  Future<void> _loadNickname() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kNicknamePrefKey)?.trim() ?? '';
      if (saved.isNotEmpty && mounted) {
        setState(() => _displayNickname = saved);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _controller.dispose();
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
          final p = context.yz;
          return Theme(
            data: yuzhanTheme(c.brightness),
            child: Builder(
              builder: (context) => Scaffold(
                body: Stack(
                  children: [
                    Column(
                      children: [
                        _topBar(context, c),
                        Divider(height: 1, color: p.line),
                        Expanded(
                          child: Row(
                            children: [
                              _navRail(context, c),
                              VerticalDivider(width: 1, color: p.line),
                              Expanded(child: _moduleView(context, c)),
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
                      Positioned(
                        top: 48,
                        left: (c.navCollapsed ? 64.0 : 208.0) + 16,
                        width: 440,
                        child: _searchDropdown(context, c),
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
  }

  Widget _topBar(BuildContext context, YuzhanController c) {
    final p = context.yz;
    final navWidth = c.navCollapsed ? 64.0 : 208.0;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: navWidth,
            height: 48,
            color: p.nav,
            alignment:
                c.navCollapsed ? Alignment.center : Alignment.centerLeft,
            padding:
                c.navCollapsed ? EdgeInsets.zero : const EdgeInsets.only(left: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: p.brandSafe,
                    borderRadius: BorderRadius.circular(p.radiusXs),
                  ),
                  alignment: Alignment.center,
                  child: Icon(Icons.chat_bubble, size: 14, color: p.onPrimary),
                ),
                if (!c.navCollapsed) ...[
                  const SizedBox(width: 8),
                  const Text(
                    '语栈 Trace',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 320,
            height: 32,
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
                hintText: '一次搜消息、文件和好友…',
                prefixIcon: const Icon(Icons.search, size: 16),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(Icons.close, size: 14, color: p.fg2),
                        tooltip: '清空',
                        onPressed: () {
                          _searchController.clear();
                          _commitQuery('');
                          _searchFocus.requestFocus();
                        },
                      ),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
              ).copyWith(
                prefixIconConstraints:
                    const BoxConstraints(minWidth: 30, maxWidth: 30),
              ),
            ),
          ),
          const Spacer(),
          const SizedBox(width: 12),
          YzIconButton(
            tooltip: c.brightness == Brightness.light ? '深色' : '浅色',
            onPressed: c.toggleTheme,
            icon: c.brightness == Brightness.light
                ? Icons.dark_mode_outlined
                : Icons.light_mode_outlined,
          ),
          const SizedBox(width: 4),
          YzIconButton(
            tooltip: '筛选',
            onPressed: () {
              setState(() {
                _searchOpen = true;
                _scopeMenuOpen = !_scopeMenuOpen;
              });
              _searchFocus.requestFocus();
            },
            icon: Icons.tune_outlined,
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: _displayNickname,
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(p.radiusSm),
              child: InkWell(
                borderRadius: BorderRadius.circular(p.radiusSm),
                onTap: () => _editNickname(context),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: p.brandSafe,
                      borderRadius: BorderRadius.circular(p.radiusXs),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.person, size: 17, color: p.onPrimary),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
        ],
      ),
    );
  }

  Future<void> _editNickname(BuildContext context) async {
    final p = context.yz;
    final controller = TextEditingController(text: _displayNickname);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: p.bg2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radiusMd),
        ),
        title: Text(
          '改一下显示昵称',
          style: TextStyle(fontSize: 15, color: p.fg0, fontWeight: FontWeight.w600),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 20,
              style: TextStyle(fontSize: 13, color: p.fg0),
              decoration: InputDecoration(
                hintText: '顶栏显示的名字',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(p.radiusSm),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '只在这台电脑上显示，不会改动你的微信资料。',
              style: TextStyle(fontSize: 11, color: p.fg1),
            ),
          ],
        ),
        actions: [
          YzButton('取消',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.of(dialogContext).pop(false)),
          YzButton('保存',
              onPressed: () => Navigator.of(dialogContext).pop(true)),
        ],
      ),
    );
    final name = controller.text.trim();
    controller.dispose();
    if (saved != true || name.isEmpty || !mounted) return;
    setState(() => _displayNickname = name);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kNicknamePrefKey, name);
    } catch (_) {}
    if (mounted && context.mounted) {
      yzToast(context, '昵称已改好，只在这台电脑上显示');
    }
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
        width: 440,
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

  Widget _navRail(BuildContext context, YuzhanController c) {
    final p = context.yz;
    final width = c.navCollapsed ? 64.0 : 208.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: width,
      color: p.nav,
      child: Column(
        children: [
          const SizedBox(height: 8),
          for (final m in _kNavMain)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: _navItem(context, c, m),
            ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Divider(
                height: 1, color: p.navFg.withValues(alpha: 0.12)),
          ),
          for (final m in _kNavBottom)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: _navItem(context, c, m),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: _navItem(
              context,
              c,
              null,
              icon: c.navCollapsed
                  ? Icons.chevron_right
                  : Icons.chevron_left,
              label: c.navCollapsed ? '展开导航' : '收起导航',
              onTap: c.toggleNav,
            ),
          ),
        ],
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
              '在「设置」里选好本机微信记录，语栈就能把聊天、图片和文件整理出来。\n只看，不会改动你的微信记录。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.fg1, height: 1.7),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                YzButton(c.busy ? '正在连接…' : '连接记录',
                    onPressed: c.busy ? null : c.connect),
                const SizedBox(width: 10),
                YzButton('打开设置',
                    variant: YzButtonVariant.outline,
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

/// 左导航项：未选中灰、hover 白字白图标、选中绿图标 + 白字 600 + 2px 绿竖条 + 选中底色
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
        ? c.todos
            .where((t) => t.status == YzTodoStatus.candidate)
            .length
        : 0;
    final iconColor = active
        ? p.navIconActive
        : _hovering
            ? p.fg0
            : p.navFg;
    final textColor = active || _hovering ? p.fg0 : p.navFg;
    final bg = active
        ? p.navHover
        : _hovering
            ? p.navHover
            : Colors.transparent;

    return Tooltip(
      message: widget.label ?? m!.label,
      child: SizedBox(
        height: 46,
        child: Stack(
          children: [
            Material(
              color: bg,
              borderRadius: BorderRadius.circular(p.radiusSm),
              child: InkWell(
                borderRadius: BorderRadius.circular(p.radiusSm),
                onHover: (v) => setState(() => _hovering = v),
                onTap: widget.onTap ?? (() => c.setModule(m!)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            widget.icon ?? m!.icon,
                            size: 19,
                            color: iconColor,
                          ),
                          if (c.navCollapsed && candidateCount > 0)
                            Positioned(
                              right: -12,
                              top: -8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 3, vertical: 1),
                                decoration: BoxDecoration(
                                  color: p.orange.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '${candidateCount > 99 ? '99+' : candidateCount}条',
                                  style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w600,
                                      color: p.orange),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (!c.navCollapsed) ...[
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            widget.label ?? m!.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: textColor,
                            ),
                          ),
                        ),
                        if (candidateCount > 0)
                          YzBadge(
                            FrontendCopy.candidateBadge(candidateCount),
                            variant: YzBadgeVariant.orange,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (active)
              Positioned(
                left: 0,
                top: 9,
                bottom: 9,
                width: 2,
                child: Container(
                  decoration: BoxDecoration(
                    color: p.navIconActive,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
