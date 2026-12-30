// 语栈工作台状态：只读聚合微信后端数据，本机管理数据写侧车
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../core/contact_archive_service.dart';
import '../core/core_services.dart';
import '../core/core_settings.dart';
import '../core/library_filter.dart';
import '../core/message_locator.dart';
import '../core/profile_catalog.dart';
import '../core/task_center.dart';
import '../core/workspace_backup.dart';
import '../models/chat_session.dart';
import '../models/contact_record.dart';
import '../models/message.dart';
import '../providers/app_state.dart';
import 'models.dart';
import 'services/workspace_db.dart';
import 'services/file_preview_service.dart';
import 'services/export_job_service.dart';

class YuzhanController extends ChangeNotifier {
  YuzhanController(this.appState) {
    db = WorkspaceDb(configService: appState.configService);
    previewService = FilePreviewService(appState, db);
    core = CoreServices(
      db: db,
      config: appState.configService,
      database: appState.databaseService,
      previewService: previewService,
    );
    exportJobs = ExportJobService(this);
    core.taskCenter.addListener((_) {
      unawaited(refreshCoreTasks());
      notifyListeners();
    });
  }

  final AppState appState;
  late final WorkspaceDb db;
  late final FilePreviewService previewService;
  late final CoreServices core;
  late final ExportJobService exportJobs;

  static const int chatPageSize = 50;

  String profileId = '';
  bool ready = false;
  bool busy = false;
  String? notice;

  YzModule module = YzModule.chat;
  bool navCollapsed = false;
  Brightness brightness = Brightness.light;

  List<ChatSession> sessions = [];
  String sessionFilter = '';
  String selectedSessionId = '';

  /// 当前会话已加载的消息（时间正序：旧 → 新）
  List<Message> messages = [];
  int totalMessages = 0;
  bool loadingOlder = false;
  List<DateTime> activeDates = [];

  Map<String, YzContactInfo> contacts = {};
  String contactQuery = '';
  String contactFilter = '全部';

  void setContactQuery(String q) {
    contactQuery = q;
    notifyListeners();
  }

  List<YzLibraryItem> libraryItems = [];
  YzLibraryTab libraryTab = YzLibraryTab.favorite;
  String libraryQuery = '';
  String libraryChip = '全部';
  String selectedLibraryId = '';
  bool libraryBatch = false;
  final Set<String> libraryChecked = {};

  // ---- M4 检索增强 / 保存搜索 / 集合 / 跨会话时间线 ----
  int? libraryStartAt;
  int? libraryEndAt;
  String librarySenderFilter = '';
  String librarySessionFilter = '';
  String libraryTagFilter = '';
  String activeCollectionId = '';
  bool libraryTimelineMode = false;
  List<YzSavedSearch> librarySavedSearches = [];
  List<YzUserCollection> libraryCollections = [];
  Map<String, List<String>> libraryCollectionItems = {};

  Future<void> loadLibraryMeta() async {
    if (profileId.isEmpty) return;
    final searches = await db.getSavedSearches(profileId);
    final cols = await db.getCollections(profileId);
    final items = await db.getAllCollectionItems(profileId);
    librarySavedSearches =
        searches.map(YzSavedSearch.fromRow).toList();
    libraryCollections = cols
        .map((r) => YzUserCollection.fromRow(
              r,
              itemKeys: items['${r['id']}'] ?? const [],
            ))
        .toList();
    libraryCollectionItems = items;
    notifyListeners();
  }

  /// 供资料库筛选组件触发界面刷新（不暴露受保护的 notifyListeners）
  void refreshLibraryUi() => notifyListeners();

  void clearLibraryFilters() {
    libraryStartAt = null;
    libraryEndAt = null;
    librarySenderFilter = '';
    librarySessionFilter = '';
    libraryTagFilter = '';
    activeCollectionId = '';
    libraryTimelineMode = false;
    libraryQuery = '';
    libraryChip = '全部';
    notifyListeners();
  }

  /// 顶栏唯一搜索（D3）：赋值自动触发全库检索
  String _globalQuery = '';
  String get globalQuery => _globalQuery;
  set globalQuery(String value) {
    if (_globalQuery == value) return;
    _globalQuery = value;
    unawaited(runGlobalSearch());
  }

  YzSearchScope _globalScope = YzSearchScope.all;
  YzSearchScope get globalScope => _globalScope;
  set globalScope(YzSearchScope value) {
    if (_globalScope == value) return;
    _globalScope = value;
    unawaited(runGlobalSearch());
  }

  bool globalSearching = false;
  List<YzGlobalSearchResult> _globalResults = [];
  int _globalSearchSeq = 0;

  List<YzTodoItem> todos = [];

  Map<String, Map<String, dynamic>> annotations = {};
  Map<String, String> savedFiles = {};
  final Set<String> _favoriteMessageKeys = {};
  final Set<String> _assetFavoriteKeys = {};
  final Set<String> _assetSavedKeys = {};
  List<Map<String, dynamic>> _favoriteMessages = [];

  bool get connected => appState.databaseService.isConnected;

  ChatSession? get selectedSession {
    for (final s in sessions) {
      if (s.username == selectedSessionId) return s;
    }
    return sessions.isEmpty ? null : sessions.first;
  }

  String get sessionTitle {
    final s = selectedSession;
    if (s == null) return '聊天';
    final c = contacts[s.username];
    return (c?.myRemark.isNotEmpty == true
            ? c!.myRemark
            : (c?.displayName ?? s.displaySummary))
        .toString();
  }

  String contactDisplayName(String username) {
    final c = contacts[username];
    if (c != null && c.myRemark.isNotEmpty) return c.myRemark;
    if (c != null && c.displayName.isNotEmpty) return c.displayName;
    return username;
  }

  bool isFavorite(String key) =>
      _favoriteMessageKeys.contains(key) ||
      _assetFavoriteKeys.contains(key) ||
      (annotations[key]?['favorite'] as int? ?? 0) == 1;

