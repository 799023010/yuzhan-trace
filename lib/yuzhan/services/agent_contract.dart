// 语栈智能体只读契约（P2-8）
// 纪律：所有工具默认关闭、逐项授权；只读，不改写微信原始缓存、不静默外发；
// 大批量读取与整理导出必须经人工确认，超时默认拒绝；对外文案一律说人话。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../../models/chat_session.dart';
import '../../models/message.dart';
import '../../providers/app_state.dart';
import '../../services/database_service.dart';
import '../models.dart';
import '../state.dart';
import 'workspace_db.dart';

/// 智能体只读工具契约。
///
/// 调用方必须先获得用户授权（总开关 + 单项工具开关），且所有工具默认关闭。
/// 授权状态持久化在侧车 workspace_meta；调用记录只追加、不在界面提供删除入口。
class YzAgentContract {
  YzAgentContract(
    this.controller, {
    this.confirmTimeout = const Duration(seconds: 60),
    this.caller = 'agent',
  });

  final YuzhanController controller;
  final Duration confirmTimeout;
  /// 审计记录中的调用来源：界面授权为 agent，只读 stdio 服务为 mcp。
  final String caller;

  AppState get _app => controller.appState;
  DatabaseService get _database => _app.databaseService;
  WorkspaceDb get _workspace => controller.db;

  // ---- 工具清单 ----
  static const String toolListProfiles = 'list_profiles';
  static const String toolListSessions = 'list_sessions';
  static const String toolSearchMessages = 'search_messages';
  static const String toolGetContext = 'get_context';
  static const String toolListMedia = 'list_media';
  static const String toolGetOriginalFile = 'get_original_file';
  static const String toolExportBundle = 'export_bundle';

  /// 工单模块尚未建设，仅预留签名，永不启用。
  static const String toolGetTicketContext = 'get_ticket_context';

  static const List<String> implementedTools = [
    toolListProfiles,
    toolListSessions,
    toolSearchMessages,
    toolGetContext,
    toolListMedia,
    toolGetOriginalFile,
    toolExportBundle,
  ];

  static const List<String> reservedTools = [toolGetTicketContext];

  /// 可授权的 7 个只读工具（预留接口不含在内）。
  List<String> get tools => List<String>.unmodifiable(implementedTools);

  /// 全部声明过的工具（含未启用的工单预留接口），供设置页逐项展示。
  List<String> get declaredTools =>
      List<String>.unmodifiable([...implementedTools, ...reservedTools]);

  /// 前台说人话的只读说明（不含技术词）。
  static const Map<String, String> toolDescriptions = {
    toolListProfiles: '查看当前可用的账号档案名称',
    toolListSessions: '查看会话名称与最近消息摘要',
    toolSearchMessages: '按关键词查找聊天内容',
    toolGetContext: '查看某条消息前后的聊天内容',
    toolListMedia: '查看已收好的图片与聊天中的文件、语音',
    toolGetOriginalFile: '查看已收好文件在本机的位置',
    toolExportBundle: '整理所选内容供你确认后导出（不会自动发送）',
    toolGetTicketContext: '工单相关上下文（尚未开放）',
  };

  /// 各工具所需字段，供授权说明展示。
  static const Map<String, List<String>> toolFields = {
    toolListProfiles: [],
    toolListSessions: ['limit', 'offset', 'query'],
    toolSearchMessages: ['query', 'limit', 'offset', 'sessionId'],
    toolGetContext: ['sessionId', 'anchor', 'before', 'after'],
    toolListMedia: ['sessionId', 'kind', 'limit', 'offset', 'scanSessions'],
    toolGetOriginalFile: [
      'id',
      'sessionId',
      'messageId',
      'includeOriginalPath',
    ],
    toolExportBundle: ['sessionIds', 'limit', 'includeMedia'],
    toolGetTicketContext: ['ticketId'],
  };

  String describeTool(String tool) => toolDescriptions[tool] ?? '未开放的能力';

  // ---- 授权状态（持久化在 workspace_meta） ----
  static const String _metaMaster = 'agent.master_enabled';
  static const String _metaDesensitize = 'agent.desensitize';
  static const String _metaAudit = 'agent.audit_log';
  static const int _maxAuditEntries = 500;

  String _metaToolKey(String tool) => 'agent.tool.$tool';

  Future<void> _ensureOpen() async {
    await _workspace.open();
  }

  Future<String?> _readMeta(String key) async {
    await _ensureOpen();
    return _workspace.getMeta(key);
  }

