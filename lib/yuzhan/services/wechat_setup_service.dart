// 软件内初始化服务：自动定位微信存储目录、选择账号、取密钥、批量解密并连接
// 所有流程在软件内由用户点击完成，不依赖外部脚本或 Agent。
import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;

import '../../providers/app_state.dart';
import '../../services/app_path_service.dart';
import '../../services/config_service.dart';
import '../../services/decrypt_service.dart';
import '../../services/go_decrypt_ffi.dart';
import '../../services/wx_image_key_service.dart';
import '../../services/wx_key_dll_injector.dart';
import '../../services/wx_key_logger.dart';
import '../../services/wx_key_remote_hook_controller.dart';
import '../../services/wx_key_service.dart';
import '../state.dart';

/// 探测到的微信文件存储根目录候选
class WechatRootCandidate {
  WechatRootCandidate({
    required this.path,
    required this.source,
    this.accountCount = 0,
  });

  final String path;
  final String source;
  int accountCount;

  String get shortPath => p.basename(path).isEmpty ? path : path;
}

/// 扫描到的微信账号（含 db_storage）
class WechatAccountCandidate {
  const WechatAccountCandidate({
    required this.accountDirName,
    required this.wxid,
    required this.accountDirPath,
    required this.dbStoragePath,
    required this.dbCount,
    required this.totalBytes,
    required this.modified,
    this.hasDecryptedCopy = false,
  });

  final String accountDirName;
  final String wxid;
  final String accountDirPath;
  final String dbStoragePath;
  final int dbCount;
  final int totalBytes;
  final DateTime modified;
  final bool hasDecryptedCopy;

  String get sizeText {
    if (totalBytes >= 1024 * 1024 * 1024) {
      return '${(totalBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (totalBytes >= 1024 * 1024) {
      return '${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(totalBytes / 1024).toStringAsFixed(0)} KB';
  }

  /// 输出目录中是否已存在可用的解密副本
  bool get hasSessionCopy => hasDecryptedCopy;
}

/// 解密进度快照
class WechatDecryptProgress {
  const WechatDecryptProgress({
    required this.current,
    required this.total,
    required this.fileName,
    this.message = '',
  });

  final int current;
  final int total;
  final String fileName;
  final String message;

  double get ratio => total <= 0 ? 0 : current / total;
}

/// 初始化流程中的可见异常
class WechatSetupException implements Exception {
  const WechatSetupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class WechatSetupService {
  WechatSetupService({
    required this.appState,
    required this.controller,
  });

  final AppState appState;
  final YuzhanController controller;
  ConfigService get _config => appState.configService;
  final DecryptService _decryptService = DecryptService();

  static const _sqliteHeader = 'SQLite format 3\x00';

  /// 去掉微信账号目录末尾的 4 位分支后缀（如 wxid_xxx_7dc3 -> wxid_xxx）
  static String normalizeWxid(String raw) {
    final name = raw.trim().split(Platform.pathSeparator).last;
    return name.replaceFirst(RegExp(r'_[0-9a-fA-F]{4}$'), '');
  }

  /// 从微信客户端配置、现有配置与常见位置探测微信文件存储根目录
  Future<List<WechatRootCandidate>> detectRoots() async {
    final found = <String, WechatRootCandidate>{};
    final preferred = <String>[];

    void add(String raw, String source, {bool highPriority = false}) {
      final path = _norm(raw);
      if (path.isEmpty || !Directory(path).existsSync()) return;
      final key = path.toLowerCase();
      final existing = found[key];
      if (existing == null) {
        found[key] = WechatRootCandidate(path: path, source: source);
      } else if (highPriority && existing.source != '微信客户端配置') {
        found[key] = WechatRootCandidate(
            path: path, source: source, accountCount: existing.accountCount);
      }
      if (highPriority) preferred.add(key);
    }

    // 1. 微信 4.x 客户端配置 ini 里直接记录存储根目录，最准确
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      final cfgDir = Directory(p.join(appData, 'Tencent', 'xwechat', 'config'));
      if (cfgDir.existsSync()) {
        for (final f in cfgDir.listSync().whereType<File>()) {
          if (p.extension(f.path).toLowerCase() != '.ini') continue;
          try {
            final content = f.readAsStringSync().trim();
            if (content.isEmpty) continue;
            add(p.join(content, 'xwechat_files'), '微信客户端配置',
                highPriority: true);
            add(content, '微信客户端配置', highPriority: true);
          } catch (_) {}
        }
      }
    }

    // 2. 用户此前在语栈里配置过的路径
    final savedDbPath = await _config.getDatabasePath();
    if (savedDbPath != null && savedDbPath.isNotEmpty) {
      add(savedDbPath, '当前配置');
      add(p.dirname(savedDbPath), '当前配置');
    }

    // 3. 常见位置（含各固定盘符浅层目录）
    final home = Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      add(p.join(home, 'Documents', 'xwechat_files'), '常用位置');
      add(p.join(home, 'Documents', 'WeChat Files'), '常用位置');
    }
    for (final drive in ['C:', 'D:', 'E:', 'F:']) {
      final root = '$drive${Platform.pathSeparator}';
      if (!Directory(root).existsSync()) continue;
      add(p.join(root, 'Wechat', 'xwechat_files'), '常用位置');
      add(p.join(root, 'xwechat_files'), '常用位置');
      add(p.join(root, 'WeChat Files'), '常用位置');
      add(p.join(root, 'Wechat'), '常用位置');
    }

