// 导出记录：一个导出入口 + 一份真实导出留痕（极简版，只读不碰微信原件）
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/export_manifest.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/dialogs.dart';
import '../widgets/yz_avatar.dart';
import '../services/export_job_service.dart';
import '../../services/app_path_service.dart';

const double _rXs = 6;

class YzExportPage extends StatefulWidget {
  const YzExportPage({super.key});

  @override
  State<YzExportPage> createState() => _YzExportPageState();
}

class _YzExportPageState extends State<YzExportPage> {
  final Set<String> _selected = {};
  bool _allTime = true;
  DateTimeRange? _range;
  String _format = 'html';
  bool _withOriginals = false;
  String? _outputDir;

  List<YzExportRecord> _records = [];
  bool _loadingRecords = true;
  bool _showAllRecords = false;
  bool _exporting = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadFolder();
      _loadRecords();
    });
  }

  String get _effectiveFormat => _withOriginals ? 'zip' : _format;

  YzExportScope _scope() => YzExportScope(
        sessionIds: _selected.toList(),
        fromSec: _allTime || _range == null
            ? null
            : DateTime(_range!.start.year, _range!.start.month, _range!.start.day)
                .millisecondsSinceEpoch ~/ 1000,
        toSec: _allTime || _range == null
            ? null
            : DateTime(_range!.end.year, _range!.end.month, _range!.end.day,
                    23, 59, 59)
                .millisecondsSinceEpoch ~/ 1000,
        format: _effectiveFormat,
      );

  Future<String> _resolveOutputDir() async {
    if (_outputDir != null && _outputDir!.isNotEmpty) return _outputDir!;
    final c = context.read<YuzhanController>();
    final docs = await AppPathService.getDocumentsDirectory(
        configService: c.appState.configService);
    return p.join(docs.path, 'YuzhanTrace', 'Export');
  }

  Future<void> _loadFolder() async {
    final prefs = await SharedPreferences.getInstance();
    final picked = prefs.getString('export_folder');
    final dir = picked ?? await _resolveOutputDir();
    if (!mounted) return;
    setState(() => _outputDir = dir);
  }

  Future<void> _pickFolder() async {
    final folder = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择导出保存位置',
    );
    if (!mounted || folder == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('export_folder', folder);
    if (!mounted) return;
    setState(() => _outputDir = folder);
  }

  Future<void> _loadRecords() async {
    final c = context.read<YuzhanController>();
    if (c.profileId.isEmpty) {
      if (mounted) setState(() => _loadingRecords = false);
      return;
    }
    try {
      final rows = await c.db.getExportRecords(c.profileId);
      if (!mounted) return;
      final list = rows.map(YzExportRecord.fromRow).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      setState(() {
        _records = list;
        _loadingRecords = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingRecords = false);
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: _range ?? DateTimeRange(
        start: now.subtract(const Duration(days: 7)),
        end: now,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _range = picked;
        _allTime = false;
      });
    }
  }

  Future<void> _pickSessions() async {
    final picked = await yzShowDialog<Set<String>>(
      context: context,
      builder: (ctx) => _YzSessionPickerDialog(initial: _selected),
    );
    if (picked == null || !mounted) return;
    setState(() => _selected
      ..clear()
      ..addAll(picked));
  }

  Future<void> _startExport() async {
    if (_exporting || _checking) return;
    final c = context.read<YuzhanController>();
    final scope = _scope();
    setState(() => _checking = true);
    YzExportPreview preview;
    try {
      preview = await c.exportJobs.preview(scope);
    } catch (_) {
      if (mounted) yzToast(context, '没能算好范围，稍后再试');
      return;
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    if (preview.isEmpty) {
      yzToast(context, '这个范围里还没有内容，换个条件试试');
      return;
    }
    final dir = await _resolveOutputDir();
    if (!mounted) return;
    final ok = await yzShowDialog<bool>(
      context: context,
      builder: (ctx) {
        final p = ctx.yz;
        return AlertDialog(
          backgroundColor: p.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(p.radiusMd)),
          title: const Text('确认导出',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          content: Text(
            '${preview.humanText()}\n'
            '保存到：$dir',
            style: TextStyle(fontSize: 12, color: p.fg1, height: 1.7),
          ),
          actions: [
            YzButton('再想想',
                variant: YzButtonVariant.ghost,
                onPressed: () => Navigator.pop(ctx, false)),
            YzButton('开始导出',
                onPressed: () => Navigator.pop(ctx, true)),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    setState(() => _exporting = true);
    final progress = ValueNotifier<String>('正在整理内容…');
    await yzShowDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ValueListenableBuilder<String>(
        valueListenable: progress,
        builder: (ctx, stage, _) => AlertDialog(
          backgroundColor: ctx.yz.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(ctx.yz.radiusMd)),
          content: SizedBox(
            width: 260,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 42,
                  height: 42,
                  child: CircularProgressIndicator(
                      strokeWidth: 3, color: ctx.yz.brandSafe),
                ),
                const SizedBox(height: 14),
                const Text('正在导出',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(stage,
                    style: TextStyle(fontSize: 12, color: ctx.yz.fg2)),
              ],
            ),
          ),
        ),
      ),
    );
    try {
      await c.exportJobs.run(
        scope: scope,
        outputDir: dir,
        preview: preview,
        onProgress: (done, total, stage) => progress.value = stage,
      );
      await _loadRecords();
      if (mounted) yzToast(context, '已导出，可在下方「导出记录」里打开');
    } catch (_) {
      if (mounted) yzToast(context, '这次没导出成，稍后再试');
    } finally {
      progress.dispose();
      if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (mounted) setState(() => _exporting = false);
    }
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

  static String _fmtDate(DateTime? d) => d == null
      ? '全部'
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _fmtDay(int sec) {
    final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    return Container(
      color: p.bg1,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 36),
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('导出记录',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: p.fg0)),
                  const SizedBox(height: 3),
                  Text('把聊天整理成文件，留在本机',
                      style: TextStyle(fontSize: 12, color: p.fg1)),
                ],
              ),
              const Spacer(),
              YzIconButton(
                icon: Icons.refresh,
                tooltip: '刷新',
                onPressed: _loadRecords,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _exportCard(p, c),
          const SizedBox(height: 14),
          _recordsCard(p),
        ],
      ),
    );
  }

  Widget _exportCard(YuzhanPalette p, YuzhanController c) {
    final rangeLabel = _allTime || _range == null
        ? '全部时间'
        : '${_fmtDate(_range!.start)} 至 ${_fmtDate(_range!.end)}';
    final sessionLabel =
        _selected.isEmpty ? '全部会话' : '已选 ${_selected.length} 个会话';
    return YzCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('导出聊天',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, color: p.fg0)),
          const SizedBox(height: 14),
          // 范围：一行选会话 + 选时间
          Row(
            children: [
              _outlineChip(p, Icons.chat_bubble_outline, sessionLabel,
                  _selected.isNotEmpty, _pickSessions),
              const SizedBox(width: 8),
              _outlineChip(
                  p,
                  Icons.calendar_today_outlined,
                  rangeLabel,
                  !_allTime,
                  _allTime
                      ? _pickRange
                      : () => setState(() => _allTime = true)),
            ],
          ),
          const SizedBox(height: 14),
          // 格式
          Row(
            children: [
              SizedBox(
                width: 44,
                child: Text('格式',
                    style: TextStyle(fontSize: 12, color: p.fg1)),
              ),
              for (final f in const [
                ('html', '网页'),
                ('csv', '表格'),
                ('json', '数据'),
              ]) ...[
                YzFilterChip(f.$2,
                    selected: !_withOriginals && _format == f.$1,
                    enabled: !_withOriginals,
                    onSelected: (_) => setState(() => _format = f.$1)),
                const SizedBox(width: 4),
              ],
              const Spacer(),
              const Text('连同原件打包',
                  style: TextStyle(fontSize: 12)),
              Switch(
                value: _withOriginals,
                activeColor: p.brandSafe,
                onChanged: (v) => setState(() => _withOriginals = v),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 保存位置
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: p.bg1,
              borderRadius: BorderRadius.circular(_rXs),
            ),
            child: Row(
              children: [
                Icon(Icons.folder_outlined, size: 14, color: p.fg2),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '保存到：${_outputDir ?? '正在读取…'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.fg1),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: _pickFolder,
                  borderRadius: BorderRadius.circular(_rXs),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text('更改',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: p.brandFunc)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 体量自动显示（即时估算，不扫描全库）
          Text(_estimateText(c),
              style: TextStyle(fontSize: 11, color: p.fg2)),
          const SizedBox(height: 8),
          YzButton(
            _exporting
                ? '正在导出…'
                : (_checking ? '正在核对范围…' : '开始导出'),
            icon: Icons.ios_share_outlined,
            fullWidth: true,
            onPressed: _exporting || _checking ? null : _startExport,
          ),
        ],
      ),
    );
  }

  /// 即时估算：按当前可见会话与资料库数据算体量，不阻塞页面
  String _estimateText(YuzhanController c) {
    final all = c.sessions;
    final ids = _selected.isEmpty
        ? all.take(ExportJobService.maxSessions).map((s) => s.username).toList()
        : _selected.take(ExportJobService.maxSessions).toList();
    final idSet = ids.toSet();
    final chosen = all.where((s) => idSet.contains(s.username)).toList();
    final msgCount = chosen.fold<int>(
      0,
      (sum, s) =>
          sum +
          s.lastMsgLocalId.clamp(0, ExportJobService.maxMessagesPerSession)
              .toInt(),
    );
    final fromSec = _allTime || _range == null
        ? null
        : DateTime(_range!.start.year, _range!.start.month, _range!.start.day)
            .millisecondsSinceEpoch ~/ 1000;
    final toSec = _allTime || _range == null
        ? null
        : DateTime(_range!.end.year, _range!.end.month, _range!.end.day, 23, 59, 59)
            .millisecondsSinceEpoch ~/ 1000;
    var assetBytes = 0;
    for (final it in c.libraryItems) {
      if (idSet.isNotEmpty && !idSet.contains(it.sessionId)) continue;
      final sec = _parseTimeSec(it.time);
      if (fromSec != null && sec < fromSec) continue;
      if (toSec != null && sec > toSec) continue;
      assetBytes += _parseSizeBytes(it.size);
    }
    final raw = msgCount * 320 +
        (_withOriginals
            ? (assetBytes * 0.85).round()
            : (_effectiveFormat == 'csv' ? assetBytes ~/ 10 : assetBytes));
    String sizeLabel;
    if (raw < 1024 * 1024) {
      sizeLabel = '${(raw / 1024).toStringAsFixed(0)} KB';
    } else {
      sizeLabel = '${(raw / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    var text = '共 ${ids.length} 个会话 · 约 $msgCount 条消息 · 约 $sizeLabel';
    if (_selected.isEmpty && all.length > ExportJobService.maxSessions) {
      text += '（一次最多整理 ${ExportJobService.maxSessions} 个，可按会话选）';
    }
    return text;
  }

  static int _parseTimeSec(String raw) {
    final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
    if (m == null) return int.tryParse(raw.trim()) ?? 0;
    return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!),
            int.parse(m.group(3)!))
        .millisecondsSinceEpoch ~/ 1000;
  }

  static int _parseSizeBytes(String raw) {
    final m = RegExp(r'([\d.]+)\s*(B|KB|MB|GB)?', caseSensitive: false)
        .firstMatch(raw.trim());
    if (m == null) return 0;
    final v = double.tryParse(m.group(1) ?? '') ?? 0;
    final factor = switch ((m.group(2) ?? 'B').toUpperCase()) {
      'KB' => 1024,
      'MB' => 1024 * 1024,
      'GB' => 1024 * 1024 * 1024,
      _ => 1,
    };
    return (v * factor).round();
  }

  Widget _outlineChip(
      YuzhanPalette p, IconData icon, String label, bool active, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(_rXs),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(_rXs),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: active ? p.brand10 : p.bg1,
            borderRadius: BorderRadius.circular(_rXs),
            border:
                Border.all(color: active ? p.brandSafe.withValues(alpha: 0.35) : p.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: active ? p.brandFunc : p.fg1),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w500 : FontWeight.normal,
                      color: active ? p.brandFunc : p.fg0)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recordsCard(YuzhanPalette p) {
    final visible = _showAllRecords
        ? _records
        : _records.take(10).toList();
    return YzCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('导出记录',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600, color: p.fg0)),
              const SizedBox(width: 8),
              YzBadge('共 ${_records.length} 个',
                  variant: YzBadgeVariant.outline),
            ],
          ),
          const SizedBox(height: 10),
          if (_loadingRecords)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text('正在读取…', style: TextStyle(fontSize: 12)),
            )
          else if (_records.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('还没有导出过文件，用上面的「开始导出」试试',
                  style: TextStyle(fontSize: 12, color: p.fg2)),
            )
          else ...[
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) Divider(height: 1, color: p.line),
              _recordRow(p, visible[i]),
            ],
            if (_records.length > 10) ...[
              Divider(height: 1, color: p.line),
              Align(
                alignment: Alignment.center,
                child: InkWell(
                  onTap: () =>
                      setState(() => _showAllRecords = !_showAllRecords),
                  borderRadius: BorderRadius.circular(_rXs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                    child: Text(
                      _showAllRecords
                          ? '收起'
                          : '查看全部（${_records.length} 个）',
                      style: TextStyle(fontSize: 12, color: p.brandFunc),
                    ),
                  ),
                ),
              ),
            ],
          ],
          Divider(height: 1, color: p.line),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => context.read<YuzhanController>()
                .setModule(YzModule.library),
            borderRadius: BorderRadius.circular(_rXs),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.photo_library_outlined, size: 14, color: p.fg2),
                  const SizedBox(width: 6),
                  Text('已存好的原件在「资料库」里看',
                      style: TextStyle(fontSize: 11, color: p.fg2)),
                  const Spacer(),
                  Icon(Icons.chevron_right, size: 14, color: p.fg2),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _recordRow(YuzhanPalette p, YzExportRecord rec) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: p.brand10,
              borderRadius: BorderRadius.circular(_rXs),
            ),
            alignment: Alignment.center,
            child: Icon(_formatIcon(rec.format), size: 16, color: p.brandFunc),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rec.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: p.fg0)),
                const SizedBox(height: 2),
                Text('${rec.sizeLabel} · ${_fmtDay(rec.createdAt)}',
                    style: TextStyle(fontSize: 11, color: p.fg2)),
              ],
            ),
          ),
          YzButton('所在位置',
              variant: YzButtonVariant.ghost,
              size: YzButtonSize.sm,
              onPressed: () => _openFolder(rec.filePath)),
          const SizedBox(width: 4),
          YzButton('打开',
              variant: YzButtonVariant.outline,
              size: YzButtonSize.sm,
              onPressed: () => _openFile(rec.filePath)),
        ],
      ),
    );
  }

  static IconData _formatIcon(String format) => switch (format) {
        'html' => Icons.language_outlined,
        'csv' => Icons.table_chart_outlined,
        'zip' => Icons.folder_zip_outlined,
        _ => Icons.data_object_outlined,
      };
}

