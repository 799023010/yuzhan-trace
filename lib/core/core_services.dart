// M2 内核门面：宿主只需依赖本类，保存/解析/下载/档案/任务中心统一由此进入
import '../services/config_service.dart';
import '../services/database_service.dart';
import '../yuzhan/models.dart';
import '../yuzhan/services/file_preview_service.dart';
import '../yuzhan/services/workspace_db.dart';
import 'annotation_service.dart';
import 'archive_service.dart';
import 'contact_archive_service.dart';
import 'core_settings.dart';
import 'download_service.dart';
import 'parse_scheduler.dart';
import 'profile_catalog.dart';
import 'readonly_verifier.dart';
import 'task_center.dart';
import 'todo_analysis_service.dart';
import 'workspace_backup.dart';

class YzSaveRequest {
  const YzSaveRequest({
    required this.profileId,
    required this.sessionId,
    this.sessionTitle = '',
    this.fromSec,
    this.toSec,
  });

  final String profileId;
  final String sessionId;
  final String sessionTitle;
  final int? fromSec;
  final int? toSec;
}

class YzDownloadRequest {
  const YzDownloadRequest({
    required this.profileId,
    required this.targets,
    this.outputDir,
  });

  final String profileId;
  final List<YzPreviewTarget> targets;
  final String? outputDir;
}

class CoreServices {
  CoreServices({
    required this.db,
    required this.config,
    required this.database,
    required this.previewService,
  }) {
    settings = CoreSettings(db);
    taskCenter = TaskCenter(db);
    verifier = ReadOnlyVerifier(db);
    profileCatalog = ProfileCatalog(db, config);
    parseScheduler = ParseScheduler(database, settings, taskCenter);
    archiveService = ArchiveService(
      db: db,
      config: config,
      database: database,
      settings: settings,
      parseScheduler: parseScheduler,
      previewService: previewService,
      verifier: verifier,
    );
    downloadService = DownloadService(
      db: db,
      config: config,
      database: database,
      settings: settings,
      verifier: verifier,
    );
    workspaceBackup = WorkspaceBackup(db, config: config);
    contactArchive = ContactArchiveService(db);
    annotations = AnnotationService(db);
    todoAnalysis = TodoAnalysisService(db, settings);
  }

  final WorkspaceDb db;
  final ConfigService config;
  final DatabaseService database;
  final FilePreviewService previewService;

  late final CoreSettings settings;
  late final TaskCenter taskCenter;
  late final ReadOnlyVerifier verifier;
  late final ProfileCatalog profileCatalog;
  late final ParseScheduler parseScheduler;
  late final ArchiveService archiveService;
  late final DownloadService downloadService;
  late final WorkspaceBackup workspaceBackup;
  late final ContactArchiveService contactArchive;
  late final AnnotationService annotations;
  late final TodoAnalysisService todoAnalysis;

  String enqueueSave(YzSaveRequest request) {
    final title = request.sessionTitle.isNotEmpty
        ? '存好「${request.sessionTitle}」'
        : '存好这段聊天';
    return taskCenter.enqueue(
      profileId: request.profileId,
      kind: YzTaskKind.save,
      title: title,
      action: _saveAction(request),
      retryFactory: (_) => _saveAction(request),
    );
  }

  String enqueueDownload(YzDownloadRequest request) =>
      taskCenter.enqueue(
        profileId: request.profileId,
        kind: YzTaskKind.download,
        title: '下载 ${request.targets.length} 个原件',
        total: request.targets.length,
        action: _downloadAction(request),
        retryFactory: (_) => _downloadAction(request),
      );

  YzTaskAction _saveAction(YzSaveRequest r) => (progress) =>
      archiveService.saveRange(
        profileId: r.profileId,
        sessionId: r.sessionId,
        sessionTitle: r.sessionTitle,
        fromSec: r.fromSec,
        toSec: r.toSec,
        progress: progress,
      );

  String enqueueBackup(String profileId, {String label = '手动备份'}) =>
      taskCenter.enqueue(
        profileId: profileId,
        kind: YzTaskKind.backup,
        title: '备份本机档案',
        action: (_) async {
          final info = await workspaceBackup.backup(label: label);
          return YzTaskResult(
            detail: '已存好一份本机备份',
            data: {'directory': info.directory, 'sha256': info.dbSha256},
          );
        },
      );

  YzTaskAction _downloadAction(YzDownloadRequest r) => (progress) =>
      downloadService.downloadOriginals(
        profileId: r.profileId,
        targets: r.targets,
        outputDir: r.outputDir,
        progress: progress,
      );
}