  bool isSaved(String key) =>
      _assetSavedKeys.contains(key) ||
      (annotations[key]?['saved'] as int? ?? 0) == 1 ||
      savedFiles.containsKey(key);

  Future<void> initialize() async {
    try {
      await db.open();
      await core.profileCatalog.migrateFromLegacy();
      profileId = await db.getProfileId();
      await _loadLocalData();
      await refreshCoreTasks();
      ready = true;
      if (connected) {
        await reloadAll();
      }
    } catch (e) {
      notice = '本机档案打开遇到问题：$e';
    }
    notifyListeners();
  }

  Future<void> _loadLocalData() async {
    annotations = await db.getAnnotations(profileId);
    savedFiles = await db.getSavedFiles(profileId);
    todos = await db.getTodos(profileId);
    await refreshFavoriteMessages();
    await refreshAssetFlags();
  }

  Future<void> refreshFavoriteMessages() async {
    try {
      _favoriteMessages = await db.getFavoriteMessages(profileId);
      _favoriteMessageKeys
        ..clear()
        ..addAll(_favoriteMessages.map((r) => r['message_key'] as String));
    } catch (_) {
      _favoriteMessages = [];
    }
  }

  Future<void> refreshAssetFlags() async {
    try {
      final assets = await db.getAssets(profileId);
      _assetFavoriteKeys
        ..clear()
        ..addAll(assets.entries
            .where((e) => (e.value['is_favorite'] as int? ?? 0) == 1)
            .map((e) => e.key));
      _assetSavedKeys
        ..clear()
        ..addAll(assets.entries
            .where((e) => (e.value['is_saved'] as int? ?? 0) == 1)
            .map((e) => e.key));
    } catch (_) {}
  }