  Future<void> _writeMeta(String key, String value) async {
    await _ensureOpen();
    await _workspace.setMeta(key, value);
  }

  /// 供 MCP 服务读取独立总开关（默认关闭，且不影响界面智能体开关）。
  Future<String?> readMeta(String key) => _readMeta(key);

  /// MCP stdio 连接总开关，默认关闭；关闭时服务不启动、已运行的连接也会停止响应。
  static const String metaMcpEnabled = 'agent.mcp_enabled';

  Future<bool> isMcpEnabled() async =>
      (await _readMeta(metaMcpEnabled)) == '1' && await isMasterEnabled();

  Future<void> setMcpEnabled(bool enabled) async {
    await _writeMeta(metaMcpEnabled, enabled ? '1' : '0');
  }

  /// 统一会话可见性：与前台一致，排除系统隐藏、本机隐藏与彻底删除的会话。
  Future<List<ChatSession>> _visibleSessions() async {
    final raw = await _database.getSessions();
    final list = raw
        .where(
          (s) =>
              !s.isHiddenSession &&
              !controller.hiddenSessions.contains(s.username) &&
              !controller.deletedSessions.contains(s.username),
        )
        .toList()
      ..sort((a, b) => b.sortTimestamp.compareTo(a.sortTimestamp));
    return list;
  }

  /// 智能体总开关，默认关闭。开启须由界面 Dialog 确认。
  Future<bool> isMasterEnabled() async => (await _readMeta(_metaMaster)) == '1';

  Future<void> setMasterEnabled(
    bool enabled, {
    Future<bool> Function(String action)? confirm,
  }) async {
    if (enabled && confirm != null) {
      final ok = await _requestConfirm(
        '允许开启智能体只读能力吗？仅可读取已收好的本机内容与媒体信息，不会自动发送，也不会改动原件',
        confirm,
      );
      if (!ok) return;
    }
    await _writeMeta(_metaMaster, enabled ? '1' : '0');
  }

  /// 单项工具是否已授权；总开关关闭或工具未授权时都返回 false。
  Future<bool> isToolEnabled(String tool) async {
    if (!implementedTools.contains(tool)) return false;
    if (!await isMasterEnabled()) return false;
    return (await _readMeta(_metaToolKey(tool))) == '1';
  }

  /// 逐项开关，默认关闭。传入 confirm 时须人工确认，超时默认拒绝。
  Future<void> setToolEnabled(
    String tool,
    bool enabled, {
    Future<bool> Function(String action)? confirm,
  }) async {
    if (reservedTools.contains(tool)) {
      throw UnsupportedError('工单模块尚未建设，该接口未启用');
    }
    if (!implementedTools.contains(tool)) {
      throw ArgumentError('不支持的工具: $tool');
    }
    if (confirm != null) {
      final ok = await _requestConfirm(
        enabled
            ? '允许开启「${describeTool(tool)}」吗？仅只读，不会改动原件'
            : '关闭「${describeTool(tool)}」吗？',
        confirm,
      );
      if (!ok) return;
    }
    await _writeMeta(_metaToolKey(tool), enabled ? '1' : '0');
  }

  /// 一键全部关闭并撤销所有授权（审计记录保留，不提供删除入口）。
  Future<void> revokeAll() async {
    await _writeMeta(_metaMaster, '0');
    for (final tool in implementedTools) {
      await _writeMeta(_metaToolKey(tool), '0');
    }
  }

  /// 敏感信息脱敏，默认开启。
  Future<bool> isDesensitizeEnabled() async =>
      (await _readMeta(_metaDesensitize)) != '0';

  Future<void> setDesensitizeEnabled(bool enabled) async {
    await _writeMeta(_metaDesensitize, enabled ? '1' : '0');
  }

  /// 只读调用入口。
  ///
  /// [confirm] 由界面提供人工确认；大批量读取与整理导出必须经过它，
  /// 超时或抛错一律按拒绝处理。
  Future<Map<String, dynamic>> invoke(
    String tool,
    Map<String, dynamic> args, {
    required Future<bool> Function(String action) confirm,
  }) async {
    final at = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await _loadAudit();
    Map<String, dynamic> result;
    try {
      if (reservedTools.contains(tool)) {
        result = _fail('工单模块尚未建设，该接口未启用');
      } else if (!implementedTools.contains(tool)) {
        result = _fail('不支持这个操作');
      } else if (!await isToolEnabled(tool)) {
        result = _fail('这项能力还未授权，请先允许后再使用');
      } else if (!_database.isConnected && tool != toolListProfiles) {
        result = _fail('还没有打开账号内容');
      } else {
        result = await _dispatch(tool, args, confirm);
      }
    } catch (_) {
      result = _fail('读取时遇到问题，请稍后重试');
    }
    await _recordAudit(at, tool, args, result);
    if (result['ok'] != true) return result;
    return await isDesensitizeEnabled() ? _applyDesensitize(result) : result;
  }

