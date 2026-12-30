// F-13 保存任务：按会话/时间范围保存结构化消息与关联媒体原件到 archive/
// 产物独立可阅读，含 messages.jsonl + files/ + manifest.json（SHA-256 与只读自证）
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/message.dart';
import '../services/app_path_service.dart';
import '../services/config_service.dart';
import '../services/database_service.dart';
import '../yuzhan/models.dart';
import '../yuzhan/services/file_preview_service.dart';
import '../yuzhan/services/workspace_db.dart';
import 'core_settings.dart';
import 'parse_scheduler.dart';
import 'readonly_verifier.dart';
import 'task_center.dart';

class YzArchiveOutcome {
  const YzArchiveOutcome({
    required this.directory,
    required this.messageCount,
    required this.mediaCount,
    required this.manifestPath,
    required this.readonlyEqual,
    this.truncated = false,
    this.missingMedia = 0,
  });

  final String directory;
  final int messageCount;
  final int mediaCount;
  final String manifestPath;
  final bool readonlyEqual;
  final bool truncated;
  final int missingMedia;
}

class ArchiveService {
  ArchiveService({
    required this.db,
    required this.config,
    required this.database,
    required this.settings,
    required this.parseScheduler,
    required this.previewService,
    required this.verifier,
  });

  final WorkspaceDb db;
  final ConfigService config;
  final DatabaseService database;
  final CoreSettings settings;
  final ParseScheduler parseScheduler;
  final FilePreviewService previewService;
  final ReadOnlyVerifier verifier;

