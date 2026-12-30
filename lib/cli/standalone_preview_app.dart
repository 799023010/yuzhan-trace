// 独立预览窗口：由主程序以 --preview <描述文件> 拉起的单独进程与窗口
// 只读展示图片 / PDF / docx / xlsx / csv / txt / 压缩包 / 语音；不嵌入主程序、不改动微信原件。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:url_launcher/url_launcher.dart';
import '../yuzhan/theme.dart';
import '../yuzhan/theme/components.dart';
import '../yuzhan/theme/file_art.dart';
import 'preview_document_parsers.dart';

class YzStandalonePreviewItem {
  const YzStandalonePreviewItem({
    required this.name,
    required this.kind,
    this.filePath = '',
    this.size = '',
    this.sender = '',
    this.session = '',
    this.time = '',
  });

  final String name;
  final String kind;
  final String filePath;
  final String size;
  final String sender;
  final String session;
  final String time;

  factory YzStandalonePreviewItem.fromJson(Map<String, dynamic> m) =>
      YzStandalonePreviewItem(
        name: (m['name'] as String?) ?? '',
        kind: (m['kind'] as String?) ?? 'file',
        filePath: (m['path'] as String?) ?? '',
        size: (m['size'] as String?) ?? '',
        sender: (m['sender'] as String?) ?? '',
        session: (m['session'] as String?) ?? '',
        time: (m['time'] as String?) ?? '',
      );
}

class YzStandalonePreviewDescriptor {
  const YzStandalonePreviewDescriptor({
    required this.items,
    this.startIndex = 0,
  });

  final List<YzStandalonePreviewItem> items;
  final int startIndex;

  static YzStandalonePreviewDescriptor fromFile(String filePath) {
    try {
      final map = jsonDecode(File(filePath).readAsStringSync()) as Map<String, dynamic>;
      final list = (map['items'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(YzStandalonePreviewItem.fromJson)
          .toList();
      final start = (map['startIndex'] as int?) ?? 0;
      return YzStandalonePreviewDescriptor(
        items: list,
        startIndex: start.clamp(0, list.isEmpty ? 0 : list.length - 1),
      );
    } catch (_) {
      return const YzStandalonePreviewDescriptor(items: []);
    }
  }
}

class YzStandalonePreviewApp extends StatelessWidget {
  const YzStandalonePreviewApp({super.key, required this.descriptor});

  final YzStandalonePreviewDescriptor descriptor;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '语栈·Trace 预览',
      debugShowCheckedModeBanner: false,
      theme: yuzhanTheme(Brightness.light),
      home: YzStandalonePreviewWindow(descriptor: descriptor),
    );
  }
}

class YzStandalonePreviewWindow extends StatefulWidget {
  const YzStandalonePreviewWindow({super.key, required this.descriptor});

  final YzStandalonePreviewDescriptor descriptor;

  @override
  State<YzStandalonePreviewWindow> createState() =>
      _YzStandalonePreviewWindowState();
}

class _YzStandalonePreviewWindowState extends State<YzStandalonePreviewWindow> {
  late int _index;
  String? _text;
  List<String> _zipEntries = const [];
  List<YzPreviewTable> _tables = const [];
  String? _error;
  bool _loading = true;
  bool _rawTableView = false;
  int _sheetIndex = 0;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _zipCtrl = TextEditingController();
  final TransformationController _transformCtrl = TransformationController();
  final AudioPlayer _audio = AudioPlayer();
  double _zoom = 1.0;
  int _turns = 0;
  Size? _imageSize;
  Size _stageSize = Size.zero;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  final List<double> _rates = const [0.75, 1.0, 1.25, 1.5, 2.0];
  int _rateIndex = 1;

  YzStandalonePreviewItem get _item =>
      widget.descriptor.items[_index.clamp(0, widget.descriptor.items.length - 1)];

