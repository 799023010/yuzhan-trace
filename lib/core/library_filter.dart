// M4 · F-20/F-21/F-22：资料库统一检索、集合、跨会话时间线与文件归类
// 纯 Dart、零 IO、宿主无关；行数据以通用 Map 表达，便于桌面/CLI/测试共用。
import 'dart:convert';

/// 文件归类口径：按扩展名确定性归类，不依赖文件内容与 AI
String yzFileCategory(String rawName) {
  final name = rawName.trim().toLowerCase();
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1);
  if (['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'tiff'].contains(ext)) {
    return '图片';
  }
  if (['amr', 'mp3', 'wav', 'm4a', 'silk', 'aac', 'ogg'].contains(ext)) {
    return '语音';
  }
  if (ext == 'pdf') return 'PDF';
  if (['xls', 'xlsx', 'csv', 'et'].contains(ext)) return '表格';
  if (['doc', 'docx', 'txt', 'md', 'rtf', 'wps', 'ppt', 'pptx'].contains(ext)) {
    return '文档';
  }
  if (['zip', 'rar', '7z', 'tar', 'gz'].contains(ext)) return '压缩包';
  if (ext.isEmpty) return '其他';
  return '其他';
}

/// F-20 统一检索描述符：关键词 / 时间 / 会话 / 类型 / 发送人 / 标签 / 集合
class YzLibraryFilter {
  const YzLibraryFilter({
    this.keyword = '',
    this.startAt,
    this.endAt,
    this.sessionId = '',
    this.kind = '',
    this.sender = '',
    this.category = '',
    this.tags = const [],
    this.collectionKeys = const [],
    this.savedOnly = false,
    this.favoriteOnly = false,
  });

  final String keyword;
  final int? startAt;
  final int? endAt;
  final String sessionId;
  final String kind;
  final String sender;
  final String category;
  final List<String> tags;
  final List<String> collectionKeys;
  final bool savedOnly;
  final bool favoriteOnly;

  bool get isEmpty =>
      keyword.trim().isEmpty &&
      startAt == null &&
      endAt == null &&
      sessionId.isEmpty &&
      kind.isEmpty &&
      sender.isEmpty &&
      category.isEmpty &&
      tags.isEmpty &&
      collectionKeys.isEmpty &&
      !savedOnly &&
      !favoriteOnly;

  YzLibraryFilter copyWith({
    String? keyword,
    int? startAt,
    bool clearStartAt = false,
    int? endAt,
    bool clearEndAt = false,
    String? sessionId,
    String? kind,
    String? sender,
    String? category,
    List<String>? tags,
    List<String>? collectionKeys,
    bool? savedOnly,
    bool? favoriteOnly,
  }) =>
      YzLibraryFilter(
        keyword: keyword ?? this.keyword,
        startAt: clearStartAt ? null : (startAt ?? this.startAt),
        endAt: clearEndAt ? null : (endAt ?? this.endAt),
        sessionId: sessionId ?? this.sessionId,
        kind: kind ?? this.kind,
        sender: sender ?? this.sender,
        category: category ?? this.category,
        tags: tags ?? this.tags,
        collectionKeys: collectionKeys ?? this.collectionKeys,
        savedOnly: savedOnly ?? this.savedOnly,
        favoriteOnly: favoriteOnly ?? this.favoriteOnly,
      );

  /// 行字段：id / keyword / time_sec / session_id / kind / sender / name /
  /// category / tags(List<String>) / saved / favorite
  bool matches(Map<String, dynamic> row) {
    final q = keyword.trim().toLowerCase();
    if (q.isNotEmpty) {
      final hay = [
        row['keyword'] ?? '',
        row['name'] ?? '',
        row['sender'] ?? '',
        row['session'] ?? '',
      ].join(' ').toLowerCase();
      if (!hay.contains(q)) return false;
    }
    final t = _asInt(row['time_sec']);
    if (startAt != null && t < startAt!) return false;
    if (endAt != null && t > endAt!) return false;
    if (sessionId.isNotEmpty && '${row['session_id'] ?? ''}' != sessionId) {
      return false;
    }
    if (kind.isNotEmpty && '${row['kind'] ?? ''}' != kind) return false;
    if (sender.isNotEmpty && '${row['sender'] ?? ''}' != sender) return false;
    if (category.isNotEmpty &&
        yzFileCategory('${row['name'] ?? ''}') != category) {
      return false;
    }
    if (savedOnly && _asBool(row['saved']) == false) return false;
    if (favoriteOnly && _asBool(row['favorite']) == false) return false;
    if (collectionKeys.isNotEmpty) {
      final key = '${row['id'] ?? ''}';
      if (!collectionKeys.contains(key)) return false;
    }
    final rowTags = asTags(row['tags']);
    for (final t in tags.where((x) => x.trim().isNotEmpty)) {
      if (!rowTags.contains(t.trim())) return false;
    }
    return true;
  }