    final list = found.values.toList();
    for (final c in list) {
      try {
        c.accountCount = (await scanAccounts(c.path)).length;
      } catch (_) {}
    }
    list.sort((a, b) {
      if (b.accountCount != a.accountCount) {
        return b.accountCount.compareTo(a.accountCount);
      }
      final ai = preferred.indexOf(a.path.toLowerCase());
      final bi = preferred.indexOf(b.path.toLowerCase());
      if (ai != bi) return (ai < 0 ? 99 : ai) - (bi < 0 ? 99 : bi);
      return a.path.compareTo(b.path);
    });
    return list.where((c) => c.accountCount > 0).toList();
  }

  /// 扫描根目录（或直接选中的账号目录 / db_storage）下的微信账号
  Future<List<WechatAccountCandidate>> scanAccounts(
    String rootPath, {
    String? outputDocumentsPath,
  }) async {
    final root = Directory(rootPath);
    if (!root.existsSync()) return [];
    final docs = outputDocumentsPath ?? await _config.getDocumentsPath();

    final dbStorages = <String>[];

    Future<void> inspectSubdirs(Directory dir, int depth) async {
      if (depth > 2) return;
      try {
        await for (final e in dir.list(recursive: false)) {
          if (e is! Directory) continue;
          final name = p.basename(e.path);
          if (name == 'db_storage') {
            dbStorages.add(e.path);
            continue;
          }
          if (depth < 2) await inspectSubdirs(e, depth + 1);
        }
      } catch (_) {}
    }

    // 用户直接选中的就是 db_storage 本身
    if (p.basename(root.path).toLowerCase() == 'db_storage') {
      dbStorages.add(root.path);
    } else {
      if (Directory(p.join(root.path, 'db_storage')).existsSync()) {
        dbStorages.add(p.join(root.path, 'db_storage'));
      }
      await inspectSubdirs(root, 0);
    }

    final seen = <String>{};
    final result = <WechatAccountCandidate>[];
    for (final dbStorage in dbStorages) {
      final normalized = _norm(dbStorage);
      if (!seen.add(normalized)) continue;
      final accountDir = Directory(p.dirname(dbStorage));
      final dbs = await _collectDatabases(dbStorage);
      if (dbs.isEmpty) continue;
      int total = 0;
      for (final f in dbs) {
        try {
          total += f.lengthSync();
        } catch (_) {}
      }
      DateTime modified = accountDir.statSync().modified;
      try {
        final session = File(p.join(dbStorage, 'message', 'session.db'));
        if (session.existsSync() && session.statSync().modified.isAfter(modified)) {
          modified = session.statSync().modified;
        }
      } catch (_) {}
      final dirName = p.basename(accountDir.path);
      final bareWxid = normalizeWxid(dirName);
      final hasCopy = docs != null &&
          (File(p.join(docs, 'EchoTrace', bareWxid, 'session.db')).existsSync() ||
              File(p.join(docs, 'EchoTrace', dirName, 'session.db')).existsSync());
      result.add(WechatAccountCandidate(
        accountDirName: dirName,
        wxid: normalizeWxid(dirName),
        accountDirPath: accountDir.path,
        dbStoragePath: dbStorage,
        dbCount: dbs.length,
        totalBytes: total,
        modified: modified,
        hasDecryptedCopy: hasCopy,
      ));
    }
    result.sort((a, b) => b.modified.compareTo(a.modified));
    return result;
  }

  /// 收集 db_storage 下所有 .db（排除 -wal/-shm 与 FTS 辅助库可选）
  Future<List<File>> _collectDatabases(String dbStoragePath) async {
    final out = <File>[];
    try {
      await for (final e in Directory(dbStoragePath).list(recursive: true)) {
        if (e is File &&
            p.extension(e.path).toLowerCase() == '.db' &&
            !e.path.endsWith('-wal') &&
            !e.path.endsWith('-shm')) {
          out.add(e);
        }
      }
    } catch (_) {}
    out.sort((a, b) => a.lengthSync().compareTo(b.lengthSync()));
    return out;
  }

