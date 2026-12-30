// M4 · F-31：按任务打包导出的范围、体量预览与清单（纯函数、宿主无关）
import 'dart:convert';
import 'library_filter.dart';

const List<String> yzExportFormats = ['html', 'csv', 'json', 'zip'];

class YzExportScope {
  const YzExportScope({
    this.sessionIds = const [],
    this.fromSec,
    this.toSec,
    this.tags = const [],
    this.savedOnly = false,
    this.format = 'json',
  });

  final List<String> sessionIds;
  final int? fromSec;
  final int? toSec;
  final List<String> tags;
  final bool savedOnly;
  final String format;

  static bool isValidFormat(String f) => yzExportFormats.contains(f);

  String get formatLabel => switch (format) {
        'html' => '网页（HTML）',
        'csv' => '表格（CSV）',
        'json' => '数据（JSON）',
        'zip' => '原件包（ZIP）',
        _ => format.toUpperCase(),
      };

  /// 前台人话范围摘要，不出现哈希与路径
  String humanSummary({int sessionCount = 0}) {
    final parts = <String>[];
    parts.add(sessionIds.isEmpty
        ? '全部会话'
        : (sessionCount > 0 ? '$sessionCount 个会话' : '${sessionIds.length} 个会话'));
    if (fromSec != null || toSec != null) {
      parts.add('${_day(fromSec)} 至 ${_day(toSec)}');
    } else {
      parts.add('全部时间');
    }
    if (tags.isNotEmpty) parts.add('标签 ${tags.join(' / ')}');
    if (savedOnly) parts.add('只看已存好的原件');
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
        'session_ids': sessionIds,
        'from_sec': fromSec,
        'to_sec': toSec,
        'tags': tags,
        'saved_only': savedOnly,
        'format': format,
      };

  factory YzExportScope.fromJson(Map<String, dynamic> raw) => YzExportScope(
        sessionIds: _strList(raw['session_ids']),
        fromSec: _nullableInt(raw['from_sec']),
        toSec: _nullableInt(raw['to_sec']),
        tags: _strList(raw['tags']),
        savedOnly: raw['saved_only'] == true || raw['saved_only'] == 1,
        format: '${raw['format'] ?? 'json'}',
      );

  static String _day(int? sec) {
    if (sec == null) return '不限';
    final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }
}

/// 导出前体量预览：导出前必须展示，0 命中直接拒绝
class YzExportPreview {
  const YzExportPreview({
    required this.sessionCount,
    required this.messageCount,
    required this.assetCount,
    required this.estimatedBytes,
    required this.format,
  });

  final int sessionCount;
  final int messageCount;
  final int assetCount;
  final int estimatedBytes;
  final String format;

  bool get isEmpty => messageCount == 0 && assetCount == 0;