  Future<void> reloadAll() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      await loadSessions();
      await loadContacts();
      await loadLibrary();
      await generateTodoCandidates();
    } catch (e) {
      notice = '整理记录时遇到问题：$e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> connect() async {
    busy = true;
    notifyListeners();
    try {
      await appState.reconnectDatabase();
      profileId = await db.getProfileId();
      await _loadLocalData();
      if (connected) await reloadAll();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void setModule(YzModule m) {
    module = m;
    notifyListeners();
    if (!connected) return;
    if (m == YzModule.contacts && contacts.isEmpty) {
      unawaited(loadContacts());
    }
    if (m == YzModule.library && libraryItems.isEmpty) {
      unawaited(loadLibrary());
    }
    if (m == YzModule.todo) {
      unawaited(() async {
        todos = await db.getTodos(profileId);
        notifyListeners();
      }());
    }
  }

  void toggleNav() {
    navCollapsed = !navCollapsed;
    notifyListeners();
  }

  void toggleTheme() {
    brightness =
        brightness == Brightness.light ? Brightness.dark : Brightness.light;
    notifyListeners();
  }

  void clearNotice() {
    notice = null;
    notifyListeners();
  }

  // ---------------- 会话与分页 ----------------
  Future<void> loadSessions() async {
    if (!connected) return;
    final list = await appState.databaseService.getSessions();
    sessions = [
      ...list.where((s) => !s.isHiddenSession),
    ]..sort((a, b) => b.sortTimestamp.compareTo(a.sortTimestamp));
    if (selectedSessionId.isEmpty && sessions.isNotEmpty) {
      selectedSessionId = sessions.first.username;
    }
    notifyListeners();
    if (selectedSessionId.isNotEmpty) {
      await selectSession(selectedSessionId);
    }
  }

  Future<void> selectSession(String id) async {
    selectedSessionId = id;
    messages = [];
    totalMessages = 0;
    activeDates = [];
    notifyListeners();
    if (!connected) return;
    try {
      totalMessages = await appState.databaseService.getMessageCount(id);
      activeDates = await appState.databaseService.getSessionActiveDates(id);
      await loadMessages(reset: true);
    } catch (e) {
      notice = '读取聊天记录失败：$e';
      notifyListeners();
    }
  }

  Future<void> loadMessages({bool reset = false}) async {
    if (!connected || selectedSessionId.isEmpty || loadingOlder) return;
    loadingOlder = true;
    notifyListeners();
    try {
      final fetched = await appState.databaseService.getMessages(
        selectedSessionId,
        limit: chatPageSize,
        offset: 0,
      );
      messages = fetched.reversed.toList(); // 后端 DESC → 界面正序
    } catch (e) {
      notice = '读取聊天记录失败：$e';
    } finally {
      loadingOlder = false;
      notifyListeners();
    }
  }

  Future<int> loadOlderMessages() async {
    if (!connected || selectedSessionId.isEmpty || loadingOlder) return 0;
    if (messages.length >= totalMessages) return 0;
    loadingOlder = true;
    notifyListeners();
    final before = messages.length;
    try {
      final fetched = await appState.databaseService.getMessages(
        selectedSessionId,
        limit: chatPageSize,
        offset: before,
      );
      messages = [...fetched.reversed.toList(), ...messages];
      return fetched.length;
    } catch (e) {
      notice = '加载更早的记录失败：$e';
      return 0;
    } finally {
      loadingOlder = false;
      notifyListeners();
    }
  }

  /// 从资料库/搜索跳到某条消息：自动补齐到目标所在页
  Future<void> locateMessage(Message target, String sessionId) async {
    selectedSessionId = sessionId;
    setModule(YzModule.chat);
    if (!connected) return;
    try {
      if (totalMessages == 0) {
        totalMessages = await appState.databaseService.getMessageCount(sessionId);
      }
      var page = 0;
      while (page * chatPageSize < totalMessages) {
        final fetched = await appState.databaseService.getMessages(
          sessionId,
          limit: chatPageSize,
          offset: page * chatPageSize,
        );
        if (fetched.isEmpty) break;
        if (fetched.any((m) =>
            m.localId == target.localId &&
            m.createTime == target.createTime)) {
          messages = fetched.reversed.toList();
          break;
        }
        page++;
      }
      if (messages.isEmpty) {
        final fetched = await appState.databaseService.getMessages(
          sessionId,
          limit: chatPageSize,
          offset: 0,
        );
        messages = fetched.reversed.toList();
      }
      notifyListeners();
    } catch (e) {
      notice = '定位原消息失败：$e';
      notifyListeners();
    }
  }

  // ---------------- 联系人 ----------------
  Future<void> loadContacts() async {
    if (!connected) return;
    try {
      final records = await appState.databaseService.getAllContacts(
        includeStrangers: true,
        includeChatroomParticipants: true,
        includeOfficialAccounts: true,
      );
      final profiles = await db.getContactProfiles(profileId);
      final relations = await db.getAllContactGroups(profileId);
      final byKey = <String, YzContactInfo>{};
      for (final r in records) {
        final c = r.contact;
        final key = c.username;
        if (key.isEmpty) continue;
        final prof = profiles[key];
        final myRemark = prof?['my_remark'] as String? ?? '';
        final tags = db.decodeTags(prof?['tags_json'] as String? ?? '[]');
        final memo = prof?['memo'] as String? ?? '';
        final pinned = (prof?['pinned'] as int? ?? 0) == 1;
        final hidden = (prof?['hidden'] as int? ?? 0) == 1;
        final groups = relations[key] ?? const <String>[];
        final sourceText = r.origin.label == '未知来源'
            ? r.source.label
            : '${r.origin.label} · ${r.source.label}';
        final pinyin = [
          c.remarkQuanPin,
          c.remarkPinYinInitial,
          c.quanPin,
          c.pinYinInitial,
        ].where((s) => s.isNotEmpty).join(' ');
        byKey[key] = YzContactInfo(
          key: key,
          displayName: myRemark.isNotEmpty
              ? myRemark
              : (c.displayName.isNotEmpty ? c.displayName : key),
          contact: c,
          myRemark: myRemark,
          tags: tags,
          memo: memo,
          nickName: c.nickName,
          alias: c.alias,
          description: c.description,
          pinyin: pinyin,
          typeText: c.isGroup
              ? '群聊'
              : c.isOfficialAccount
                  ? '公众号'
                  : r.source.label,
          sourceText: sourceText,
          relationText: r.source.label,
          groupNames: groups,
          avatarUrl: c.avatarUrl,
          pinned: pinned,
          hidden: hidden,
        );
      }
      // 从会话做只读互动聚合（不写微信）
      for (final s in sessions) {
        final info = byKey[s.username];
        if (info != null) {
          final lastTime = s.lastMessageTime;
          final lastStr =
              '${lastTime.month.toString().padLeft(2, '0')}-${lastTime.day.toString().padLeft(2, '0')} ${lastTime.hour.toString().padLeft(2, '0')}:${lastTime.minute.toString().padLeft(2, '0')}';
          byKey[s.username] = YzContactInfo(
            key: info.key,
            displayName: info.displayName,
            contact: info.contact,
            myRemark: info.myRemark,
            tags: info.tags,
            memo: info.memo,
            nickName: info.nickName,
            alias: info.alias,
            description: info.description,
            pinyin: info.pinyin,
            typeText: info.typeText,
            sourceText: info.sourceText,
            relationText: info.relationText,
            firstAt: info.firstAt,
            lastAt: lastStr,
            messageCount: info.messageCount,
            fileCount: info.fileCount,
            groupNames: relations[info.key] ?? info.groupNames,
            recentText: s.displaySummary,
            avatarUrl: info.avatarUrl,
            sayings: info.sayings,
            files: info.files,
            pinned: info.pinned,
            hidden: info.hidden,
          );
        }
      }
      contacts = byKey;
      notifyListeners();
    } catch (e) {
      notice = '整理通讯录失败：$e';
      notifyListeners();
    }
  }

  Future<void> updateContactProfile(
    String key, {
    String? myRemark,
    List<String>? tags,
    String? memo,
    bool? pinned,
    bool? hidden,
    String? group,
    bool clearGroups = false,
  }) async {
    await core.contactArchive.updateFields(
      profileId,
      key,
      ContactArchiveFields(
        myRemark: myRemark,
        tags: tags,
        memo: memo,
        pinned: pinned,
        hidden: hidden,
        group: group,
        clearGroups: clearGroups,
      ),
    );
    await loadContacts();
  }

  Future<void> setMessageNote(String key, String note) async {
    await core.annotations.setNote(profileId, key, note);
    annotations = await db.getAnnotations(profileId);
    notifyListeners();
  }

  Future<void> setMessageTags(String key, List<String> tags) async {
    await core.annotations.setTags(profileId, key, tags);
    annotations = await db.getAnnotations(profileId);
    notifyListeners();
  }

  String annotationNote(String key) =>
      annotations[key]?['note'] as String? ?? '';

  List<String> annotationTags(String key) =>
      db.decodeTags(annotations[key]?['tags_json'] as String? ?? '[]');

  // ---------------- 顶栏唯一搜索（D3） ----------------
  /// 返回最近一次检索的命中列表；修改 globalQuery/globalScope 后调用
  /// setGlobalQuery / setGlobalScope / runGlobalSearch 触发刷新。
  List<YzGlobalSearchResult> globalResults() =>
      List<YzGlobalSearchResult>.unmodifiable(_globalResults);

  void setGlobalQuery(String q, {bool composing = false}) {
    if (composing) return; // 中文输入法组合期不误提交
    globalQuery = q;
  }

  void setGlobalScope(YzSearchScope scope) {
    globalScope = scope;
  }

  void clearGlobalSearch() {
    _globalQuery = '';
    _globalResults = [];
    globalSearching = false;
    notifyListeners();
  }

  Future<void> runGlobalSearch() async {
    final q = globalQuery.trim();
    final seq = ++_globalSearchSeq;
    if (q.isEmpty) {
      _globalResults = [];
      globalSearching = false;
      notifyListeners();
      return;
    }
    globalSearching = true;
    notifyListeners();
    final lq = q.toLowerCase();
    final out = <YzGlobalSearchResult>[];
    final seen = <String>{};
    void add(YzGlobalSearchResult r, String key) {
      if (seen.add(key)) out.add(r);
    }

    if (connected) {
      // 1. 全库消息检索（不扫本地限量会话）
      if (globalScope == YzSearchScope.all ||
          globalScope == YzSearchScope.sessions) {
        try {
          final msgs =
              await appState.databaseService.searchMessages(q, limit: 100);
          for (final m in msgs) {
            final key = 'msg_${m.localId}_${m.createTime}';
            add(
              YzGlobalSearchResult(
                scope: YzSearchScope.sessions,
                title: m.displayContent.replaceAll(RegExp(r'\s+'), ' ').trim(),
                subtitle: _fmtTime(m.createTime),
                messageId: key,
              ),
              key,
            );
          }
        } catch (_) {}
      }
      // 2. 当前会话（仅聊天页可见该范围）
      if (globalScope == YzSearchScope.currentSession &&
          selectedSessionId.isNotEmpty) {
        try {
          final total = await appState.databaseService
              .getMessageCount(selectedSessionId);
          const pageSize = 200;
          final capped = total > 1000 ? 1000 : total;
          final pages = (capped + pageSize - 1) ~/ pageSize;
          for (var page = 0; page < pages; page++) {
            final msgs = await appState.databaseService.getMessages(
              selectedSessionId,
              limit: pageSize,
              offset: page * pageSize,
            );
            for (final m in msgs) {
              if (m.isSystemLike) continue;
              final text = m.displayContent;
              if (!text.toLowerCase().contains(lq)) continue;
              final key = 'msg_${selectedSessionId}_${m.localId}_${m.createTime}';
              add(
                YzGlobalSearchResult(
                  scope: YzSearchScope.currentSession,
                  title: text.replaceAll(RegExp(r'\s+'), ' ').trim(),
                  subtitle: '${sessionTitle} · ${_fmtTime(m.createTime)}',
                  messageId: key,
                  sessionId: selectedSessionId,
                ),
                key,
              );
            }
          }
        } catch (_) {}
      }
      // 3. 侧车资料：收藏消息与内容资产
      if (globalScope == YzSearchScope.all ||
          globalScope == YzSearchScope.library) {
        try {
          final favs = await db.getFavoriteMessages(profileId, query: q);
          for (final r in favs) {
            final key = r['message_key'] as String;
            add(
              YzGlobalSearchResult(
                scope: YzSearchScope.library,
                title: r['title'] as String? ?? '',
                subtitle:
                    '${r['sender'] ?? ''} · ${r['session'] ?? ''} · ${r['time'] ?? ''}',
                messageId: key,
                sessionId: r['session_id'] as String? ?? '',
                libraryItemId: key,
              ),
              'fav_$key',
            );
          }
        } catch (_) {}
        try {
          final assets = await db.getAssets(profileId, query: q);
          for (final e in assets.entries) {
            final r = e.value;
            final subtitle = [r['sender'], r['session'], r['time']]
                .where((x) => (x as String? ?? '').isNotEmpty)
                .join(' · ');
            add(
              YzGlobalSearchResult(
                scope: YzSearchScope.library,
                title: r['name'] as String? ?? '',
                subtitle: subtitle,
                libraryItemId: e.key,
                messageId: e.key,
              ),
              'asset_${e.key}',
            );
          }
        } catch (_) {}
      }
    }

    // 4. 联系人（内存聚合，无条数上限）
    if (globalScope == YzSearchScope.all ||
        globalScope == YzSearchScope.contacts) {
      for (final c in contacts.values) {
        final hay =
            [c.displayName, c.myRemark, c.nickName, c.alias, c.pinyin]
                .join(' ')
                .toLowerCase();
        if (!hay.contains(lq)) continue;
        add(
          YzGlobalSearchResult(
            scope: YzSearchScope.contacts,
            title: c.displayName,
            subtitle: c.typeText,
            contactKey: c.key,
          ),
          'contact_${c.key}',
        );
      }
    }

    if (seq != _globalSearchSeq) return;
    _globalResults = out;
    globalSearching = false;
    notifyListeners();
  }

  // ---------------- 资料库（ASSET 唯一资产表） ----------------
  static const Set<int> _linkMessageTypes = {
    17179869233, // 卡片式链接
    21474836529, // 图文消息
    154618822705, // 小程序分享
  };
  static const Set<int> _fileMessageTypes = {
    25769803825,
    34359738417,
    103079215153,
  };
  static final RegExp _urlRe = RegExp(r'https?://[^\s，。；）]+');

  /// canonical URL：去 query/fragment（含常见跟踪参数）并统一大小写与末尾斜杠
  static String canonicalUrl(String raw) {
    var s = raw.replaceAll('&amp;', '&').trim();
    s = s.replaceAll('"', '').replaceAll("'", '');
    s = s.replaceAll(RegExp(r'[)）\]】>|,，。;；:：!！?？\s]+$'), '');
    final uri = Uri.tryParse(s);
    if (uri == null || uri.scheme.isEmpty || uri.host.isEmpty) {
      return s.toLowerCase();
    }
    var path = uri.path;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final port = (uri.hasPort &&
            uri.port != 80 &&
            uri.port != 443)
        ? ':${uri.port}'
        : '';
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}$port$path';
  }

  Future<void> loadLibrary() async {
    if (!connected) return;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final existing = await db.getAssets(profileId);
    final assets = <String, Map<String, dynamic>>{};
    final messageIndex = <String, Message>{};
    final linksByCanonical = <String, Map<String, dynamic>>{};

    void putAsset(Map<String, dynamic> row, {Message? message}) {
      final key = row['asset_key'] as String;
      assets[key] = row;
      if (message != null) messageIndex[key] = message;
    }

    // 1. 本机已整理的图片原件
    for (final f in appState.imageFiles) {
      final key = 'img_${f.originalPath}';
      final prev = existing[key];
      putAsset({
        'profile_id': profileId,
        'asset_key': key,
        'kind': 'image',
        'name': p.basename(f.decryptedPath.isNotEmpty
            ? f.decryptedPath
            : f.originalPath),
        'text': '',
        'sender': '',
        'session': '',
        'session_id': '',
        'time': '',
        'size': '${(f.fileSize / 1024).round()} KB',
        'file_key': prev?['file_key'] as String? ?? '',
        'url_canonical': '',
        'occurrences': 1,
        'is_favorite': prev?['is_favorite'] as int? ?? (isFavorite(key) ? 1 : 0),
        'is_saved': prev?['is_saved'] as int? ?? (isSaved(key) ? 1 : 0),
        'created_at': prev?['created_at'] as int? ?? now,
        'updated_at': now,
      });
    }

    // 2. 从消息派生唯一内容资产（file/image/link/voice），不产 message/contact
    const maxSessions = 80;
    const maxPerSession = 200;
    const maxMessages = 8000;
    var scanned = 0;
    for (final s in sessions.take(maxSessions)) {
      if (scanned >= maxMessages) break;
      try {
        final msgs = await appState.databaseService.getMessages(
          s.username,
          limit: maxPerSession,
          offset: 0,
        );
        for (final m in msgs) {
          scanned++;
          if (m.isSystemLike) continue;
          final derived = _deriveAssetFromMessage(m, s.username);
          if (derived == null) continue;
          final kind = derived['kind'] as String;
          final key = derived['key'] as String;
          final prev = existing[key];
          final favoriteFlag =
              prev?['is_favorite'] as int? ?? (isFavorite(key) ? 1 : 0);
          final savedFlag =
              prev?['is_saved'] as int? ?? (isSaved(key) ? 1 : 0);
          final canonical = derived['urlCanonical'] as String;

          if (kind == 'link') {
            final hit = linksByCanonical[canonical];
            if (hit != null) {
              hit['occurrences'] = (hit['occurrences'] as int) + 1;
              continue;
            }
            final row = {
              'profile_id': profileId,
              'asset_key': key,
              'kind': 'link',
              'name': derived['name'],
              'text': derived['text'],
              'sender': derived['sender'],
              'session': derived['session'],
              'session_id': s.username,
              'time': derived['time'],
              'size': derived['size'],
              'file_key': '',
              'url_canonical': canonical,
              'occurrences': 1,
              'is_favorite': favoriteFlag,
              'is_saved': savedFlag,
              'created_at': prev?['created_at'] as int? ?? now,
              'updated_at': now,
            };
            linksByCanonical[canonical] = row;
            putAsset(row, message: m);
          } else {
            putAsset(
              {
                'profile_id': profileId,
                'asset_key': key,
                'kind': kind,
                'name': derived['name'],
                'text': derived['text'],
                'sender': derived['sender'],
                'session': derived['session'],
                'session_id': s.username,
                'time': derived['time'],
                'size': derived['size'],
                'file_key': prev?['file_key'] as String? ?? key,
                'url_canonical': '',
                'occurrences': 1,
                'is_favorite': favoriteFlag,
                'is_saved': savedFlag,
                'created_at': prev?['created_at'] as int? ?? now,
                'updated_at': now,
              },
              message: m,
            );
          }
        }
      } catch (_) {}
    }

    await db.replaceAssets(profileId, assets.values.toList());
    await refreshFavoriteMessages();
    await refreshAssetFlags();

    final items = assets.values
        .map(
          (row) => YzLibraryItem(
            id: row['asset_key'] as String,
            kind: row['kind'] as String,
            name: row['name'] as String? ?? '',
            text: row['text'] as String? ?? '',
            sender: row['sender'] as String? ?? '',
            session: row['session'] as String? ?? '',
            sessionId: row['session_id'] as String? ?? '',
            time: row['time'] as String? ?? '',
            size: row['size'] as String? ?? '',
            saved: isSaved(row['asset_key'] as String),
            favorite: isFavorite(row['asset_key'] as String),
            urlCanonical: row['url_canonical'] as String? ?? '',
            occurrences: row['occurrences'] as int? ?? 1,
            message: messageIndex[row['asset_key'] as String],
          ),
        )
        .toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    libraryItems = items;
    if (selectedLibraryId.isEmpty ||
        !items.any((i) => i.id == selectedLibraryId)) {
      selectedLibraryId = items.isEmpty ? '' : items.first.id;
    }
    notifyListeners();
  }

  /// 仅派生内容资产；纯聊天文本不产资产（D1/D2）
  Map<String, dynamic>? _deriveAssetFromMessage(Message m, String sessionId) {
    final xml =
        m.compressContent.isNotEmpty ? m.compressContent : m.messageContent;
    final display = m.displayContent;
    final urlMatch = _urlRe.firstMatch(display) ?? _urlRe.firstMatch(xml);
    final isLinkType = _linkMessageTypes.contains(m.localType);
    final time = _fmtTime(m.createTime);
    final sender =
        m.isSend == 1 ? '我' : contactDisplayName(m.senderUsername ?? '');
    final session = contactDisplayName(sessionId);
    final key = 'asset_${sessionId}_${m.localId}_${m.createTime}';

    if ((isLinkType || m.isTextMessage) && urlMatch != null) {
      final canonical = canonicalUrl(urlMatch.group(0)!);
      if (canonical.isEmpty) return null;
      final title = _xmlValue(xml, 'title');
      final name = title.isNotEmpty
          ? title
          : (canonical.length > 60 ? '${canonical.substring(0, 60)}…' : canonical);
      return {
        'kind': 'link',
        'key': 'link_$canonical',
        'name': name,
        'text': canonical,
        'sender': sender,
        'session': session,
        'time': time,
        'size': '',
        'urlCanonical': canonical,
      };
    }
    if (isLinkType) return null; // 无正文 URL 的链接卡不抽（D2）
    if (m.isImageMessage) {
      return {
        'kind': 'image',
        'key': key,
        'name': _messageFileName(m),
        'text': display,
        'sender': sender,
        'session': session,
        'time': time,
        'size': _xmlSize(m),
        'urlCanonical': '',
      };
    }
    if (m.isVoiceMessage) {
      return {
        'kind': 'voice',
        'key': key,
        'name': _messageFileName(m),
        'text': display,
        'sender': sender,
        'session': session,
        'time': time,
        'size': _xmlSize(m),
        'urlCanonical': '',
      };
    }
    if (m.isVideoMessage || _fileMessageTypes.contains(m.localType)) {
      return {
        'kind': 'file',
        'key': key,
        'name': _messageFileName(m),
        'text': display,
        'sender': sender,
        'session': session,
        'time': time,
        'size': _xmlSize(m),
        'urlCanonical': '',
      };
    }
    return null;
  }

  String _xmlValue(String xml, String tag) {
    if (xml.isEmpty) return '';
    final m = RegExp('<$tag[^>]*>([\\s\\S]*?)</$tag>', caseSensitive: false)
        .firstMatch(xml);
    if (m == null) return '';
    return m.group(1)!.replaceAll('<![CDATA[', '').replaceAll(']]>', '').trim();
  }

  String _messageFileName(Message m) {
    final xml =
        m.compressContent.isNotEmpty ? m.compressContent : m.messageContent;
    final title = _xmlValue(xml, 'title');
    if (title.isNotEmpty) {
      final ext = _xmlValue(xml, 'fileext');
      if (ext.isNotEmpty && p.extension(title).isEmpty) return '$title.$ext';
      return title;
    }
    if (m.isImageMessage) {
      final md5 = m.imageMd5;
      return '图片_${(md5 != null && md5.length >= 8 ? md5.substring(0, 8) : m.localId)}.jpg';
    }
    if (m.isVoiceMessage) return '语音消息_${m.localId}';
    if (m.isVideoMessage) return '视频_${m.localId}.mp4';
    return '';
  }

  String _xmlSize(Message m) {
    final xml =
        m.compressContent.isNotEmpty ? m.compressContent : m.messageContent;
    if (m.isVoiceMessage) {
      final ms = int.tryParse(_xmlValue(xml, 'voicelength')) ?? 0;
      if (ms > 0) return '${(ms / 1000).round()} 秒';
      return '';
    }
    final bytes = int.tryParse(_xmlValue(xml, 'length')) ??
        int.tryParse(_xmlValue(xml, 'filesize')) ??
        0;
    if (bytes > 0) return '${(bytes / 1024).round()} KB';
    return '';
  }

  String _fmtTime(int epochSec) {
    if (epochSec <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  void setLibraryQuery(String q, {bool composing = false}) {
    if (composing) return;
    libraryQuery = q;
    unawaited(refreshFavoriteMessages());
    notifyListeners();
  }

  List<YzLibraryItem> filteredLibrary() {
    final q = libraryQuery.trim().toLowerCase();
    final m4Filter = YzLibraryFilter(
      startAt: libraryStartAt,
      endAt: libraryEndAt,
      sessionId: librarySessionFilter,
      sender: librarySenderFilter,
      tags: libraryTagFilter
          .split(RegExp(r'[\s,，]+'))
          .where((s) => s.isNotEmpty)
          .toList(),
      collectionKeys: activeCollectionId.isEmpty
          ? const []
          : (libraryCollectionItems[activeCollectionId] ?? const []),
    );
    final result = libraryItems.where((it) {
      if (it.kind == 'message' || it.kind == 'contact') return false;
      if (!m4Filter.matches({
        'id': it.id,
        'name': it.name,
        'sender': it.sender,
        'session': it.session,
        'time_sec': _parseAssetTimeSec(it.time),
        'session_id': it.sessionId,
        'kind': it.kind,
        'saved': isSaved(it.id),
        'favorite': isFavorite(it.id),
        'tags': annotationTags(it.id),
      })) return false;
      switch (libraryTab) {
        case YzLibraryTab.favorite:
          if (!isFavorite(it.id)) return false;
        case YzLibraryTab.file:
          if (it.kind != 'file') return false;
        case YzLibraryTab.image:
          if (it.kind != 'image') return false;
        case YzLibraryTab.link:
          if (it.kind != 'link') return false;
        case YzLibraryTab.voice:
          if (it.kind != 'voice') return false;
        case YzLibraryTab.saved:
          if (!isSaved(it.id)) return false;
      }
      if (libraryChip == '已存好' && !isSaved(it.id)) return false;
      if (libraryChip == '整理中' && isSaved(it.id)) return false;
      if (libraryChip == 'PDF' && it.ext != 'pdf') return false;
      if (libraryChip == '表格' && !['xls', 'xlsx', 'csv'].contains(it.ext)) {
        return false;
      }
      if (libraryChip == '文档' &&
          !['doc', 'docx', 'ppt', 'pptx', 'txt'].contains(it.ext)) {
        return false;
      }
      if (libraryChip == '压缩包' &&
          !['zip', 'rar', '7z', 'tar', 'gz', 'tgz'].contains(it.ext)) {
        return false;
      }
      if (q.isNotEmpty) {
        return [it.name, it.text, it.sender, it.session, it.urlCanonical]
            .any((s) => s.toLowerCase().contains(q));
      }
      return true;
    }).toList();

    // D1：收藏消息默认不展示；仅搜索时作为命中返回，不混入资产表
    if (q.isNotEmpty && libraryTab == YzLibraryTab.favorite) {
      for (final row in _favoriteMessages) {
        final title = row['title'] as String? ?? '';
        final sender = row['sender'] as String? ?? '';
        final session = row['session'] as String? ?? '';
        if (![title, sender, session]
            .any((s) => s.toLowerCase().contains(q))) {
          continue;
        }
        result.add(
          YzLibraryItem(
            id: row['message_key'] as String,
            kind: 'message',
            name: title,
            text: title,
            sender: sender,
            session: session,
            sessionId: row['session_id'] as String? ?? '',
            time: row['time'] as String? ?? '',
            favorite: true,
            mark: '收藏消息',
          ),
        );
      }
    }
    if (libraryTimelineMode) {
      result.sort((a, b) =>
          _parseAssetTimeSec(b.time).compareTo(_parseAssetTimeSec(a.time)));
    }
    return result;
  }

  static int _parseAssetTimeSec(String raw) {
    final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    if (m != null) {
      return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!),
              int.parse(m.group(3)!))
          .millisecondsSinceEpoch ~/ 1000;
    }
    return int.tryParse(raw.trim()) ?? 0;
  }

  YzLibraryItem? _findLibraryItem(String key) {
    for (final it in libraryItems) {
      if (it.id == key) return it;
    }
    return null;
  }

  ({String sessionId, int localId, int createTime})? _parseMessageKey(
      String key) {
    if (!key.startsWith('msg_')) return null;
    final parts = key.substring(4).split('_');
    if (parts.length < 3) return null;
    final createTime = int.tryParse(parts.last);
    final localId = int.tryParse(parts[parts.length - 2]);
    if (createTime == null || localId == null) return null;
    return (
      sessionId: parts.sublist(0, parts.length - 2).join('_'),
      localId: localId,
      createTime: createTime,
    );
  }

  Future<Message?> _findMessageByKey(String key) async {
    final parsed = _parseMessageKey(key);
    if (parsed == null) return null;
    bool match(Message m) =>
        m.localId == parsed.localId && m.createTime == parsed.createTime;
    for (final m in messages) {
      if (match(m)) return m;
    }
    if (!connected || parsed.sessionId.isEmpty) return null;
    try {
      const pageSize = 100;
      for (var page = 0; page < 10; page++) {
        final list = await appState.databaseService.getMessages(
          parsed.sessionId,
          limit: pageSize,
          offset: page * pageSize,
        );
        if (list.isEmpty) break;
        for (final m in list) {
          if (match(m)) return m;
        }
        if (list.length < pageSize) break;
      }
    } catch (_) {}
    return null;
  }

  Future<void> toggleFavorite(String key) async {
    final next = !isFavorite(key);
    if (key.startsWith('msg_')) {
      // 聊天消息：写 favorite_message 仅供搜索，不进入资产表
      if (next) {
        final parsed = _parseMessageKey(key);
        final it = _findLibraryItem(key);
        final msg = await _findMessageByKey(key);
        final sessionId = parsed?.sessionId ?? it?.sessionId ?? '';
        await db.favoriteMessage(
          profileId,
          key,
          title: (msg?.displayContent ?? it?.text ?? it?.name ?? '').trim(),
          sender: msg == null
              ? (it?.sender ?? '')
              : (msg.isSend == 1
                  ? '我'
                  : contactDisplayName(msg.senderUsername ?? '')),
          session: sessionId.isNotEmpty
              ? contactDisplayName(sessionId)
              : (it?.session ?? ''),
          sessionId: sessionId,
          time: msg != null
              ? _fmtTime(msg.createTime)
              : (it?.time ?? ''),
        );
      } else {
        await db.unfavoriteMessage(profileId, key);
      }
    } else {
      await db.setAssetFavorite(profileId, key, next);
      await db.setAnnotation(profileId, key, favorite: next);
    }
    annotations = await db.getAnnotations(profileId);
    await refreshFavoriteMessages();
    await refreshAssetFlags();
    libraryItems = libraryItems
        .map((it) => it.id == key ? it.copyWith(favorite: next) : it)
        .toList();
    notifyListeners();
  }

  Future<void> markSaved(String key) async {
    await db.setAnnotation(profileId, key, saved: true);
    if (!key.startsWith('msg_')) {
      final it = _findLibraryItem(key);
      await db.setAssetSaved(profileId, key, it?.id ?? key, true);
    }
    annotations = await db.getAnnotations(profileId);
    savedFiles = await db.getSavedFiles(profileId);
    await refreshAssetFlags();
    libraryItems =
        libraryItems.map((it) => it.id == key ? it.copyWith(saved: true) : it).toList();
    notifyListeners();
  }

  // ---------------- 待办与待审核（F-28，红线 9）----------------
  String? pendingHighlightKey;
  int pendingHighlightSeq = 0;

  /// 增量本地规则识别：只写 todo_candidate「待审核」，返回新候选数（0 时静默）
  Future<int> generateTodoCandidates() async {
    if (!connected) return 0;
    const maxSessions = 60;
    const maxPerSession = 100;
    final scanLimit = (await core.settings.load(profileId)).indexTodoScanLimit;
    var added = 0;
    var scanned = 0;
    for (final s in sessions.take(maxSessions)) {
      if (scanned >= scanLimit) break;
      try {
        final msgs = await appState.databaseService.getMessages(
          s.username,
          limit: maxPerSession,
          offset: 0,
        );
        scanned += msgs.length;
        added += await core.todoAnalysis.analyzeIncremental(
          profileId,
          msgs,
          sessionId: s.username,
          who: contactDisplayName(s.username),
          limit: maxPerSession,
        );
      } catch (_) {}
    }
    await loadTodos();
    return added;
  }

  Future<void> loadTodos() async {
    todos = await db.getTodos(profileId);
    notifyListeners();
  }

  /// 唯一把候选挂载为待办的人工确认入口（可选先「改一下」）
  Future<void> acceptCandidate(
    YzTodoItem item, {
    String? title,
    String? dueAt,
    String? note,
  }) async {
    var target = item;
    if (title != null || dueAt != null || note != null) {
      await db.updateTodoCandidate(
        profileId,
        item.id,
        title: title,
        dueAt: dueAt,
        note: note,
      );
      target = item.copyWith(
        title: title?.trim().isEmpty == true ? item.title : title,
        dueAt: dueAt,
        note: note,
      );
    }
    await db.acceptTodoCandidate(profileId, target);
    await loadTodos();
  }

  Future<void> updateCandidate(
    String id, {
    String? title,
    String? dueAt,
    String? note,
    YzTodoStatus? status,
  }) async {
    await db.updateTodoCandidate(profileId, id,
        title: title, dueAt: dueAt, note: note, status: status);
    await loadTodos();
  }

  Future<void> addManualTodo(String title, {String? dueAt, String? note}) async {
    if (title.trim().isEmpty) return;
    await db.addManualTodo(profileId, title, dueAt: dueAt ?? '', note: note ?? '');
    await loadTodos();
  }

  Future<void> setTodoStatus(String id, YzTodoStatus status) async {
    await db.setTodoStatus(profileId, id, status);
    await loadTodos();
  }

  Future<void> updateTodoItem(
    String id, {
    String? title,
    String? dueAt,
    String? note,
  }) async {
    await db.updateTodoItem(profileId, id,
        title: title, dueAt: dueAt, note: note);
    await loadTodos();
  }

  Future<void> removeTodo(String id) async {
    await db.removeTodo(profileId, id);
    await loadTodos();
  }

  /// 按 F-19 定位键跳回原消息并高亮；供待审核/分析结论/资料库共用
  Future<bool> locateByKey(String key,
      {String fallbackSessionId = ''}) async {
    final parsed = MessageLocator.parse(key);
    final legacy = MessageLocator.parseLegacy(key);
    final canonicalSession =
        parsed != null && parsed.sessionId.isNotEmpty ? parsed.sessionId : '';
    final sessionId = canonicalSession.isNotEmpty
        ? canonicalSession
        : (legacy != null && legacy.sessionId.isNotEmpty
            ? legacy.sessionId
            : fallbackSessionId);
    if (sessionId.isEmpty || !connected) return false;
    await selectSession(sessionId);
    pendingHighlightKey = key.isNotEmpty ? key : 'msg_${sessionId}_0_0';
    pendingHighlightSeq++;
    setModule(YzModule.chat);
    return true;
  }

  /// 跳回来源消息并高亮；来源已不在当前档案时给人话提示，不自动改动状态
  Future<bool> locateTodoSource(YzTodoItem item) =>
      locateByKey(item.locatorKey, fallbackSessionId: item.sessionId);

  // ---------------- M3 侧车备份与恢复 ----------------
  String enqueueBackup(String profileId, {String label = '手动备份'}) =>
      core.enqueueBackup(profileId, label: label);

  Future<YzBackupInfo> backupWorkspace({String label = '手动备份'}) =>
      core.workspaceBackup.backup(label: label);

  Future<List<YzBackupInfo>> listWorkspaceBackups() =>
      core.workspaceBackup.list();

  Future<void> restoreWorkspace(String backupDir) =>
      core.workspaceBackup.restore(backupDir, onReopen: () async {
        await db.open();
        await core.profileCatalog.migrateFromLegacy();
        profileId = await db.getProfileId();
        await _loadLocalData();
        await refreshCoreTasks();
        if (connected) await reloadAll();
        notifyListeners();
      });

  // ---------------- M2 内核闭环：档案 / 解析 / 保存 / 下载 / 任务中心 ----------------
  List<YzCoreTask> coreTasks = [];

  Future<void> refreshCoreTasks() async {
    coreTasks = await core.taskCenter.tasks(profileId);
    notifyListeners();
  }

  Future<YzCoreTask?> awaitCoreTask(String taskId) =>
      core.taskCenter.awaitTask(taskId);

  Future<bool> saveOriginalTarget(YzPreviewTarget target) async {
    if (target.path.isEmpty) return false;
    final id = core.taskCenter.enqueue(
      profileId: profileId,
      kind: YzTaskKind.save,
      title: '存好「${target.name}」',
      action: (progress) async {
        final saved = await previewService.saveToArchive(target, profileId);
        if (saved == null) throw StateError('找不到原件');
        await markSaved(target.id);
        return YzTaskResult(
          detail: '已存好',
          data: {'path': saved.path},
        );
      },
    );
    final task = await core.taskCenter.awaitTask(id);
    return task?.status == YzTaskStatus.done;
  }

  Future<bool> downloadTargets(
    List<YzPreviewTarget> targets, {
    String? outputDir,
  }) async {
    if (targets.isEmpty) return false;
    final id = core.enqueueDownload(YzDownloadRequest(
      profileId: profileId,
      targets: targets,
      outputDir: outputDir,
    ));
    final task = await core.taskCenter.awaitTask(id);
    return task?.status == YzTaskStatus.done;
  }

  Future<bool> saveCurrentSession({
    String? sessionId,
    int? fromSec,
    int? toSec,
  }) async {
    final sid = sessionId ?? selectedSessionId;
    if (sid.isEmpty) return false;
    final id = core.enqueueSave(YzSaveRequest(
      profileId: profileId,
      sessionId: sid,
      sessionTitle: contactDisplayName(sid),
      fromSec: fromSec,
      toSec: toSec,
    ));
    final task = await core.taskCenter.awaitTask(id);
    return task?.status == YzTaskStatus.done;
  }

  Future<void> retryCoreTask(String taskId) async {
    await core.taskCenter.retry(profileId, taskId);
    await refreshCoreTasks();
  }

  Future<YzCoreSettings> get coreSettings => core.settings.load(profileId);

  Future<void> updateCoreSettings(
      YzCoreSettings Function(YzCoreSettings) patch) async {
    await core.settings.update(profileId, patch);
    notifyListeners();
  }

  Future<List<YzProfile>> get coreProfiles => core.profileCatalog.list();

  Future<YzProfilePreflight> preflightCoreProfile(YzProfileDraft draft) =>
      core.profileCatalog.preflight(draft);

  Future<YzProfile> upsertCoreProfile(YzProfileDraft draft) async {
    final saved = await core.profileCatalog.upsert(draft);
    notifyListeners();
    return saved;
  }

  Future<void> deleteCoreProfile(String id) async {
    await core.profileCatalog.delete(id);
    notifyListeners();
  }

  Future<void> activateCoreProfile(String id) async {
    await core.profileCatalog.activate(id);
    await connect();
  }
}
