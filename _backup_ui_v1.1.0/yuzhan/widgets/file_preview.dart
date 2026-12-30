// 文件原件预览：图片 / 语音 / 压缩包 / 文本 / 文档（系统预览），只读不改微信
import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:url_launcher/url_launcher.dart';
import '../models.dart';
import '../services/file_preview_service.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/file_art.dart';

class YuzhanFilePreview extends StatefulWidget {
  const YuzhanFilePreview({
    super.key,
    required this.item,
    required this.controller,
  });

  final YzLibraryItem item;
  final YuzhanController controller;

  static Future<void> show(
    BuildContext context, {
    required YzLibraryItem item,
    required YuzhanController controller,
  }) {
    final p = context.yz;
    return showDialog<void>(
      context: context,
      barrierColor: p.overlay,
      builder: (_) => YuzhanFilePreview(item: item, controller: controller),
    );
  }

  @override
  State<YuzhanFilePreview> createState() => _YuzhanFilePreviewState();
}

class _YuzhanFilePreviewState extends State<YuzhanFilePreview> {
  YzPreviewTarget? _target;
  bool _loading = true;
  String? _text;
  List<String> _zipEntries = const [];
  double _zoom = 1.0;
  double _turns = 0;
  final AudioPlayer _audio = AudioPlayer();
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _rate = 1.0;