  Future<YzTaskResult> saveRange({
    required String profileId,
    required String sessionId,
    String sessionTitle = '',
    int? fromSec,
    int? toSec,
    YzTaskProgress? progress,
  }) async {
    final cfg = await settings.load(profileId);
    final targets = await ReadOnlyVerifier.discoverTargets(database.dbPath);
    final before = await verifier.snapshot(profileId, files: targets);

    final range = await parseScheduler.collectRange(
      profileId,
      sessionId,
      fromSec: fromSec,
      toSec: toSec,
      effective: cfg,
      progress: progress,
    );

    final docs =
        await AppPathService.getDocumentsDirectory(configService: config);
    final now = DateTime.now();
    final ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final label = yzSafeSegment(sessionTitle.isEmpty ? sessionId : sessionTitle);
    final stamp = '${now.year}${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final outDir = Directory(p.join(
        docs.path, 'YuzhanTrace', 'Archive', yzSafeSegment(profileId), ym,
        '${label}_$stamp'));
    final filesDir = Directory(p.join(outDir.path, 'files'));
    if (!await filesDir.exists()) await filesDir.create(recursive: true);

    // 1. 结构化消息落盘（按保存策略输出 JSONL / JSON / CSV，含稳定定位键）
    final rows = [
      for (final m in range.messages) _messageToMap(profileId, sessionId, m),
    ];
    final messagesFileName = switch (cfg.saveExportFormat) {
      'json' => 'messages.json',
      'csv' => 'messages.csv',
      _ => 'messages.jsonl',
    };
    final messagesFile = File(p.join(outDir.path, messagesFileName));
    switch (cfg.saveExportFormat) {
      case 'json':
        await messagesFile.writeAsString(
            const JsonEncoder.withIndent('  ').convert(rows));
      case 'csv':
        final buf = StringBuffer(
            'message_key,create_time,sender,is_send,content\n');
        for (final r in rows) {
          buf.writeln([
            '${r['message_key']}',
            '${r['create_time']}',
            '${r['sender']}',
            '${r['is_send']}',
            '${r['content']}',
          ].map(_csvCell).join(','));
        }
        await messagesFile.writeAsString(buf.toString());
      default:
        final sink = messagesFile.openWrite();
        try {
          for (var i = 0; i < rows.length; i++) {
            sink.writeln(jsonEncode(rows[i]));
            if (i % 50 == 0) {
              progress?.report(i, rows.length, '已存好 $i 条消息');
            }
          }
        } finally {
          await sink.close();
        }
    }

    // 2. 关联媒体原件副本（原格式、不覆盖、带 SHA-256）
    final mediaRows = <Map<String, dynamic>>[];
    var missing = 0;
    if (cfg.saveIncludeMedia) {
      final mediaMessages = range.messages
          .where((m) => parseScheduler.shouldIncludeMedia(m, cfg))
          .toList();
      for (var i = 0; i < mediaMessages.length; i++) {
        final m = mediaMessages[i];
        final asset = _libraryItemFromMessage(m, sessionId, sessionTitle);
        try {
          final resolved = await previewService.resolve(asset, profileId);
          if (resolved.path.isNotEmpty && File(resolved.path).existsSync()) {
            final copied = await copyUnique(
              File(resolved.path),
              filesDir,
              asset.name,
            );
            final digest = await ReadOnlyVerifier.hashFile(copied);
            mediaRows.add({
              'message_key': yzStableMessageKey(profileId, sessionId, m),
              'name': asset.name,
              'relative_path': p.join('files', p.basename(copied.path)),
              'size_bytes': copied.lengthSync(),
              'sha256': digest,
              'sender': asset.sender,
              'time': asset.time,
            });
          } else {
            missing++;
          }
        } catch (_) {
          missing++;
        }
        progress?.report(
          i + 1,
          mediaMessages.length,
          '已存好 ${i + 1} 个原件',
        );
      }
    }

    final after = await verifier.verify(
      profileId,
      before: before,
      files: targets,
    );

    // 3. 清单（含前后只读哈希自证）
    final manifest = {
      'format': 'yuzhan-archive-v1',
      'created_at': now.toIso8601String(),
      'profile_id': profileId,
      'session_id': sessionId,
      'session_title': sessionTitle.isNotEmpty ? sessionTitle : sessionId,
      'from_sec': fromSec,
      'to_sec': toSec,
      'message_count': range.messages.length,
      'truncated': range.truncated,
      'messages_file': messagesFileName,
      'messages_format': cfg.saveExportFormat,
      'files': mediaRows,
      'missing_media': missing,
      'readonly_check': {
        'before_hash': before.beforeHash,
        'after_hash': after.afterHash,
        'checked_files': after.checkedFiles,
        'equal': after.equal,
      },
    };
    final manifestFile = File(p.join(outDir.path, 'manifest.json'));
    await manifestFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(manifest));

    return YzTaskResult(
      detail: '已存好 ${range.messages.length} 条消息与 ${mediaRows.length} 个原件',
      data: {
        'directory': outDir.path,
        'manifest_path': manifestFile.path,
        'message_count': range.messages.length,
        'messages_format': cfg.saveExportFormat,
        'media_count': mediaRows.length,
        'missing_media': missing,
        'readonly_equal': after.equal,
      },
      readonlyEqual: after.equal,
    );
  }

  Map<String, dynamic> _messageToMap(
      String profileId, String sessionId, Message m) {
    return {
      'message_key': yzStableMessageKey(profileId, sessionId, m),
      'session_id': sessionId,
      'local_id': m.localId,
      'server_id': m.serverId,
      'local_type': m.localType,
      'sort_seq': m.sortSeq,
      'origin_source': m.originSource,
      'create_time': m.createTime,
      'is_send': m.isSend,
      'sender': m.senderUsername ?? '',
      'content': m.displayContent,
    };
  }

  YzLibraryItem _libraryItemFromMessage(
      Message m, String sessionId, String sessionTitle) {
    final key = 'asset_${sessionId}_${m.localId}_${m.createTime}';
    final xml =
        m.compressContent.isNotEmpty ? m.compressContent : m.messageContent;
    final title = _xmlValue(xml, 'title');
    final ext = m.isVoiceMessage ? '.silk' : (m.isImageMessage ? '.jpg' : '');
    final name = title.isNotEmpty
        ? title
        : '${m.localId}_${m.createTime}$ext';
    final kind = m.isImageMessage
        ? 'image'
        : (m.isVoiceMessage ? 'voice' : 'file');
    final dt = DateTime.fromMillisecondsSinceEpoch(m.createTime * 1000);
    final time = '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
    return YzLibraryItem(
      id: key,
      kind: kind,
      name: name,
      text: m.displayContent,
      sender: m.isSend == 1 ? '我' : (m.senderUsername ?? ''),
      session: sessionTitle.isNotEmpty ? sessionTitle : sessionId,
      sessionId: sessionId,
      time: time,
      message: m,
    );
  }

  String _xmlValue(String xml, String tag) {
    final m = RegExp('<$tag>([^<]*)</$tag>').firstMatch(xml);
    return m?.group(1)?.trim() ?? '';
  }

  static String _csvCell(String raw) =>
      '"${raw.replaceAll('"', '""').replaceAll('\r', ' ').replaceAll('\n', ' ')}"';

  /// 原子独占创建，同名按 (1)/(2) 递增，绝不覆盖任何既有文件
  static Future<File> copyUnique(
      File source, Directory dir, String rawName) async {
    final safe = yzSafeSegment(rawName);
    final dot = safe.lastIndexOf('.');
    final stem = dot > 0 ? safe.substring(0, dot) : safe;
    final ext = dot > 0 ? safe.substring(dot) : '';
    for (var i = 0; i < 999; i++) {
      final name = i == 0 ? '$stem$ext' : '$stem($i)$ext';
      final dest = File(p.join(dir.path, name));
      if (dest.existsSync()) continue;
      try {
        await dest.create(recursive: false);
        await source.copy(dest.path);
        return dest;
      } on FileSystemException catch (e) {
        final code = e.osError?.errorCode;
        if (code == 17 || code == 80 || code == 183) continue;
        rethrow;
      }
    }
    throw StateError('同名原件过多，无法保存');
  }
}
