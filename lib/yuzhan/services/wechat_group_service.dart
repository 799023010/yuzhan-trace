// 微信群数据服务：只读解析 contact.db 的群名称、群成员映射与非好友群成员集合
// 群名口径：contact.remark（群备注）> contact.nick_name（群名称）> 成员昵称拼接 > 群号
// 成员关系：chatroom_member(room_id, member_id) -> name2id(rowid -> username)
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../services/database_service.dart';

class YzWechatGroup {
  const YzWechatGroup({
    required this.username,
    required this.name,
    this.owner = '',
    this.memberUsernames = const [],
    this.hasRealName = false,
  });

  final String username;
  final String name;
  final String owner;
  final List<String> memberUsernames;
  final bool hasRealName;

  int get memberCount => memberUsernames.length;

  String get shortId => username.replaceAll(RegExp(r'@chatroom$'), '');

  YzWechatGroup copyWith({
    String? name,
    bool? hasRealName,
    List<String>? memberUsernames,
  }) =>
      YzWechatGroup(
        username: username,
        name: name ?? this.name,
        owner: owner,
        memberUsernames: memberUsernames ?? this.memberUsernames,
        hasRealName: hasRealName ?? this.hasRealName,
      );
}

class YzGroupData {
  const YzGroupData({
    this.groups = const {},
    this.memberGroups = const {},
    this.memberOnlyUsernames = const {},
    this.memberNames = const {},
  });

  /// 群 username（xxx@chatroom）-> 群资料
  final Map<String, YzWechatGroup> groups;

  /// 成员 username -> 所在群 username 列表
  final Map<String, List<String>> memberGroups;

  /// 非好友但属于微信群成员的 username（通讯录不单独展示）
  final Set<String> memberOnlyUsernames;

  /// 所有群成员 username -> 显示名（remark > nick_name > alias > username）
  final Map<String, String> memberNames;
}

class WechatGroupService {
  WechatGroupService(this.databaseService);

  final DatabaseService databaseService;

  Future<YzGroupData> loadGroups() async {
    final contactPath = await databaseService.getContactDatabasePath();
    if (contactPath == null || !File(contactPath).existsSync()) {
      return const YzGroupData();
    }

    final db = await databaseFactoryFfi.openDatabase(
      contactPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      return await _readGroups(db);
    } catch (_) {
      return const YzGroupData();
    } finally {
      await db.close();
    }
  }