  String get sizeLabel {
    if (estimatedBytes < 1024) return '$estimatedBytes B';
    if (estimatedBytes < 1024 * 1024) {
      return '${(estimatedBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(estimatedBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String humanText() {
    final bits = <String>['$sessionCount 个会话', '$messageCount 条消息'];
    if (assetCount > 0) bits.add('$assetCount 个原件');
    return '这次会打包 ${bits.join('、')}，大约 $sizeLabel。';
  }
}

/// 按范围过滤消息与原件，并给出人话体量预估
YzExportPreview yzEstimateExportPreview({
  required YzExportScope scope,
  required Iterable<Map<String, dynamic>> allMessages,
  required Iterable<Map<String, dynamic>> allAssets,
}) {
  final messages = yzFilterExportMessages(allMessages, scope);
  final assets = yzFilterExportAssets(allAssets, scope);
  final sessions = <String>{
    ...messages.map((m) => '${m['session_id'] ?? ''}'),
    ...assets.map((a) => '${a['session_id'] ?? ''}'),
  }..remove('');
  final messageBytes = messages.length * 320;
  final assetBytes = assets.fold<int>(0,
      (sum, a) => sum + _int(a['size_bytes'] ?? a['sizeBytes'] ?? a['size']).clamp(0, 1 << 40));
  final estimated = scope.format == 'zip'
      ? messageBytes + (assetBytes * 0.85).round()
      : messageBytes + (scope.format == 'csv' ? (assetBytes ~/ 10) : assetBytes);
  return YzExportPreview(
    sessionCount: sessions.length,
    messageCount: messages.length,
    assetCount: assets.length,
    estimatedBytes: estimated,
    format: scope.format,
  );
}

/// 范围过滤后的消息行（导出与预览唯一口径）
List<Map<String, dynamic>> yzFilterExportMessages(
    Iterable<Map<String, dynamic>> rows, YzExportScope scope) {
  final ids = scope.sessionIds.toSet();
  return rows.where((m) {
    if (ids.isNotEmpty && !ids.contains('${m['session_id'] ?? ''}')) return false;
    final t = _int(m['create_time'] ?? m['createTime']);
    if (scope.fromSec != null && t < scope.fromSec!) return false;
    if (scope.toSec != null && t > scope.toSec!) return false;
    if (scope.tags.isNotEmpty) {
      final tagSet = YzLibraryFilter.asTags(m['tags']).toSet();
      if (!scope.tags.every(tagSet.contains)) return false;
    }
    return true;
  }).toList();
}

/// 范围过滤后的原件行（导出与预览唯一口径）
List<Map<String, dynamic>> yzFilterExportAssets(
  Iterable<Map<String, dynamic>> rows,
  YzExportScope scope,
) {
  final ids = scope.sessionIds.toSet();
  return rows.where((a) {
    if (scope.savedOnly && a['saved'] != true && a['saved'] != 1) return false;
    if (ids.isNotEmpty && !ids.contains('${a['session_id'] ?? ''}')) return false;
    final t = _int(a['create_time'] ?? a['createTime']);
    if (scope.fromSec != null && t < scope.fromSec!) return false;
    if (scope.toSec != null && t > scope.toSec!) return false;
    if (scope.tags.isNotEmpty) {
      final tagSet = YzLibraryFilter.asTags(a['tags']).toSet();
      if (!scope.tags.every(tagSet.contains)) return false;
    }
    return true;
  }).toList();
}

/// 打包清单 JSON（不写死路径与密钥，含每条原件来源与校验值）
String yzBuildExportManifest({
  required YzExportScope scope,
  required List<Map<String, dynamic>> messages,
  required List<Map<String, dynamic>> assets,
  required String outputSha256,
  required bool readonlyEqual,
  int? createdAt,
}) {
  final payload = {
    'generator': '语栈 Trace',
    'format': scope.format,
    'created_at': createdAt ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
    'scope': scope.toJson(),
    'message_count': messages.length,
    'asset_count': assets.length,
    'readonly_equal': readonlyEqual,
    'output_sha256': outputSha256,
    'messages': messages
        .map((m) => {
              'locator_key': m['locator_key'] ?? m['locatorKey'] ?? '',
              'session_id': m['session_id'] ?? '',
              'sender': m['sender'] ?? '',
              'create_time': m['create_time'] ?? m['createTime'] ?? 0,
            })
        .toList(),
    'assets': assets
        .map((a) => {
              'name': a['name'] ?? '',
              'locator_key': a['locator_key'] ?? a['locatorKey'] ?? '',
              'size_bytes': _int(a['size_bytes'] ?? a['sizeBytes'] ?? 0),
              'sha256': a['sha256'] ?? '',
            })
        .toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

/// 纯文本 JSONL（一行一条，供 zip 原件包与落盘共用）
String yzBuildMessagesJsonl(List<Map<String, dynamic>> messages) {
  final buf = StringBuffer();
  for (final m in messages) {
    buf.writeln(jsonEncode({
      'locator_key': m['locator_key'] ?? m['locatorKey'] ?? '',
      'session_id': m['session_id'] ?? '',
      'sender': m['sender'] ?? '',
      'create_time': m['create_time'] ?? m['createTime'] ?? 0,
      'content': m['content'] ?? '',
      'kind': m['kind'] ?? 'text',
    }));
  }
  return buf.toString();
}

/// 导出留痕侧车行映射（按 profile_id 隔离）
class YzExportRecord {
  const YzExportRecord({
    required this.id,
    required this.title,
    required this.scope,
    required this.format,
    required this.filePath,
    required this.sizeBytes,
    required this.messageCount,
    required this.assetCount,
    required this.sha256,
    required this.readonlyEqual,
    required this.createdAt,
    this.status = 'done',
  });

  final String id;
  final String title;
  final YzExportScope scope;
  final String format;
  final String filePath;
  final int sizeBytes;
  final int messageCount;
  final int assetCount;
  final String sha256;
  final bool readonlyEqual;
  final int createdAt;
  final String status;

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory YzExportRecord.fromRow(Map<String, dynamic> row) {
    Map<String, dynamic> scopeMap;
    try {
      scopeMap = jsonDecode('${row['scope_json'] ?? '{}'}') as Map<String, dynamic>;
    } catch (_) {
      scopeMap = {};
    }
    return YzExportRecord(
      id: '${row['id'] ?? ''}',
      title: '${row['title'] ?? ''}',
      scope: YzExportScope.fromJson(scopeMap),
      format: '${row['format'] ?? 'json'}',
      filePath: '${row['file_path'] ?? ''}',
      sizeBytes: _int(row['size_bytes']),
      messageCount: _int(row['message_count']),
      assetCount: _int(row['asset_count']),
      sha256: '${row['sha256'] ?? ''}',
      readonlyEqual: row['readonly_equal'] != 0,
      createdAt: _int(row['created_at']),
      status: '${row['status'] ?? 'done'}',
    );
  }

  Map<String, dynamic> toRow(String profileId) => {
        'profile_id': profileId,
        'id': id,
        'title': title,
        'scope_json': jsonEncode(scope.toJson()),
        'format': format,
        'file_path': filePath,
        'size_bytes': sizeBytes,
        'message_count': messageCount,
        'asset_count': assetCount,
        'sha256': sha256,
        'readonly_equal': readonlyEqual ? 1 : 0,
        'status': status,
        'created_at': createdAt,
      };
}

int _int(dynamic v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

List<String> _strList(dynamic v) {
  if (v is List) return v.map((e) => '$e').where((e) => e.isNotEmpty).toList();
  if (v is String && v.isNotEmpty) {
    return v.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }
  return const [];
}

int? _nullableInt(dynamic v) {
  if (v == null || v == '') return null;
  return _int(v);
}
