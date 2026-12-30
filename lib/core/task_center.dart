// F-15 任务中心：串行执行、进度留痕、失败重试，前台只 consuming 人话状态
import 'dart:async';
import 'dart:convert';
import 'package:path/path.dart' as p;
import '../yuzhan/services/workspace_db.dart';

enum YzTaskKind { save, download, parse, verify, backup }

enum YzTaskStatus { queued, running, done, failed, canceled }

extension YzTaskKindExt on YzTaskKind {
  String get value => switch (this) {
        YzTaskKind.save => 'save',
        YzTaskKind.download => 'download',
        YzTaskKind.parse => 'parse',
        YzTaskKind.verify => 'verify',
        YzTaskKind.backup => 'backup',
      };
  String get label => switch (this) {
        YzTaskKind.save => '存好档案',
        YzTaskKind.download => '下载原件',
        YzTaskKind.parse => '整理记录',
        YzTaskKind.verify => '核对原件',
        YzTaskKind.backup => '备份本机档案',
      };
  static YzTaskKind from(String raw) => switch (raw) {
        'download' => YzTaskKind.download,
        'parse' => YzTaskKind.parse,
        'verify' => YzTaskKind.verify,
        'backup' => YzTaskKind.backup,
        _ => YzTaskKind.save,
      };
}

extension YzTaskStatusExt on YzTaskStatus {
  String get value => switch (this) {
        YzTaskStatus.queued => 'queued',
        YzTaskStatus.running => 'running',
        YzTaskStatus.done => 'done',
        YzTaskStatus.failed => 'failed',
        YzTaskStatus.canceled => 'canceled',
      };
  String get copy => switch (this) {
        YzTaskStatus.queued => '正在整理',
        YzTaskStatus.running => '正在整理',
        YzTaskStatus.done => '已存好',
        YzTaskStatus.failed => '还没存好，点此重试',
        YzTaskStatus.canceled => '已取消',
      };
  static YzTaskStatus from(String raw) => switch (raw) {
        'running' => YzTaskStatus.running,
        'done' => YzTaskStatus.done,
        'failed' => YzTaskStatus.failed,
        'canceled' => YzTaskStatus.canceled,
        _ => YzTaskStatus.queued,
      };
}

class YzTaskResult {
  const YzTaskResult({
    this.detail = '',
    this.data = const {},
    this.readonlyEqual,
  });

  final String detail;
  final Map<String, dynamic> data;
  final bool? readonlyEqual;
}

class YzTaskProgress {
  YzTaskProgress(this._emit);

  final void Function(int done, int total, String detail) _emit;
  void report(int done, int total, [String detail = '']) =>
      _emit(done < 0 ? 0 : done, total < 0 ? 0 : total, detail);
}

class YzCoreTask {
  const YzCoreTask({
    required this.profileId,
    required this.taskId,
    required this.kind,
    required this.status,
    required this.title,
    required this.createdAt,
    this.progress = 0,
    this.total = 0,
    this.done = 0,
    this.detail = '',
    this.error = '',
    this.retryOf = '',
    this.resultData = const {},
    this.startedAt = 0,
    this.finishedAt = 0,
  });

  final String profileId;
  final String taskId;
  final YzTaskKind kind;
  final YzTaskStatus status;
  final String title;
  final int createdAt;
  final int progress;
  final int total;
  final int done;
  final String detail;
  final String error;
  final String retryOf;
  final Map<String, dynamic> resultData;
  final int startedAt;
  final int finishedAt;

  String get statusCopy => status.copy;

  factory YzCoreTask.fromRow(Map<String, dynamic> row) => YzCoreTask(
        profileId: '${row['profile_id'] ?? ''}',
        taskId: '${row['task_id'] ?? ''}',
        kind: YzTaskKindExt.from('${row['kind'] ?? ''}'),
        status: YzTaskStatusExt.from('${row['status'] ?? ''}'),
        title: '${row['title'] ?? ''}',
        createdAt: _int(row['created_at']),
        progress: _int(row['progress']),
        total: _int(row['total']),
        done: _int(row['done']),
        detail: '${row['detail'] ?? ''}',
        error: '${row['error'] ?? ''}',
        retryOf: '${row['retry_of'] ?? ''}',
        resultData: _parseJson('${row['result_json'] ?? '{}'}'),
        startedAt: _int(row['started_at']),
        finishedAt: _int(row['finished_at']),
      );

