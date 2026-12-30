// M4 · F-31：按任务打包导出门面 + 留痕（只读查询，绝不回写微信）
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import '../../core/export_manifest.dart';
import '../../core/message_locator.dart';
import '../../core/readonly_verifier.dart';
import '../state.dart';
import '../models.dart';

/// 打包范围预演与执行结果
class ExportJobService {
  ExportJobService(this.c);

  final YuzhanController c;

  static const int maxSessions = 60;
  static const int maxMessagesPerSession = 4000;
  static const int maxAssetsInZip = 300;

  /// 只读采集范围内消息与资料库条目（通用 Map，供 core 纯函数使用）
  Future<({List<Map<String, dynamic>> messages, List<Map<String, dynamic>> assets})>
      collect(YzExportScope scope) async {
    final profileId = c.profileId;
    final db = c.appState.databaseService;
    final annotations = await c.db.getAnnotations(profileId);
    final sessionIds = scope.sessionIds.isEmpty
        ? c.sessions.take(maxSessions).map((s) => s.username).toList()
        : scope.sessionIds.take(maxSessions).toList();
    final sessionTitles = <String, String>{
      for (final s in c.sessions) s.username: c.contactDisplayName(s.username),
    };

    final messages = <Map<String, dynamic>>[];
    for (final sid in sessionIds) {
      final list = await db.getMessages(sid,
          limit: maxMessagesPerSession, offset: 0);
      for (final m in list) {
        final key = MessageLocator.fromMessage(
          m,
          profileId: profileId,
          sessionId: sid,
        ).canonicalKey;
        final legacy = MessageLocator.fromMessage(
          m,
          profileId: profileId,
          sessionId: sid,
        ).legacyKey;
        final note = annotations[key] ?? annotations[legacy];
        final tags = note == null
            ? <String>[]
            : (note['tags'] is List
                ? (note['tags'] as List).map((e) => '$e').toList()
                : <String>[]);
        messages.add({
          'locator_key': key,
          'session_id': sid,
          'session_title': sessionTitles[sid] ?? sid,
          'sender': c.contactDisplayName(m.senderUsername ?? ''),
          'content': m.displayContent,
          'create_time': m.createTime,
          'kind': m.isImageMessage
              ? 'image'
              : (m.isVoiceMessage
                  ? 'voice'
                  : (m.localType == 6 ? 'file' : 'text')),
          'tags': tags,
        });
      }
    }
    messages.sort((a, b) =>
        (b['create_time'] as int).compareTo(a['create_time'] as int));

    final assets = <Map<String, dynamic>>[];
    final saved = await c.db.getSavedFiles(profileId);
    for (final it in c.libraryItems) {
      final key = _assetKey(it, profileId);
      final note = annotations[key] ?? annotations[it.id];
      final tags = note == null
          ? <String>[]
          : (note['tags'] is List
              ? (note['tags'] as List).map((e) => '$e').toList()
              : <String>[]);
      final sec = _parseTimeSec(it.time);
      assets.add({
        'id': it.id,
        'name': it.name,
        'locator_key': key,
        'session_id': it.sessionId,
        'sender': it.sender,
        'content': it.text,
        'create_time': sec,
        'kind': it.kind,
        'size_bytes': _parseSizeBytes(it.size),
        'saved': saved.containsKey(it.id) || it.saved,
        'tags': tags,
        'item': it,
      });
    }
    return (messages: messages, assets: assets);
  }

  Future<YzExportPreview> preview(YzExportScope scope) async {
    final data = await collect(scope);
    return yzEstimateExportPreview(
      scope: scope,
      allMessages: data.messages,
      allAssets: data.assets,
    );
  }