  Future<YzGroupData> _readGroups(Database db) async {
    // 1. 读取 contact 表（TEXT 列按 BLOB 容错解码，避免脏字节导致整表失败）
    final contactInfo = <String, _ContactLite>{};
    final contactRows = await _safeQuery(db, 'contact');
    for (final row in contactRows) {
      final username = _str(row['username']);
      if (username.isEmpty) continue;
      final lower = username.toLowerCase();
      final flag = (row['flag'] as int?) ?? 0;
      final verifyFlag = ((row['verifyFlag'] ?? row['verify_flag']) as int?) ?? 0;
      final isSystem = lower.contains('@chatroom') ||
          lower.startsWith('gh_') ||
          lower.startsWith('weixin') ||
          lower.startsWith('qqmail') ||
          lower.startsWith('fmessage') ||
          lower.contains('@openim') ||
          verifyFlag != 0;
      contactInfo[username] = _ContactLite(
        username: username,
        isGroup: lower.contains('@chatroom'),
        isFriend: !isSystem && (flag & 0x1) != 0,
        remark: _str(row['remark']),
        nickName: _str(row['nick_name'] ?? row['nickName']),
        alias: _str(row['alias']),
        deleteFlag: ((row['deleteFlag'] ?? row['delete_flag']) as int?) ?? 0,
      );
    }

    // 2. name2id：rowid -> username；chatroom_member：room_id / member_id 均为 name2id.rowid
    final idToUsername = <int, String>{};
    try {
      final rows = await db.rawQuery('SELECT rowid AS rid, username FROM name2id');
      for (final row in rows) {
        final rid = row['rid'];
        final uname = _str(row['username']);
        if (rid is int && uname.isNotEmpty) idToUsername[rid] = uname;
      }
    } catch (_) {}

    final roomMembers = <String, List<String>>{};
    try {
      final rows = await db.rawQuery('SELECT room_id, member_id FROM chatroom_member');
      for (final row in rows) {
        final rid = row['room_id'];
        final mid = row['member_id'];
        if (rid is! int || mid is! int) continue;
        final room = idToUsername[rid];
        final member = idToUsername[mid];
        if (room == null || member == null) continue;
        if (!room.toLowerCase().contains('@chatroom')) continue;
        roomMembers.putIfAbsent(room, () => <String>[]).add(member);
      }
    } catch (_) {}

    final roomOwners = <String, String>{};
    try {
      final rows = await db.rawQuery('SELECT id, username, owner FROM chat_room');
      for (final row in rows) {
        final room = _str(row['username']);
        final owner = _str(row['owner']);
        if (room.isNotEmpty && owner.isNotEmpty) roomOwners[room] = owner;
      }
    } catch (_) {}

    // 3. 生成群资料与成员索引
    final groups = <String, YzWechatGroup>{};
    final memberGroups = <String, List<String>>{};
    final memberNames = <String, String>{};
    final memberOnly = <String>{};

    String displayOf(String username) {
      final info = contactInfo[username];
      if (info == null) return username;
      if (info.remark.isNotEmpty) return info.remark;
      if (info.nickName.isNotEmpty) return info.nickName;
      if (info.alias.isNotEmpty) return info.alias;
      return username;
    }

    for (final entry in contactInfo.entries) {
      final info = entry.value;
      if (!info.isGroup || info.deleteFlag != 0) continue;
      final username = info.username;
      final members = roomMembers[username] ?? const <String>[];
      final uniqueMembers = <String>[];
      final seen = <String>{};
      for (final m in members) {
        if (seen.add(m)) uniqueMembers.add(m);
      }
      // 好友优先，其次按显示名排序
      uniqueMembers.sort((a, b) {
        final fa = contactInfo[a]?.isFriend == true ? 0 : 1;
        final fb = contactInfo[b]?.isFriend == true ? 0 : 1;
        if (fa != fb) return fa.compareTo(fb);
        return displayOf(a).compareTo(displayOf(b));
      });

      final hasRealName = info.remark.isNotEmpty || info.nickName.isNotEmpty;
      var name = info.remark.isNotEmpty ? info.remark : info.nickName;
      if (name.isEmpty && uniqueMembers.isNotEmpty) {
        // 未命名群按微信风格用成员名拼接
        final preview = uniqueMembers.take(4).map(displayOf).join('、');
        name = uniqueMembers.length > 4 ? '$preview等' : preview;
      }
      if (name.isEmpty) name = username;

      groups[username] = YzWechatGroup(
        username: username,
        name: name,
        owner: roomOwners[username] ?? '',
        memberUsernames: uniqueMembers,
        hasRealName: hasRealName,
      );

      for (final m in uniqueMembers) {
        memberGroups.putIfAbsent(m, () => <String>[]).add(username);
        memberNames[m] = displayOf(m);
        final mi = contactInfo[m];
        if (mi == null || !mi.isFriend) {
          memberOnly.add(m);
        }
      }
    }

    // 兜底：chatroom_member 里有但 contact 表未收录的群行
    for (final entry in roomMembers.entries) {
      final room = entry.key;
      if (groups.containsKey(room)) continue;
      final uniqueMembers = <String>[];
      final seen = <String>{};
      for (final m in entry.value) {
        if (seen.add(m)) uniqueMembers.add(m);
        memberGroups.putIfAbsent(m, () => <String>[]).add(room);
        memberNames[m] = displayOf(m);
        final mi = contactInfo[m];
        if (mi == null || !mi.isFriend) memberOnly.add(m);
      }
      final preview = uniqueMembers.take(4).map(displayOf).join('、');
      groups[room] = YzWechatGroup(
        username: room,
        name: preview.isEmpty ? room : (uniqueMembers.length > 4 ? '$preview等' : preview),
        owner: roomOwners[room] ?? '',
        memberUsernames: uniqueMembers,
        hasRealName: false,
      );
    }

    return YzGroupData(
      groups: groups,
      memberGroups: memberGroups,
      memberOnlyUsernames: memberOnly,
      memberNames: memberNames,
    );
  }

  /// 容错读取整张表：TEXT 列统一 CAST AS BLOB 后按 UTF-8 解码
  Future<List<Map<String, dynamic>>> _safeQuery(Database db, String table) async {
    final safeTable = table.replaceAll('"', '""');
    final pragma = await db.rawQuery('PRAGMA table_info("$safeTable")');
    final textCols = <String>{};
    final selectParts = <String>[];
    for (final col in pragma) {
      final name = _str(col['name']);
      if (name.isEmpty) continue;
      final safeCol = name.replaceAll('"', '""');
      if ((_str(col['type'])).toUpperCase() == 'TEXT') {
        textCols.add(name);
        selectParts.add('CAST("$safeCol" AS BLOB) AS "$safeCol"');
      } else {
        selectParts.add('"$safeCol"');
      }
    }
    if (selectParts.isEmpty) return <Map<String, dynamic>>[];
    final raw = await db.rawQuery('SELECT ${selectParts.join(', ')} FROM "$safeTable"');
    return raw.map((row) {
      final map = Map<String, dynamic>.from(row);
      for (final col in textCols) {
        final v = map[col];
        if (v is List<int>) {
          map[col] = utf8.decode(v, allowMalformed: true);
        }
      }
      return map;
    }).toList();
  }

  static String _str(dynamic v) {
    if (v == null) return '';
    if (v is String) return v;
    if (v is List<int>) return utf8.decode(v, allowMalformed: true);
    return v.toString();
  }
}

class _ContactLite {
  const _ContactLite({
    required this.username,
    required this.isGroup,
    required this.isFriend,
    required this.remark,
    required this.nickName,
    required this.alias,
    required this.deleteFlag,
  });

  final String username;
  final bool isGroup;
  final bool isFriend;
  final String remark;
  final String nickName;
  final String alias;
  final int deleteFlag;

  String get displayName {
    if (remark.isNotEmpty) return remark;
    if (nickName.isNotEmpty) return nickName;
    if (alias.isNotEmpty) return alias;
    return username;
  }
}