  // ---- 审计（只追加，界面不可删） ----
  List<Map<String, dynamic>> _audit = [];
  bool _auditLoaded = false;

  List<Map<String, dynamic>> get auditLog =>
      List<Map<String, dynamic>>.unmodifiable(_audit);

  Future<void> _loadAudit() async {
    if (_auditLoaded) return;
    _auditLoaded = true;
    try {
      final raw = await _readMeta(_metaAudit);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _audit = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {
      _audit = [];
    }
  }

  Future<void> _recordAudit(
    int at,
    String tool,
    Map<String, dynamic> args,
    Map<String, dynamic> result,
  ) async {
    final keys = args.keys.toList()..sort();
    final entry = <String, dynamic>{
      'at': at,
      'tool': tool,
      'caller': caller,
      'argsSummary': keys,
      'resultCount': _countResults(result),
      'ok': result['ok'] == true,
    };
    if (result['ok'] != true) {
      entry['reason'] = result['reason'] ?? '';
    }
    _audit.add(entry);
    if (_audit.length > _maxAuditEntries) {
      _audit.removeRange(0, _audit.length - _maxAuditEntries);
    }
    try {
      await _writeMeta(_metaAudit, jsonEncode(_audit));
    } catch (_) {}
  }

  int _countResults(Map<String, dynamic> result) {
    int count(Map<String, dynamic> m) {
      var total = 0;
      for (final entry in m.entries) {
        if (entry.value is List) total += (entry.value as List).length;
      }
      final bundle = m['bundle'];
      if (bundle is Map) {
        for (final v in bundle.values) {
          if (v is List) total += v.length;
        }
      }
      return total;
    }

    return count(result);
  }

  // ---- 分发 ----
  Future<Map<String, dynamic>> _dispatch(
    String tool,
    Map<String, dynamic> args,
    Future<bool> Function(String action) confirm,
  ) async {
    switch (tool) {
      case toolListProfiles:
        return _listProfiles();
      case toolListSessions:
        return _listSessions(args, confirm);
      case toolSearchMessages:
        return _searchMessages(args, confirm);
      case toolGetContext:
        return _getContext(args, confirm);
      case toolListMedia:
        return _listMedia(args, confirm);
      case toolGetOriginalFile:
        return _getOriginalFile(args, confirm);
      case toolExportBundle:
        return _exportBundle(args, confirm);
      default:
        return _fail('不支持这个操作');
    }
  }

  // ---- 各只读工具实现 ----

  /// 只返回本机档案别名，不暴露账号标识与目录位置。
  Future<Map<String, dynamic>> _listProfiles() async {
    final authorized = <String>[];
    for (final tool in implementedTools) {
      if ((await _readMeta(_metaToolKey(tool))) == '1') {
        authorized.add(tool);
      }
    }
    return _ok({
      'profiles': [
        {
          'id': 'current',
          'label': '当前账号',
          'active': true,
          'authorizedTools': authorized,
        },
      ],
      'count': 1,
    });
  }

  Future<Map<String, dynamic>> _listSessions(
    Map<String, dynamic> args,
    Future<bool> Function(String action) confirm,
  ) async {
    final limit = _intArg(args, 'limit', def: 50, min: 1, max: 200);
    final offset = _intArg(args, 'offset', def: 0, min: 0, max: 100000);
    final query = (_strArg(args, 'query') ?? '').trim().toLowerCase();
    final all = _boolArg(args, 'all');

    if (all || limit > 100) {
      if (!await _requestConfirm('允许读取更多会话列表吗？', confirm)) {
        return _denied('未获得确认，已取消读取');
      }
    }

    final list = await _visibleSessions();
    final filtered = query.isEmpty
        ? list
        : list
              .where(
                (s) =>
                    controller
                        .contactDisplayName(s.username)
                        .toLowerCase()
                        .contains(query) ||
                    s.displaySummary.toLowerCase().contains(query),
              )
              .toList();
    final total = filtered.length;
    final slice = offset >= total
        ? <dynamic>[]
        : filtered.skip(offset).take(limit).toList();
    final sessions = slice.map((s) {
      return <String, dynamic>{
        'sessionId': s.username,
        'title': controller.contactDisplayName(s.username),
        'type': s.typeDescription,
        'summary': s.displaySummary,
        'lastTime': _fmtTime(s.lastTimestamp),
        'lastTimestamp': s.lastTimestamp,
      };
    }).toList();
    return _ok({
      'sessions': sessions,
      'count': sessions.length,
      'total': total,
      'offset': offset,
    });
  }

  Future<Map<String, dynamic>> _searchMessages(
    Map<String, dynamic> args,
    Future<bool> Function(String action) confirm,
  ) async {
    final query = (_strArg(args, 'query') ?? '').trim();
    if (query.isEmpty) return _fail('请给出要找的内容');
    final limit = _intArg(args, 'limit', def: 50, min: 1, max: 200);
    final offset = _intArg(args, 'offset', def: 0, min: 0, max: 100000);
    final sessionId = _strArg(args, 'sessionId') ?? '';

    if (limit > 100) {
      if (!await _requestConfirm('允许查找更多聊天内容吗？', confirm)) {
        return _denied('未获得确认，已取消查找');
      }
    }

    // 全库检索：走 DatabaseService.searchMessages，限制单次读取上限
    final fetchLimit = (limit + offset).clamp(1, 200);
    final found = await _database.searchMessages(query, limit: fetchLimit);
    final visible = {
      for (final s in await _visibleSessions()) s.username,
    };
    final filtered = found
        .where(
          (m) =>
              visible.contains(m.source) &&
              (sessionId.isEmpty ||
                  m.source == sessionId ||
                  m.senderUsername == sessionId),
        )
        .toList();
    final total = filtered.length;
    final slice = offset >= total
        ? <Message>[]
        : filtered.skip(offset).take(limit).toList();
    final messages = slice
        .map((m) => _messageMap(m, sessionId: m.source))
        .toList();
    return _ok({
      'query': query,
      'messages': messages,
      'count': messages.length,
      'total': total,
      'offset': offset,
    });
  }

  Future<Map<String, dynamic>> _getContext(
    Map<String, dynamic> args,
    Future<bool> Function(String action) confirm,
  ) async {
    final sessionId = (_strArg(args, 'sessionId') ?? '').trim();
    if (sessionId.isEmpty) return _fail('请先指定一个会话');
    final before = _intArg(args, 'before', def: 10, min: 0, max: 50);
    final after = _intArg(args, 'after', def: 10, min: 0, max: 50);
    final total = await _database.getMessageCount(sessionId);
    if (total <= 0) {
      return _ok({
        'sessionId': sessionId,
        'messages': <Map<String, dynamic>>[],
        'count': 0,
        'hasMoreBefore': false,
        'hasMoreAfter': false,
      });
    }

    final anchorRaw = args['anchor'] ?? args['messageId'];
    int descIndex;
    if (anchorRaw != null) {
      final anchorId = _parseLocalId(anchorRaw);
      if (anchorId == null) return _fail('没有找到这条消息');
      const pageSize = 50;
      final maxPages = ((total / pageSize).ceil()).clamp(1, 40);
      var hit = -1;
      for (var page = 0; page < maxPages; page++) {
        final rows = await _database.getMessages(
          sessionId,
          limit: pageSize,
          offset: page * pageSize,
        );
        final idx = rows.indexWhere((m) => m.localId == anchorId);
        if (idx >= 0) {
          hit = page * pageSize + idx;
          break;
        }
        if (rows.length < pageSize) break;
      }
      if (hit < 0) return _fail('没有找到这条消息');
      descIndex = hit;
    } else {
      descIndex = _intArg(args, 'offset', def: 0, min: 0, max: total - 1);
    }

    if (before + after + 1 > 50) {
      if (!await _requestConfirm('允许读取较多前后聊天内容吗？', confirm)) {
        return _denied('未获得确认，已取消读取');
      }
    }

    // 后端按时间倒序返回：offset 越小越新
    final start = (descIndex - after) < 0 ? 0 : descIndex - after;
    final end = (descIndex + before + 1) > total
        ? total
        : descIndex + before + 1;
    final rows = await _database.getMessages(
      sessionId,
      limit: end - start,
      offset: start,
    );
    final messages = rows.reversed
        .map((m) => _messageMap(m, sessionId: sessionId))
        .toList();
    return _ok({
      'sessionId': sessionId,
      'messages': messages,
      'count': messages.length,
      'anchorIndex': end - 1 - descIndex,
      'hasMoreBefore': end < total,
      'hasMoreAfter': start > 0,
    });
  }

  Future<Map<String, dynamic>> _listMedia(
    Map<String, dynamic> args,
    Future<bool> Function(String action) confirm,
  ) async {
    final kind = (_strArg(args, 'kind') ?? 'all').toLowerCase();
    final limit = _intArg(args, 'limit', def: 50, min: 1, max: 200);
    final offset = _intArg(args, 'offset', def: 0, min: 0, max: 100000);
    final sessionId = (_strArg(args, 'sessionId') ?? '').trim();
    final scanSessions = _boolArg(args, 'scanSessions');

    if (limit > 100) {
      if (!await _requestConfirm('允许读取更多媒体条目吗？', confirm)) {
        return _denied('未获得确认，已取消读取');
      }
    }

    final items = <Map<String, dynamic>>[];
    final seen = <String>{};
    void add(Map<String, dynamic> item) {
      final id = item['id'] as String;
      if (!seen.add(id)) return;
      final k = item['kind'] as String;
      if (kind != 'all' && kind != k) return;
      items.add(item);
    }

    // 1) 已在本机收好的图片副本（只读内存清单，不触碰原件目录）
    for (final f in _app.imageFiles) {
      final localPath = f.decryptedPath;
      if (localPath.isEmpty || !await File(localPath).exists()) continue;
      final name = p.basename(localPath);
      add({
        'id': 'img_${p.basenameWithoutExtension(localPath)}',
        'kind': 'image',
        'name': name,
        'size': f.fileSize,
        'time': '',
        'sessionId': '',
        'sender': '',
        'path': localPath,
        'source': 'localCopy',
      });
    }

    // 2) 消息扫描：默认只扫指定单会话；跨会话扫描须人工确认
    final scanIds = <String>[];
    if (sessionId.isNotEmpty) {
      scanIds.add(sessionId);
    } else if (scanSessions) {
      if (!await _requestConfirm('允许逐个查看会话中的媒体消息吗？', confirm)) {
        return _denied('未获得确认，已取消读取');
      }
      final top = await _visibleSessions();
      final maxScan = _intArg(
        args,
        'maxScanSessions',
        def: 10,
        min: 1,
        max: 20,
      );
      scanIds.addAll(top.take(maxScan).map((s) => s.username));
    }

    for (final sid in scanIds) {
      final rows = await _database.getMessages(sid, limit: 100, offset: 0);
      for (final m in rows) {
        final mediaKind = _mediaKindOf(m);
        if (mediaKind.isEmpty) continue;
        add({
          'id': 'msg_${sid}_${m.localId}_${m.createTime}',
          'kind': mediaKind,
          'name': _messageFileName(m),
          'size': _xmlInt(m, 'totallen'),
          'time': _fmtTime(m.createTime),
          'sessionId': sid,
          'sender': m.isSend == 1 ? '我' : (m.senderUsername ?? ''),
          'path': _localImagePathFor(m),
          'source': 'message',
        });
      }
    }

    final total = items.length;
    final slice = offset >= total
        ? <Map<String, dynamic>>[]
        : items.skip(offset).take(limit).toList();
    return _ok({
      'items': slice,
      'count': slice.length,
      'total': total,
      'offset': offset,
      'scannedSessions': scanIds.length,
    });
  }

  /// 只读定位本机已收好副本；默认不接触原件目录。
  /// 仅当显式要求 includeOriginalPath 且人工确认后，才给出原件只读位置。
  Future<Map<String, dynamic>> _getOriginalFile(
    Map<String, dynamic> args,
    Future<bool> Function(String action) confirm,
  ) async {
    final key = (_strArg(args, 'id') ?? _strArg(args, 'fileKey') ?? '').trim();
    final sessionId = (_strArg(args, 'sessionId') ?? '').trim();
    final includeOriginal = _boolArg(args, 'includeOriginalPath');
    final profileId = await _profileId();
    final docs = await _app.configService.getDocumentsPath();

    String? path;
    String name = '';
    String source = '';
    int sizeBytes = 0;

    // 1) 侧车记录的已收好副本
    if (key.isNotEmpty) {
      final saved = await _workspace.getSavedFiles(profileId);
      final rel = saved[key];
      if (rel != null && rel.isNotEmpty && docs != null) {
        final candidate = p.join(docs, rel);
        if (await File(candidate).exists()) {
          path = candidate;
          name = p.basename(candidate);
          sizeBytes = await File(candidate).length();
          source = 'localCopy';
        }
      }
    }

    // 2) 已扫描的本机图片副本
    if (path == null && key.isNotEmpty) {
      for (final f in _app.imageFiles) {
        final localPath = f.decryptedPath;
        if (localPath.isEmpty) continue;
        final base = p.basenameWithoutExtension(localPath);
        if (key == 'img_$base' || key == base || key == f.fileName) {
          if (await File(localPath).exists()) {
            path = localPath;
            name = p.basename(localPath);
            sizeBytes = f.fileSize;
            source = 'localCopy';
            break;
          }
        }
      }
    }

    // 3) 显式请求原件位置：须人工确认，只读不改
    if (path == null &&
        includeOriginal &&
        args['messageId'] != null &&
        sessionId.isNotEmpty) {
      if (!await _requestConfirm('允许只读查看这份文件的位置吗？不会改动原件，也不会自动发送', confirm)) {
        return _denied('未获得确认，已取消读取');
      }
      final mid = _parseLocalId(args['messageId']!);
      if (mid != null) {
        final rows = await _database.getMessages(
          sessionId,
          limit: 50,
          offset: 0,
        );
        for (final m in rows) {
          if (m.localId != mid) continue;
          final item = YzLibraryItem(
            id: 'msg_${sessionId}_${m.localId}_${m.createTime}',
            kind: _mediaKindOf(m).isEmpty ? 'file' : _mediaKindOf(m),
            name: _messageFileName(m),
            text: m.displayContent,
            sender: m.isSend == 1 ? '我' : (m.senderUsername ?? ''),
            session: controller.contactDisplayName(sessionId),
            sessionId: sessionId,
            time: _fmtTime(m.createTime),
            message: m,
          );
          final target = await controller.previewService.resolve(
            item,
            profileId,
          );
          if (target.path.isNotEmpty && await File(target.path).exists()) {
            path = target.path;
            name = target.name;
            sizeBytes = await File(target.path).length();
            final isLocal =
                docs != null &&
                p
                    .normalize(target.path)
                    .toLowerCase()
                    .startsWith(p.normalize(docs).toLowerCase());
            source = isLocal ? 'localCopy' : 'original';
          }
          break;
        }
      }
    }

    if (path == null) {
      return _fail('还没有这份文件的本机副本，请先把它存好');
    }
    return _ok({
      'id': key.isNotEmpty ? key : '${sessionId}_${args['messageId']}',
      'name': name,
      'path': path,
      'source': source,
      'sizeBytes': sizeBytes,
      'sent': false,
    });
  }

  /// 整理导出：必须人工确认且超时默认拒绝；只在本机返回结构化结果，绝不外发。
  Future<Map<String, dynamic>> _exportBundle(
    Map<String, dynamic> args,
    Future<bool> Function(String action) confirm,
  ) async {
    const int maxSessions = 10;
    const int maxTotalMessages = 500;
    const int maxMedia = 100;

    final rawIds = args['sessionIds'];
    final perSessionLimit = _intArg(args, 'limit', def: 50, min: 1, max: 200);
    final includeMedia = _boolArg(args, 'includeMedia', def: true);

    final sorted = await _visibleSessions();
    final byName = {for (final s in sorted) s.username: s};

    final wanted = <String>[];
    if (rawIds is List && rawIds.isNotEmpty) {
      for (final v in rawIds) {
        if (v is String && byName.containsKey(v) && !wanted.contains(v)) {
          wanted.add(v);
        }
      }
    } else {
      wanted.addAll(sorted.take(3).map((s) => s.username));
    }
    if (wanted.isEmpty) return _fail('没有可整理的会话');
    if (wanted.length > maxSessions ||
        wanted.length * perSessionLimit > maxTotalMessages) {
      return _fail('一次整理的范围太大，请缩小后再试');
    }

    if (!await _requestConfirm(
      '允许整理并导出这 ${wanted.length} 个会话的内容吗？只在本机生成，不会自动发送',
      confirm,
    )) {
      return _denied('未获得确认，已取消整理导出');
    }

    final sessionSummaries = <Map<String, dynamic>>[];
    final allMessages = <Map<String, dynamic>>[];
    for (final sid in wanted.take(maxSessions)) {
      final s = byName[sid]!;
      sessionSummaries.add({
        'sessionId': sid,
        'title': controller.contactDisplayName(sid),
        'type': s.typeDescription,
        'lastTime': _fmtTime(s.lastTimestamp),
      });
      final rows = await _database.getMessages(
        sid,
        limit: perSessionLimit,
        offset: 0,
      );
      for (final m in rows) {
        if (allMessages.length >= maxTotalMessages) break;
        allMessages.add(_messageMap(m, sessionId: sid));
      }
    }

    final media = <Map<String, dynamic>>[];
    if (includeMedia) {
      for (final f in _app.imageFiles) {
        if (media.length >= maxMedia) break;
        final localPath = f.decryptedPath;
        if (localPath.isEmpty || !await File(localPath).exists()) continue;
        media.add({
          'id': 'img_${p.basenameWithoutExtension(localPath)}',
          'kind': 'image',
          'name': p.basename(localPath),
          'size': f.fileSize,
          'path': localPath,
          'source': 'localCopy',
        });
      }
    }

    return _ok({
      'bundle': {
        'createdAt': _fmtTime(DateTime.now().millisecondsSinceEpoch ~/ 1000),
        'scope': {'sessionIds': wanted, 'perSessionLimit': perSessionLimit},
        'sessions': sessionSummaries,
        'messages': allMessages,
        'media': media,
      },
      'count': allMessages.length,
      'sent': false,
      'note': '仅在本机整理返回，未发送',
    });
  }

  // ---- 通用辅助 ----

  Future<String> _profileId() async {
    if (controller.profileId.isNotEmpty) return controller.profileId;
    return _workspace.getProfileId();
  }

  Future<bool> _requestConfirm(
    String action,
    Future<bool> Function(String action) confirm,
  ) async {
    try {
      return await confirm(
        action,
      ).timeout(confirmTimeout, onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _ok(Map<String, dynamic> data) => <String, dynamic>{
    'ok': true,
    ...data,
  };

  Map<String, dynamic> _fail(String reason) => <String, dynamic>{
    'ok': false,
    'reason': reason,
  };

  Map<String, dynamic> _denied(String reason) => <String, dynamic>{
    'ok': false,
    'reason': reason,
    'denied': true,
  };

  String? _strArg(Map<String, dynamic> args, String key) {
    final v = args[key];
    if (v == null) return null;
    if (v is String) return v;
    return v.toString();
  }

  int _intArg(
    Map<String, dynamic> args,
    String key, {
    required int def,
    required int min,
    required int max,
  }) {
    final raw = args[key];
    int? v;
    if (raw is int) {
      v = raw;
    } else if (raw is num) {
      v = raw.toInt();
    } else if (raw is String) {
      v = int.tryParse(raw.trim());
    }
    if (v == null) return def;
    if (v < min) return min;
    if (v > max) return max;
    return v;
  }

  bool _boolArg(Map<String, dynamic> args, String key, {bool def = false}) {
    final raw = args[key];
    if (raw == null) return def;
    if (raw is bool) return raw;
    if (raw is num) return raw != 0;
    if (raw is String) {
      final s = raw.trim().toLowerCase();
      if (s == 'true' || s == '1' || s == 'yes') return true;
      if (s == 'false' || s == '0' || s == 'no') return false;
    }
    return def;
  }

  int? _parseLocalId(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) {
      final direct = int.tryParse(raw.trim());
      if (direct != null) return direct;
      final m = RegExp(r'_(\d+)_(\d+)$').firstMatch(raw.trim());
      if (m != null) return int.tryParse(m.group(1)!);
    }
    return null;
  }

  String _fmtTime(int epochSec) {
    if (epochSec <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> _messageMap(Message m, {String sessionId = ''}) {
    final sid = sessionId.isNotEmpty
        ? sessionId
        : (m.source.isNotEmpty ? m.source : '');
    return <String, dynamic>{
      'id': 'msg_${sid}_${m.localId}_${m.createTime}',
      'messageId': m.localId,
      'sessionId': sid,
      'sender': m.isSend == 1 ? '我' : (m.senderUsername ?? ''),
      'text': m.displayContent,
      'type': m.typeDescription,
      'time': _fmtTime(m.createTime),
      'timestamp': m.createTime,
      'isMine': m.isSend == 1,
    };
  }

  String _mediaKindOf(Message m) {
    if (m.isImageMessage) return 'image';
    if (m.isVoiceMessage) return 'voice';
    if (m.isVideoMessage) return 'video';
    const fileTypes = [25769803825, 34359738417, 103079215153];
    if (fileTypes.contains(m.localType)) return 'file';
    final xml = m.compressContent.isNotEmpty
        ? m.compressContent
        : m.messageContent;
    if (xml.contains('<appmsg') && _xmlValue(xml, 'title').isNotEmpty) {
      return 'file';
    }
    return '';
  }

  String _messageFileName(Message m) {
    final xml = m.compressContent.isNotEmpty
        ? m.compressContent
        : m.messageContent;
    final title = _xmlValue(xml, 'title');
    if (title.isNotEmpty) return title;
    if (m.isImageMessage) {
      return '图片_${m.imageMd5?.substring(0, 8) ?? m.localId}.jpg';
    }
    if (m.isVoiceMessage) return '语音消息_${m.localId}';
    if (m.isVideoMessage) return '视频消息_${m.localId}';
    return '消息_${m.localId}';
  }

  String _xmlValue(String xml, String tag) {
    final match = RegExp('<$tag[^>]*>([^<]*)</$tag>').firstMatch(xml);
    return match?.group(1)?.trim() ?? '';
  }

  int _xmlInt(Message m, String tag) {
    final raw = _xmlValue(
      m.compressContent.isNotEmpty ? m.compressContent : m.messageContent,
      tag,
    );
    return int.tryParse(raw) ?? 0;
  }

  /// 只匹配已经在本机收好的图片副本，绝不返回原件目录位置。
  String _localImagePathFor(Message m) {
    final md5 = m.imageMd5?.toLowerCase();
    final dat = m.imageDatName?.toLowerCase();
    if (md5 == null && dat == null) return '';
    for (final f in _app.imageFiles) {
      final local = f.decryptedPath;
      if (local.isEmpty) continue;
      final hay = '${f.fileName} $local'.toLowerCase();
      if ((md5 != null && hay.contains(md5)) ||
          (dat != null && hay.contains(dat))) {
        return local;
      }
    }
    return '';
  }

  // ---- 敏感信息脱敏 ----
  static const Set<String> _sensitiveKeys = {
    'text',
    'content',
    'summary',
    'title',
    'name',
    'sender',
    'preview',
    'description',
    'displayName',
    'label',
    'note',
  };

  static final RegExp _wxidRe = RegExp(r'wxid_[A-Za-z0-9_-]{3,}');
  static final RegExp _idCardRe = RegExp(r'(?<!\d)\d{17}[\dXx](?!\d)');
  static final RegExp _bankCardRe = RegExp(r'(?<!\d)\d{16,19}(?!\d)');
  static final RegExp _phoneRe = RegExp(r'(?<!\d)1[3-9]\d{9}(?!\d)');

  Map<String, dynamic> _applyDesensitize(Map<String, dynamic> result) {
    var masked = false;
    final out = _maskValue(result, () => masked = true);
    if (masked && out is Map<String, dynamic>) {
      out['desensitized'] = true;
    }
    return out is Map<String, dynamic> ? out : result;
  }

  Object? _maskValue(Object? value, void Function() mark) {
    if (value is String) return _maskText(value, mark);
    if (value is List) {
      return value.map((e) => _maskValue(e, mark)).toList();
    }
    if (value is Map) {
      final out = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = entry.key.toString();
        final v = entry.value;
        if (_sensitiveKeys.contains(key) && v is String) {
          out[key] = _maskText(v, mark);
        } else {
          out[key] = _maskValue(v, mark);
        }
      }
      return out;
    }
    return value;
  }

  String _maskText(String input, void Function() mark) {
    if (input.isEmpty) return input;
    var out = input;
    out = out.replaceAllMapped(_wxidRe, (m) {
      final s = m.group(0)!;
      mark();
      return '${s.substring(0, 5)}***（已脱敏）';
    });
    out = out.replaceAllMapped(_idCardRe, (m) {
      final s = m.group(0)!;
      mark();
      return '${s.substring(0, 4)}**********${s.substring(s.length - 2)}';
    });
    out = out.replaceAllMapped(_bankCardRe, (m) {
      final s = m.group(0)!;
      mark();
      return '${s.substring(0, 4)}****${s.substring(s.length - 2)}';
    });
    out = out.replaceAllMapped(_phoneRe, (m) {
      final s = m.group(0)!;
      mark();
      return '${s.substring(0, 3)}****${s.substring(s.length - 4)}';
    });
    return out;
  }
}
