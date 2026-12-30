// M2 内核策略配置：解析规则 / 索引策略 / 保存下载策略，按 profile_id 分域
// 宿主无关，不依赖 Flutter UI；全部值以字符串落侧车，读取时转整数/布尔
import '../yuzhan/services/workspace_db.dart';

/// 解析规则 / 索引策略 / 保存下载策略的可配项键名
abstract final class YzSettingKey {
  static const String parsePageSize = 'parse.page_size';
  static const String parseMaxMessages = 'parse.max_messages';
  static const String parseIncludeVoice = 'parse.include_voice';
  static const String parseIncludeImage = 'parse.include_image';

  static const String indexIncrementalPages = 'index.incremental_pages';
  static const String indexTodoScanLimit = 'index.todo_scan_limit';
  static const String indexAutoTodoCandidates = 'index.auto_todo_candidates';

  static const String saveIncludeMedia = 'save.include_media';
  static const String saveExportFormat = 'save.export_format';
  static const String downloadDirectory = 'download.directory';
}

class YzCoreSettings {
  const YzCoreSettings({
    this.parsePageSize = 100,
    this.parseMaxMessages = 5000,
    this.parseIncludeVoice = true,
    this.parseIncludeImage = true,
    this.indexIncrementalPages = 20,
    this.indexTodoScanLimit = 3000,
    this.indexAutoTodoCandidates = true,
    this.saveIncludeMedia = true,
    this.saveExportFormat = 'jsonl',
    this.downloadDirectory = '',
  });

  final int parsePageSize;
  final int parseMaxMessages;
  final bool parseIncludeVoice;
  final bool parseIncludeImage;
  final int indexIncrementalPages;
  final int indexTodoScanLimit;
  final bool indexAutoTodoCandidates;
  final bool saveIncludeMedia;
  final String saveExportFormat;
  final String downloadDirectory;

  static const defaults = YzCoreSettings();

  Map<String, String> toRawMap() => {
        YzSettingKey.parsePageSize: '$parsePageSize',
        YzSettingKey.parseMaxMessages: '$parseMaxMessages',
        YzSettingKey.parseIncludeVoice: parseIncludeVoice ? '1' : '0',
        YzSettingKey.parseIncludeImage: parseIncludeImage ? '1' : '0',
        YzSettingKey.indexIncrementalPages: '$indexIncrementalPages',
        YzSettingKey.indexTodoScanLimit: '$indexTodoScanLimit',
        YzSettingKey.indexAutoTodoCandidates: indexAutoTodoCandidates ? '1' : '0',
        YzSettingKey.saveIncludeMedia: saveIncludeMedia ? '1' : '0',
        YzSettingKey.saveExportFormat: saveExportFormat,
        YzSettingKey.downloadDirectory: downloadDirectory,
      };

  YzCoreSettings copyWith({
    int? parsePageSize,
    int? parseMaxMessages,
    bool? parseIncludeVoice,
    bool? parseIncludeImage,
    int? indexIncrementalPages,
    int? indexTodoScanLimit,
    bool? indexAutoTodoCandidates,
    bool? saveIncludeMedia,
    String? saveExportFormat,
    String? downloadDirectory,
  }) =>
      YzCoreSettings(
        parsePageSize: parsePageSize ?? this.parsePageSize,
        parseMaxMessages: parseMaxMessages ?? this.parseMaxMessages,
        parseIncludeVoice: parseIncludeVoice ?? this.parseIncludeVoice,
        parseIncludeImage: parseIncludeImage ?? this.parseIncludeImage,
        indexIncrementalPages: indexIncrementalPages ?? this.indexIncrementalPages,
        indexTodoScanLimit: indexTodoScanLimit ?? this.indexTodoScanLimit,
        indexAutoTodoCandidates:
            indexAutoTodoCandidates ?? this.indexAutoTodoCandidates,
        saveIncludeMedia: saveIncludeMedia ?? this.saveIncludeMedia,
        saveExportFormat: saveExportFormat ?? this.saveExportFormat,
        downloadDirectory: downloadDirectory ?? this.downloadDirectory,
      );

  static int _int(Map<String, String> raw, String key, int fallback) {
    final v = int.tryParse(raw[key] ?? '');
    if (v == null) return fallback;
    return v < 1 ? fallback : v;
  }

  static bool _bool(Map<String, String> raw, String key, bool fallback) {
    final v = raw[key];
    if (v == null) return fallback;
    return v == '1' || v.toLowerCase() == 'true';
  }

  factory YzCoreSettings.fromRaw(Map<String, String> raw) => YzCoreSettings(
        parsePageSize: _int(raw, YzSettingKey.parsePageSize, 100),
        parseMaxMessages: _int(raw, YzSettingKey.parseMaxMessages, 5000),
        parseIncludeVoice:
            _bool(raw, YzSettingKey.parseIncludeVoice, true),
        parseIncludeImage:
            _bool(raw, YzSettingKey.parseIncludeImage, true),
        indexIncrementalPages:
            _int(raw, YzSettingKey.indexIncrementalPages, 20),
        indexTodoScanLimit:
            _int(raw, YzSettingKey.indexTodoScanLimit, 3000),
        indexAutoTodoCandidates:
            _bool(raw, YzSettingKey.indexAutoTodoCandidates, true),
        saveIncludeMedia: _bool(raw, YzSettingKey.saveIncludeMedia, true),
        saveExportFormat: const ['jsonl', 'json', 'csv']
                .contains(raw[YzSettingKey.saveExportFormat])
            ? raw[YzSettingKey.saveExportFormat]!
            : 'jsonl',
        downloadDirectory: raw[YzSettingKey.downloadDirectory] ?? '',
      );
}

/// 按 profile_id 读写内核策略；未配置的键回退到默认值，不写隐式全局配置
class CoreSettings {
  CoreSettings(this.db);

  final WorkspaceDb db;

  Future<YzCoreSettings> load(String profileId) async {
    final raw = await db.getCoreSettings(profileId);
    return YzCoreSettings.fromRaw(raw);
  }

  Future<YzCoreSettings> save(
      String profileId, YzCoreSettings values) async {
    await db.setCoreSettings(profileId, values.toRawMap());
    return values;
  }

  Future<YzCoreSettings> update(
      String profileId, YzCoreSettings Function(YzCoreSettings) patch) async {
    final current = await load(profileId);
    final next = patch(current);
    return await save(profileId, next);
  }
}
