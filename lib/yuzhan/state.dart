// 语栈工作台状态：只读聚合微信后端数据，本机管理数据写侧车
import 'dart:async';
import 'dart:typed_data';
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
import '../models/contact.dart';
import '../providers/app_state.dart';
import '../services/contact_local_assets_service.dart';
import '../utils/contact_extra_buffer.dart';
import 'services/wechat_group_service.dart';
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
  /// 本机置顶的会话 username（只存语栈侧车）
  final Set<String> pinnedSessions = {};
  /// 本机已删除/隐藏的会话 username（只隐藏语栈显示，不改动微信）
  final Set<String> hiddenSessions = {};
  /// 本机彻底删除、永久不显示的会话 username（同步也不会再出现）
  final Set<String> deletedSessions = {};

  // ---- 定时增量同步（只读刷新本机微信库） ----
  static const String _metaSyncEnabled = 'yuzhan_sync_enabled';
  static const String _metaSyncMinutes = 'yuzhan_sync_minutes';
  static const String _metaLastSyncAt = 'yuzhan_sync_last_at';
  bool syncEnabled = true;
  int syncIntervalMinutes = 15;
  int? lastSyncAt;
  String lastSyncSummary = '';
  bool syncing = false;
  Timer? _syncTimer;

  /// 当前会话已加载的消息（时间正序：旧 → 新）
  List<Message> messages = [];
  int totalMessages = 0;
  bool loadingOlder = false;
  /// 整页替换消息时递增；用于新会话/首次加载自动定位到底部（最新消息）
  int messageLoadRevision = 0;
  List<DateTime> activeDates = [];

  Map<String, YzContactInfo> contacts = {};
  String contactQuery = '';
  String contactFilter = '联系人';
  String? contactsError;
  Map<String, Uint8List> _avatarBytes = {};
  Map<String, ContactExtraMeta> _contactMeta = {};

  /// 当前微信账号本人真实昵称与头像 URL（只读本地库）
  String selfNickname = '';
  String selfAvatarUrl = '';

  /// 微信群真实名称与成员归档（非好友群成员不单独进入 contacts）
  Map<String, YzWechatGroup> groups = {};
  Map<String, YzContactInfo> groupInfos = {};
  Map<String, List<String>> groupMemberships = {};
  Set<String> memberOnlyUsernames = {};
  Map<String, String> groupMemberNames = {};

  /// 本地缓存头像二进制（O(1) 同步读取，无网络延迟）
  Uint8List? avatarBytesFor(String? username) {
    if (username == null || username.isEmpty) return null;
    return _avatarBytes[username];
  }

  String avatarUrlFor(String? username) {
    if (username == null || username.isEmpty) return '';
    final c = contacts[username];
    return c?.avatarUrl ?? '';
  }

  Future<void> loadLocalAvatars() async {
    if (!connected) return;
    try {
      final map =
          await ContactLocalAssetsService(appState.databaseService)
              .loadLocalAvatars();
      if (map.isNotEmpty) _avatarBytes = map;
    } catch (_) {}
  }

  void setContactQuery(String q) {
    contactQuery = q;
    notifyListeners();
  }

  List<YzLibraryItem> libraryItems = [];
  YzLibraryTab libraryTab = YzLibraryTab.file;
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
    if (c != null && c.myRemark.isNotEmpty) return c.myRemark;
    final g = groups[s.username];
    if (g != null && g.name.isNotEmpty) return g.name;
    if (s.displayName != null && s.displayName!.isNotEmpty) {
      return s.displayName!;
    }
    return contactDisplayName(s.username);
  }

  /// 统一显示名：微信群真实名称 > 好友备注/昵称 > 群成员昵称 > username
  String contactDisplayName(String username) {
    final g = groups[username];
    if (g != null && g.name.isNotEmpty) return g.name;
    final c = contacts[username];
    if (c != null && c.myRemark.isNotEmpty) return c.myRemark;
    if (c != null && c.displayName.isNotEmpty) return c.displayName;
    final mn = groupMemberNames[username];
    if (mn != null && mn.isNotEmpty) return mn;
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
      await _loadSyncSettings();
      await core.taskCenter.recoverInterrupted(profileId);
      await refreshCoreTasks();
      ready = true;
      if (connected) {
        await reloadAll();
        _restartSyncTimer();
      }
    } catch (e) {
      notice = '本机档案打开遇到问题：$e';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _syncTimer = null;
    super.dispose();
  }

  Future<void> _loadLocalData() async {
    annotations = await db.getAnnotations(profileId);
    savedFiles = await db.getSavedFiles(profileId);
    todos = await db.getTodos(profileId);
    await refreshFavoriteMessages();
    await refreshAssetFlags();
  }

  Future<void> _loadSyncSettings() async {
    try {
      syncEnabled = (await db.getMeta(_metaSyncEnabled)) != '0';
      syncIntervalMinutes =
          int.tryParse(await db.getMeta(_metaSyncMinutes) ?? '') ?? 15;
      lastSyncAt = int.tryParse(await db.getMeta(_metaLastSyncAt) ?? '');
    } catch (_) {}
  }

  Future<void> setSyncSettings({bool? enabled, int? minutes}) async {
    if (enabled != null) syncEnabled = enabled;
    if (minutes != null) syncIntervalMinutes = minutes.clamp(1, 240);
    await db.setMeta(_metaSyncEnabled, syncEnabled ? '1' : '0');
    await db.setMeta(_metaSyncMinutes, '$syncIntervalMinutes');
    _restartSyncTimer();
    notifyListeners();
  }

  void _restartSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (!syncEnabled || !connected) return;
    _syncTimer = Timer.periodic(
      Duration(minutes: syncIntervalMinutes),
      (_) => unawaited(incrementalSync(silent: true)),
    );
  }

  /// 定时/手动增量同步：只读比对本机微信库的新消息，有变化才重载列表与资料
  Future<int> incrementalSync({bool silent = false}) async {
    if (syncing || !connected || !ready) return 0;
    syncing = true;
    notifyListeners();
    final startedAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    try {
      final all = await appState.databaseService.getSessions();
      final since = lastSyncAt ?? 0;
      final changed = all
          .where((s) => !s.isHiddenSession && s.sortTimestamp > since)
          .length;
      final totalVisible =
          all.where((s) => !s.isHiddenSession).length;
      if (since == 0 || changed > 0 || sessions.length != totalVisible) {
        await reloadAll();
        // 当前会话如有新消息，顺带刷新已加载的最新一页
        if (selectedSessionId.isNotEmpty) {
          final count =
              await appState.databaseService.getMessageCount(selectedSessionId);
          if (count != totalMessages) {
            await loadMessages();
          }
        }
        lastSyncSummary = '更新了 $changed 个会话';
      } else {
        lastSyncSummary = '没有新消息';
      }
      lastSyncAt = startedAt;
      await db.setMeta(_metaLastSyncAt, '$startedAt');
      if (!silent) {
        notice = '增量同步完成：$lastSyncSummary';
      }
      return changed;
    } catch (e) {
      lastSyncSummary = '同步失败';
      if (!silent) notice = '增量同步失败：$e';
      return 0;
    } finally {
      syncing = false;
      notifyListeners();
    }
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
      await loadGroups();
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
      if (connected) {
        await reloadAll();
        _restartSyncTimer();
      }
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
    final profiles = await db.getContactProfiles(profileId);
    pinnedSessions
      ..clear()
      ..addAll(profiles.entries
          .where((e) => (e.value['pinned'] as int? ?? 0) == 1)
          .map((e) => e.key));
    hiddenSessions
      ..clear()
      ..addAll(profiles.entries
          .where((e) => (e.value['hidden'] as int? ?? 0) == 1)
          .map((e) => e.key));
    deletedSessions
      ..clear()
      ..addAll(await db.getDeletedSessions(profileId));
    sessions = [
      ...list.where((s) =>
          !s.isHiddenSession &&
          !hiddenSessions.contains(s.username) &&
          !deletedSessions.contains(s.username)),
    ]..sort(_compareSessions);
    if ((selectedSessionId.isEmpty ||
            !sessions.any((s) => s.username == selectedSessionId)) &&
        sessions.isNotEmpty) {
      selectedSessionId = sessions.first.username;
    }
    notifyListeners();
    if (selectedSessionId.isNotEmpty) {
      await selectSession(selectedSessionId);
    }
  }

  /// 置顶优先，其余按最近更新时间倒序
  int _compareSessions(ChatSession a, ChatSession b) {
    final ap = pinnedSessions.contains(a.username);
    final bp = pinnedSessions.contains(b.username);
    if (ap != bp) return ap ? -1 : 1;
    final ts = b.sortTimestamp.compareTo(a.sortTimestamp);
    return ts != 0 ? ts : a.username.compareTo(b.username);
  }

  Future<void> setSessionPinned(String username, bool pinned) async {
    if (username.isEmpty) return;
    await db.upsertContactProfile(profileId, username, pinned: pinned);
    if (pinned) {
      pinnedSessions.add(username);
    } else {
      pinnedSessions.remove(username);
    }
    sessions.sort(_compareSessions);
    notifyListeners();
  }

  /// 在语栈中删除（隐藏）会话；微信侧记录只读、绝不动
  Future<void> deleteSession(String username) async {
    if (username.isEmpty) return;
    await db.upsertContactProfile(profileId, username, hidden: true);
    hiddenSessions.add(username);
    sessions.removeWhere((s) => s.username == username);
    if (selectedSessionId == username) {
      selectedSessionId = sessions.isEmpty ? '' : sessions.first.username;
      messages = [];
      messageLoadRevision++;
      totalMessages = 0;
    }
    notifyListeners();
    if (selectedSessionId.isNotEmpty) {
      await selectSession(selectedSessionId);
    }
  }

  Future<int> restoreHiddenSessions() async {
    final keys = hiddenSessions.toList();
    for (final key in keys) {
      await db.upsertContactProfile(profileId, key, hidden: false);
    }
    hiddenSessions.clear();
    await loadSessions();
    return keys.length;
  }

  /// 恢复单个被隐藏的会话
  Future<void> restoreSession(String username) async {
    if (username.isEmpty) return;
    await db.upsertContactProfile(profileId, username, hidden: false);
    hiddenSessions.remove(username);
    await loadSessions();
  }

  /// 彻底删除会话：只清语栈侧车与显示名单，微信原件完全不动
  Future<void> permanentlyDeleteSession(String username) async {
    if (username.isEmpty) return;
    await db.purgeSessionLocalData(profileId, username);
    hiddenSessions.remove(username);
    deletedSessions.add(username);
    await db.setDeletedSessions(profileId, deletedSessions);
    if (selectedSessionId == username) {
      selectedSessionId = '';
      messages = [];
      messageLoadRevision++;
      totalMessages = 0;
    }
    await loadSessions();
  }

  int _selectSeq = 0;

  /// 硬切换会话：首屏消息、总数与活跃日期一次性就绪后才通知界面，
  /// 避免右侧先闪空态、再从头跳到底部的弹出感。
  Future<void> selectSession(String id) async {
    final seq = ++_selectSeq;
    if (!connected) {
      selectedSessionId = id;
      messages = [];
      messageLoadRevision++;
      totalMessages = 0;
      activeDates = [];
      notifyListeners();
      return;
    }
    try {
      final results = await Future.wait<Object>([
        appState.databaseService.getMessageCount(id),
        appState.databaseService.getSessionActiveDates(id),
        appState.databaseService.getMessages(
          id,
          limit: chatPageSize,
          offset: 0,
        ),
      ]);
      if (seq != _selectSeq) return;
      final fetched = results[2] as List<Message>;
      selectedSessionId = id;
      totalMessages = results[0] as int;
      activeDates = results[1] as List<DateTime>;
      messages = fetched.reversed.toList(); // 后端 DESC → 界面正序
      messageLoadRevision++;
      notifyListeners();
    } catch (e) {
      if (seq != _selectSeq) return;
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
      messageLoadRevision++;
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
          messageLoadRevision++;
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
        messageLoadRevision++;
      }
      notifyListeners();
    } catch (e) {
      notice = '定位原消息失败：$e';
      notifyListeners();
    }
  }

  // ---------------- 联系人与微信群 ----------------

  /// 读取微信群真实名称与成员归档（非好友群成员不单独进入通讯录）
  Future<void> loadGroups() async {
    if (!connected) return;
    try {
      final data = await WechatGroupService(appState.databaseService)
          .loadGroups();
      groups = data.groups;
      groupMemberships = data.memberGroups;
      memberOnlyUsernames = data.memberOnlyUsernames;
      groupMemberNames = data.memberNames;

      final sessionByUser = <String, ChatSession>{
        for (final s in sessions) s.username: s,
      };
      final infos = <String, YzContactInfo>{};
      for (final entry in groups.entries) {
        final g = entry.value;
        final s = sessionByUser[g.username];
        final lastStr = s == null
            ? ''
            : '${s.lastMessageTime.month.toString().padLeft(2, '0')}-${s.lastMessageTime.day.toString().padLeft(2, '0')} ${s.lastMessageTime.hour.toString().padLeft(2, '0')}:${s.lastMessageTime.minute.toString().padLeft(2, '0')}';
        infos[g.username] = YzContactInfo(
          key: g.username,
          displayName: g.name,
          alias: g.shortId,
          description: g.owner.isNotEmpty ? '群主 ${contactDisplayName(g.owner)}' : '',
          typeText: '微信群',
          relationText: '微信群',
          lastAt: lastStr,
          recentText: s?.displaySummary ?? '',
          messageCount: 0,
        );
      }
      groupInfos = infos;
    } catch (_) {}
  }

  Future<void> loadContacts() async {
    if (!connected) return;
    try {
      final assets = ContactLocalAssetsService(appState.databaseService);
      final results = await Future.wait<dynamic>([
        appState.databaseService.getAllContacts(
          includeStrangers: true,
          includeChatroomParticipants: true,
          includeOfficialAccounts: true,
        ),
        assets.loadContactMeta(),
        assets.loadLocalAvatars(),
        WechatGroupService(appState.databaseService).loadGroups(),
        appState.databaseService.getSelfProfile(),
      ]);
      final records = results[0] as List<ContactRecord>;
      final metaMap = results[1] as Map<String, ContactExtraMeta>;
      final avatarMap = results[2] as Map<String, Uint8List>;
      final groupData = results[3] as YzGroupData;
      final selfProfile = results[4] as ({String nickname, String avatarUrl});
      selfNickname = selfProfile.nickname;
      selfAvatarUrl = selfProfile.avatarUrl;
      _contactMeta = metaMap;
      if (avatarMap.isNotEmpty) _avatarBytes = avatarMap;
      groups = groupData.groups;
      groupMemberships = groupData.memberGroups;
      memberOnlyUsernames = groupData.memberOnlyUsernames;
      groupMemberNames = groupData.memberNames;

      final profiles = await db.getContactProfiles(profileId);
      final relations = await db.getAllContactGroups(profileId);
      final sessionByUser = <String, ChatSession>{
        for (final s in sessions) s.username: s,
      };
      final byKey = <String, YzContactInfo>{};
      final groupInfosMap = <String, YzContactInfo>{};
      for (final entry in groups.entries) {
        final g = entry.value;
        final s = sessionByUser[g.username];
        final lastStr = s == null
            ? ''
            : '${s.lastMessageTime.month.toString().padLeft(2, '0')}-${s.lastMessageTime.day.toString().padLeft(2, '0')} ${s.lastMessageTime.hour.toString().padLeft(2, '0')}:${s.lastMessageTime.minute.toString().padLeft(2, '0')}';
        groupInfosMap[g.username] = YzContactInfo(
          key: g.username,
          displayName: g.name,
          alias: g.shortId,
          description:
              g.owner.isNotEmpty ? '群主 ${groupMemberNames[g.owner] ?? g.owner}' : '',
          typeText: '微信群',
          relationText: '微信群',
          lastAt: lastStr,
          recentText: s?.displaySummary ?? '',
          updatedAt: s?.sortTimestamp ?? 0,
        );
      }
      groupInfos = groupInfosMap;

      for (final r in records) {
        // 通讯录只保留通讯录好友；非好友群成员归档到微信群中，不单独展示
        if (r.source != ContactRecognitionSource.friend) continue;
        final c = r.contact;
        final key = c.username;
        if (key.isEmpty) continue;
        final prof = profiles[key];
        final myRemark = prof?['my_remark'] as String? ?? '';
        final tags = db.decodeTags(prof?['tags_json'] as String? ?? '[]');
        final memo = prof?['memo'] as String? ?? '';
        final pinned = (prof?['pinned'] as int? ?? 0) == 1;
        final hidden = (prof?['hidden'] as int? ?? 0) == 1;
        final localGroups = relations[key] ?? const <String>[];
        final meta = metaMap[key];
        final sourceText = r.origin.label == '未知来源'
            ? r.source.label
            : '${r.origin.label} · ${r.source.label}';
        final pinyin = [
          c.remarkQuanPin,
          c.remarkPinYinInitial,
          c.quanPin,
          c.pinYinInitial,
        ].where((s) => s.isNotEmpty).join(' ');
        final s = sessionByUser[key];
        final lastStr = s == null
            ? ''
            : '${s.lastMessageTime.month.toString().padLeft(2, '0')}-${s.lastMessageTime.day.toString().padLeft(2, '0')} ${s.lastMessageTime.hour.toString().padLeft(2, '0')}:${s.lastMessageTime.minute.toString().padLeft(2, '0')}';
        final sig = (meta?.signature.isNotEmpty == true)
            ? meta!.signature
            : c.description;
        byKey[key] = YzContactInfo(
          key: key,
          displayName: myRemark.isNotEmpty
              ? myRemark
              : (c.displayName.isNotEmpty ? c.displayName : key),
          contact: c,
          myRemark: myRemark,
          tags: tags,
          wechatTags: meta?.wechatTags ?? const [],
          region: meta?.regionText ?? '',
          gender: meta?.genderText ?? '',
          signature: sig,
          memo: memo,
          nickName: c.nickName,
          alias: c.alias,
          description: sig,
          pinyin: pinyin,
          typeText: r.source.label,
          sourceText: sourceText,
          relationText: r.source.label,
          lastAt: lastStr,
          groupNames: localGroups,
          recentText: s?.displaySummary ?? '',
          avatarUrl: c.avatarUrl,
          pinned: pinned,
          hidden: hidden,
          updatedAt: s?.sortTimestamp ?? 0,
        );
      }
      contacts = byKey;
      contactsError = null;
      notifyListeners();
    } catch (e) {
      contactsError = '$e';
      notice = '整理通讯录失败：$e';
      notifyListeners();
    }
  }

  /// 根据 username 获取联系人卡片信息；通讯录未收录时回退查 contact 表或直接给最小资料。
  Future<YzContactInfo> ensureContactInfo(
    String username, {
    String fallbackName = '',
  }) async {
    final existing = contacts[username];
    if (existing != null) return existing;
    final isGroup = username.toLowerCase().contains('@chatroom');
    if (isGroup) {
      final gi = groupInfos[username];
      if (gi != null) return gi;
      if (groups.isEmpty) await loadGroups();
      final g = groups[username];
      ChatSession? s;
      for (final x in sessions) {
        if (x.username == username) {
          s = x;
          break;
        }
      }
      return YzContactInfo(
        key: username,
        displayName: g?.name ?? (fallbackName.isNotEmpty ? fallbackName : username),
        alias: g?.shortId ?? '',
        description: g != null && g.owner.isNotEmpty
            ? '群主 ${groupMemberNames[g.owner] ?? g.owner}'
            : '',
        typeText: '微信群',
        relationText: '微信群',
        recentText: s?.displaySummary ?? '',
      );
    }
    Contact? c;
    try {
      c = await appState.databaseService.getContact(username);
    } catch (_) {}
    var meta = _contactMeta[username];
    if (meta == null) {
      meta = (await ContactLocalAssetsService(appState.databaseService)
          .loadContactMeta())[username];
    }
    final memberName = groupMemberNames[username] ?? '';
    final display = memberName.isNotEmpty
        ? memberName
        : (c != null && c.displayName.isNotEmpty
            ? c.displayName
            : (fallbackName.isNotEmpty ? fallbackName : username));
    final isMemberOnly = memberOnlyUsernames.contains(username);
    return YzContactInfo(
      key: username,
      displayName: display,
      contact: c,
      nickName: c?.nickName ?? '',
      alias: c?.alias ?? '',
      description: (meta?.signature.isNotEmpty ?? false)
          ? meta!.signature
          : (c?.description ?? ''),
      signature: meta?.signature ?? '',
      region: meta?.regionText ?? '',
      gender: meta?.genderText ?? '',
      wechatTags: meta?.wechatTags ?? const [],
      avatarUrl: c?.avatarUrl ?? '',
      typeText: isMemberOnly ? '群成员' : '联系人',
      relationText: isMemberOnly ? '微信群成员（非好友）' : '未入通讯录',
    );
  }

  /// 按需加载好友卡片最近聊天、媒体文件与消息总数（真实查询消息库）
  Future<YzContactActivity> loadContactActivity(String username) async {
    if (!connected || username.isEmpty) {
      return const YzContactActivity(loaded: true);
    }
    final hasDirect = sessions.any((s) => s.username == username);
    try {
      if (hasDirect) {
        final count = await appState.databaseService.getMessageCount(username);
        final fetched = await appState.databaseService
            .getMessages(username, limit: 300, offset: 0);
        final media = fetched
            .where((m) => !m.isSystemLike && _isMediaOrFileMessage(m))
            .take(40)
            .toList();
        return YzContactActivity(
          loaded: true,
          hasDirectSession: true,
          messageCount: count,
          recentMessages: fetched.take(30).toList(),
          mediaMessages: media,
        );
      }
      final sent = await appState.databaseService
          .getRecentMessagesBySender(username, limit: 30);
      final media = sent
          .where((m) => !m.isSystemLike && _isMediaOrFileMessage(m))
          .toList();
      return YzContactActivity(
        loaded: true,
        hasDirectSession: false,
        messageCount: 0,
        recentMessages: sent.take(20).toList(),
        mediaMessages: media.take(30).toList(),
      );
    } catch (e) {
      return YzContactActivity(
        loaded: true,
        hasDirectSession: hasDirect,
        error: '$e',
      );
    }
  }

  static bool _isMediaOrFileMessage(Message m) {
    return m.isImageMessage ||
        m.isVideoMessage ||
        m.isVoiceMessage ||
        _fileMessageTypes.contains(m.localType);
  }

  /// 跳转到某联系人的单聊会话（聊天页内定位）
  Future<void> openContactChat(String username) async {
    setModule(YzModule.chat);
    await selectSession(username);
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
    final contactKeys = <String, String>{};
    final linksByCanonical = <String, Map<String, dynamic>>{};

    void putAsset(Map<String, dynamic> row, {Message? message, String? sessionId}) {
      final key = row['asset_key'] as String;
      assets[key] = row;
      if (message != null) {
        messageIndex[key] = message;
        final senderId = message.isSend == 1
            ? (message.myWxid ?? '')
            : ((message.senderUsername ?? '').isNotEmpty
                ? message.senderUsername!
                : ((sessionId != null && !sessionId.contains('@chatroom'))
                    ? sessionId
                    : ''));
        if (senderId.isNotEmpty) contactKeys[key] = senderId;
      }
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
            putAsset(row, message: m, sessionId: s.username);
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
              sessionId: s.username,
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
            contactKey: contactKeys[row['asset_key'] as String],
            senderUsername: contactKeys[row['asset_key'] as String] ?? '',
            updatedAt: _parseAssetTimeSec(row['time'] as String? ?? ''),
          ),
        )
        .toList()
      ..sort((a, b) {
        final ts = b.updatedAt.compareTo(a.updatedAt);
        return ts != 0 ? ts : a.name.compareTo(b.name);
      });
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
      if (libraryChip == '未存好' && isSaved(it.id)) return false;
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
            updatedAt: _parseAssetTimeSec(row['time'] as String? ?? ''),
          ),
        );
      }
    }
    // 统一按最近更新时间倒序（不是默认/字典序）
    result.sort((a, b) {
      final ts = b.updatedAt.compareTo(a.updatedAt);
      return ts != 0 ? ts : a.name.compareTo(b.name);
    });
    return result;
  }

  static int _parseAssetTimeSec(String raw) {
    final m = RegExp(
            r'(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?')
        .firstMatch(raw);
    if (m != null) {
      return DateTime(
              int.parse(m.group(1)!),
              int.parse(m.group(2)!),
              int.parse(m.group(3)!),
              int.parse(m.group(4) ?? '0'),
              int.parse(m.group(5) ?? '0'),
              int.parse(m.group(6) ?? '0'))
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
