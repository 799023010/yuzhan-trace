// 联系人「图片与文件」列表行：图片显示本机缩略图，其它格式显示文件图标，
// 每行提供独立窗口预览按钮；点击缩略图或整行也可直接拉起独立预览。
import 'dart:io';
import 'package:flutter/material.dart';
import '../../models/message.dart';
import '../models.dart';
import '../services/standalone_preview_launcher.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/file_art.dart';

class YzContactMediaHelper {
  static const _imageExts = <String>{
    'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'heic', 'svg',
  };

  static String extOf(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  static String fileName(Message m) {
    final xml =
        m.compressContent.isNotEmpty ? m.compressContent : m.messageContent;
    String xmlValue(String tag) {
      final match = RegExp('<$tag[^>]*>([\\s\\S]*?)</$tag>',
              caseSensitive: false)
          .firstMatch(xml);
      return match == null
          ? ''
          : match.group(1)!
              .replaceAll('<![CDATA[', '')
              .replaceAll(']]>', '')
              .trim();
    }

    final title = xmlValue('title');
    if (title.isNotEmpty) {
      final ext = xmlValue('fileext');
      if (ext.isNotEmpty && extOf(title).isEmpty) return '$title.$ext';
      return title;
    }
    final display = m.displayContent.trim();
    if (display.startsWith('[文件]')) {
      final n = display.substring(4).trim();
      if (n.isNotEmpty && !n.endsWith(']')) return n;
    }
    if (m.isImageMessage) {
      final md5 = m.imageMd5;
      return '图片_${(md5 != null && md5.length >= 8 ? md5.substring(0, 8) : m.localId)}.jpg';
    }
    return '';
  }

  static String kindOf(Message m) {
    final name = fileName(m);
    if (m.isImageMessage || _imageExts.contains(extOf(name))) return 'image';
    if (m.isVoiceMessage) return 'voice';
    if (m.isVideoMessage) return 'video';
    return 'file';
  }

  static String tagOf(String kind) => switch (kind) {
        'image' => '图片',
        'voice' => '语音',
        'video' => '视频',
        _ => '文件',
      };

  static bool isPreviewable(Message m) {
    final kind = kindOf(m);
    if (kind == 'image' || kind == 'voice' || kind == 'video') return true;
    return m.displayContent.startsWith('[文件]') || fileName(m).isNotEmpty;
  }

  static String fmtTime(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  static YzLibraryItem itemFromMessage(
    YuzhanController c,
    Message m, {
    required String contactKey,
    String? sessionId,
  }) {
    final dt = m.createTimeDt;
    final name = fileName(m);
    final kind = kindOf(m);
    final senderKey = m.isSend == 1
        ? (m.myWxid ?? '')
        : (m.senderUsername ?? '');
    return YzLibraryItem(
      id: 'msg_${sessionId ?? contactKey}_${m.localId}_${m.createTime}',
      kind: kind,
      name: name.isNotEmpty ? name : m.displayContent,
      text: m.displayContent,
      sender: m.isSend == 1 ? '我' : c.contactDisplayName(m.senderUsername ?? ''),
      contactKey: senderKey,
      senderUsername: senderKey,
      session: c.contactDisplayName(contactKey),
      sessionId: sessionId ?? '',
      time: fmtTime(dt),
      message: m,
    );
  }

  /// 拉起独立预览窗口，可在同一联系人的图片与文件间上下切换
  static Future<void> openPreview(
    BuildContext context,
    YuzhanController c,
    List<Message> allMessages,
    Message target, {
    required String contactKey,
    String? sessionId,
  }) async {
    final previewables = allMessages.where(isPreviewable).toList();
    if (previewables.isEmpty) return;
    final items = previewables
        .map((m) => itemFromMessage(
              c,
              m,
              contactKey: contactKey,
              sessionId: sessionId,
            ))
        .toList();
    final idx = previewables.indexWhere((m) =>
        m.localId == target.localId && m.createTime == target.createTime);
    final ok = await YzStandalonePreviewLauncher.openItems(
      c,
      items: items,
      startIndex: idx < 0 ? 0 : idx,
    );
    if (!ok && context.mounted) {
      yzToast(context, '独立预览窗口启动失败，可稍后重试');
    }
  }
}

class YzContactMediaRow extends StatefulWidget {
  const YzContactMediaRow({
    super.key,
    required this.message,
    required this.controller,
    required this.allMessages,
    required this.contactKey,
    required this.timeLabel,
    this.senderLabel,
    this.showSender = false,
    this.sessionId,
  });

  final Message message;
  final YuzhanController controller;
  final List<Message> allMessages;
  final String contactKey;
  final String timeLabel;
  final String? senderLabel;
  final bool showSender;
  final String? sessionId;

  @override
  State<YzContactMediaRow> createState() => _YzContactMediaRowState();
}

class _YzContactMediaRowState extends State<YzContactMediaRow> {
  static final Map<String, Future<String>> _thumbCache = {};

  late final YzLibraryItem _item;
  late final Future<String> _thumb;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _item = YzContactMediaHelper.itemFromMessage(
      c,
      widget.message,
      contactKey: widget.contactKey,
      sessionId: widget.sessionId,
    );
    if (_item.kind == 'image') {
      final key = '${c.profileId}:${_item.id}';
      _thumb = _thumbCache.putIfAbsent(key, () async {
        try {
          final target = await c.previewService
              .resolve(_item, c.profileId)
              .timeout(const Duration(seconds: 8));
          return target.kind == 'image' ? target.path : '';
        } catch (_) {
          return '';
        }
      });
    } else {
      _thumb = Future.value('');
    }
  }

  void _open() {
    YzContactMediaHelper.openPreview(
      context,
      widget.controller,
      widget.allMessages,
      widget.message,
      contactKey: widget.contactKey,
      sessionId: widget.sessionId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final kind = _item.kind;
    final tag = YzContactMediaHelper.tagOf(kind);
    final display = widget.message.displayContent;
    final title = _item.name.isNotEmpty ? _item.name : tag;
    return InkWell(
      onTap: _open,
      borderRadius: BorderRadius.circular(p.radiusSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: kind == 'image'
                  ? FutureBuilder<String>(
                      future: _thumb,
                      builder: (_, snap) {
                        final path = snap.data ?? '';
                        if (path.isNotEmpty && File(path).existsSync()) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(p.radiusSm),
                            child: Image.file(
                              File(path),
                              width: 40,
                              height: 40,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => _fallbackArt(),
                            ),
                          );
                        }
                        return _fallbackArt();
                      },
                    )
                  : _fallbackArt(),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.showSender && widget.senderLabel != null)
                    Text(
                      '${widget.senderLabel} · ${widget.timeLabel}',
                      style: TextStyle(fontSize: 11, color: p.fg2),
                    ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.fg0),
                  ),
                  if (!widget.showSender)
                    Text('${widget.timeLabel} · $tag',
                        style: TextStyle(fontSize: 10, color: p.fg2))
                  else if (display != title && display.isNotEmpty)
                    Text(
                      display,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: p.fg2),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            YzIconButton(
              icon: Icons.visibility_outlined,
              tooltip: '独立窗口预览',
              size: 16,
              onPressed: _open,
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackArt() {
    return Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: YzFileArt(
          _item.name,
          kind: _item.kind,
          ext: YzFileArt.keyFor(_item.name, _item.kind),
          size: YzFileArtSize.md,
        ),
      ),
    );
  }
}