  /// 执行打包并写留痕；输出文件原子独占创建，失败不留半成品
  Future<YzExportRecord> run({
    required YzExportScope scope,
    required String outputDir,
    required YzExportPreview preview,
    void Function(int done, int total, String stage)? onProgress,
  }) async {
    if (!YzExportScope.isValidFormat(scope.format)) {
      throw ArgumentError('不支持的导出格式：${scope.format}');
    }
    if (preview.isEmpty) {
      throw StateError('这个范围内没有可导出的内容，请调整范围后再试');
    }
    final profileId = c.profileId;
    final out = Directory(outputDir);
    if (!await out.exists()) await out.create(recursive: true);
    final data = await collect(scope);
    final messages = yzFilterExportMessages(data.messages, scope);
    final assets = yzFilterExportAssets(data.assets, scope);

    // 只读自证：前后哈希必须一致
    final taskId = 'export_${DateTime.now().microsecondsSinceEpoch}';
    final targets = await ReadOnlyVerifier.discoverTargets(
        c.appState.databaseService.dbPath);
    final before = await c.core.verifier.snapshot(profileId,
        files: targets, taskId: taskId);

    final ext = scope.format == 'zip'
        ? 'zip'
        : (scope.format == 'csv'
            ? 'csv'
            : (scope.format == 'html' ? 'html' : 'json'));
    final stamp = _stamp();
    final title = '${scope.humanSummary(sessionCount: preview.sessionCount)} · ${scope.formatLabel}';
    final file = await _exclusiveFile(out, '语栈导出_$stamp.$ext');
    String outputSha = '';
    int writtenBytes = 0;
    int assetCount = 0;
    try {
      onProgress?.call(0, messages.length + assets.length, '正在整理内容…');
      if (scope.format == 'zip') {
        final result = await _writeZip(
          file: file,
          scope: scope,
          messages: messages,
          assets: assets,
          onProgress: onProgress,
        );
        assetCount = result.assetCount;
      } else {
        final content = switch (scope.format) {
          'csv' => _renderCsv(messages),
          'html' => _renderHtml(title, messages),
          _ => _renderJson(scope, title, messages, assets),
        };
        await file.writeAsString(content);
      }
      final stat = await file.stat();
      writtenBytes = stat.size;
      outputSha = await ReadOnlyVerifier.hashFile(file);
    } catch (e) {
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      rethrow;
    }

    final after = await c.core.verifier.verify(
      profileId,
      before: before,
      files: targets,
      taskId: taskId,
    );
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final manifest = yzBuildExportManifest(
      scope: scope,
      messages: messages,
      assets: assets.take(maxAssetsInZip).toList(),
      outputSha256: outputSha,
      readonlyEqual: after.equal,
      createdAt: now,
    );
    if (scope.format == 'zip') {
      // 清单已随包内文件写入；这里仅用于留痕核对，不再二次改包
      assert(manifest.isNotEmpty);
    }

    final record = YzExportRecord(
      id: '${now}_${file.path.hashCode.abs()}',
      title: title,
      scope: scope,
      format: scope.format,
      filePath: file.path,
      sizeBytes: writtenBytes,
      messageCount: messages.length,
      assetCount: assetCount == 0 ? assets.length : assetCount,
      sha256: outputSha,
      readonlyEqual: after.equal,
      createdAt: now,
    );
    await c.db.upsertExportRecord(record.toRow(profileId));
    onProgress?.call(messages.length + assets.length,
        messages.length + assets.length, '已整理好');
    return record;
  }