  @override
  void initState() {
    super.initState();
    _index = widget.descriptor.startIndex;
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

  @override
  void dispose() {
    _audio.dispose();
    _transformCtrl.dispose();
    _searchCtrl.dispose();
    _zipCtrl.dispose();
    super.dispose();
  }

  String get _ext => path.extension(_item.name).replaceFirst('.', '').toLowerCase();

  String get _kind {
    if (_item.kind == 'image' || _item.kind == 'voice' || _item.kind == 'zip') {
      return _item.kind;
    }
    final ext = _ext;
    if (['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'svg'].contains(ext)) return 'image';
    if (ext == 'pdf') return 'pdf';
    if (['txt', 'md', 'json', 'log', 'html', 'htm', 'xml'].contains(ext)) return 'text';
    if (ext == 'csv') return 'csv';
    if (ext == 'docx') return 'docx';
    if (ext == 'xlsx') return 'xlsx';
    if (['silk', 'mp3', 'amr', 'wav', 'm4a'].contains(ext)) return 'voice';
    if (['zip', 'rar', '7z'].contains(ext)) return 'zip';
    if (ext == 'doc' || ext == 'xls' || ext == 'ppt' || ext == 'pptx') return 'legacy';
    return 'file';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _text = null;
      _tables = const [];
      _zipEntries = const [];
      _zoom = 1.0;
      _turns = 0;
      _imageSize = null;
      _rawTableView = false;
      _sheetIndex = 0;
      _transformCtrl.value = Matrix4.identity();
      _searchCtrl.clear();
      _zipCtrl.clear();
    });
    unawaited(_audio.stop());
    final p = _item.filePath;
    if (p.isEmpty || !File(p).existsSync()) {
      setState(() {
        _loading = false;
        _error = '这份原件还没找到，可回到主程序点「存好」后再预览。';
      });
      return;
    }
    try {
      final bytes = await File(p).readAsBytes();
      switch (_kind) {
        case 'text':
          final decoded = decodeTextBytes(bytes);
          _text = _ext == 'html' || _ext == 'htm' ? htmlToText(decoded) : decoded;
        case 'csv':
          _text = decodeTextBytes(bytes);
          _tables = [YzPreviewTable(sheet: 'CSV', rows: csvToRows(_text!))];
        case 'docx':
          _text = docxToText(bytes);
          if (_text!.isEmpty) {
            _error = '这份 Word 文档暂时读不出文字，请用系统程序打开查看。';
          }
        case 'xlsx':
          _tables = xlsxToTables(bytes);
          if (_tables.isEmpty) {
            _error = '这份表格暂时读不出内容，请用系统程序打开查看。';
          }
        case 'zip':
          final archive = ZipDecoder().decodeBytes(bytes);
          _zipEntries = archive.files.map((f) => f.name).take(300).toList();
        default:
          break;
      }
    } catch (e) {
      _error = '读取失败：$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  void _switch(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.descriptor.items.length) return;
    setState(() => _index = next);
    _load();
  }

  double get _displayZoom {
    final img = _imageSize;
    return img == null ? _zoom : _fitScale(img, _stageSize, _turns) * _zoom;
  }

  double _fitScale(Size img, Size stage, int turns) {
    if (img.width <= 0 || img.height <= 0 || stage.width <= 0 || stage.height <= 0) {
      return 1.0;
    }
    final r = turns.isOdd ? Size(img.height, img.width) : img;
    return math.min(
      math.max(40.0, stage.width - 24) / r.width,
      math.max(40.0, stage.height - 24) / r.height,
    );
  }

  void _setZoom(double z) {
    final old = _transformCtrl.value.getMaxScaleOnAxis();
    final factor = z / (old > 0 ? old : 1.0);
    final c = _stageSize * 0.5;
    final m = Matrix4.translationValues(c.width, c.height, 0);
    m.multiply(Matrix4.diagonal3Values(factor, factor, 1));
    m.multiply(Matrix4.translationValues(-c.width, -c.height, 0));
    m.multiply(_transformCtrl.value);
    setState(() {
      _transformCtrl.value = m;
      _zoom = z.clamp(0.5, 8.0);
    });
  }

  void _fitToWindow() {
    setState(() {
      _zoom = 1.0;
      _turns = 0;
      _transformCtrl.value = Matrix4.identity();
    });
  }

  Future<void> _togglePlay() async {
    final p = _item.filePath;
    if (_kind != 'voice' || p.isEmpty) return;
    if (_playing) {
      await _audio.pause();
      if (mounted) setState(() => _playing = false);
    } else {
      await _audio.setPlaybackRate(_rates[_rateIndex]);
      await _audio.play(DeviceFileSource(p),
          position: _duration > Duration.zero && _position >= _duration
              ? Duration.zero
              : _position);
      if (mounted) setState(() => _playing = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final items = widget.descriptor.items;
    final total = items.length;
    final k = _kind;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => exit(0),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _switch(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _switch(1),
        const SingleActivator(LogicalKeyboardKey.add): () => _setZoom(_zoom + 0.25),
        const SingleActivator(LogicalKeyboardKey.equal): () => _setZoom(_zoom + 0.25),
        const SingleActivator(LogicalKeyboardKey.minus): () => _setZoom(_zoom - 0.25),
        const SingleActivator(LogicalKeyboardKey.keyR): () =>
            setState(() => _turns = (_turns + 1) % 4),
        const SingleActivator(LogicalKeyboardKey.digit0): _fitToWindow,
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: p.bg1,
          body: Column(
            children: [
              SizedBox(
                height: 60,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Image.asset('assets/yz_logo.png', width: 32, height: 32),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 34,
                        height: 36,
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: YzFileArt(_item.name, kind: k),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _item.name.isEmpty ? '语栈·Trace 预览' : _item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w700, color: p.fg0),
                            ),
                            Text(
                              [
                                if (_item.session.isNotEmpty) _item.session,
                                if (_item.sender.isNotEmpty) _item.sender,
                                if (_item.size.isNotEmpty) _item.size,
                                if (total > 1) '${_index + 1}/$total',
                              ].where((s) => s.isNotEmpty).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: p.fg1),
                            ),
                          ],
                        ),
                      ),
                      if (k == 'image') ...[
                        YzIconButton(icon: Icons.remove, tooltip: '缩小', size: 17,
                            onPressed: () => _setZoom(_zoom - 0.25)),
                        SizedBox(
                          width: 48,
                          child: Text('${(_displayZoom * 100).round()}%',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11, color: p.fg1)),
                        ),
                        YzIconButton(icon: Icons.add, tooltip: '放大', size: 17,
                            onPressed: () => _setZoom(_zoom + 0.25)),
                        YzButton('适合窗口', variant: YzButtonVariant.ghost,
                            size: YzButtonSize.sm, onPressed: _fitToWindow),
                        YzIconButton(icon: Icons.rotate_right_outlined,
                            tooltip: '旋转 90° (R)', size: 18,
                            onPressed: () => setState(() => _turns = (_turns + 1) % 4)),
                      ],
                      YzIconButton(icon: Icons.close, tooltip: '关闭 (Esc)', size: 18,
                          onPressed: () => exit(0)),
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
                      : _error != null
                          ? YzEmpty('这份原件暂时无法预览',
                              desc: _error, icon: Icons.error_outline)
                          : _buildStage(context, k),
                ),
              ),
              Divider(height: 1, color: p.line),
              SizedBox(
                height: 52,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      if (total > 1) ...[
                        YzButton('上一条', icon: Icons.chevron_left,
                            variant: YzButtonVariant.ghost, size: YzButtonSize.sm,
                            onPressed: _index > 0 ? () => _switch(-1) : null),
                        Text('${_index + 1} / $total',
                            style: TextStyle(fontSize: 11, color: p.fg2)),
                        YzButton('下一条', icon: Icons.chevron_right,
                            variant: YzButtonVariant.ghost, size: YzButtonSize.sm,
                            onPressed: _index < total - 1 ? () => _switch(1) : null),
                      ] else
                        Text('只读预览 · 不改动微信原件',
                            style: TextStyle(fontSize: 11, color: p.fg1)),
                      const Spacer(),
                      if (_item.filePath.isNotEmpty && File(_item.filePath).existsSync())
                        YzButton('系统打开', icon: Icons.open_in_new,
                            variant: YzButtonVariant.ghost, size: YzButtonSize.sm,
                            onPressed: () => _openExternal(_item.filePath)),
                      const SizedBox(width: 6),
                      YzButton('下载', icon: Icons.download_outlined,
                          variant: YzButtonVariant.outline, size: YzButtonSize.sm,
                          onPressed: _download),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context, String k) {
    switch (k) {
      case 'image':
        return _imageStage(context);
      case 'pdf':
        return SfPdfViewer.file(File(_item.filePath));
      case 'voice':
        return _voiceStage(context);
      case 'zip':
        return _zipStage(context);
      case 'csv':
      case 'xlsx':
        return _tableStage(context);
      case 'text':
      case 'docx':
        return _textStage(context);
      default:
        return _legacyStage(context);
    }
  }