  List<Map<String, dynamic>> apply(Iterable<Map<String, dynamic>> rows) =>
      rows.where(matches).toList();

  /// 存进侧车 saved_search 的紧凑描述（不含任何技术路径）
  String toQueryText() {
    final parts = <String>[];
    if (keyword.trim().isNotEmpty) parts.add(keyword.trim());
    if (startAt != null || endAt != null) {
      parts.add('时间 ${_day(startAt)}~${_day(endAt)}');
    }
    if (sessionId.isNotEmpty) parts.add('会话 $sessionId');
    if (kind.isNotEmpty) parts.add('类型 $kind');
    if (sender.isNotEmpty) parts.add('发送人 $sender');
    if (category.isNotEmpty) parts.add('文件 $category');
    if (tags.isNotEmpty) parts.add('标签 ${tags.join(' ')}');
    if (savedOnly) parts.add('已存好');
    if (favoriteOnly) parts.add('已收藏');
    return parts.join(' · ');
  }

  static YzLibraryFilter fromQueryText(String raw) {
    final filter = YzLibraryFilter(keyword: raw.trim());
    // 目前仅关键词回填为主，复杂筛选保留在内存描述符；避免误解析用户关键词
    return filter;
  }

  static String _day(int? sec) {
    if (sec == null) return '不限';
    final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static int _asInt(dynamic v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

  static bool _asBool(dynamic v) => v == true || v == 1 || v == '1';

  static List<String> asTags(dynamic v) {
    if (v is List) return v.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
    if (v is String && v.isNotEmpty) {
      try {
        final decoded = jsonDecode(v);
        if (decoded is List) {
          return decoded.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
        }
      } catch (_) {}
      return v.split(RegExp(r'[\s,，]+')).where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }
}

/// F-21 保存搜索 / 自定义集合（侧车行映射）
class YzSavedSearch {
  const YzSavedSearch({
    required this.id,
    required this.query,
    required this.scope,
    this.createdAt = 0,
  });

  final String id;
  final String query;
  final String scope;
  final int createdAt;

  factory YzSavedSearch.fromRow(Map<String, dynamic> row) => YzSavedSearch(
        id: '${row['id'] ?? ''}',
        query: '${row['query'] ?? ''}',
        scope: '${row['scope'] ?? ''}',
        createdAt: _int(row['created_at']),
      );
}

class YzUserCollection {
  const YzUserCollection({
    required this.id,
    required this.name,
    this.itemKeys = const [],
    this.createdAt = 0,
  });

  final String id;
  final String name;
  final List<String> itemKeys;
  final int createdAt;

  YzUserCollection withItems(List<String> keys) =>
      YzUserCollection(id: id, name: name, itemKeys: keys, createdAt: createdAt);

  factory YzUserCollection.fromRow(
    Map<String, dynamic> row, {
    List<String> itemKeys = const [],
  }) =>
      YzUserCollection(
        id: '${row['id'] ?? ''}',
        name: '${row['name'] ?? ''}',
        itemKeys: itemKeys,
        createdAt: _int(row['created_at']),
      );
}

/// F-21 跨会话时间线条目（只读聚合，不新增持久数据）
class YzTimelineEntry {
  const YzTimelineEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.kind,
    required this.timeSec,
    required this.sessionId,
    this.locatorKey = '',
  });

  final String id;
  final String title;
  final String subtitle;
  final String kind;
  final int timeSec;
  final String sessionId;
  final String locatorKey;
}

/// 行字段：id / title / subtitle / kind / time_sec / session_id / locator_key
List<YzTimelineEntry> yzBuildTimeline(Iterable<Map<String, dynamic>> rows) {
  final list = rows.map((r) => YzTimelineEntry(
        id: '${r['id'] ?? ''}',
        title: '${r['title'] ?? ''}',
        subtitle: '${r['subtitle'] ?? ''}',
        kind: '${r['kind'] ?? ''}',
        timeSec: _int(r['time_sec']),
        sessionId: '${r['session_id'] ?? ''}',
        locatorKey: '${r['locator_key'] ?? ''}',
      )).toList();
  list.sort((a, b) {
    final c = b.timeSec.compareTo(a.timeSec);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  return list;
}

int _int(dynamic v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);
