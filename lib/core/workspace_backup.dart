// F-16 侧车备份与恢复：只操作 workspace.db 与语栈自有 Backup 目录，绝不触碰微信库
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../services/app_path_service.dart';
import '../services/config_service.dart';
import '../yuzhan/services/workspace_db.dart';
import 'readonly_verifier.dart';

class YzBackupInfo {
  const YzBackupInfo({
    required this.directory,
    required this.createdAt,
    required this.dbSha256,
    required this.sizeBytes,
    required this.profileIds,
    required this.tableCounts,
    required this.label,
    this.schemaVersion = 4,
  });

  final String directory;
  final int createdAt;
  final String dbSha256;
  final int sizeBytes;
  final List<String> profileIds;
  final Map<String, int> tableCounts;
  final String label;
  final int schemaVersion;

  DateTime get createdTime =>
      DateTime.fromMillisecondsSinceEpoch(createdAt * 1000);

  static YzBackupInfo? tryLoad(String dirPath) {
    final file = File(p.join(dirPath, 'backup_manifest.json'));
    if (!file.existsSync()) return null;
    try {
      final m = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final counts = <String, int>{};
      (m['table_counts'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
        counts[k] = (v as num).toInt();
      });
      return YzBackupInfo(
        directory: dirPath,
        createdAt: (m['created_at'] as num).toInt(),
        dbSha256: m['db_sha256'] as String? ?? '',
        sizeBytes: (m['size_bytes'] as num).toInt(),
        profileIds: (m['profile_ids'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        tableCounts: counts,
        label: m['label'] as String? ?? '手动备份',
        schemaVersion: (m['schema_version'] as num?)?.toInt() ?? 4,
      );
    } catch (_) {
      return null;
    }
  }
}

class WorkspaceBackup {
  WorkspaceBackup(this.db, {ConfigService? config})
      : _config = config ?? ConfigService();

  final WorkspaceDb db;
  final ConfigService _config;

  Future<Directory> backupRoot() async {
    final docs =
        await AppPathService.getDocumentsDirectory(configService: _config);
    final dir = Directory(p.join(docs.path, 'YuzhanTrace', 'Backup'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 立即备份：先记表行数与档案列表，再拷贝单文件并写清单（原子目录、绝不覆盖）
  Future<YzBackupInfo> backup({String label = '手动备份'}) async {
    final source = File(db.path);
    if (db.path.isEmpty || !await source.exists()) {
      throw StateError('本机档案还没准备好，暂时无法备份');
    }
    final counts = await db.tableRowCounts();
    final profileRows = await db.rawProfiles();
    final root = await backupRoot();
    final stamp = _stamp(DateTime.now());
    var dir = Directory(p.join(root.path, stamp));
    var seq = 1;
    while (await dir.exists()) {
      dir = Directory(p.join(root.path, '${stamp}_$seq'));
      seq++;
    }
    await dir.create(recursive: true);
    final target = File(p.join(dir.path, 'workspace.db'));
    await source.copy(target.path);
    final hash = await ReadOnlyVerifier.hashFile(target);
    final stat = await target.stat();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final manifest = {
      'schema_version': 4,
      'label': label,
      'created_at': now,
      'source_path': db.path,
      'db_sha256': hash,
      'size_bytes': stat.size,
      'profile_ids': profileRows,
      'table_counts': counts,
    };
    await File(p.join(dir.path, 'backup_manifest.json'))
        .writeAsString(jsonEncode(manifest));
    return YzBackupInfo(
      directory: dir.path,
      createdAt: now,
      dbSha256: hash,
      sizeBytes: stat.size,
      profileIds: profileRows,
      tableCounts: counts,
      label: label,
      schemaVersion: 4,
    );
  }

  Future<List<YzBackupInfo>> list() async {
    final root = await backupRoot();
    final dirs =
        (await root.list().toList()).whereType<Directory>().toList();
    final infos = <YzBackupInfo>[];
    for (final d in dirs) {
      final info = YzBackupInfo.tryLoad(d.path);
      if (info != null) infos.add(info);
    }
    infos.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return infos;
  }

  /// 恢复：先自动备份当前 → 校验清单哈希 → 关连接后原子替换 → 回调重开并重连
  /// [onReopen] 必须重新打开侧车并刷新档案指针；失败时自动回滚到恢复前备份
  Future<YzBackupInfo> restore(
    String backupDir, {
    Future<void> Function()? onReopen,
  }) async {
    final info = YzBackupInfo.tryLoad(backupDir);
    if (info == null) throw StateError('这份备份不完整，换一份试试');
    final src = File(p.join(backupDir, 'workspace.db'));
    if (!await src.exists()) throw StateError('备份里找不到档案文件');
    final actual = await ReadOnlyVerifier.hashFile(src);
    if (info.dbSha256.isNotEmpty && actual != info.dbSha256) {
      throw StateError('备份文件与清单不一致，已停止恢复');
    }

    // 恢复前自动留一份快照，任何失败都可回到原点
    final safety = await backup(label: '恢复前自动备份');
    final target = File(db.path);
    try {
      await db.close();
      final tmp = File('${target.path}.restore_tmp');
      if (await tmp.exists()) await tmp.delete();
      await src.copy(tmp.path);
      if (await target.exists()) await target.delete();
      await tmp.rename(target.path);
      if (onReopen != null) await onReopen();
      return info;
    } catch (e) {
      // 原子回滚：把恢复前快照写回
      try {
        await db.close();
        final safetyFile = File(p.join(safety.directory, 'workspace.db'));
        if (await safetyFile.exists()) {
          if (await target.exists()) await target.delete();
          await safetyFile.copy(target.path);
        }
        if (onReopen != null) await onReopen();
      } catch (_) {}
      throw StateError('恢复没有完成，已回到恢复前状态：$e');
    }
  }

  static String _stamp(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}_'
      '${dt.hour.toString().padLeft(2, '0')}'
      '${dt.minute.toString().padLeft(2, '0')}'
      '${dt.second.toString().padLeft(2, '0')}';
}