  @override
  void initState() {
    super.initState();
    _audio.onPositionChanged.listen((d) {
      if (mounted) setState(() => _position = d);
    });
    _audio.onDurationChanged.listen((d) {
      if (mounted) setState(() => _duration = d);
    });
    _audio.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _position = Duration.zero;
        });
      }
    });
    _load();
  }

  Future<void> _load() async {
    final target = await widget.controller.previewService.resolve(
      widget.item,
      widget.controller.profileId,
    );
    String? text;
    List<String> entries = const [];
    if (target.path.isNotEmpty) {
      if (target.kind == 'text') {
        text = await widget.controller.previewService.readText(target);
      } else if (target.kind == 'zip') {
        entries = await widget.controller.previewService.zipEntries(target);
      }
    }
    if (!mounted) return;
    setState(() {
      _target = target;
      _text = text;
      _zipEntries = entries;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _audio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final t = _target;
    return Dialog(
      backgroundColor: p.bg2,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(p.radiusLg)),
      child: SizedBox(
        width: 860,
        height: 720,
        child: Column(
          children: [
            SizedBox(
              height: 52,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _fileBadge(t?.kind ?? widget.item.kind),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            widget.item.name.isEmpty ? '原件预览' : widget.item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            [
                              widget.item.session,
                              widget.item.sender,
                              widget.item.size,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: p.fg1),
                          ),
                        ],
                      ),
                    ),
                    if (t?.kind == 'image' || t?.kind == 'pdf') ...[
                      YzButton('＋ 放大',
                          variant: YzButtonVariant.ghost,
                          size: YzButtonSize.sm,
                          onPressed: () => setState(() {
                            _zoom = _zoom >= 1.75 ? 1.0 : _zoom + 0.25;
                          })),
                      YzButton('适合窗口',
                          variant: YzButtonVariant.ghost,
                          size: YzButtonSize.sm,
                          onPressed: () => setState(() {
                            _zoom = 1.0;
                            _turns = 0;
                          })),
                      if (t?.kind == 'image')
                        YzIconButton(
                          icon: Icons.rotate_right_outlined,
                          tooltip: '旋转',
                          size: 18,
                          onPressed: () =>
                              setState(() => _turns = (_turns + 1) % 4),
                        ),
                    ],
                    YzIconButton(
                      icon: Icons.close,
                      tooltip: '关闭',
                      size: 18,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: p.line),
            Expanded(
              child: Container(
                color: p.bg3,
                alignment: Alignment.center,
                child: _loading
                    ? const CircularProgressIndicator(strokeWidth: 2)
                    : _buildStage(context, t),
              ),
            ),
            Divider(height: 1, color: p.line),
            SizedBox(
              height: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '只看，不改动微信里的原件',
                        style: TextStyle(fontSize: 11, color: p.fg1),
                      ),
                    ),
                    YzButton('查看原消息',
                        icon: Icons.link_outlined,
                        variant: YzButtonVariant.ghost,
                        size: YzButtonSize.sm,
                        onPressed: () => _jumpToOriginal(t)),
                    const SizedBox(width: 6),
                    YzButton('下载',
                        icon: Icons.download_outlined,
                        variant: YzButtonVariant.outline,
                        size: YzButtonSize.sm,
                        onPressed: () => _download(t)),
                    const SizedBox(width: 6),
                    YzButton(widget.item.saved ? '已存好' : '存好',
                        icon: Icons.archive_outlined,
                        size: YzButtonSize.sm,
                        onPressed: () => _save(t)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context, YzPreviewTarget? t) {
    final p = context.yz;
    if (t == null || t.path.isEmpty || !File(t.path).existsSync()) {
      return YzEmpty(
        '这份原件还没有存到本机',
        desc: '点右下角「存好」，语栈会在本机留一份副本，微信里的原件不动。',
        icon: Icons.folder_off_outlined,
      );
    }
    switch (t.kind) {
      case 'image':
        return InteractiveViewer(
          minScale: 0.5,
          maxScale: 4,
          child: Transform.rotate(
            angle: _turns * 1.5707963,
            child: Transform.scale(
              scale: _zoom,
              child: _PreviewImage(
                file: File(t.path),
                name: t.name,
              ),
            ),
          ),
        );
      case 'voice':
        return _voiceStage(context, t);
      case 'zip':
        return _zipStage(context, t);
      case 'text':
        if (_text != null) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              color: p.bg2,
              child: SelectableText(
                _text!,
                style: TextStyle(fontSize: 12, color: p.fg0, height: 1.7),
              ),
            ),
          );
        }
        return _documentStage(context, t);
      default:
        return _documentStage(context, t);
    }
  }

  Widget _voiceStage(BuildContext context, YzPreviewTarget t) {
    final p = context.yz;
    final bars = [12, 24, 40, 28, 52, 62, 36, 20, 46, 64, 54, 30, 18, 42, 58, 38, 26, 48, 60, 32, 16, 36, 52, 28, 14];
    return Container(
      width: 460,
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: p.bg2,
        borderRadius: BorderRadius.circular(p.radiusMd),
        border: Border.all(color: p.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 20),
          SizedBox(
            height: 64,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < bars.length; i++)
                  Container(
                    width: 3,
                    height: bars[i].toDouble(),
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: _playing && i < (bars.length * 0.6).round()
                          ? p.brandFunc
                          : p.brand170,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: () async {
                  if (_playing) {
                    await _audio.pause();
                    setState(() => _playing = false);
                  } else {
                    await _audio.setPlaybackRate(_rate);
                    await _audio.play(DeviceFileSource(t.path),
                        position: _duration > Duration.zero &&
                                _position >= _duration
                            ? Duration.zero
                            : _position);
                    setState(() => _playing = true);
                  }
                },
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow, size: 28),
                color: p.brandSafe,
              ),
              const SizedBox(width: 12),
              Text(
                '${_fmtDur(_position)} / ${_fmtDur(_duration)}',
                style: TextStyle(fontSize: 12, color: p.fg1),
              ),
              const SizedBox(width: 12),
              YzButton('${_rate.toStringAsFixed(1)}×',
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: () => setState(() {
                    _rate = _rate == 1.0 ? 1.5 : 1.0;
                  })),
            ],
          ),
          const SizedBox(height: 8),
          Text('语音原件只在本机播放，不会改动微信记录',
              style: TextStyle(fontSize: 11, color: p.fg1)),
        ],
      ),
    );
  }

  Widget _zipStage(BuildContext context, YzPreviewTarget t) {
    final p = context.yz;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
        color: p.bg2,
        borderRadius: BorderRadius.circular(p.radiusSm),
        border: Border.all(color: p.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.name,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            if (_zipEntries.isEmpty)
              Text('压缩包里没有可列出的条目',
                  style: TextStyle(fontSize: 12, color: p.fg1)),
            for (final name in _zipEntries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Icon(Icons.insert_drive_file_outlined,
                        size: 16, color: p.fg1),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _documentStage(BuildContext context, YzPreviewTarget t) {
    final p = context.yz;
    final ext = path.extension(t.name).replaceFirst('.', '').toUpperCase();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Container(
        width: 560,
        constraints: const BoxConstraints(minHeight: 500),
        padding: const EdgeInsets.all(36),
        decoration: BoxDecoration(
          color: p.bg2,
          borderRadius: BorderRadius.circular(p.radiusMd),
          border: Border.all(color: p.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t.name.replaceFirst(RegExp(r'\.[^.]+$'), ''),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              [t.session, t.sender, t.time].where((s) => s.isNotEmpty).join(' · '),
              style: TextStyle(fontSize: 11, color: p.fg2),
            ),
            const Divider(height: 26),
            if (ext.isNotEmpty) YzTag('$ext 文件'),
            const SizedBox(height: 20),
            Text(
              '这份原件已在本机找到，内置预览暂时不支持 $ext 格式。点下方「用系统程序打开」即可按原样查看，微信里的文件不会改动。',
              style: TextStyle(fontSize: 12, color: p.fg1, height: 1.8),
            ),
            const SizedBox(height: 24),
            YzButton('用系统程序打开',
              icon: Icons.open_in_new,
              onPressed: () async {
                try {
                  await launchUrl(Uri.file(t.path),
                      mode: LaunchMode.externalApplication);
                } catch (_) {
                  if (context.mounted) yzToast(context, '系统暂时无法打开这份文件');
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _fileBadge(String kind) {
    final name = widget.item.name;
    return SizedBox(
      width: 34,
      height: 36,
      child: FittedBox(
        fit: BoxFit.contain,
        child: YzFileArt(name, kind: kind),
      ),
    );
  }

  String _fmtDur(Duration d) {
    final s = d.inSeconds;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _save(YzPreviewTarget? t) async {
    if (t == null) return;
    final path = await widget.controller.previewService.saveToArchive(
        t, widget.controller.profileId);
    if (path == null) {
      if (mounted) yzToast(context, '这份原件还没找到，先查看原消息试试');
      return;
    }
    await widget.controller.markSaved(widget.item.id);
    if (mounted) yzToast(context, '已存好，放在本机语栈档案里');
  }

  Future<void> _download(YzPreviewTarget? t) async {
    if (t == null) return;
    final path = await widget.controller.previewService.download(t);
    if (mounted) {
      yzToast(context, path == null
          ? '下载目录不可用'
          : '已放本机下载目录，原件保持不变');
    }
  }

  void _jumpToOriginal(YzPreviewTarget? t) {
    final msg = t?.message ?? widget.item.message;
    Navigator.of(context).pop();
    if (msg != null && widget.item.sessionId.isNotEmpty) {
      widget.controller.locateMessage(msg, widget.item.sessionId);
    } else if (context.mounted) {
      yzToast(context, '这条消息的上下文已经不在当前记录里');
    }
  }
}

/// F-38：按原图比例约束在 YzPhotoLimits 内，不裁切、不拉伸。
class _PreviewImage extends StatefulWidget {
  const _PreviewImage({required this.file, required this.name});

  final File file;
  final String name;

  @override
  State<_PreviewImage> createState() => _PreviewImageState();
}

class _PreviewImageState extends State<_PreviewImage> {
  Size? _intrinsic;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(covariant _PreviewImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _intrinsic = null;
      _measure();
    }
  }

  Future<void> _measure() async {
    try {
      final provider = FileImage(widget.file);
      final stream = provider.resolve(ImageConfiguration.empty);
      final completer = Completer<void>();
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          if (!mounted) return;
          setState(() {
            _intrinsic = Size(
              info.image.width.toDouble(),
              info.image.height.toDouble(),
            );
          });
          if (!completer.isCompleted) completer.complete();
        },
        onError: (_, __) {
          if (!completer.isCompleted) completer.complete();
        },
      );
      stream.addListener(listener);
      await completer.future;
      if (mounted) stream.removeListener(listener);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final landscape = _intrinsic == null ||
        _intrinsic!.width >= _intrinsic!.height;
    final maxW = landscape
        ? YzPhotoLimits.landscapeMaxW
        : YzPhotoLimits.portraitMaxW;
    final maxH = landscape
        ? YzPhotoLimits.landscapeMaxH
        : YzPhotoLimits.portraitMaxH;
    return LayoutBuilder(
      builder: (context, constraints) {
        final widthLimit = maxW < constraints.maxWidth ? maxW : constraints.maxWidth;
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widthLimit, maxHeight: maxH),
          child: Image.file(
            widget.file,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => YzEmpty(
              '这张图片暂时打不开',
              desc: '点「存好」在本机留一份副本，再试一次。',
              icon: Icons.broken_image_outlined,
            ),
          ),
        );
      },
    );
  }
}
