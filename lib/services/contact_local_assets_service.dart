import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/contact_extra_buffer.dart';
import 'database_service.dart';

/// 从解密后的 contact.db / head_image.db 读取本地扩展资料与头像二进制。
/// 全程只读打开、读完即关，不长时间占用文件句柄，避免影响后续重新解密覆盖。
class ContactLocalAssetsService {
  ContactLocalAssetsService(this.databaseService);

  final DatabaseService databaseService;

  /// 读取微信标签、地区、性别、签名（key = username）。
  Future<Map<String, ContactExtraMeta>> loadContactMeta() async {
    final out = <String, ContactExtraMeta>{};
    String? dbPath;
    try {
      dbPath = await databaseService.getContactDatabasePath();
    } catch (_) {}
    if (dbPath == null || !await File(dbPath).exists()) return out;

    sqfliteFfiInit();
    Database? db;
    try {
      db = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      final labels = <int, String>{};
      try {
        final labelRows = await db.rawQuery(
          'SELECT label_id_, CAST(label_name_ AS BLOB) AS name_blob FROM contact_label',
        );
        for (final r in labelRows) {
          final id = r['label_id_'];
          final idInt = id is int ? id : int.tryParse('$id') ?? 0;
          final raw = r['name_blob'];
          final name = raw is List<int>
              ? utf8.decode(raw, allowMalformed: true).trim()
              : (raw?.toString() ?? '').trim();
          if (idInt > 0 && name.isNotEmpty) labels[idInt] = name;
        }
      } catch (_) {
        // 老版本库无 contact_label 表时仅解析地区/签名
      }

      final rows = await db.rawQuery(
        'SELECT CAST(username AS BLOB) AS u_blob, CAST(extra_buffer AS BLOB) AS eb FROM contact',
      );
      for (final r in rows) {
        final uRaw = r['u_blob'];
        final username = uRaw is List<int>
            ? utf8.decode(uRaw, allowMalformed: true).trim()
            : (uRaw?.toString() ?? '').trim();
        if (username.isEmpty) continue;
        final eb = r['eb'];
        final meta = ContactExtraBufferParser.parse(eb is List<int> ? eb : null);
        final tagNames = <String>[];
        for (final id in meta.labelIds) {
          final name = labels[id];
          if (name != null && name.isNotEmpty && !tagNames.contains(name)) {
            tagNames.add(name);
          }
        }
        out[username] = meta.withWechatTags(tagNames);
      }
    } catch (_) {
      // 实时加密库或非标准结构时安全降级为空扩展信息
    } finally {
      try {
        await db?.close();
      } catch (_) {}
    }
    return out;
  }

  /// 读取 head_image.db 中缓存的头像 JPEG/PNG 字节（key = username）。
  Future<Map<String, Uint8List>> loadLocalAvatars() async {
    final out = <String, Uint8List>{};
    final sessionPath = databaseService.dbPath;
    if (sessionPath == null || sessionPath.isEmpty) return out;
    try {
      File? avatarDbFile;
      final sibling = File(
          p.join(p.dirname(sessionPath), 'head_image.db'));
      if (await sibling.exists()) {
        avatarDbFile = sibling;
      } else {
        // 兼容非扁平目录：在解密账号目录下浅层查找 head_image.db
        final rootDir = Directory(p.dirname(sessionPath));
        if (await rootDir.exists()) {
          await for (final entity
              in rootDir.list(recursive: true, followLinks: false)) {
            if (entity is File &&
                p.basename(entity.path).toLowerCase() == 'head_image.db') {
              avatarDbFile = entity;
              break;
            }
          }
        }
      }
      if (avatarDbFile == null) return out;

      sqfliteFfiInit();
      final db = await databaseFactoryFfi.openDatabase(
        avatarDbFile.path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        final rows = await db.rawQuery(
          'SELECT CAST(username AS BLOB) AS u_blob, image_buffer FROM head_image',
        );
        for (final r in rows) {
          final uRaw = r['u_blob'];
          final username = uRaw is List<int>
              ? utf8.decode(uRaw, allowMalformed: true).trim()
              : (uRaw?.toString() ?? '').trim();
          final img = r['image_buffer'];
          if (username.isEmpty || img is! List<int> || img.length < 64) continue;
          out[username] = Uint8List.fromList(img);
        }
      } finally {
        await db.close();
      }
    } catch (_) {}
    return out;
  }
}
