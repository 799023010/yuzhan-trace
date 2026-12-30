// 只读自证：流式计算微信原始库文件前后 SHA-256，绝不写/删/移动微信目录
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../yuzhan/services/workspace_db.dart';

class YzReadonlyReport {
  const YzReadonlyReport({
    required this.beforeHash,
    required this.afterHash,
    required this.checkedFiles,
    this.reportId = '',
    this.taskId = '',
  });

  final String reportId;
  final String taskId;
  final String beforeHash;
  final String afterHash;
  final int checkedFiles;
  bool get equal =>
      beforeHash.isNotEmpty && beforeHash == afterHash;
}

/// 只读哈希校验器。默认只检查当前连接的会话库及其同目录最多 20 个 .db 文件，
/// 避免遍历整个微信缓存目录；也可显式传入文件列表用于单测或定向校验。
class ReadOnlyVerifier {
  ReadOnlyVerifier(this.db);

  final WorkspaceDb db;
  static const int maxFiles = 20;

  /// 计算一组文件的组合 SHA-256；文件按规范化路径排序，逐文件喂入
  /// `<相对名>\0<长度>\0<文件SHA-256>\n`，单个文件 >2GB 直接报错拒绝扫描。
  Future<YzReadonlyReport> snapshot(
    String profileId, {
    required List<String> files,
    String taskId = '',
    String reportId = '',
  }) async {
    final unique = <String>{};
    for (final f in files) {
      if (f.trim().isEmpty) continue;
      unique.add(p.normalize(f));
    }
    final sorted = unique.toList()..sort();
    final digestSink = _DigestSink();
    final hasher = sha256.startChunkedConversion(digestSink);
    var checked = 0;
    for (final file in sorted.take(maxFiles)) {
      final entity = File(file);
      if (!await entity.exists()) continue;
      final stat = await entity.stat();
      if (stat.size > 2 * 1024 * 1024 * 1024) {
        throw StateError('单个文件超过 2GB，已跳过只读校验');
      }
      final fileHash = await hashFile(entity);
      final name = p.basename(file);
      hasher.add(utf8.encode('$name\0${stat.size}\0$fileHash\n'));
      checked++;
    }
    hasher.close();
    final hash = digestSink.value?.toString() ?? '';
    final id = reportId.isEmpty
        ? 'ro_${DateTime.now().microsecondsSinceEpoch}'
        : reportId;
    final report = YzReadonlyReport(
      reportId: id,
      taskId: taskId,
      beforeHash: hash,
      afterHash: hash,
      checkedFiles: checked,
    );
    await db.insertReadonlyReport(
      profileId: profileId,
      reportId: id,
      taskId: taskId,
      beforeHash: hash,
      afterHash: hash,
      checkedFiles: checked,
      equal: true,
    );
    return report;
  }

  /// 按连接库路径推导只读校验目标（仅 .db 文件，目录不存在时返回空列表）
  static Future<List<String>> discoverTargets(String? dbPath) async {
    if (dbPath == null || dbPath.trim().isEmpty) return const [];
    final main = File(dbPath);
    if (!await main.exists()) return const [];
    final result = <String>[main.path];
    final dir = main.parent;
    try {
      final entities = await dir.list().toList();
      for (final e in entities) {
        if (e is File && p.extension(e.path).toLowerCase() == '.db') {
          if (p.normalize(e.path) != p.normalize(main.path)) {
            result.add(e.path);
          }
        }
        if (result.length >= maxFiles) break;
      }
    } catch (_) {
      // 目录不可列举时至少校验主库
    }
    return result;
  }

  Future<YzReadonlyReport> verify(
    String profileId, {
    required YzReadonlyReport before,
    required List<String> files,
    String taskId = '',
  }) async {
    final after = await snapshot(
      profileId,
      files: files,
      taskId: taskId,
      reportId: '${before.reportId}_after',
    );
    final equal = before.beforeHash == after.beforeHash &&
        before.beforeHash.isNotEmpty;
    await db.insertReadonlyReport(
      profileId: profileId,
      reportId: '${before.reportId}_final',
      taskId: taskId,
      beforeHash: before.beforeHash,
      afterHash: after.afterHash,
      checkedFiles: after.checkedFiles,
      equal: equal,
    );
    return YzReadonlyReport(
      reportId: before.reportId,
      taskId: taskId,
      beforeHash: before.beforeHash,
      afterHash: after.afterHash,
      checkedFiles: after.checkedFiles,
    );
  }

  /// 流式计算单个文件 SHA-256（供各内核服务复用）
  static Future<String> hashFile(File file) async {
    final sink = _DigestSink();
    final hasher = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      hasher.add(chunk);
    }
    hasher.close();
    return sink.value?.toString() ?? '';
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void addError(Object error, [StackTrace? stackTrace]) => throw error;
  @override
  Future<void> close() async {}
}
