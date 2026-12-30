// M4 · F-31：导出记录「按任务打包」范围选择、体量预览与留痕回查
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/export_manifest.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../../services/app_path_service.dart';
import '../theme/dialogs.dart';

class YzExportBundleSection extends StatefulWidget {
  const YzExportBundleSection({super.key, this.onDone});

  final VoidCallback? onDone;

  @override
  State<YzExportBundleSection> createState() => _YzExportBundleSectionState();
}

class _YzExportBundleSectionState extends State<YzExportBundleSection> {
  final Set<String> _sessions = {};
  DateTimeRange? _range;
  bool _allTime = true;
  final TextEditingController _tagCtrl = TextEditingController();
  bool _savedOnly = false;
  String _format = 'json';
  String? _outputDir;
  YzExportPreview? _preview;
  bool _busy = false;
  bool _previewing = false;
  List<YzExportRecord> _records = [];
  bool _loadingRecords = true;
  String? _detailId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadFolder();
      _loadRecords();
    });
  }

  @override
  void dispose() {
    _tagCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFolder() async {
    final c = context.read<YuzhanController>();
    final prefs = await SharedPreferences.getInstance();
    final picked = prefs.getString('export_folder');
    final dir = picked ?? await _defaultDir(c);
    if (!mounted) return;
    setState(() => _outputDir = dir);
  }

  Future<String> _defaultDir(YuzhanController c) async {
    final docs = await AppPathService.getDocumentsDirectory(
        configService: c.appState.configService);
    return p.join(docs.path, 'YuzhanTrace', 'Export');
  }

  Future<void> _pickFolder() async {
    final folder = await FilePicker.platform.getDirectoryPath(
        dialogTitle: '选择导出保存位置');
    if (!mounted || folder == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('export_folder', folder);
    if (!mounted) return;
    setState(() {
      _outputDir = folder;
      _preview = null;
    });
  }

  Future<void> _loadRecords() async {
    final c = context.read<YuzhanController>();
    if (c.profileId.isEmpty) {
      if (mounted) setState(() => _loadingRecords = false);
      return;
    }
    final rows = await c.db.getExportRecords(c.profileId);
    if (!mounted) return;
    setState(() {
      _records = rows.map(YzExportRecord.fromRow).toList();
      _loadingRecords = false;
    });
  }

  YzExportScope _scope() {
    final tags = _tagCtrl.text
        .split(RegExp(r'[\s,，]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return YzExportScope(
      sessionIds: _sessions.toList(),
      fromSec: _allTime || _range == null
          ? null
          : DateTime(_range!.start.year, _range!.start.month, _range!.start.day)
              .millisecondsSinceEpoch ~/ 1000,
      toSec: _allTime || _range == null
          ? null
          : DateTime(_range!.end.year, _range!.end.month, _range!.end.day,
                  23, 59, 59)
              .millisecondsSinceEpoch ~/ 1000,
      tags: tags,
      savedOnly: _savedOnly,
      format: _format,
    );
  }

  Future<void> _runPreview() async {
    if (_busy || _previewing) return;
    setState(() => _previewing = true);
    try {
      final c = context.read<YuzhanController>();
      final preview = await c.exportJobs.preview(_scope());
      if (!mounted) return;
      setState(() => _preview = preview);
      if (preview.isEmpty && mounted) {
        yzToast(context, '这个范围里还没有内容，换个条件试试');
      }
    } catch (_) {
      if (mounted) yzToast(context, '没能算好范围，稍后再试');
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  Future<void> _runExport() async {
    if (_busy) return;
    final c = context.read<YuzhanController>();
    final scope = _scope();
    final preview = _preview ?? await c.exportJobs.preview(scope);
    if (!mounted) return;
    setState(() => _preview = preview);
    if (preview.isEmpty) {
      yzToast(context, '这个范围里还没有内容，换个条件试试');
      return;
    }
    final dir = _outputDir ?? await _defaultDir(c);
    final ok = await yzShowDialog<bool>(
      context: context,
      builder: (ctx) {
        final p = ctx.yz;
        return AlertDialog(
          backgroundColor: p.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(p.radiusMd)),
          title: const Text('确认打包',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          content: Text(
            '${preview.humanText()}\n'
            '格式：${scope.formatLabel}\n'
            '保存位置：$dir',
            style: TextStyle(fontSize: 12, color: p.fg1, height: 1.6),
          ),
          actions: [
            YzButton('再想想',
                variant: YzButtonVariant.ghost,
                onPressed: () => Navigator.pop(ctx, false)),
            YzButton('开始打包',
                onPressed: () => Navigator.pop(ctx, true)),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    final progress = ValueNotifier<_ExportProgress>(_ExportProgress(0, 1, '正在整理…'));
    yzShowDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ValueListenableBuilder<_ExportProgress>(
        valueListenable: progress,
        builder: (ctx, v, _) => AlertDialog(
          backgroundColor: ctx.yz.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(ctx.yz.radiusMd)),
          title: const Text('正在打包',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          content: SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(v.stage, style: TextStyle(fontSize: 12, color: ctx.yz.fg1)),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: v.total <= 0 ? null : v.done / v.total,
                  minHeight: 4,
                  color: ctx.yz.brandSafe,
                  backgroundColor: ctx.yz.bg3,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    try {
      final record = await c.exportJobs.run(
        scope: scope,
        outputDir: dir,
        preview: preview,
        onProgress: (d, t, stage) => progress.value = _ExportProgress(d, t, stage),
      );
      if (mounted) {
        yzToast(
          context,
          record.readonlyEqual
              ? '已打包好，原件没有变动'
              : '已打包好，但核对时发现原件有变动，请查看技术详情',
        );
      }
      await _loadRecords();
      widget.onDone?.call();
    } catch (_) {
      if (mounted) yzToast(context, '这次没打包成，可以换个范围再试');
    } finally {
      if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      progress.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(p, [
          Row(
            children: [
              Text('按任务打包',
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: p.fg0)),
              const Spacer(),
              YzButton('换个保存位置',
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: _busy ? null : _pickFolder),
            ],
          ),
          const SizedBox(height: 8),
          Text('选好要整理的内容，先看一眼体量，再打包成文件；原件只读，不会改动。',
              style: TextStyle(fontSize: 11, color: p.fg2, height: 1.6)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _outlined(p, '全部会话', _sessions.isEmpty, () {
                setState(() {
                  _sessions.clear();
                  _preview = null;
                });
              }),
              for (final s in c.sessions.take(12))
                _outlined(p, c.contactDisplayName(s.username),
                    _sessions.contains(s.username), () {
                  setState(() {
                    if (!_sessions.remove(s.username)) {
                      _sessions.add(s.username);
                    }
                    _preview = null;
                  });
                }),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _outlined(p, _allTime ? '全部时间' : '选个时间段', _allTime, () async {
                if (_allTime) {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                    initialDateRange: _range ??
                        DateTimeRange(
                          start: DateTime.now().subtract(const Duration(days: 7)),
                          end: DateTime.now(),
                        ),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _range = picked;
                      _allTime = false;
                      _preview = null;
                    });
                  }
                } else {
                  setState(() {
                    _allTime = true;
                    _preview = null;
                  });
                }
              }),
              _outlined(p, '只看已存好', _savedOnly, () {
                setState(() {
                  _savedOnly = !_savedOnly;
                  _preview = null;
                });
              }),
              SizedBox(
                width: 160,
                child: TextField(
                  controller: _tagCtrl,
                  onChanged: (_) => setState(() => _preview = null),
                  decoration: yzInputDecoration(p,
                      hintText: '按标签筛（空格分隔）',
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                  style: TextStyle(fontSize: 11, color: p.fg0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text('打包成', style: TextStyle(fontSize: 12, color: p.fg1)),
              const SizedBox(width: 8),
              for (final f in yzExportFormats)
                _outlined(p, YzExportScope(format: f).formatLabel, _format == f,
                    () {
                  setState(() {
                    _format = f;
                    _preview = null;
                  });
                }),
            ],
          ),
          const SizedBox(height: 12),
          YzCard(
            color: p.bg3,
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _preview == null
                        ? '先看看这次会打包多少内容'
                        : (_preview!.isEmpty
                            ? '这个范围内没有可打包的内容'
                            : _preview!.humanText()),
                    style: TextStyle(fontSize: 11, color: p.fg1, height: 1.5),
                  ),
                ),
                const SizedBox(width: 8),
                YzButton(_previewing ? '正在算…' : '看看体量',
                    variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm,
                    onPressed: _busy || _previewing ? null : _runPreview),
                const SizedBox(width: 6),
                YzButton(_busy ? '正在打包…' : '开始打包',
                    size: YzButtonSize.sm,
                    onPressed: _busy ? null : _runExport),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 14),
        _card(p, [
          Row(
            children: [
              Text('导出留痕',
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: p.fg0)),
              const Spacer(),
              YzButton('刷新',
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: _loadRecords),
            ],
          ),
          const SizedBox(height: 6),
          Text('每一次打包都会记在这里，方便以后回查；留痕只存在这台电脑上。',
              style: TextStyle(fontSize: 11, color: p.fg2, height: 1.6)),
          const SizedBox(height: 8),
          if (_loadingRecords)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                  child: Text('正在读取…',
                      style: TextStyle(fontSize: 11, color: p.fg2))),
            )
          else if (_records.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                  child: Text('还没有导出记录',
                      style: TextStyle(fontSize: 11, color: p.fg2))),
            )
          else
            for (final rec in _records) ...[
              _recordRow(p, rec),
              Divider(height: 1, color: p.line),
            ],
        ]),
      ],
    );
  }

  Widget _recordRow(YuzhanPalette p, YzExportRecord rec) {
    final expanded = _detailId == rec.id;
    final dt = DateTime.fromMillisecondsSinceEpoch(rec.createdAt * 1000);
    final day =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(rec.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600, color: p.fg0)),
              ),
              Text(day, style: TextStyle(fontSize: 10, color: p.fg2)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${rec.messageCount} 条消息 · ${rec.sizeLabel} · ${rec.readonlyEqual ? '原件核对一致' : '原件有变动，建议查看技术详情'}',
            style: TextStyle(fontSize: 11, color: p.fg2),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              YzButton('打开',
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: () => _openFile(rec.filePath)),
              YzButton('打开所在位置',
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: () => _openFolder(rec.filePath)),
              YzButton(expanded ? '收起技术详情' : '查看技术详情',
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: () =>
                      setState(() => _detailId = expanded ? null : rec.id)),
            ],
          ),
          if (expanded)
            SelectableText(
              '文件：${rec.filePath}\n'
              '格式：${rec.format} · 原件数：${rec.assetCount}\n'
              'SHA-256：${rec.sha256}',
              style: TextStyle(fontSize: 10, color: p.fg2, height: 1.6),
            ),
        ],
      ),
    );
  }

  Future<void> _openFile(String path) async {
    try {
      final ok = await launchUrl(Uri.file(path),
          mode: LaunchMode.externalApplication);
      if (!ok && mounted) yzToast(context, '没能打开这个文件');
    } catch (_) {
      if (mounted) yzToast(context, '没能打开这个文件');
    }
  }

  Future<void> _openFolder(String path) async {
    try {
      final parent = p.dirname(path);
      if (Platform.isWindows) {
        await Process.start('explorer', [parent],
            mode: ProcessStartMode.detached);
      } else {
        await launchUrl(Uri.directory(parent),
            mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      if (mounted) yzToast(context, '没能打开所在位置');
    }
  }

  Widget _card(YuzhanPalette p, List<Widget> children) => YzCard(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );

  Widget _outlined(YuzhanPalette p, String label, bool active,
      VoidCallback onTap) {
    return YzFilterChip(label,
        selected: active, onSelected: (_) => onTap());
  }
}

class _ExportProgress {
  const _ExportProgress(this.done, this.total, this.stage);
  final int done;
  final int total;
  final String stage;
}