  /// 用最小的数据库快速验证 64 位密钥是否正确
  Future<bool> validateKey(String dbStoragePath, String hexKey) async {
    final key = hexKey.trim().replaceAll('0x', '');
    if (key.length != 64) return false;
    final dbs = await _collectDatabases(dbStoragePath);
    final candidates = dbs
        .where((f) => !p.basename(f.path).toLowerCase().contains('fts'))
        .toList();
    final probe = candidates.isNotEmpty ? candidates.first : (dbs.isNotEmpty ? dbs.first : null);
    if (probe == null) return false;
    return _decryptService.validateKey(probe.path, key);
  }

  /// 自动从微信进程提取数据库密钥（复用原版 DLL Hook 流程）
  Future<String?> extractDatabaseKey({
    required void Function(String) onProgress,
    required Future<bool> Function() confirmCloseWeChat,
  }) async {
    Timer? timeoutTimer;
    try {
      await WxKeyLogger.init();
      final dllPath = await WxKeyService.extractDllToTemp();
      onProgress('Hook 组件已准备，正在检查微信进程…');

      if (DllInjector.isProcessRunning('Weixin.exe')) {
        final ok = await confirmCloseWeChat();
        if (!ok) {
          onProgress('已取消，未关闭微信');
          return null;
        }
        DllInjector.killWeChatProcesses();
        await Future.delayed(const Duration(seconds: 2));
      }

      onProgress('正在启动微信，请稍候…');
      final launched = await DllInjector.launchWeChat();
      if (!launched) {
        throw const WechatSetupException('微信启动失败，请确认已安装微信 4.x');
      }
      onProgress('等待微信窗口加载…');
      if (!await DllInjector.waitForWeChatWindow(maxWaitSeconds: 15)) {
        throw const WechatSetupException('等待微信窗口超时，请重试');
      }
      onProgress('检测微信界面组件…');
      if (!await DllInjector.waitForWeChatWindowComponents(maxWaitSeconds: 15)) {
        throw const WechatSetupException('微信界面组件未就绪，请重试');
      }
      onProgress('正在安装密钥读取组件…');
      if (!RemoteHookController.initialize(dllPath)) {
        throw const WechatSetupException('密钥组件初始化失败，可能被安全软件拦截');
      }
      final pid = DllInjector.findMainWeChatPid();
      if (pid == null) {
        throw const WechatSetupException('未找到微信主进程');
      }

      final completer = Completer<String>();
      timeoutTimer = Timer(const Duration(seconds: 60), () {
        if (!completer.isCompleted) {
          completer.completeError(
              const WechatSetupException('等待密钥超时（60 秒），请在微信登录后再试'));
        }
      });
      final installed = RemoteHookController.installHook(
        targetPid: pid,
        onKeyReceived: (keyHex) {
          if (!completer.isCompleted) completer.complete(keyHex);
        },
        onStatus: (status, level) => onProgress(status),
      );
      if (!installed) {
        final err = RemoteHookController.getLastErrorMessage();
        throw WechatSetupException('密钥组件安装失败：$err');
      }
      onProgress('请在微信窗口扫码登录，登录后会拿到密钥…');
      final key = await completer.future;
      timeoutTimer.cancel();
      onProgress('已获取密钥，正在校验…');
      return key.trim();
    } on TimeoutException {
      throw const WechatSetupException('获取密钥超时，请重试');
    } finally {
      timeoutTimer?.cancel();
      RemoteHookController.dispose();
    }
  }

  /// 自动提取图片密钥（可选；失败不影响聊天库连接）
  Future<({String? xorKey, String? aesKey, String? error})> extractImageKeys({
    required String rootPath,
    required String wxid,
    required void Function(String) onProgress,
  }) async {
    try {
      await WxKeyLogger.init();
      var result = await ImageKeyService.getImageKeys(
        rootPath: rootPath,
        preferredWxid: wxid,
        onProgress: onProgress,
      );
      if (!result.success && result.needManualSelection) return (
        xorKey: null,
        aesKey: null,
        error: '需要手动选择微信缓存目录，可在「设置」中单独获取图片密钥',
      );
      if (result.success && result.xorKey != null && result.aesKey != null) {
        final xorHex = result.xorKey!.toRadixString(16).toUpperCase().padLeft(2, '0');
        return (xorKey: '0x$xorHex', aesKey: result.aesKey, error: null);
      }
      return (xorKey: null, aesKey: null, error: result.error ?? '未能获取图片密钥');
    } catch (e) {
      return (xorKey: null, aesKey: null, error: '$e');
    }
  }