  Map<String, dynamic> toRow() => {
        'profile_id': profileId,
        'task_id': taskId,
        'kind': kind.value,
        'status': status.value,
        'progress': progress,
        'total': total,
        'done': done,
        'title': title,
        'detail': detail,
        'error': error,
        'retry_of': retryOf,
        'result_json': _encodeJson(resultData),
        'created_at': createdAt,
        'started_at': startedAt,
        'finished_at': finishedAt,
      };

  YzCoreTask copyWith({
    YzTaskStatus? status,
    int? progress,
    int? total,
    int? done,
    String? detail,
    String? error,
    int? startedAt,
    int? finishedAt,
    Map<String, dynamic>? resultData,
  }) =>
      YzCoreTask(
        profileId: profileId,
        taskId: taskId,
        kind: kind,
        status: status ?? this.status,
        title: title,
        createdAt: createdAt,
        progress: progress ?? this.progress,
        total: total ?? this.total,
        done: done ?? this.done,
        detail: detail ?? this.detail,
        error: error ?? this.error,
        retryOf: retryOf,
        resultData: resultData ?? this.resultData,
        startedAt: startedAt ?? this.startedAt,
        finishedAt: finishedAt ?? this.finishedAt,
      );

  static String _encodeJson(Map<String, dynamic> data) {
    try {
      return jsonEncode(data);
    } catch (_) {
      return '{}';
    }
  }

  static int _int(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
  static Map<String, dynamic> _parseJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }
}

typedef YzTaskAction = Future<YzTaskResult> Function(YzTaskProgress progress);
typedef YzTaskFactory = YzTaskAction Function(YzCoreTask task);

/// 串行任务中心。所有保存/下载/解析/校验动作均经此留痕；失败可按原工厂重试。
class TaskCenter {
  TaskCenter(this.db);

  final WorkspaceDb db;
  final List<void Function(YzCoreTask)> _listeners = [];
  final Map<String, YzTaskFactory> _factories = {};
  final Map<String, YzTaskAction> _actions = {};
  final Map<String, YzCoreTask> _lastTasks = {};
  final List<YzCoreTask> _queue = [];
  bool _running = false;

  void addListener(void Function(YzCoreTask) listener) =>
      _listeners.add(listener);

  void removeListener(void Function(YzCoreTask) listener) =>
      _listeners.remove(listener);

  void registerFactory(YzTaskKind kind, YzTaskFactory factory) =>
      _factories[kind.value] = factory;

