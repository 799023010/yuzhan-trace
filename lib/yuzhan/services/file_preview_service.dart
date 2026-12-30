// 文件原件解析与预览服务：只读定位微信原件，保存/下载只写本机副本
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import '../models.dart';
import '../../models/message.dart';
import '../../providers/app_state.dart';
import '../../services/app_path_service.dart';
import '../../services/image_service.dart';
import '../../services/image_decrypt_service.dart';
import 'workspace_db.dart';

/// F-38：聊天图片上限（等比缩放，不裁切不拉伸）
class YzPhotoLimits {
  static const double landscapeMaxW = 268;
  static const double landscapeMaxH = 180;
  static const double portraitMaxW = 180;
  static const double portraitMaxH = 240;
}

class FilePreviewService {
  FilePreviewService(this.appState, this.workspaceDb);

  final AppState appState;
  final WorkspaceDb workspaceDb;
  final ImageService _imageService = ImageService();

  /// .dat 原件索引：一次扫描、多次命中，避免每次预览都递归全盘查找
  String? _datIndexRoot;
  final Map<String, String> _datIndex = {};

  /// 文件原件索引（微信 4.x 存放于 msg/file/YYYY-MM/，兼容 FileStorage/File）
  String? _fileIndexRoot;
  final Map<String, String> _fileIndex = {};

  static String kindOf(String name, {String fallback = 'file'}) {
    final ext = p.extension(name).toLowerCase().replaceFirst('.', '');
    if (['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'].contains(ext)) return 'image';
    if (['silk', 'mp3', 'amr', 'wav', 'm4a'].contains(ext)) return 'voice';
    if (['mp4', 'mov', 'avi', 'mkv', 'wmv'].contains(ext)) return 'video';
    if (['zip', 'rar', '7z'].contains(ext)) return 'zip';
    if (ext == 'pdf') return 'pdf';
    if (['txt', 'csv', 'json', 'xml', 'md', 'log', 'html', 'htm'].contains(ext)) {
      return 'text';
    }
    if (['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx'].contains(ext)) {
      return 'office';
    }
    return fallback;
  }

  /// 从资料库条目解析真实可预览的原件路径
  Future<YzPreviewTarget> resolve(YzLibraryItem item, String profileId) async {
    var kind = kindOf(item.name, fallback: item.kind);
    if (item.kind == 'voice') kind = 'voice';
    if (item.kind == 'image') kind = 'image';

    final target = YzPreviewTarget(
      id: item.id,
      name: item.name,
      kind: kind,
      size: item.size,
      time: item.time,
      sender: item.sender,
      senderUsername: item.contactKey ?? item.senderUsername,
      session: item.session,
      sessionId: item.sessionId,
      message: item.message,
      saved: item.saved,
      mark: item.mark,
    );

    // 已存好的本机副本优先（按消息/资产 ID 读回，不触碰微信目录）
    final savedRel = await workspaceDb.getSavedPath(profileId, item.id);
    if (savedRel != null && savedRel.isNotEmpty) {
      final docs =
          await AppPathService.getDocumentsDirectory(configService: appState.configService);
      final savedFile = File(p.join(docs.path, savedRel));
      if (await savedFile.exists()) {
        return YzPreviewTarget(
          id: target.id,
          name: target.name,
          kind: target.kind,
          path: savedFile.path,
          size: target.size,
          time: target.time,
          sender: target.sender,
          senderUsername: target.senderUsername,
          session: target.session,
          sessionId: target.sessionId,
          message: target.message,
          saved: true,
          mark: target.mark,
        );
      }
    }

    final msg = item.message;
    if (msg == null) return target;

    if (msg.isImageMessage || kind == 'image') {
      final path = await _resolveImage(msg, item.sessionId);
      if (path != null) return _withPath(target, path);
    }
    if (msg.isVoiceMessage || kind == 'voice') {
      try {
        final file = await appState.voiceService.ensureVoiceDecoded(
            msg, item.sessionId);
        return _withPath(target, file.path);
      } catch (_) {
        // 自发言音或解码器缺失，界面给出人话提示
      }
    }
    if (msg.isVideoMessage || kind == 'video') {
      final path = await _findAttachment(msg, fallbackName: item.name);
      if (path != null) return _withPath(target, path);
    }
    if (kind == 'file' || kind == 'pdf' || kind == 'office' ||
        kind == 'zip' || kind == 'text' || kind == 'video') {
      final path = await _findAttachment(msg, fallbackName: item.name);
      if (path != null) return _withPath(target, path);
    }
    return target;
  }