  Widget _imageStage(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stage = Size(constraints.maxWidth, constraints.maxHeight);
        _stageSize = stage;
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: (signal) {
                  if (signal is PointerScrollEvent) {
                    _setZoom(_zoom + (signal.scrollDelta.dy < 0 ? 0.25 : -0.25));
                  }
                },
                child: GestureDetector(
                  onDoubleTap: () => _setZoom(_zoom > 1.1 ? 1.0 : 2.0),
                  child: InteractiveViewer(
                    transformationController: _transformCtrl,
                    constrained: true,
                    minScale: 0.5,
                    maxScale: 8,
                    onInteractionUpdate: (_) {
                      final z = _transformCtrl.value.getMaxScaleOnAxis();
                      if ((z - _zoom).abs() > 0.01) setState(() => _zoom = z);
                    },
                    child: Center(
                      child: _StandaloneImage(
                        file: File(_item.filePath),
                        stage: stage,
                        turns: _turns,
                        onSize: (size) {
                          if (mounted && _imageSize != size) {
                            setState(() => _imageSize = size);
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_imageSize != null)
              Positioned(
                left: 12,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.yz.bg2.withValues(alpha: .85),
                    borderRadius: BorderRadius.circular(context.yz.radiusXs),
                    border: Border.all(color: context.yz.line),
                  ),
                  child: Text(
                    '原图 ${_imageSize!.width.toInt()} × ${_imageSize!.height.toInt()} · ${(_displayZoom * 100).round()}%',
                    style: TextStyle(fontSize: 10, color: context.yz.fg1),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _textStage(BuildContext context) {
    final p = context.yz;
    final q = _searchCtrl.text.trim();
    final text = _text ?? '';
    final hits = q.isEmpty
        ? 0
        : text.toLowerCase().split(q.toLowerCase()).length - 1;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
          child: Row(
            children: [
              SizedBox(
                width: 260,
                height: 32,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 12, color: p.fg0),
                  decoration: yzInputDecoration(p,
                      hintText: '在内容里搜索…',
                      prefixIcon: Icon(Icons.search, size: 15, color: p.fg2),
                      contentPadding: const EdgeInsets.symmetric(vertical: 5)),
                ),
              ),
              const SizedBox(width: 10),
              if (q.isNotEmpty)
                YzBadge('命中 $hits 处',
                    variant: hits > 0 ? YzBadgeVariant.green : YzBadgeVariant.neutral),
              const Spacer(),
              YzButton('复制全文', icon: Icons.copy_outlined,
                  variant: YzButtonVariant.ghost, size: YzButtonSize.sm,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (mounted) yzToast(context, '已复制全文');
                  }),
            ],
          ),
        ),
        Divider(height: 1, color: p.line),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              color: p.bg2,
              child: SelectableText(
                text.isEmpty ? '这份文件里没有可显示的文字内容。' : text,
                style: TextStyle(fontSize: 13, color: p.fg0, height: 1.7),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tableStage(BuildContext context) {
    final p = context.yz;
    final table = _tables.isEmpty
        ? const YzPreviewTable(sheet: '', rows: [])
        : _tables[_sheetIndex.clamp(0, _tables.length - 1)];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
          child: Row(
            children: [
              ..._tables.asMap().entries.map((e) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: YzFilterChip(e.value.sheet,
                        selected: e.key == _sheetIndex,
                        onSelected: (_) => setState(() => _sheetIndex = e.key)),
                  )),
              const Spacer(),
              if (_kind == 'csv')
                YzFilterChip(_rawTableView ? '原始文本' : '表格视图',
                    selected: _rawTableView,
                    onSelected: (_) => setState(() => _rawTableView = !_rawTableView)),
              YzBadge('${table.rows.length} 行', variant: YzBadgeVariant.neutral),
            ],
          ),
        ),
        Divider(height: 1, color: p.line),
        Expanded(
          child: _rawTableView && _kind == 'csv'
              ? _textStage(context)
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: table.rows.isEmpty
                      ? Center(
                          child: Text('表格里没有内容',
                              style: TextStyle(fontSize: 12, color: p.fg2)))
                      : Container(
                          decoration: BoxDecoration(
                            color: p.bg2,
                            border: Border.all(color: p.line),
                            borderRadius: BorderRadius.circular(p.radiusSm),
                          ),
                          child: Table(
                            defaultColumnWidth: const IntrinsicColumnWidth(),
                            border: TableBorder.all(color: p.line, width: 1),
                            children: [
                              for (final row in table.rows.take(500))
                                TableRow(
                                  decoration: BoxDecoration(
                                    color: table.rows.indexOf(row) == 0
                                        ? p.bg1
                                        : null,
                                  ),
                                  children: [
                                    for (final cell in row)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 7),
                                        child: SelectableText(
                                          cell,
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: p.fg0,
                                              fontWeight: table.rows.indexOf(row) == 0
                                                  ? FontWeight.w600
                                                  : FontWeight.normal),
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                ),
        ),
      ],
    );
  }

  Widget _zipStage(BuildContext context) {
    final p = context.yz;
    final q = _zipCtrl.text.trim().toLowerCase();
    final entries = q.isEmpty
        ? _zipEntries
        : _zipEntries.where((e) => e.toLowerCase().contains(q)).toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Center(
        child: Container(
          width: 560,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: p.bg2,
            borderRadius: BorderRadius.circular(p.radiusSm),
            border: Border.all(color: p.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(_item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  YzBadge('共 ${_zipEntries.length} 项', variant: YzBadgeVariant.neutral),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 32,
                child: TextField(
                  controller: _zipCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 12, color: p.fg0),
                  decoration: yzInputDecoration(p,
                      hintText: '筛选压缩包内文件…',
                      prefixIcon: Icon(Icons.search, size: 15, color: p.fg2),
                      contentPadding: const EdgeInsets.symmetric(vertical: 5)),
                ),
              ),
              const SizedBox(height: 8),
              for (final name in entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Icon(name.endsWith('/')
                          ? Icons.folder_outlined
                          : Icons.insert_drive_file_outlined,
                          size: 16, color: p.fg1),
                      const SizedBox(width: 8),
                      Expanded(child: Text(name, maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _voiceStage(BuildContext context) {
    final p = context.yz;
    final maxMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
    return Center(
      child: Container(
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
            Text(_item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            Slider(
              value: _position.inMilliseconds.toDouble().clamp(0.0, maxMs),
              max: maxMs,
              onChanged: (v) async {
                final d = Duration(milliseconds: v.round());
                setState(() => _position = d);
                await _audio.seek(d);
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                YzIconButton(icon: _playing ? Icons.pause : Icons.play_arrow,
                    tooltip: _playing ? '暂停' : '播放',
                    size: 26, color: p.brandFunc, onPressed: _togglePlay),
                const SizedBox(width: 10),
                Text('${_fmtDur(_position)} / ${_fmtDur(_duration)}',
                    style: TextStyle(fontSize: 12, color: p.fg1)),
                const SizedBox(width: 14),
                YzButton('${_rates[_rateIndex]}×', variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm, onPressed: () async {
                  setState(() => _rateIndex = (_rateIndex + 1) % _rates.length);
                  await _audio.setPlaybackRate(_rates[_rateIndex]);
                }),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _legacyStage(BuildContext context) {
    final p = context.yz;
    final ext = _ext.toUpperCase();
    return Center(
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: p.bg2,
          borderRadius: BorderRadius.circular(p.radiusMd),
          border: Border.all(color: p.line),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_item.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text([_item.session, _item.sender, _item.time, _item.size]
                .where((s) => s.isNotEmpty).join(' · '),
                style: TextStyle(fontSize: 11, color: p.fg2)),
            const Divider(height: 24),
            if (ext.isNotEmpty) YzTag('$ext 文件'),
            const SizedBox(height: 16),
            Text('这类旧版格式需要在系统关联的程序中打开（如 WPS / Office）。点击下面按钮即可按原样查看，微信里的原件不会改动。',
                style: TextStyle(fontSize: 12, color: p.fg1, height: 1.8)),
            const SizedBox(height: 16),
            YzButton('用系统程序打开', icon: Icons.open_in_new,
                onPressed: () => _openExternal(_item.filePath)),
          ],
        ),
      ),
    );
  }

  String _fmtDur(Duration d) =>
      '${(d.inSeconds ~/ 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _openExternal(String filePath) async {
    try {
      await launchUrl(Uri.file(filePath), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) yzToast(context, '系统暂时无法打开这份文件');
    }
  }

  Future<void> _download() async {
    final src = File(_item.filePath);
    if (!src.existsSync()) return;
    final downloads = Directory(path.join(
        Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path, 'Downloads'));
    if (!await downloads.exists()) {
      if (mounted) yzToast(context, '下载目录不可用');
      return;
    }
    var name = _item.name.isEmpty ? '预览文件' : _item.name;
    var dest = File(path.join(downloads.path, name));
    var i = 1;
    while (await dest.exists()) {
      final dot = name.lastIndexOf('.');
      final base = dot > 0 ? name.substring(0, dot) : name;
      final ext = dot > 0 ? name.substring(dot) : '';
      dest = File(path.join(downloads.path, '$base($i)$ext'));
      i++;
    }
    await src.copy(dest.path);
    if (mounted) yzToast(context, '已放本机下载目录，原件保持不变');
  }
}

class _StandaloneImage extends StatefulWidget {
  const _StandaloneImage({
    required this.file,
    required this.stage,
    required this.turns,
    required this.onSize,
  });

  final File file;
  final Size stage;
  final int turns;
  final ValueChanged<Size> onSize;

  @override
  State<_StandaloneImage> createState() => _StandaloneImageState();
}

class _StandaloneImageState extends State<_StandaloneImage> {
  Size? _intrinsic;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(covariant _StandaloneImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _intrinsic = null;
      _failed = false;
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
          final size = Size(info.image.width.toDouble(), info.image.height.toDouble());
          setState(() => _intrinsic = size);
          widget.onSize(size);
          if (!completer.isCompleted) completer.complete();
        },
        onError: (_, __) {
          if (mounted) setState(() => _failed = true);
          if (!completer.isCompleted) completer.complete();
        },
      );
      stream.addListener(listener);
      await completer.future;
      if (mounted) stream.removeListener(listener);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final intrinsic = _intrinsic;
    if (_failed) {
      return SizedBox(
        width: 320,
        height: 180,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined,
                  size: 36, color: context.yz.fg2),
              const SizedBox(height: 10),
              Text('这张图片使用了微信特殊加密格式，暂时无法预览',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: context.yz.fg2)),
              const SizedBox(height: 4),
              Text('可点右下角「系统打开」交给系统程序尝试',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: context.yz.fg2)),
            ],
          ),
        ),
      );
    }
    if (intrinsic == null ||
        intrinsic.width <= 0 ||
        intrinsic.height <= 0 ||
        widget.stage.width <= 0 ||
        widget.stage.height <= 0) {
      return const SizedBox(
          width: 240, height: 180,
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final rotated = widget.turns.isOdd ? Size(intrinsic.height, intrinsic.width) : intrinsic;
    final scale = math.min(
      math.max(40.0, widget.stage.width - 24) / rotated.width,
      math.max(40.0, widget.stage.height - 24) / rotated.height,
    );
    return Transform.rotate(
      angle: widget.turns * 1.5707963,
      child: SizedBox(
        width: intrinsic.width * scale,
        height: intrinsic.height * scale,
        child: Image.file(widget.file, fit: BoxFit.fill,
            errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, size: 48)),
      ),
    );
  }
}