  /// 解密指定账号的全部 .db 到 <outputDocumentsPath>/EchoTrace/<accountDirName>/
  Future<void> decryptAll({
    required WechatAccountCandidate account,
    required String hexKey,
    required String outputDocumentsPath,
    required void Function(WechatDecryptProgress) onProgress,
    bool skipExisting = true,
  }) async {
    final key = hexKey.trim().replaceAll('0x', '');
    if (key.length != 64) {
      throw const WechatSetupException('密钥需为 64 位十六进制字符');
    }
    // 先关闭当前数据库连接，避免覆盖时被占用
    try {
      await appState.databaseService.close();
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 250));

    final outDir = Directory(
        p.join(outputDocumentsPath, 'EchoTrace', account.wxid));
    if (!outDir.existsSync()) outDir.createSync(recursive: true);

    final dbs = await _collectDatabases(account.dbStoragePath);
    if (dbs.isEmpty) {
      throw const WechatSetupException('在所选账号下没有找到任何 .db 数据库');
    }

    int done = 0;
    for (final src in dbs) {
      final target = File(p.join(outDir.path, p.basename(src.path)));
      if (skipExisting && _isPlaintextSqlite(target)) {
        done++;
        onProgress(WechatDecryptProgress(
          current: done,
          total: dbs.length,
          fileName: p.basename(src.path),
          message: '已有解密副本，跳过',
        ));
        continue;
      }
      onProgress(WechatDecryptProgress(
        current: done,
        total: dbs.length,
        fileName: p.basename(src.path),
        message: '正在解密…',
      ));
      String tempPath;
      try {
        tempPath = await _decryptService.decryptDatabase(src.path, key, (_, __) {});
      } catch (e) {
        throw WechatSetupException('解密 ${p.basename(src.path)} 失败：$e');
      }
      await _replaceFile(tempPath, target.path);
      done++;
      onProgress(WechatDecryptProgress(
        current: done,
        total: dbs.length,
        fileName: p.basename(src.path),
        message: '完成',
      ));
    }

    if (!File(p.join(outDir.path, 'session.db')).existsSync()) {
      throw const WechatSetupException(
          '解密完成但缺少 session.db，请确认选择了正确的微信账号目录');
    }
  }

  bool _isPlaintextSqlite(File file) {
    try {
      if (!file.existsSync() || file.lengthSync() < 16) return false;
      final head = file.openSync().readSync(16);
      return String.fromCharCodes(head) == _sqliteHeader;
    } catch (_) {
      return false;
    }
  }

  Future<void> _replaceFile(String tempPath, String targetPath) async {
    final target = File(targetPath);
    try {
      for (var i = 0; i < 3; i++) {
        try {
          if (await target.exists()) await target.delete();
          break;
        } catch (_) {
          GoDecryptFFI().forceUnlockFile(targetPath);
          await Future.delayed(Duration(milliseconds: 250 * (i + 1)));
        }
      }
      if (await target.exists()) {
        // 仍被占用时把旧文件改名，保证本次解密副本能落盘
        final backup = '$targetPath.old.${DateTime.now().millisecondsSinceEpoch}';
        await target.rename(backup);
      }
      await File(tempPath).copy(targetPath);
    } finally {
      try {
        if (await File(tempPath).exists()) await File(tempPath).delete();
      } catch (_) {}
    }
  }

  /// 保存配置并重新连接语栈
  Future<void> applyAndConnect({
    required String databasePath,
    required String outputDocumentsPath,
    required WechatAccountCandidate account,
    required String hexKey,
    String? imageXorKey,
    String? imageAesKey,
    bool privacyAccepted = true,
  }) async {
    final key = hexKey.trim().replaceAll('0x', '');
    await _config.saveDatabasePath(databasePath.trim());
    await _config.saveDatabaseMode('backup');
    await _config.saveManualWxid(account.wxid);
    await _config.saveDecryptKey(key);
    final docs = outputDocumentsPath.trim();
    if (docs.isEmpty) {
      await _config.clearDocumentsPath();
      AppPathService.clearCache();
    } else {
      await _config.saveDocumentsPath(docs);
      AppPathService.setCustomDocumentsPath(docs);
    }
    if ((imageXorKey ?? '').trim().isNotEmpty) {
      await _config.saveImageXorKey(imageXorKey!.trim());
    }
    if ((imageAesKey ?? '').trim().isNotEmpty) {
      await _config.saveImageAesKey(imageAesKey!.trim());
    }
    if (privacyAccepted) await _config.setPrivacyAccepted(true);
    appState.setConfigured(true);
    appState.resetImageScan();
    await controller.connect();
  }

  static String _norm(String raw) {
    var s = raw.trim().replaceAll('"', '');
    while (s.length > 3 && (s.endsWith(r'\\') || s.endsWith('/'))) {
      s = s.substring(0, s.length - 1);
    }
    return s.replaceAll('/', Platform.pathSeparator);
  }
}