  Future<({int assetCount})> _writeZip({
    required File file,
    required YzExportScope scope,
    required List<Map<String, dynamic>> messages,
    required List<Map<String, dynamic>> assets,
    void Function(int done, int total, String stage)? onProgress,
  }) async {
    final archive = Archive();
    final jsonl = utf8.encode(yzBuildMessagesJsonl(messages));
    archive.addFile(ArchiveFile('messages.jsonl', jsonl.length, jsonl));
    var copied = 0;
    final manifestAssets = <Map<String, dynamic>>[];
    final selected = assets.take(maxAssetsInZip).toList();
    for (var i = 0; i < selected.length; i++) {
      final a = selected[i];
      final item = a['item'] as YzLibraryItem?;
      String? sha = '';
      if (item != null) {
        try {
          final target = await c.previewService.resolve(item, c.profileId);
          if (target.path.isNotEmpty) {
            final src = File(target.path);
            if (await src.exists()) {
              final bytes = await src.readAsBytes();
              final name = _safeName('${a['name']}');
              archive.addFile(ArchiveFile('files/$name', bytes.length, bytes));
              sha = await ReadOnlyVerifier.hashFile(src);
              copied++;
            }
          }
        } catch (_) {}
      }
      manifestAssets.add({
        'name': a['name'] ?? '',
        'locator_key': a['locator_key'] ?? '',
        'size_bytes': a['size_bytes'] ?? 0,
        'sha256': sha ?? '',
      });
      onProgress?.call(i + 1, selected.length, '正在打包原件…');
    }
    final manifestBytes = utf8.encode(jsonEncode({
      'generator': '语栈 Trace',
      'scope': scope.toJson(),
      'message_count': messages.length,
      'asset_count': copied,
      'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'messages_file': 'messages.jsonl',
      'assets': manifestAssets,
    }));
    archive.addFile(
        ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
    final zipped = ZipEncoder().encode(archive);
    if (zipped == null) throw StateError('打包原件时没能生成压缩包');
    await file.writeAsBytes(zipped);
    return (assetCount: copied);
  }

  static String _renderCsv(List<Map<String, dynamic>> messages) {
    final buf = StringBuffer('\uFEFF时间,会话,发送人,类型,内容,定位\n');
    for (final m in messages) {
      buf.writeln([
        _fmtTime(_int(m['create_time'])),
        m['session_title'] ?? '',
        m['sender'] ?? '',
        m['kind'] ?? '',
        m['content'] ?? '',
        m['locator_key'] ?? '',
      ].map((v) => _csvCell('$v')).join(','));
    }
    return buf.toString();
  }

  static String _renderJson(
    YzExportScope scope,
    String title,
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> assets,
  ) =>
      const JsonEncoder.withIndent('  ').convert({
        'generator': '语栈 Trace',
        'title': title,
        'scope': scope.toJson(),
        'exported_at': DateTime.now().toIso8601String(),
        'message_count': messages.length,
        'messages': messages,
        'assets': assets
            .map((a) => {
                  'name': a['name'] ?? '',
                  'locator_key': a['locator_key'] ?? '',
                  'session_id': a['session_id'] ?? '',
                  'sender': a['sender'] ?? '',
                  'saved': a['saved'] ?? false,
                })
            .toList(),
      });

  static String _renderHtml(String title, List<Map<String, dynamic>> messages) {
    final rows = StringBuffer();
    for (final m in messages) {
      rows.writeln(
          '<div class="row"><div class="meta">${_esc('${m['session_title'] ?? ''} · ${m['sender'] ?? ''} · ${_fmtTime(_int(m['create_time']))}')}</div>'
          '<div class="body">${_esc('${m['content'] ?? ''}')}</div></div>');
    }
    return '''<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<title>${_esc(title)}</title><style>
body{font-family:system-ui,-apple-system,"Microsoft YaHei",sans-serif;background:#f5f5f5;color:#191919;margin:0;padding:24px}
h1{font-size:18px;margin:0 0 8px}header{color:#666;font-size:12px;margin-bottom:18px}
.row{background:#fff;border:1px solid #e5e5e5;border-radius:8px;padding:10px 14px;margin-bottom:8px}
.meta{font-size:11px;color:#888;margin-bottom:4px}.body{font-size:13px;white-space:pre-wrap;word-break:break-word}
</style></head><body><h1>${_esc(title)}</h1>
<header>由本机语栈 Trace 只读导出，共 ${messages.length} 条消息</header>$rows</body></html>''';
  }
}

String _csvCell(String v) {
  final s = v.replaceAll('"', '""');
  return s.contains(',') || s.contains('\n') || s.contains('"')
      ? '"$s"'
      : s;
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _safeName(String raw) {
  final clean = raw.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_').trim();
  return clean.isEmpty ? 'file' : clean;
}

Future<File> _exclusiveFile(Directory dir, String base) async {
  final stem = p.basenameWithoutExtension(base);
  final ext = p.extension(base);
  for (var i = 0; i < 999; i++) {
    final name = i == 0 ? base : '${stem}_$i$ext';
    final f = File(p.join(dir.path, name));
    try {
      await f.create(recursive: false);
      return f;
    } on FileSystemException {
      // 同名已存在或目录不可写时尝试下一序号；全部失败在循环结束后报错
      continue;
    }
  }
  throw StateError('无法创建独占导出文件');
}

String _stamp() {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}${two(d.month)}${two(d.day)}_${two(d.hour)}${two(d.minute)}${two(d.second)}';
}

String _fmtTime(int sec) {
  if (sec <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

String _assetKey(YzLibraryItem it, String profileId) {
  final m = it.message;
  if (m != null) {
    return MessageLocator.fromMessage(
      m,
      profileId: profileId,
      sessionId: it.sessionId,
    ).canonicalKey;
  }
  return it.id;
}

int _parseTimeSec(String raw) {
  final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
  if (m != null) {
    final dt = DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
    return dt.millisecondsSinceEpoch ~/ 1000;
  }
  return int.tryParse(raw.trim()) ?? 0;
}

int _parseSizeBytes(String raw) {
  final m = RegExp(r'([\d.]+)\s*(B|KB|MB|GB)?', caseSensitive: false)
      .firstMatch(raw.trim());
  if (m == null) return 0;
  final v = double.tryParse(m.group(1) ?? '') ?? 0;
  final unit = (m.group(2) ?? 'B').toUpperCase();
  final factor = switch (unit) {
    'KB' => 1024,
    'MB' => 1024 * 1024,
    'GB' => 1024 * 1024 * 1024,
    _ => 1,
  };
  return (v * factor).round();
}

int _int(dynamic v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);