/// 带头像与搜索的会话选择弹窗（支持全选/清空）
class _YzSessionPickerDialog extends StatefulWidget {
  const _YzSessionPickerDialog({required this.initial});

  final Set<String> initial;

  @override
  State<_YzSessionPickerDialog> createState() =>
      _YzSessionPickerDialogState();
}

class _YzSessionPickerDialogState extends State<_YzSessionPickerDialog> {
  late final Set<String> _selected = Set<String>.from(widget.initial);
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final all = c.sessions;
    final filtered = _query.isEmpty
        ? all
        : all
            .where((s) => c
                .contactDisplayName(s.username)
                .toLowerCase()
                .contains(_query))
            .toList();

    return Dialog(
      backgroundColor: p.bg2,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radiusMd)),
      child: SizedBox(
        width: 420,
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('选择会话',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.fg0)),
                  const Spacer(),
                  YzButton('清空',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => setState(() => _selected.clear())),
                  YzButton('全选',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => setState(() => _selected
                        ..clear()
                        ..addAll(all.map((s) => s.username)))),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                decoration: yzInputDecoration(p, hintText: '搜索会话名称'),
                style: TextStyle(fontSize: 12, color: p.fg0),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: p.bg1,
                    borderRadius: BorderRadius.circular(_rXs),
                    border: Border.all(color: p.line),
                  ),
                  child: filtered.isEmpty
                      ? Center(
                          child: Text('没有符合条件的会话',
                              style: TextStyle(fontSize: 12, color: p.fg2)))
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: p.line),
                          itemBuilder: (_, i) {
                            final s = filtered[i];
                            final id = s.username;
                            final name = c.contactDisplayName(id);
                            final checked = _selected.contains(id);
                            return InkWell(
                              onTap: () => setState(() {
                                if (checked) {
                                  _selected.remove(id);
                                } else {
                                  _selected.add(id);
                                }
                              }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                child: Row(
                                  children: [
                                    YzAvatar(
                                      bytes: c.avatarBytesFor(id),
                                      imageUrl: c.avatarUrlFor(id),
                                      name: name,
                                      size: 28,
                                      radius: 5,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 12, color: p.fg0)),
                                    ),
                                    Checkbox(
                                      value: checked,
                                      visualDensity: VisualDensity.compact,
                                      activeColor: p.brandSafe,
                                      onChanged: (_) => setState(() {
                                        if (checked) {
                                          _selected.remove(id);
                                        } else {
                                          _selected.add(id);
                                        }
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(_selected.isEmpty
                      ? '不选＝全部会话'
                      : '已选 ${_selected.length} 个会话',
                      style: TextStyle(fontSize: 11, color: p.fg2)),
                  const Spacer(),
                  YzButton('取消',
                      variant: YzButtonVariant.ghost,
                      onPressed: () => Navigator.pop(context)),
                  const SizedBox(width: 8),
                  YzButton('确定',
                      onPressed: () => Navigator.pop(context, _selected)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