  String enqueue({
    required String profileId,
    required YzTaskKind kind,
    required String title,
    required YzTaskAction action,
    YzTaskFactory? retryFactory,
    int total = 0,
    String retryOf = '',
  }) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final taskId = '${now}_${DateTime.now().microsecondsSinceEpoch}';
    final task = YzCoreTask(
      profileId: profileId,
      taskId: taskId,
      kind: kind,
      status: YzTaskStatus.queued,
      title: title,
      createdAt: now,
      total: total,
      retryOf: retryOf,
    );
    unawaited(_persistAndNotify(task));
    _queue.add(task);
    _actions[taskId] = action;
    if (retryFactory != null) _factories[taskId] = retryFactory;
    unawaited(_drain());
    return taskId;
  }

  Future<String> retry(String profileId, String taskId) async {
    final row = await db.getTask(profileId, taskId);
    if (row == null) throw StateError('找不到这次任务');
    final original = YzCoreTask.fromRow(row);
    final factory = _factories[original.taskId] ??
        _factories[original.kind.value];
    if (factory == null) throw StateError('这次任务不能重试');
    return enqueue(
      profileId: profileId,
      kind: original.kind,
      title: original.title,
      action: factory(original),
      retryFactory: factory,
      total: original.total,
      retryOf: original.taskId,
    );
  }

  Future<List<YzCoreTask>> tasks(String profileId, {int limit = 100}) async =>
      (await db.getTasks(profileId, limit: limit))
          .map(YzCoreTask.fromRow)
          .toList();

  /// 启动时回收上次退出遗留的 queued/running 任务，避免「正在整理」永久卡住
  Future<int> recoverInterrupted(String profileId) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    var fixed = 0;
    for (final row in await db.getTasks(profileId, limit: 100)) {
      final task = YzCoreTask.fromRow(row);
      if (task.status != YzTaskStatus.queued &&
          task.status != YzTaskStatus.running) {
        continue;
      }
      final recovered = task.copyWith(
        status: YzTaskStatus.canceled,
        detail: '上次整理被中断（程序已重启）',
        finishedAt: now,
      );
      await db.upsertTask(recovered.toRow());
      _lastTasks[task.taskId] = recovered;
      fixed++;
    }
    return fixed;
  }

  /// 等待指定任务进入终态（done / failed / canceled），供宿主同步反馈使用
  Future<YzCoreTask> awaitTask(String taskId) {
    final row = _lastTasks[taskId];
    if (row != null && _isTerminal(row.status)) return Future.value(row);
    final completer = Completer<YzCoreTask>();
    void listener(YzCoreTask t) {
      if (t.taskId != taskId || !_isTerminal(t.status)) return;
      removeListener(listener);
      if (!completer.isCompleted) completer.complete(t);
    }

    addListener(listener);
    return completer.future;
  }

  static bool _isTerminal(YzTaskStatus s) => s == YzTaskStatus.done ||
      s == YzTaskStatus.failed ||
      s == YzTaskStatus.canceled;

  Future<void> _persistAndNotify(YzCoreTask task) async {
    _lastTasks[task.taskId] = task;
    await db.upsertTask(task.toRow());
    for (final listener in List.of(_listeners)) {
      listener(task);
    }
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_queue.isNotEmpty) {
        final task = _queue.removeAt(0);
        await _execute(task);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _execute(YzCoreTask task) async {
    var current = task.copyWith(
      status: YzTaskStatus.running,
      startedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    await _persistAndNotify(current);
    final action = _actions.remove(task.taskId);
    if (action == null) return;
    try {
      final result = await action(
        YzTaskProgress((done, total, detail) {
          final pct = total <= 0
              ? 0
              : ((done * 100) ~/ total).clamp(0, 100);
          current = current.copyWith(
            done: done,
            total: total,
            progress: pct,
            detail: detail,
          );
          unawaited(_persistAndNotify(current));
        }),
      );
      current = current.copyWith(
        status: YzTaskStatus.done,
        progress: 100,
        done: current.total > 0 ? current.total : current.done,
        detail: result.detail.isEmpty ? '已存好' : result.detail,
        resultData: result.data,
        finishedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
    } catch (e) {
      current = current.copyWith(
        status: YzTaskStatus.failed,
        error: _humanError(e),
        detail: '还没存好，点此重试',
        finishedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
    }
    await _persistAndNotify(current);
  }

  /// 前台错误文案不给错误码/堆栈；完整技术信息仅可按需从本机日志查看
  String _humanError(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('filesystemexception') ||
        text.contains('access denied') ||
        text.contains('permission')) {
      return '保存位置没法写入，请检查本机文件夹权限';
    }
    if (text.contains('socket') || text.contains('network')) {
      return '读取本机记录时中断了，请重试';
    }
    return '整理时出了点问题，可以再试一次';
  }
}

/// 路径清洗：只允许单层安全目录/文件名片段
String yzSafeSegment(String raw) {
  var s = p.basename(raw.trim().replaceAll('\\', '/'));
  s = s.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.isEmpty || s == '.' || s == '..') return '未命名';
  return s;
}