  YzPreviewTarget _withPath(YzPreviewTarget t, String path) => YzPreviewTarget(
        id: t.id,
        name: t.name,
        kind: t.kind,
        path: path,
        size: t.size,
        time: t.time,
        sender: t.sender,
        senderUsername: t.senderUsername,
        session: t.session,
        sessionId: t.sessionId,
        message: t.message,
        saved: t.saved,
        mark: t.mark,
      );

  Future<void> _ensureDatIndex(String rootPath) async {
    if (_datIndexRoot == rootPath && _datIndex.isNotEmpty) return;
    _datIndex.clear();
    _datIndexRoot = rootPath;
    final root = Directory(rootPath);
    if (!await root.exists()) return;
    try {
      await for (final e in root.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path).toLowerCase();
        if (!name.endsWith('.dat')) continue;
        _datIndex.putIfAbsent(
            name.substring(0, name.length - 4), () => e.path);
      }
    } catch (_) {}
  }

  /// 优先原图 <md5>.dat，其次高清 <md5>_h.dat，最后缩略图 <md5>_t.dat
  String? _lookupDat(String? key) {
    if (key == null || key.isEmpty) return null;
    final k = key.toLowerCase().replaceFirst(RegExp(r'\.dat$'), '');
    return _datIndex[k] ?? _datIndex['${k}_h'] ?? _datIndex['${k}_t'];
  }

  Future<String?> _decryptDat(String datPath) async {
    try {
      final xorHex = await appState.configService.getImageXorKey();
      if (xorHex == null || xorHex.isEmpty) return null;
      final xor = ImageDecryptService.hexToXorKey(xorHex);
      final aesHex = await appState.configService.getImageAesKey();
      Uint8List? aes;
      if (aesHex != null && aesHex.isNotEmpty) {
        try {
          aes = ImageDecryptService.hexToBytes16(aesHex);
        } catch (_) {}
      }
      final docs = await appState.configService.getDocumentsPath();
      final out = p.join(docs ?? '', 'YuzhanTrace', 'Preview',
          '${p.basenameWithoutExtension(datPath)}.jpg');
      final outFile = File(out);
      if (await outFile.exists() && outFile.lengthSync() > 100) return out;
      if (!await outFile.parent.exists()) {
        await outFile.parent.create(recursive: true);
      }
      await ImageDecryptService().decryptDatAutoAsync(datPath, out, xor, aes);
      if (await outFile.exists()) return out;
    } catch (_) {}
    return null;
  }

  Future<String?> _resolveImage(Message msg, String sessionId) async {
    final md5 = msg.imageMd5?.toLowerCase();
    final dat = msg.imageDatName?.toLowerCase();
    final dbPath = await appState.configService.getDatabasePath();
    if (dbPath != null && dbPath.isNotEmpty) {
      await _ensureDatIndex(dbPath);
      final hit = _lookupDat(dat) ?? _lookupDat(md5);
      if (hit != null) {
        final decrypted = await _decryptDat(hit);
        if (decrypted != null) return decrypted;
      }
    }
    // 兜底：已预解密缓存
    for (final f in appState.imageFiles) {
      if (f.decryptedPath.isNotEmpty && await File(f.decryptedPath).exists()) {
        final hit = (dat != null &&
                p.basenameWithoutExtension(f.originalPath)
                    .toLowerCase()
                    .startsWith(dat)) ||
            (md5 != null &&
                p.basenameWithoutExtension(f.originalPath)
                    .toLowerCase()
                    .startsWith(md5));
        if (hit) return f.decryptedPath;
      }
    }
    // 兜底：通过 hardlink.db 定位原图（只读）
    try {
      if (dbPath != null && md5 != null) {
        await _imageService.init(Directory(dbPath).parent.path);
        final found = await _imageService.getImagePath(md5, sessionId);
        if (found != null) return found;
      }
    } catch (_) {}
    return null;
  }

  static int _filePriority(String path) {
    final l = path.replaceAll('\\', '/').toLowerCase();
    if (l.contains('/msg/file/')) return 0;
    if (l.contains('/filestorage/file/')) return 1;
    if (l.contains('/msg/video/')) return 2;
    return 3;
  }

  /// 一次性索引微信文件原件（微信 4.x 为 msg/file/YYYY-MM/，旧版为 FileStorage/File/）
  Future<void> _ensureFileIndex(String rootPath) async {
    if (_fileIndexRoot == rootPath && _fileIndex.isNotEmpty) return;
    _fileIndex.clear();
    _fileIndexRoot = rootPath;
    final root = Directory(rootPath);
    if (!await root.exists()) return;
    try {
      await for (final e in root.list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path).toLowerCase();
        if (name.endsWith('.dat')) continue;
        final old = _fileIndex[name];
        if (old == null || _filePriority(e.path) < _filePriority(old)) {
          _fileIndex[name] = e.path;
        }
      }
    } catch (_) {}
  }

  /// 从消息 XML 解析文件名 / attachid / 视频 md5，再只读定位微信原件
  Future<String?> _findAttachment(Message msg, {String? fallbackName}) async {
    final xml = msg.compressContent.isNotEmpty
        ? msg.compressContent
        : msg.messageContent;
    final title = _xmlValue(xml, 'title');
    final attachId = _xmlValue(xml, 'attachid');
    final ext = _xmlValue(xml, 'fileext');
    final md5Match = RegExp('md5\\s*=\\s*[\'\"]([a-fA-F0-9]+)[\'\"]')
        .firstMatch(xml);
    final md5 = md5Match?.group(1)?.toLowerCase() ?? '';
    final dbPath = await appState.configService.getDatabasePath();
    if (dbPath == null || dbPath.isEmpty) return null;
    await _ensureFileIndex(dbPath);
    if (_fileIndex.isEmpty) return null;

    final candidates = <String>[
      if (title.isNotEmpty) title,
      if (title.isNotEmpty && ext.isNotEmpty && p.extension(title).isEmpty)
        '$title.$ext',
      if (attachId.isNotEmpty) attachId,
      if (attachId.isNotEmpty && ext.isNotEmpty) '$attachId.$ext',
      if (md5.isNotEmpty) '$md5.mp4',
      if (fallbackName != null && fallbackName.isNotEmpty) fallbackName,
    ];
    for (final c in candidates) {
      final hit = _fileIndex[c.toLowerCase()];
      if (hit != null && File(hit).existsSync()) return hit;
    }
    return null;
  }

  String _xmlValue(String xml, String tag) {
    final m = RegExp('<$tag[^>]*>([^<]*)</$tag>')
        .firstMatch(xml);
    return m?.group(1)?.trim() ?? '';
  }

  /// 存好：把原件复制到本机语栈档案（不改微信），fileKey 统一为消息/资产 ID
  Future<File?> saveToArchive(YzPreviewTarget target, String profileId) async {
    if (target.path.isEmpty) return null;
    final src = File(target.path);
    if (!await src.exists()) return null;
    final fileKey = _fileKeyOf(target);
    if (fileKey.isEmpty) return null;
    final docs = await AppPathService.getDocumentsDirectory(
        configService: appState.configService);
    final bytes = await src.readAsBytes();
    final rel = await workspaceDb.saveCopy(
      profileId: profileId,
      fileKey: fileKey,
      name: target.name,
      bytes: bytes,
      archiveRoot: docs.path,
    );
    return File(p.join(docs.path, rel));
  }

  String _fileKeyOf(YzPreviewTarget target) {
    if (target.id.isNotEmpty) return target.id;
    final msg = target.message;
    if (msg != null) return 'msg_${msg.localId}_${msg.serverId}';
    return '';
  }

  /// 下载：复制一份到用户下载目录
  Future<File?> download(YzPreviewTarget target) async {
    if (target.path.isEmpty) return null;
    final src = File(target.path);
    if (!await src.exists()) return null;
    final downloads = Directory(p.join(
        Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path,
        'Downloads'));
    if (!await downloads.exists()) return null;
    var name = target.name;
    var dest = File(p.join(downloads.path, name));
    var i = 1;
    while (await dest.exists()) {
      final dot = target.name.lastIndexOf('.');
      name = dot > 0
          ? '${target.name.substring(0, dot)}($i)${target.name.substring(dot)}'
          : '${target.name}($i)';
      dest = File(p.join(downloads.path, name));
      i++;
    }
    return src.copy(dest.path);
  }

  Future<String?> readText(YzPreviewTarget target) async {
    if (target.path.isEmpty) return null;
    try {
      final bytes = await File(target.path).readAsBytes();
      if (bytes.length > 512 * 1024) return null;
      return utf8Decode(bytes);
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> zipEntries(YzPreviewTarget target) async {
    if (target.path.isEmpty) return const [];
    try {
      final bytes = await File(target.path).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      return archive.files.map((f) => f.name).take(200).toList();
    } catch (_) {
      return const [];
    }
  }
}

String utf8Decode(List<int> bytes) {
  // 独立实现避免额外 import 冲突
  return const Utf8Decoder(allowMalformed: true).convert(bytes);
}
