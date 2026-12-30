// F-14 原件下载：图片/文件/语音原格式复制，附清单与 SHA-256 校验，同名不覆盖
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../services/config_service.dart';
import '../services/database_service.dart';
import '../yuzhan/models.dart';
import '../yuzhan/services/workspace_db.dart';
import 'archive_service.dart';
import 'core_settings.dart';
import 'readonly_verifier.dart';
import 'task_center.dart';

class YzDownloadOutcome {
  const YzDownloadOutcome({
    required this.files,
    required this.manifestPath,
    required this.readonlyEqual,
  });

  final List<String> files;
  final String manifestPath;
  final bool readonlyEqual;
}

class DownloadService {
  DownloadService({
    required this.db,
    required this.config,
    required this.database,
    required this.settings,
    required this.verifier,
  });

  final WorkspaceDb db;
  final ConfigService config;
  final DatabaseService database;
  final CoreSettings settings;
  final ReadOnlyVerifier verifier;

  Future<String> defaultDirectory() async {
    final cfg = await settings.load('');
    if (cfg.downloadDirectory.trim().isNotEmpty) {
      return cfg.downloadDirectory.trim();
    }
    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.systemTemp.path;
    return p.join(home, 'Downloads');
  }

  Future<YzTaskResult> downloadOriginals({
    required String profileId,
    required List<YzPreviewTarget> targets,
    String? outputDir,
    YzTaskProgress? progress,
  }) async {
    final dirPath = (outputDir ?? await defaultDirectory()).trim();
    final dir = Directory(dirPath);
    if (!await dir.exists()) await dir.create(recursive: true);

    final readonlyTargets =
        await ReadOnlyVerifier.discoverTargets(database.dbPath);
    final before = await verifier.snapshot(profileId, files: readonlyTargets);

    final rows = <Map<String, dynamic>>[];
    final copied = <String>[];
    for (var i = 0; i < targets.length; i++) {
      final t = targets[i];
      if (t.path.isEmpty) continue;
      final src = File(t.path);
      if (!await src.exists()) continue;
      final dest = await ArchiveService.copyUnique(src, dir, t.name);
      final digest = await ReadOnlyVerifier.hashFile(dest);
      rows.add({
        'name': p.basename(dest.path),
        'size_bytes': dest.lengthSync(),
        'sha256': digest,
        'kind': t.kind,
        'sender': t.sender,
        'session': t.session,
        'time': t.time,
        'message_id': t.id,
      });
      copied.add(dest.path);
      progress?.report(i + 1, targets.length, '已下载 ${i + 1} 个原件');
    }

    final after = await verifier.verify(
      profileId,
      before: before,
      files: readonlyTargets,
    );

    final now = DateTime.now();
    final stamp = '${now.year}${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final manifest = {
      'format': 'yuzhan-download-v1',
      'created_at': now.toIso8601String(),
      'count': rows.length,
      'readonly_check': {
        'before_hash': before.beforeHash,
        'after_hash': after.afterHash,
        'checked_files': after.checkedFiles,
        'equal': after.equal,
      },
      'files': rows,
    };
    final manifestFile = await _writeUniqueText(
      dir,
      'download_manifest_$stamp.json',
      const JsonEncoder.withIndent('  ').convert(manifest),
    );

    return YzTaskResult(
      detail: '已下载 ${rows.length} 个原件',
      data: {
        'files': copied,
        'manifest_path': manifestFile.path,
        'readonly_equal': after.equal,
      },
      readonlyEqual: after.equal,
    );
  }

  static Future<File> _writeUniqueText(
      Directory dir, String rawName, String content) async {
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
        await dest.writeAsString(content);
        return dest;
      } on FileSystemException catch (e) {
        final code = e.osError?.errorCode;
        if (code == 17 || code == 80 || code == 183) continue;
        rethrow;
      }
    }
    throw StateError('同名清单过多，无法保存');
  }
}
