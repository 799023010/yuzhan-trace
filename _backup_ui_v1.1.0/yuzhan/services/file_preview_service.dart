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
      final path = await _findAttachment(msg);
      if (path != null) return _withPath(target, path);
    }
    if (kind == 'file' || kind == 'pdf' || kind == 'office' ||
        kind == 'zip' || kind == 'text') {
      final path = await _findAttachment(msg);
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
        session: t.session,
        sessionId: t.sessionId,
        message: t.message,
        saved: t.saved,
        mark: t.mark,
      );

  Future<String?> _resolveImage(Message msg, String sessionId) async {
    final md5 = msg.imageMd5?.toLowerCase();
    final dat = msg.imageDatName?.toLowerCase();
    for (final f in appState.imageFiles) {
      if (f.decryptedPath.isNotEmpty && await File(f.decryptedPath).exists()) {
        final hit = (md5 != null && f.originalPath.toLowerCase().contains(md5)) ||
            (dat != null && f.originalPath.toLowerCase().contains(dat));
        if (hit) return f.decryptedPath;
      }
    }
    // 尝试用现有图片密钥把 dat 解密到语栈自己的目录
    try {
      final dbPath = await appState.configService.getDatabasePath();
      if (dbPath != null && dat != null) {
        final xorHex = await appState.configService.getImageXorKey();
        if (xorHex != null && xorHex.isNotEmpty) {
          final xor = ImageDecryptService.hexToXorKey(xorHex);
          final aesHex = await appState.configService.getImageAesKey();
          Uint8List? aes;
          if (aesHex != null && aesHex.isNotEmpty) {
            try {
              aes = ImageDecryptService.hexToBytes16(aesHex);
            } catch (_) {}
          }
          final root = Directory(dbPath).parent;
          final datFile = await _findDat(root, dat);
          if (datFile != null) {
            final docs = await appState.configService.getDocumentsPath();
            final out = p.join(docs ?? '', 'YuzhanTrace', 'Preview',
                '$dat.jpg');
            final outFile = File(out);
            if (!await outFile.parent.exists()) {
              await outFile.parent.create(recursive: true);
            }
            await ImageDecryptService().decryptDatAutoAsync(
                datFile.path, out, xor, aes);
            if (await outFile.exists()) return out;
          }
        }
      }
    } catch (_) {}
    // 通过 hardlink.db 定位原图（只读）
    try {
      final dbPath = await appState.configService.getDatabasePath();
      if (dbPath != null && md5 != null) {
        await _imageService.init(Directory(dbPath).parent.path);
        final found = await _imageService.getImagePath(md5, sessionId);
        if (found != null) return found;
      }
    } catch (_) {}
    return null;
  }

  Future<File?> _findDat(Directory root, String dat) async {
    try {
      await for (final e in root.list(recursive: true)) {
        if (e is File &&
            p.basename(e.path).toLowerCase().contains(dat) &&
            e.path.toLowerCase().endsWith('.dat')) {
          return e;
        }
      }
    } catch (_) {}
    return null;
  }

  /// 从消息 XML 解析文件名 / attachid，再到微信 FileStorage 只读定位原件
  Future<String?> _findAttachment(Message msg) async {
    final xml = msg.compressContent.isNotEmpty
        ? msg.compressContent
        : msg.messageContent;
    final title = _xmlValue(xml, 'title');
    final attachId = _xmlValue(xml, 'attachid');
    final ext = _xmlValue(xml, 'fileext');
    final dbPath = await appState.configService.getDatabasePath();
    if (dbPath == null) return null;
    final accountRoot = Directory(dbPath).parent;
    final candidates = <String>[
      if (attachId.isNotEmpty) attachId,
      if (title.isNotEmpty) title,
      if (attachId.isNotEmpty && ext.isNotEmpty) '$attachId.$ext',
    ];
    final dirs = <Directory>[
      Directory(p.join(accountRoot.path, 'FileStorage', 'File')),
      Directory(p.join(accountRoot.path, 'FileStorage', 'Cache', 'File')),
    ];
    for (final dir in dirs) {
      if (!await dir.exists()) continue;
      try {
        await for (final e in dir.list(recursive: true)) {
          if (e is! File) continue;
          final name = p.basename(e.path);
          for (final c in candidates) {
            if (name == c || name.toLowerCase() == c.toLowerCase()) {
              return e.path;
            }
          }
        }
      } catch (_) {}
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
