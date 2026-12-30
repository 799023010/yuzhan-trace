// 语栈侧车工作库：只存本机管理数据，按 profile_id 分域，绝不回写微信缓存
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../models.dart';
import '../../services/app_path_service.dart';
import '../../services/config_service.dart';

class WorkspaceDb {
  WorkspaceDb({ConfigService? configService})
      : _config = configService ?? ConfigService();

  final ConfigService _config;
  Database? _db;
  String? _path;

  String get path => _path ?? '';

  Future<void> open() async {
    if (_db != null) return;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final docs = await AppPathService.getDocumentsDirectory(configService: _config);
    final dir = Directory(p.join(docs.path, 'YuzhanTrace'));
    if (!await dir.exists()) await dir.create(recursive: true);
    _path = p.join(dir.path, 'workspace.db');
    _db = await databaseFactory.openDatabase(
      _path!,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, version) async {
          await _createSchema(db);
        },
        onUpgrade: (db, oldV, newV) async {
          await _createSchema(db);
          await _ensureTodoCandidateUpdatedAt(db);
          await _ensureV4Columns(db);
        },
      ),
    );
  }

  /// 建表全部幂等；v1 全部表与列原样保留，只增量补列/补表，不丢数据
  Future<void> _createSchema(Database db) async {
    await db.execute('PRAGMA journal_mode=DELETE');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS workspace_meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS contact_profile (
        profile_id TEXT NOT NULL,
        contact_key TEXT NOT NULL,
        my_remark TEXT NOT NULL DEFAULT '',
        tags_json TEXT NOT NULL DEFAULT '[]',
        memo TEXT NOT NULL DEFAULT '',
        pinned INTEGER NOT NULL DEFAULT 0,
        hidden INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (profile_id, contact_key)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS message_annotation (
        profile_id TEXT NOT NULL,
        msg_key TEXT NOT NULL,
        favorite INTEGER NOT NULL DEFAULT 0,
        saved INTEGER NOT NULL DEFAULT 0,
        note TEXT NOT NULL DEFAULT '',
        tags_json TEXT NOT NULL DEFAULT '[]',
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (profile_id, msg_key)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_file (
        profile_id TEXT NOT NULL,
        file_key TEXT NOT NULL,
        name TEXT NOT NULL,
        relative_path TEXT NOT NULL,
        size_bytes INTEGER NOT NULL DEFAULT 0,
        saved_at INTEGER NOT NULL,
        PRIMARY KEY (profile_id, file_key)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS todo_candidate (
        profile_id TEXT NOT NULL,
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'candidate',
        who TEXT NOT NULL DEFAULT '',
        session_id TEXT NOT NULL DEFAULT '',
        source_quote TEXT NOT NULL DEFAULT '',
        reason_text TEXT NOT NULL DEFAULT '',
        due_at TEXT NOT NULL DEFAULT '',
        locator_key TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        fingerprint TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS todo_item (
        profile_id TEXT NOT NULL,
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'todo',
        source TEXT NOT NULL DEFAULT '',
        who TEXT NOT NULL DEFAULT '',
        session_id TEXT NOT NULL DEFAULT '',
        source_quote TEXT NOT NULL DEFAULT '',
        reason_text TEXT NOT NULL DEFAULT '',
        locator_key TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        due_at TEXT NOT NULL DEFAULT '',
        cancelled_at INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (profile_id, id)
      )
    ''');

    // ---- v2：资料库资产、收藏消息、常用搜索、合集、联系人分群 ----
    await db.execute('''
      CREATE TABLE IF NOT EXISTS asset_item (
        profile_id TEXT NOT NULL,
        asset_key TEXT NOT NULL,
        kind TEXT NOT NULL DEFAULT 'file',
        name TEXT NOT NULL DEFAULT '',
        "text" TEXT NOT NULL DEFAULT '',
        sender TEXT NOT NULL DEFAULT '',
        session TEXT NOT NULL DEFAULT '',
        session_id TEXT NOT NULL DEFAULT '',
        time TEXT NOT NULL DEFAULT '',
        size TEXT NOT NULL DEFAULT '',
        file_key TEXT NOT NULL DEFAULT '',
        url_canonical TEXT NOT NULL DEFAULT '',
        occurrences INTEGER NOT NULL DEFAULT 1,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_saved INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, asset_key)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS favorite_message (
        profile_id TEXT NOT NULL,
        message_key TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        sender TEXT NOT NULL DEFAULT '',
        session TEXT NOT NULL DEFAULT '',
        session_id TEXT NOT NULL DEFAULT '',
        time TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, message_key)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_search (
        profile_id TEXT NOT NULL,
        id TEXT NOT NULL,
        "query" TEXT NOT NULL DEFAULT '',
        scope TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS "collection" (
        profile_id TEXT NOT NULL,
        id TEXT NOT NULL,
        name TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS collection_item (
        profile_id TEXT NOT NULL,
        collection_id TEXT NOT NULL,
        asset_key TEXT NOT NULL,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, collection_id, asset_key)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS contact_relation (
        profile_id TEXT NOT NULL,
        contact_key TEXT NOT NULL,
        group_name TEXT NOT NULL,
        created_at INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, contact_key, group_name)
      )
    ''');

    // ---- v3：M2 内核闭环（数据源档案 / 策略 / 任务中心 / 只读自证）----
    await db.execute('''
      CREATE TABLE IF NOT EXISTS data_profile (
        profile_id TEXT PRIMARY KEY,
        display_name TEXT NOT NULL DEFAULT '我的微信',
        db_root TEXT NOT NULL DEFAULT '',
        manual_wxid TEXT NOT NULL DEFAULT '',
        mode TEXT NOT NULL DEFAULT 'backup',
        decrypt_key TEXT NOT NULL DEFAULT '',
        image_xor_key TEXT NOT NULL DEFAULT '',
        image_aes_key TEXT NOT NULL DEFAULT '',
        last_connected_at INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS core_setting (
        profile_id TEXT NOT NULL,
        key TEXT NOT NULL,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (profile_id, key)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS core_task (
        profile_id TEXT NOT NULL,
        task_id TEXT NOT NULL,
        kind TEXT NOT NULL,
        status TEXT NOT NULL,
        progress INTEGER NOT NULL DEFAULT 0,
        total INTEGER NOT NULL DEFAULT 0,
        done INTEGER NOT NULL DEFAULT 0,
        title TEXT NOT NULL DEFAULT '',
        detail TEXT NOT NULL DEFAULT '',
        error TEXT NOT NULL DEFAULT '',
        retry_of TEXT NOT NULL DEFAULT '',
        result_json TEXT NOT NULL DEFAULT '{}',
        created_at INTEGER NOT NULL,
        started_at INTEGER NOT NULL DEFAULT 0,
        finished_at INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (profile_id, task_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS readonly_report (
        profile_id TEXT NOT NULL,
        report_id TEXT NOT NULL,
        task_id TEXT NOT NULL DEFAULT '',
        before_hash TEXT NOT NULL DEFAULT '',
        after_hash TEXT NOT NULL DEFAULT '',
        checked_files INTEGER NOT NULL DEFAULT 0,
        equal INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (profile_id, report_id)
      )
    ''');

    // ---- v5：M4 按任务打包导出留痕 ----
    await db.execute('''
      CREATE TABLE IF NOT EXISTS export_record (
        profile_id TEXT NOT NULL,
        id TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        scope_json TEXT NOT NULL DEFAULT '{}',
        format TEXT NOT NULL DEFAULT 'json',
        file_path TEXT NOT NULL DEFAULT '',
        size_bytes INTEGER NOT NULL DEFAULT 0,
        message_count INTEGER NOT NULL DEFAULT 0,
        asset_count INTEGER NOT NULL DEFAULT 0,
        sha256 TEXT NOT NULL DEFAULT '',
        readonly_equal INTEGER NOT NULL DEFAULT 1,
        status TEXT NOT NULL DEFAULT 'done',
        created_at INTEGER NOT NULL,
        PRIMARY KEY (profile_id, id)
      )
    ''');
  }

  /// v1 老库补列：已存在则跳过，可重复执行
  Future<void> _ensureTodoCandidateUpdatedAt(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(todo_candidate)');
    final hasUpdatedAt = cols.any((c) => c['name'] == 'updated_at');
    if (!hasUpdatedAt) {
      await db.execute(
          'ALTER TABLE todo_candidate ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0');
    }
  }

  /// M3 幂等补列：v1/v2/v3 老库原地升级，不丢任何既有侧车数据
  Future<void> _ensureV4Columns(Database db) async {
    const additions = <Map<String, String>>[
      {'table': 'contact_profile', 'column': 'pinned', 'ddl': 'INTEGER NOT NULL DEFAULT 0'},
      {'table': 'contact_profile', 'column': 'hidden', 'ddl': 'INTEGER NOT NULL DEFAULT 0'},
      {'table': 'message_annotation', 'column': 'tags_json', 'ddl': "TEXT NOT NULL DEFAULT '[]'"},
      {'table': 'todo_candidate', 'column': 'who', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_candidate', 'column': 'session_id', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_candidate', 'column': 'source_quote', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_candidate', 'column': 'reason_text', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_candidate', 'column': 'due_at', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_candidate', 'column': 'locator_key', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_candidate', 'column': 'note', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_candidate', 'column': 'fingerprint', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_item', 'column': 'who', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_item', 'column': 'session_id', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_item', 'column': 'source_quote', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_item', 'column': 'reason_text', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_item', 'column': 'locator_key', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_item', 'column': 'note', 'ddl': "TEXT NOT NULL DEFAULT ''"},
      {'table': 'todo_item', 'column': 'cancelled_at', 'ddl': 'INTEGER NOT NULL DEFAULT 0'},
    ];
    for (final item in additions) {
      final cols = await db.rawQuery('PRAGMA table_info(${item['table']})');
      if (!cols.any((c) => c['name'] == item['column'])) {
        await db.execute(
            'ALTER TABLE ${item['table']} ADD COLUMN ${item['column']} ${item['ddl']}');
      }
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  /// 唯一 profile_id 派生规则：与 M1 既有侧车数据完全兼容，换档案自动隔离
  static String profileIdFor(String wxid, String dbRoot) =>
      '${wxid.trim()}|${dbRoot.trim()}';

  Future<String> getProfileId() async {
    final wxid = await _config.getManualWxid();
    final dbPath = await _config.getDatabasePath();
    return profileIdFor(wxid ?? '', dbPath ?? '');
  }

  int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  // ---- 本机通用元数据（工具授权状态等） ----
  Future<String?> getMeta(String key) async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query(
      'workspace_meta',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) async {
    final db = _db;
    if (db == null) return;
    await db.insert(
      'workspace_meta',
      {'key': key, 'value': value, 'updated_at': _now()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---- 永久不显示会话（彻底删除，防止下次同步再冒出来） ----
  String _deletedKey(String profileId) => 'yuzhan_deleted_sessions::$profileId';

  Future<Set<String>> getDeletedSessions(String profileId) async {
    final raw = await getMeta(_deletedKey(profileId));
    if (raw == null || raw.isEmpty) return {};
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list.map((e) => '$e').where((e) => e.isNotEmpty).toSet();
      }
    } catch (_) {}
    return {};
  }

  Future<void> setDeletedSessions(
      String profileId, Iterable<String> keys) async {
    await setMeta(_deletedKey(profileId), jsonEncode(keys.toList()));
  }

  /// 彻底删除会话在语栈这边的全部本机痕迹；微信原件完全不动
  Future<void> purgeSessionLocalData(
      String profileId, String sessionKey) async {
    final db = _db;
    if (db == null || sessionKey.isEmpty) return;
    await db.delete(
      'contact_profile',
      where: 'profile_id = ? AND contact_key = ?',
      whereArgs: [profileId, sessionKey],
    );
    for (final table in const [
      'asset_item',
      'todo_candidate',
      'todo_item',
    ]) {
      await db.delete(
        table,
        where: 'profile_id = ? AND session_id = ?',
        whereArgs: [profileId, sessionKey],
      );
    }
    // 消息标注按定位键关联会话，逐个精确筛除，避免误伤其它会话
    final escaped = sessionKey.replaceAll('%', '%25').replaceAll('|', '%7C');
    final annotations = await db.query(
      'message_annotation',
      columns: ['msg_key'],
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    for (final row in annotations) {
      final key = '${row['msg_key'] ?? ''}';
      final inCanonical =
          key.contains('|$escaped|') || key.endsWith('|$escaped');
      final inLegacy = key.startsWith('msg_${sessionKey}_');
      if (inCanonical || inLegacy) {
        await db.delete(
          'message_annotation',
          where: 'profile_id = ? AND msg_key = ?',
          whereArgs: [profileId, key],
        );
      }
    }
  }

  // ---- 联系人本机标记 ----
  Future<Map<String, Map<String, dynamic>>> getContactProfiles(
      String profileId) async {
    final db = _db;
    if (db == null) return {};
    final rows = await db.query(
      'contact_profile',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    return {
      for (final r in rows) r['contact_key'] as String: r,
    };
  }

  Future<void> upsertContactProfile(
    String profileId,
    String contactKey, {
    String? myRemark,
    List<String>? tags,
    String? memo,
    bool? pinned,
    bool? hidden,
  }) async {
    final db = _db;
    if (db == null) return;
    final existing = await db.query(
      'contact_profile',
      where: 'profile_id = ? AND contact_key = ?',
      whereArgs: [profileId, contactKey],
      limit: 1,
    );
    final row = existing.isEmpty ? <String, dynamic>{} : existing.first;
    final merged = {
      'profile_id': profileId,
      'contact_key': contactKey,
      'my_remark': myRemark ?? row['my_remark'] ?? '',
      'tags_json': tags != null
          ? _encodeTags(tags)
          : (row['tags_json'] as String? ?? '[]'),
      'memo': memo ?? row['memo'] ?? '',
      'pinned': pinned != null
          ? (pinned ? 1 : 0)
          : (row['pinned'] as int? ?? 0),
      'hidden': hidden != null
          ? (hidden ? 1 : 0)
          : (row['hidden'] as int? ?? 0),
      'updated_at': _now(),
    };
    await db.insert(
      'contact_profile',
      merged,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  String _encodeTags(List<String> tags) {
    // 手工 JSON 数组编码，避免额外依赖
    final escaped = tags
        .where((t) => t.trim().isNotEmpty)
        .map((t) => '"${t.replaceAll('"', r'\"')}"')
        .join(',');
    return '[$escaped]';
  }

  List<String> decodeTags(String raw) {
    final matches = RegExp(r'"((?:[^"\\]|\\.)*)"').allMatches(raw);
    return matches
        .map((m) => m.group(1)!.replaceAll(r'\"', '"'))
        .where((s) => s.isNotEmpty)
        .toList();
  }

  // ---- 消息收藏 / 存好 ----
  Future<Map<String, Map<String, dynamic>>> getAnnotations(
      String profileId) async {
    final db = _db;
    if (db == null) return {};
    final rows = await db.query(
      'message_annotation',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    return {for (final r in rows) r['msg_key'] as String: r};
  }

  Future<void> setAnnotation(
    String profileId,
    String msgKey, {
    bool? favorite,
    bool? saved,
    String? note,
    List<String>? tags,
  }) async {
    final db = _db;
    if (db == null) return;
    final rows = await db.query(
      'message_annotation',
      where: 'profile_id = ? AND msg_key = ?',
      whereArgs: [profileId, msgKey],
      limit: 1,
    );
    final row = rows.isEmpty ? <String, dynamic>{} : rows.first;
    await db.insert(
      'message_annotation',
      {
        'profile_id': profileId,
        'msg_key': msgKey,
        'favorite': (favorite ?? (row['favorite'] as int? ?? 0) == 1) ? 1 : 0,
        'saved': (saved ?? (row['saved'] as int? ?? 0) == 1) ? 1 : 0,
        'note': note ?? row['note'] ?? '',
        'tags_json': tags != null
            ? _encodeTags(tags)
            : (row['tags_json'] as String? ?? '[]'),
        'updated_at': _now(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---- 资料库唯一资产表 ----
  Future<Map<String, Map<String, dynamic>>> getAssets(
    String profileId, {
    String? kind,
    bool? favorite,
    bool? saved,
    String? query,
  }) async {
    final db = _db;
    if (db == null) return {};
    final clauses = <String>['profile_id = ?'];
    final args = <dynamic>[profileId];
    if (kind != null && kind.isNotEmpty) {
      clauses.add('kind = ?');
      args.add(kind);
    }
    if (favorite != null) {
      clauses.add('is_favorite = ?');
      args.add(favorite ? 1 : 0);
    }
    if (saved != null) {
      clauses.add('is_saved = ?');
      args.add(saved ? 1 : 0);
    }
    final q = query?.trim();
    if (q != null && q.isNotEmpty) {
      final like = '%${_escapeLike(q)}%';
      clauses.add(
          '(name LIKE ? ESCAPE \'\\\' OR "text" LIKE ? ESCAPE \'\\\' OR '
          'sender LIKE ? ESCAPE \'\\\' OR session LIKE ? ESCAPE \'\\\' OR '
          'url_canonical LIKE ? ESCAPE \'\\\')');
      args.addAll([like, like, like, like, like]);
    }
    final rows = await db.query(
      'asset_item',
      where: clauses.join(' AND '),
      whereArgs: args,
      orderBy: 'created_at DESC, asset_key ASC',
    );
    return {for (final r in rows) r['asset_key'] as String: r};
  }

  Future<void> replaceAssets(
      String profileId, List<Map<String, dynamic>> assets) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.transaction((txn) async {
      await txn.delete(
        'asset_item',
        where: 'profile_id = ?',
        whereArgs: [profileId],
      );
      for (final a in assets) {
        final assetKey = _str(a['asset_key'] ?? a['id']);
        if (assetKey.isEmpty) continue;
        await txn.insert(
          'asset_item',
          {
            'profile_id': profileId,
            'asset_key': assetKey,
            'kind': _assetKind(_str(a['kind'])),
            'name': _str(a['name']),
            'text': _str(a['text'] ?? a['title']),
            'sender': _str(a['sender']),
            'session': _str(a['session']),
            'session_id': _str(a['session_id'] ?? a['sessionId']),
            'time': _str(a['time']),
            'size': _str(a['size']),
            'file_key': _str(a['file_key'] ?? a['fileKey']),
            'url_canonical': _str(a['url_canonical'] ?? a['urlCanonical']),
            'occurrences': _intOf(a['occurrences'], fallback: 1),
            'is_favorite': _boolInt(a['is_favorite'] ?? a['favorite']),
            'is_saved': _boolInt(a['is_saved'] ?? a['saved']),
            'created_at': _intOf(a['created_at'], fallback: now),
            'updated_at': _intOf(a['updated_at'], fallback: now),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> setAssetFavorite(
      String profileId, String assetKey, bool value) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.transaction((txn) async {
      final changed = await txn.update(
        'asset_item',
        {'is_favorite': value ? 1 : 0, 'updated_at': now},
        where: 'profile_id = ? AND asset_key = ?',
        whereArgs: [profileId, assetKey],
      );
      if (changed == 0) {
        await txn.insert(
          'asset_item',
          {
            'profile_id': profileId,
            'asset_key': assetKey,
            'kind': 'file',
            'is_favorite': value ? 1 : 0,
            'created_at': now,
            'updated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  Future<void> setAssetSaved(
      String profileId, String assetKey, String fileKey, bool value) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.transaction((txn) async {
      final changed = await txn.update(
        'asset_item',
        {
          'is_saved': value ? 1 : 0,
          'file_key': fileKey,
          'updated_at': now,
        },
        where: 'profile_id = ? AND asset_key = ?',
        whereArgs: [profileId, assetKey],
      );
      if (changed == 0) {
        await txn.insert(
          'asset_item',
          {
            'profile_id': profileId,
            'asset_key': assetKey,
            'kind': 'file',
            'is_saved': value ? 1 : 0,
            'file_key': fileKey,
            'created_at': now,
            'updated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  // ---- 收藏消息：只进后端资料库供搜索，不进 asset_item ----
  Future<void> favoriteMessage(
    String profileId,
    String messageKey, {
    required String title,
    required String sender,
    required String session,
    required String sessionId,
    required String time,
  }) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.transaction((txn) async {
      await txn.insert(
        'favorite_message',
        {
          'profile_id': profileId,
          'message_key': messageKey,
          'title': title,
          'sender': sender,
          'session': session,
          'session_id': sessionId,
          'time': time,
          'created_at': now,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.update(
        'message_annotation',
        {'favorite': 1, 'updated_at': now},
        where: 'profile_id = ? AND msg_key = ?',
        whereArgs: [profileId, messageKey],
      );
    });
  }

  Future<void> unfavoriteMessage(
      String profileId, String messageKey) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.transaction((txn) async {
      await txn.delete(
        'favorite_message',
        where: 'profile_id = ? AND message_key = ?',
        whereArgs: [profileId, messageKey],
      );
      await txn.update(
        'message_annotation',
        {'favorite': 0, 'updated_at': now},
        where: 'profile_id = ? AND msg_key = ?',
        whereArgs: [profileId, messageKey],
      );
    });
  }

  Future<List<Map<String, dynamic>>> getFavoriteMessages(
      String profileId, {String? query}) async {
    final db = _db;
    if (db == null) return const [];
    final clauses = <String>['profile_id = ?'];
    final args = <dynamic>[profileId];
    final q = query?.trim();
    if (q != null && q.isNotEmpty) {
      final like = '%${_escapeLike(q)}%';
      clauses.add('(title LIKE ? ESCAPE \'\\\' OR sender LIKE ? ESCAPE \'\\\' '
          'OR session LIKE ? ESCAPE \'\\\')');
      args.addAll([like, like, like]);
    }
    return db.query(
      'favorite_message',
      where: clauses.join(' AND '),
      whereArgs: args,
      orderBy: 'created_at DESC, message_key ASC',
    );
  }

  // ---- 待办：候选与正式待办严格分离 ----
  Future<bool> addTodoCandidate(
    String profileId,
    String id,
    String title, {
    String source = 'rule',
    String who = '',
    String sessionId = '',
    String sourceQuote = '',
    String reasonText = '',
    String dueAt = '',
    String locatorKey = '',
    String fingerprint = '',
  }) async {
    final db = _db;
    if (db == null) return false;
    // 按指纹去重：已忽略/已收进的同一句不再重复冒出
    if (fingerprint.isNotEmpty) {
      final dup = await db.query(
        'todo_candidate',
        columns: ['id'],
        where: 'profile_id = ? AND fingerprint = ?',
        whereArgs: [profileId, fingerprint],
        limit: 1,
      );
      if (dup.isNotEmpty) return false;
    }
    final now = _now();
    final changed = await db.insert(
      'todo_candidate',
      {
        'profile_id': profileId,
        'id': id,
        'title': title,
        'source': source,
        'status': 'candidate',
        'who': who,
        'session_id': sessionId,
        'source_quote': sourceQuote,
        'reason_text': reasonText,
        'due_at': dueAt,
        'locator_key': locatorKey,
        'fingerprint': fingerprint.isNotEmpty ? fingerprint : id,
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return changed > 0;
  }

  Future<List<YzTodoItem>> getTodos(String profileId) async {
    final db = _db;
    if (db == null) return [];
    final candidates = await db.query(
      'todo_candidate',
      where: "profile_id = ? AND status IN ('candidate', 'ignored')",
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
    );
    final items = await db.query(
      'todo_item',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
    );
    YzTodoStatus candidateStatus(String s) =>
        s == 'ignored' ? YzTodoStatus.ignored : YzTodoStatus.candidate;
    YzTodoStatus itemStatus(String s) {
      switch (s) {
        case 'done':
          return YzTodoStatus.done;
        case 'canceled':
          return YzTodoStatus.canceled;
        default:
          return YzTodoStatus.todo;
      }
    }

    return [
      ...candidates.map((r) => YzTodoItem(
            id: r['id'] as String,
            title: r['title'] as String,
            status: candidateStatus(r['status'] as String? ?? ''),
            createdAt: _fmt(r['created_at'] as int),
            source: r['source'] as String? ?? '',
            dueAt: r['due_at'] as String? ?? '',
            who: r['who'] as String? ?? '',
            sessionId: r['session_id'] as String? ?? '',
            sourceQuote: r['source_quote'] as String? ?? '',
            reasonText: r['reason_text'] as String? ?? '',
            locatorKey: r['locator_key'] as String? ?? '',
            note: r['note'] as String? ?? '',
          )),
      ...items.map((r) => YzTodoItem(
            id: r['id'] as String,
            title: r['title'] as String,
            status: itemStatus(r['status'] as String? ?? ''),
            createdAt: _fmt(r['created_at'] as int),
            source: r['source'] as String? ?? '',
            dueAt: r['due_at'] as String? ?? '',
            who: r['who'] as String? ?? '',
            sessionId: r['session_id'] as String? ?? '',
            sourceQuote: r['source_quote'] as String? ?? '',
            reasonText: r['reason_text'] as String? ?? '',
            locatorKey: r['locator_key'] as String? ?? '',
            note: r['note'] as String? ?? '',
          )),
    ];
  }

  /// 唯一允许把候选挂载为正式待办的路径（必须人工确认，红线 9）
  Future<void> acceptTodoCandidate(
      String profileId, YzTodoItem candidate) async {
    final db = _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.update(
        'todo_candidate',
        {'status': 'accepted', 'updated_at': _now()},
        where: 'profile_id = ? AND id = ?',
        whereArgs: [profileId, candidate.id],
      );
      await txn.insert('todo_item', {
        'profile_id': profileId,
        'id': candidate.id,
        'title': candidate.title,
        'status': 'todo',
        'source': candidate.source,
        'who': candidate.who,
        'session_id': candidate.sessionId,
        'source_quote': candidate.sourceQuote,
        'reason_text': candidate.reasonText,
        'locator_key': candidate.locatorKey,
        'note': candidate.note,
        'due_at': candidate.dueAt,
        'created_at': _now(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }

  Future<void> addManualTodo(String profileId, String title,
      {String dueAt = '', String note = ''}) async {
    final db = _db;
    if (db == null) return;
    await db.insert('todo_item', {
      'profile_id': profileId,
      'id': 'manual_${_now()}_${title.hashCode.abs()}',
      'title': title.trim(),
      'status': 'todo',
      'source': '手动添加',
      'due_at': dueAt,
      'note': note,
      'created_at': _now(),
    });
  }

  /// 候选「改一下 / 忽略 / 找回」；只动 todo_candidate，绝不写 todo_item
  Future<void> updateTodoCandidate(
    String profileId,
    String id, {
    String? title,
    String? dueAt,
    String? note,
    YzTodoStatus? status,
  }) async {
    final db = _db;
    if (db == null) return;
    final data = <String, dynamic>{'updated_at': _now()};
    if (title != null) data['title'] = title.trim();
    if (dueAt != null) data['due_at'] = dueAt.trim();
    if (note != null) data['note'] = note.trim();
    if (status == YzTodoStatus.ignored) data['status'] = 'ignored';
    if (status == YzTodoStatus.candidate) data['status'] = 'candidate';
    await db.update('todo_candidate', data,
        where: 'profile_id = ? AND id = ?', whereArgs: [profileId, id]);
  }

  Future<void> setTodoStatus(
      String profileId, String id, YzTodoStatus status) async {
    final db = _db;
    if (db == null) return;
    final value = status == YzTodoStatus.done
        ? 'done'
        : status == YzTodoStatus.canceled
            ? 'canceled'
            : 'todo';
    await db.update(
      'todo_item',
      {
        'status': value,
        if (status == YzTodoStatus.canceled) 'cancelled_at': _now(),
      },
      where: 'profile_id = ? AND id = ?',
      whereArgs: [profileId, id],
    );
  }

  /// 正式待办「改一下」：改标题、截止时间或备注
  Future<void> updateTodoItem(
    String profileId,
    String id, {
    String? title,
    String? dueAt,
    String? note,
  }) async {
    final db = _db;
    if (db == null) return;
    final data = <String, dynamic>{};
    if (title != null) data['title'] = title.trim();
    if (dueAt != null) data['due_at'] = dueAt.trim();
    if (note != null) data['note'] = note.trim();
    if (data.isEmpty) return;
    await db.update('todo_item', data,
        where: 'profile_id = ? AND id = ?', whereArgs: [profileId, id]);
  }

  Future<void> removeTodo(String profileId, String id) async {
    final db = _db;
    if (db == null) return;
    await db.delete(
      'todo_item',
      where: 'profile_id = ? AND id = ?',
      whereArgs: [profileId, id],
    );
    await db.delete(
      'todo_candidate',
      where: 'profile_id = ? AND id = ?',
      whereArgs: [profileId, id],
    );
  }

  // ---- 常用搜索 ----
  Future<void> saveSearch(String profileId, String query, String scope) async {
    final db = _db;
    if (db == null) return;
    final q = query.trim();
    if (q.isEmpty) return;
    final now = _now();
    await db.insert(
      'saved_search',
      {
        'profile_id': profileId,
        'id': '${scope}_${q.toLowerCase()}',
        'query': q,
        'scope': scope,
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getSavedSearches(String profileId) async {
    final db = _db;
    if (db == null) return const [];
    return db.query(
      'saved_search',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
    );
  }

  // ---- 联系人分群关系 ----
  Future<void> upsertContactRelation(
      String profileId, String contactKey, String groupName) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.insert(
      'contact_relation',
      {
        'profile_id': profileId,
        'contact_key': contactKey,
        'group_name': groupName,
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<Map<String, List<String>>> getAllContactGroups(
      String profileId) async {
    final db = _db;
    if (db == null) return {};
    final rows = await db.query(
      'contact_relation',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    final result = <String, List<String>>{};
    for (final r in rows) {
      final key = r['contact_key'] as String;
      result.putIfAbsent(key, () => []).add(r['group_name'] as String);
    }
    return result;
  }

  Future<void> clearContactGroups(String profileId, String contactKey) async {
    final db = _db;
    if (db == null) return;
    await db.delete(
      'contact_relation',
      where: 'profile_id = ? AND contact_key = ?',
      whereArgs: [profileId, contactKey],
    );
  }

  Future<List<String>> getContactGroups(
      String profileId, String contactKey) async {
    final db = _db;
    if (db == null) return [];
    final rows = await db.query(
      'contact_relation',
      columns: ['group_name'],
      where: 'profile_id = ? AND contact_key = ?',
      whereArgs: [profileId, contactKey],
    );
    return rows.map((r) => r['group_name'] as String).toList();
  }

  // ---- 已存好的本机副本 ----
  Future<Map<String, String>> getSavedFiles(String profileId) async {
    final db = _db;
    if (db == null) return {};
    final rows = await db.query(
      'saved_file',
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
    return {
      for (final r in rows)
        r['file_key'] as String: r['relative_path'] as String,
    };
  }

  /// 按 D6 落盘：`Archive/<YYYY-MM>/<原名>_<HHMMSS>_<2位序号>.<ext>`，同名绝不覆盖
  /// archiveRoot 为本机文档根目录；返回相对该根目录的路径（含 YuzhanTrace 前缀）
  Future<String> saveCopy({
    required String profileId,
    required String fileKey,
    required String name,
    required List<int> bytes,
    required String archiveRoot,
  }) async {
    final root = archiveRoot.isNotEmpty
        ? archiveRoot
        : (await AppPathService.getDocumentsDirectory(configService: _config))
            .path;
    final safeName = _safeFileName(name);
    final ext = p.extension(safeName);
    final stem = safeName.substring(0, safeName.length - ext.length);
    final baseStem = stem.isEmpty ? 'file' : stem;
    final now = DateTime.now();
    final db = _db;

    for (var secOffset = 0; secOffset < 60; secOffset++) {
      final ts = now.add(Duration(seconds: secOffset));
      final ym = '${ts.year.toString().padLeft(4, '0')}-'
          '${ts.month.toString().padLeft(2, '0')}';
      final hhmmss = '${ts.hour.toString().padLeft(2, '0')}'
          '${ts.minute.toString().padLeft(2, '0')}'
          '${ts.second.toString().padLeft(2, '0')}';
      for (var seq = 1; seq <= 99; seq++) {
        final fileName =
            '${baseStem}_${hhmmss}_${seq.toString().padLeft(2, '0')}$ext';
        final rel = p.join('YuzhanTrace', 'Archive', ym, fileName);
        final dest = File(p.join(root, rel));
        if (await dest.exists()) continue;
        if (!await dest.parent.exists()) {
          await dest.parent.create(recursive: true);
        }
        try {
          // create 为原子独占创建，已存在则抛错，绝不覆盖同名副本
          await dest.create(recursive: false);
          await dest.writeAsBytes(bytes, mode: FileMode.writeOnly);
          if (db != null) {
            await db.insert(
              'saved_file',
              {
                'profile_id': profileId,
                'file_key': fileKey,
                'name': name,
                'relative_path': rel,
                'size_bytes': bytes.length,
                'saved_at': _now(),
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
          return rel;
        } on FileSystemException catch (e) {
          // 并发落盘撞名时继续试下一个序号，绝不覆盖
          final code = e.osError?.errorCode;
          if (code == 17 || code == 80 || code == 183) continue;
          rethrow;
        }
      }
    }
    throw StateError('本机档案目录同名副本过多，请稍后重试');
  }

  /// 返回相对路径，并确认副本确实存在于本机；缺失时返回 null 以便回退原件
  Future<String?> getSavedPath(String profileId, String fileKey) async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query(
      'saved_file',
      columns: ['relative_path'],
      where: 'profile_id = ? AND file_key = ?',
      whereArgs: [profileId, fileKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final rel = rows.first['relative_path'] as String?;
    if (rel == null || rel.isEmpty) return null;
    final docs =
        await AppPathService.getDocumentsDirectory(configService: _config);
    final file = File(p.join(docs.path, rel));
    return await file.exists() ? rel : null;
  }

  String _safeFileName(String raw) {
    var s = p.basename(raw.trim().replaceAll('\\', '/'));
    s = s.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s == '.' || s == '..') return 'file';
    return s.isEmpty ? 'file' : s;
  }

  String _escapeLike(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');

  String _str(dynamic v) => v == null ? '' : v.toString();

  int _intOf(dynamic v, {int fallback = 0}) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? fallback;
    return fallback;
  }

  int _boolInt(dynamic v) {
    if (v == true) return 1;
    if (v is num) return v == 1 ? 1 : 0;
    if (v is String) return v == '1' || v.toLowerCase() == 'true' ? 1 : 0;
    return 0;
  }

  String _assetKind(String raw) =>
      const {'file', 'image', 'link', 'voice'}.contains(raw) ? raw : 'file';

  String _fmt(int sec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  // ---- v3：M2 数据源档案 / 策略 / 任务中心 / 只读自证 ----
  Future<List<Map<String, dynamic>>> getProfiles() async {
    final db = _db;
    if (db == null) return [];
    return await db.query('data_profile', orderBy: 'updated_at DESC');
  }

  Future<Map<String, dynamic>?> getProfile(String profileId) async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query('data_profile',
        where: 'profile_id = ?', whereArgs: [profileId], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> upsertProfile({
    required String profileId,
    required String displayName,
    required String dbRoot,
    required String manualWxid,
    required String mode,
    String decryptKey = '',
    String imageXorKey = '',
    String imageAesKey = '',
  }) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.insert(
      'data_profile',
      {
        'profile_id': profileId,
        'display_name': displayName.trim().isEmpty ? '我的微信' : displayName.trim(),
        'db_root': dbRoot.trim(),
        'manual_wxid': manualWxid.trim(),
        'mode': mode,
        'decrypt_key': decryptKey,
        'image_xor_key': imageXorKey,
        'image_aes_key': imageAesKey,
        'last_connected_at': 0,
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> touchProfileConnected(String profileId) async {
    final db = _db;
    if (db == null) return;
    await db.update(
      'data_profile',
      {'last_connected_at': _now(), 'updated_at': _now()},
      where: 'profile_id = ?',
      whereArgs: [profileId],
    );
  }

  /// 只删本机档案记录，绝不触碰微信原始目录
  Future<void> deleteProfile(String profileId) async {
    final db = _db;
    if (db == null) return;
    await db.delete('data_profile',
        where: 'profile_id = ?', whereArgs: [profileId]);
  }

  Future<String?> getActiveProfileId() => getMeta('active_profile_id');

  Future<void> setActiveProfileId(String profileId) =>
      setMeta('active_profile_id', profileId);

  Future<Map<String, String>> getCoreSettings(String profileId) async {
    final db = _db;
    if (db == null) return {};
    final rows = await db.query('core_setting',
        where: 'profile_id = ?', whereArgs: [profileId]);
    return {for (final r in rows) r['key'] as String: r['value'] as String};
  }

  Future<void> setCoreSetting(
      String profileId, String key, String value) async {
    final db = _db;
    if (db == null) return;
    await db.insert(
      'core_setting',
      {'profile_id': profileId, 'key': key, 'value': value, 'updated_at': _now()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setCoreSettings(
      String profileId, Map<String, String> values) async {
    for (final e in values.entries) {
      await setCoreSetting(profileId, e.key, e.value);
    }
  }

  Future<void> upsertTask(Map<String, dynamic> task) async {
    final db = _db;
    if (db == null) return;
    await db.insert('core_task', task,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getTasks(String profileId,
      {int limit = 100}) async {
    final db = _db;
    if (db == null) return [];
    return await db.query('core_task',
        where: 'profile_id = ?',
        whereArgs: [profileId],
        orderBy: 'created_at DESC',
        limit: limit);
  }

  Future<Map<String, dynamic>?> getTask(
      String profileId, String taskId) async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query('core_task',
        where: 'profile_id = ? AND task_id = ?',
        whereArgs: [profileId, taskId],
        limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> insertReadonlyReport({
    required String profileId,
    required String reportId,
    required String taskId,
    required String beforeHash,
    required String afterHash,
    required int checkedFiles,
    required bool equal,
  }) async {
    final db = _db;
    if (db == null) return;
    await db.insert(
      'readonly_report',
      {
        'profile_id': profileId,
        'report_id': reportId,
        'task_id': taskId,
        'before_hash': beforeHash,
        'after_hash': afterHash,
        'checked_files': checkedFiles,
        'equal': equal ? 1 : 0,
        'created_at': _now(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getReadonlyReports(String profileId,
      {int limit = 30}) async {
    final db = _db;
    if (db == null) return [];
    return await db.query('readonly_report',
        where: 'profile_id = ?',
        whereArgs: [profileId],
        orderBy: 'created_at DESC',
        limit: limit);
  }

  /// 备份清单用：当前已登记的数据源档案 ID 列表
  Future<List<String>> rawProfiles() async {
    final db = _db;
    if (db == null) return [];
    final rows = await db.query('data_profile', columns: ['profile_id']);
    return rows.map((r) => r['profile_id'] as String).toList();
  }

  /// 备份清单用：当前侧车所有用户表及行数（不含 sqlite 内部表）
  Future<Map<String, int>> tableRowCounts() async {
    final db = _db;
    if (db == null) return {};
    final names = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name");
    final result = <String, int>{};
    for (final row in names) {
      final name = row['name'] as String;
      final count = await db.rawQuery('SELECT COUNT(*) AS c FROM "$name"');
      result[name] = (count.first['c'] as int?) ?? 0;
    }
    return result;
  }

  // ---- M4 导出留痕（按 profile_id 隔离，UI 内不提供删除） ----
  Future<void> upsertExportRecord(Map<String, dynamic> row) async {
    final db = _db;
    if (db == null) return;
    await db.insert('export_record', row,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getExportRecords(
    String profileId, {
    int limit = 100,
  }) async {
    final db = _db;
    if (db == null) return const [];
    return db.query(
      'export_record',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
      limit: limit,
    );
  }

  Future<Map<String, dynamic>?> getExportRecord(
      String profileId, String id) async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query(
      'export_record',
      where: 'profile_id = ? AND id = ?',
      whereArgs: [profileId, id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  // ---- M4 自定义集合与保存搜索 ----
  Future<void> deleteSavedSearch(String profileId, String id) async {
    final db = _db;
    if (db == null) return;
    await db.delete(
      'saved_search',
      where: 'profile_id = ? AND id = ?',
      whereArgs: [profileId, id],
    );
  }

  Future<void> upsertCollection(String profileId, String id, String name) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.insert(
      '"collection"',
      {
        'profile_id': profileId,
        'id': id,
        'name': name.trim(),
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getCollections(String profileId) async {
    final db = _db;
    if (db == null) return const [];
    return db.query(
      '"collection"',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
    );
  }

  Future<void> deleteCollection(String profileId, String id) async {
    final db = _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.delete(
        'collection_item',
        where: 'profile_id = ? AND collection_id = ?',
        whereArgs: [profileId, id],
      );
      await txn.delete(
        '"collection"',
        where: 'profile_id = ? AND id = ?',
        whereArgs: [profileId, id],
      );
    });
  }

  Future<void> setCollectionItems(
    String profileId,
    String collectionId,
    Iterable<String> assetKeys,
  ) async {
    final db = _db;
    if (db == null) return;
    final now = _now();
    await db.transaction((txn) async {
      await txn.delete(
        'collection_item',
        where: 'profile_id = ? AND collection_id = ?',
        whereArgs: [profileId, collectionId],
      );
      for (final key in assetKeys.where((k) => k.trim().isNotEmpty)) {
        await txn.insert('collection_item', {
          'profile_id': profileId,
          'collection_id': collectionId,
          'asset_key': key.trim(),
          'created_at': now,
          'updated_at': now,
        });
      }
    });
  }

  Future<void> toggleCollectionItem(
      String profileId, String collectionId, String assetKey) async {
    final db = _db;
    if (db == null) return;
    final exists = await db.query(
      'collection_item',
      where: 'profile_id = ? AND collection_id = ? AND asset_key = ?',
      whereArgs: [profileId, collectionId, assetKey],
      limit: 1,
    );
    if (exists.isNotEmpty) {
      await db.delete(
        'collection_item',
        where: 'profile_id = ? AND collection_id = ? AND asset_key = ?',
        whereArgs: [profileId, collectionId, assetKey],
      );
    } else {
      final now = _now();
      await db.insert('collection_item', {
        'profile_id': profileId,
        'collection_id': collectionId,
        'asset_key': assetKey,
        'created_at': now,
        'updated_at': now,
      });
    }
  }

  Future<Map<String, List<String>>> getAllCollectionItems(
      String profileId) async {
    final db = _db;
    if (db == null) return {};
    final rows = await db.query(
      'collection_item',
      where: 'profile_id = ?',
      whereArgs: [profileId],
      orderBy: 'created_at DESC',
    );
    final result = <String, List<String>>{};
    for (final r in rows) {
      final cid = r['collection_id'] as String;
      result.putIfAbsent(cid, () => []).add(r['asset_key'] as String);
    }
    return result;
  }
}
