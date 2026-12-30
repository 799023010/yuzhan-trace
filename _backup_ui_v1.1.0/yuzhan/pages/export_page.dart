// 导出记录：已存好的文件清单 + 原有聊天导出能力，套语栈视觉与「说人话」文案
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import 'export_m4_sections.dart';
import '../../services/app_path_service.dart';
import '../../services/chat_export_service.dart';
import '../../services/database_service.dart';
import '../../models/chat_session.dart';
import '../../models/message.dart';

const double _rXs = 6;

/// 兼容 state.dart 尚未加入 globalQuery 的阶段；加入后自动生效
String _globalQueryOf(YuzhanController c) {
  try {
    return ((c as dynamic).globalQuery as String? ?? '').trim().toLowerCase();
  } catch (_) {
    return '';
  }
}

class YzExportPage extends StatefulWidget {
  const YzExportPage({super.key});

  @override
  State<YzExportPage> createState() => _YzExportPageState();
}

class _YzExportPageState extends State<YzExportPage> {
  final Set<String> _selected = {};
  String _format = 'json';
  DateTimeRange? _range;
  bool _useAllTime = false;
  bool _exportFolderPicked = false;
  String? _exportFolder;
  bool _exportMedia = false;
  bool _exportImages = true;
  bool _exportVoices = true;
  bool _exportEmojis = true;
  bool _exportAvatars = true;
  Map<String, String> _saved = {};
  bool _loadingSaved = true;

  @override
  void initState() {
    super.initState();
    _loadSaved();
    _loadFolder();
  }

  Future<void> _loadSaved() async {
    final c = context.read<YuzhanController>();
    try {
      final files = await c.db.getSavedFiles(c.profileId);
      if (!mounted) return;
      setState(() {
        _saved = files;
        _loadingSaved = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingSaved = false);
    }
  }

  Future<void> _loadFolder() async {
    final prefs = await SharedPreferences.getInstance();
    final folder = prefs.getString('export_folder');
    if (!mounted || folder == null) return;
    setState(() {
      _exportFolder = folder;
      _exportFolderPicked = true;
    });
  }

  Future<String> _absolutePath(String rel) async {
    if (p.isAbsolute(rel)) return rel;
    final docs = await AppPathService.getDocumentsDirectory(
        configService: context.read<YuzhanController>().appState.configService);
    return p.join(docs.path, rel);
  }

  Future<void> _openFile(String rel) async {
    try {
      final abs = await _absolutePath(rel);
      final ok = await launchUrl(Uri.file(abs),
          mode: LaunchMode.externalApplication);
      if (!ok && mounted) yzToast(context, '没能打开这个文件，请稍后再试');
    } catch (_) {
      if (mounted) yzToast(context, '没能打开这个文件，请稍后再试');
    }
  }

  Future<void> _showInFolder(String rel) async {
    try {
      final parent = p.dirname(await _absolutePath(rel));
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

  Future<void> _pickFolder() async {
    final folder = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择保存位置',
    );
    if (!mounted || folder == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('export_folder', folder);
    if (!mounted) return;
    setState(() {
      _exportFolder = folder;
      _exportFolderPicked = true;
    });
    yzToast(context, '已选好保存位置');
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
    if (picked != null && mounted) setState(() => _range = picked);
  }

  Future<void> _startExport(YuzhanController c) async {
    if (_selected.isEmpty) {
      yzToast(context, '先选几个会话吧');
      return;
    }
    if (!_exportFolderPicked || _exportFolder == null) {
      yzToast(context, '先选好保存位置');
      return;
    }
    final rangeText = _useAllTime
        ? '全部时间'
        : '${_fmtDate(_range?.start)} 至 ${_fmtDate(_range?.end)}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) {
        final p = context.yz;
        return AlertDialog(
          backgroundColor: p.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(p.radiusMd)),
          title: const Text('确认导出',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          content: Text(
            '要把选中的 ${_selected.length} 个会话整理成文件吗？\n'
            '时间：$rangeText\n'
            '格式：${_formatLabel(_format)}\n'
            '保存位置：$_exportFolder\n\n'
            '内容比较多时，需要等一会儿。',
            style: TextStyle(fontSize: 12, color: p.fg1, height: 1.6),
          ),
          actions: [
            YzButton('再想想',
                variant: YzButtonVariant.ghost,
                onPressed: () => Navigator.pop(context, false)),
            YzButton('开始导出',
                onPressed: () => Navigator.pop(context, true)),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _YzExportProgressDialog(
        sessions: _selected.toList(),
        format: _format,
        folder: _exportFolder!,
        range: _range,
        useAllTime: _useAllTime,
        exportMedia: _exportMedia,
        exportImages: _exportImages,
        exportVoices: _exportVoices,
        exportEmojis: _exportEmojis,
        exportAvatars: _exportAvatars,
        onDone: _loadSaved,
      ),
    );
  }

  static String _formatLabel(String f) => switch (f) {
        'json' => 'JSON 文件',
        'html' => '网页文件',
        'xlsx' => 'Excel 表格',
        'sql' => 'SQL 文件',
        _ => f.toUpperCase(),
      };

  static String _fmtDate(DateTime? d) => d == null
      ? '全部'
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final query = _globalQueryOf(c);
    final sessions = c.sessions.where((s) {
      if (query.isEmpty) return true;
      return c.contactDisplayName(s.username).toLowerCase().contains(query);
    }).toList();

    return Container(
      color: p.bg1,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
        children: [
          _header(context, p),
          const SizedBox(height: 14),
          YzExportBundleSection(onDone: _loadSaved),
          const SizedBox(height: 14),
          _savedCard(context, p),
          const SizedBox(height: 14),
          _exportCard(context, p, c, sessions, query),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, YuzhanPalette p) {
    return Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('导出记录',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text('把聊天整理成文件，留在本机',
                style: TextStyle(fontSize: 12, color: p.fg1)),
          ],
        ),
        const Spacer(),
        YzButton('选择保存位置',
            icon: Icons.folder_open_outlined,
            variant: YzButtonVariant.outline,
            onPressed: _pickFolder),
        const SizedBox(width: 8),
        YzIconButton(
          icon: Icons.refresh,
          tooltip: '刷新',
          onPressed: _loadSaved,
        ),
      ],
    );
  }

  Widget _card(YuzhanPalette p, Widget child) {
    return YzCard(padding: const EdgeInsets.all(16), child: child);
  }

  Widget _savedCard(BuildContext context, YuzhanPalette p) {
    final items = _saved.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('已导出的文件',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            YzBadge('共 ${items.length} 个', variant: YzBadgeVariant.outline),
          ],
        ),
        const SizedBox(height: 10),
        if (_loadingSaved)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: p.brandSafe),
              ),
            ),
          )
        else if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: Text('还没有存好的文件，可以在下方导出聊天，或在资料库里点「存好」',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: p.fg2)),
            ),
          )
        else
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.line),
            _savedRow(context, p, items[i].value),
          ],
      ],
    ));
  }

  Widget _savedRow(BuildContext context, YuzhanPalette p, String rel) {
    final name = path.basename(rel);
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
            child: Icon(Icons.insert_drive_file_outlined,
                size: 17, color: p.brandFunc),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text('已存好', style: TextStyle(fontSize: 11, color: p.fg2)),
              ],
            ),
          ),
          YzButton('所在位置',
              variant: YzButtonVariant.ghost,
              size: YzButtonSize.sm,
              onPressed: () => _showInFolder(rel)),
          const SizedBox(width: 6),
          YzButton('打开',
              variant: YzButtonVariant.outline,
              size: YzButtonSize.sm,
              onPressed: () => _openFile(rel)),
        ],
      ),
    );
  }

  Widget _exportCard(
      BuildContext context,
      YuzhanPalette p,
      YuzhanController c,
      List<ChatSession> sessions,
      String query) {
    return _card(p, Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('导出聊天记录',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const Spacer(),
            YzBadge('已选 ${_selected.length} 个会话',
                variant: YzBadgeVariant.outline),
            const SizedBox(width: 8),
            YzButton(
                _selected.length == sessions.length && sessions.isNotEmpty
                    ? '清空选择'
                    : '全选',
                variant: YzButtonVariant.ghost,
                size: YzButtonSize.sm,
                onPressed: () => setState(() {
                  if (_selected.length == sessions.length) {
                    _selected.clear();
                  } else {
                    _selected
                      ..clear()
                      ..addAll(sessions.map((s) => s.username));
                  }
                })),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 210,
          decoration: BoxDecoration(
            color: p.bg1,
            borderRadius: BorderRadius.circular(_rXs),
            border: Border.all(color: p.line),
          ),
          child: sessions.isEmpty
              ? Center(
                  child: Text(
                      query.isEmpty ? '还没有会话' : '没有符合条件的会话',
                      style: TextStyle(fontSize: 12, color: p.fg2)))
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: sessions.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
                  itemBuilder: (_, i) {
                    final s = sessions[i];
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
                      borderRadius: BorderRadius.circular(_rXs),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: p.brand10,
                                borderRadius:
                                    BorderRadius.circular(_rXs),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                name.isEmpty ? '聊' : name.substring(0, 1),
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.brandFunc),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: checked
                                          ? FontWeight.w600
                                          : FontWeight.normal)),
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
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in ['json', 'html', 'xlsx', 'sql'])
              YzFilterChip(_formatLabel(f),
                  selected: _format == f,
                  onSelected: (_) => setState(() => _format = f)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Text('全部时间', style: TextStyle(fontSize: 12)),
            Switch(
              value: _useAllTime,
              activeColor: p.brandSafe,
              onChanged: (v) => setState(() => _useAllTime = v),
            ),
            const SizedBox(width: 10),
            if (!_useAllTime)
              InkWell(
                onTap: _pickRange,
                borderRadius: BorderRadius.circular(_rXs),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: p.bg1,
                    borderRadius: BorderRadius.circular(_rXs),
                    border: Border.all(color: p.line),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.calendar_today_outlined,
                          size: 14, color: p.fg1),
                      const SizedBox(width: 6),
                      Text(
                        '${_fmtDate(_range?.start)} 至 ${_fmtDate(_range?.end)}',
                        style: TextStyle(fontSize: 12, color: p.fg1),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final opt in [
              ('图片', _exportImages, (bool v) => _exportImages = v),
              ('语音', _exportVoices, (bool v) => _exportVoices = v),
              ('表情', _exportEmojis, (bool v) => _exportEmojis = v),
            ])
              YzFilterChip(opt.$1,
                  selected: opt.$2,
                  enabled: _exportMedia,
                  onSelected: (v) => setState(() => opt.$3(v))),
          ],
        ),
        Row(
          children: [
            const Text('带上图片、语音和表情', style: TextStyle(fontSize: 12)),
            Switch(
              value: _exportMedia,
              activeColor: p.brandSafe,
              onChanged: (v) => setState(() => _exportMedia = v),
            ),
            const SizedBox(width: 10),
            const Text('带上头像', style: TextStyle(fontSize: 12)),
            Switch(
              value: _exportAvatars,
              activeColor: p.brandSafe,
              onChanged: (v) => setState(() => _exportAvatars = v),
            ),
          ],
        ),
        const SizedBox(height: 8),
        YzButton('开始导出',
            icon: Icons.ios_share_outlined,
            fullWidth: true,
            onPressed: () => _startExport(c)),
      ],
    ));
  }
}

enum _YzExportStatus { working, done, failed }

class _YzExportProgressDialog extends StatefulWidget {
  final List<String> sessions;
  final String format;
  final String folder;
  final DateTimeRange? range;
  final bool useAllTime;
  final bool exportMedia;
  final bool exportImages;
  final bool exportVoices;
  final bool exportEmojis;
  final bool exportAvatars;
  final VoidCallback onDone;

  const _YzExportProgressDialog({
    required this.sessions,
    required this.format,
    required this.folder,
    required this.range,
    required this.useAllTime,
    required this.exportMedia,
    required this.exportImages,
    required this.exportVoices,
    required this.exportEmojis,
    required this.exportAvatars,
    required this.onDone,
  });

  @override
  State<_YzExportProgressDialog> createState() =>
      _YzExportProgressDialogState();
}

class _YzExportProgressDialogState extends State<_YzExportProgressDialog> {
  _YzExportStatus _status = _YzExportStatus.working;
  int _done = 0;
  int _failed = 0;
  int _messages = 0;
  double _progress = 0;
  String _current = '';
  String _stage = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final c = context.read<YuzhanController>();
    final db = c.appState.databaseService;
    try {
      if (db.mode == DatabaseMode.realtime) {
        throw '还没整理好完整记录，请先连好本机记录再试。';
      }
      final service = ChatExportService(db);
      final start = widget.useAllTime || widget.range == null
          ? 0
          : DateTime(widget.range!.start.year, widget.range!.start.month,
                  widget.range!.start.day)
                  .millisecondsSinceEpoch ~/
              1000;
      final end = widget.useAllTime || widget.range == null
          ? 0
          : DateTime(widget.range!.end.year, widget.range!.end.month,
                  widget.range!.end.day, 23, 59, 59)
                  .millisecondsSinceEpoch ~/
              1000;

      for (var i = 0; i < widget.sessions.length; i++) {
        if (!mounted) return;
        final username = widget.sessions[i];
        final name = c.contactDisplayName(username);
        setState(() {
          _current = name;
          _stage = '正在整理聊天内容…';
          _progress = i / widget.sessions.length;
        });

        final target = c.sessions
            .where((s) => s.username == username)
            .firstOrNull;
        if (target == null) {
          _failed++;
          continue;
        }
        final all = <Message>[];
        await db.exportSessionMessages(
          username,
          (batch) async => all.addAll(batch),
          exportBatchSize: 2000,
          begintimestamp: start,
          endTimestamp: end,
        );
        if (all.isEmpty) {
          _failed++;
          continue;
        }

        final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final stamp = DateTime.now().millisecondsSinceEpoch;
        final dir = widget.exportMedia
            ? p.join(widget.folder, '${safe}_$stamp')
            : widget.folder;
        if (widget.exportMedia) {
          await Directory(dir).create(recursive: true);
        }
        final savePath = widget.exportMedia
            ? p.join(dir, '$safe.${widget.format}')
            : p.join(widget.folder, '${safe}_$stamp.${widget.format}');
        final mediaOptions = widget.exportMedia
            ? MediaExportOptions(
                exportImages: widget.exportImages,
                exportVoices: widget.exportVoices,
                exportEmojis: widget.exportEmojis,
                exportDir: dir,
                sessionUsername: username,
                configService: c.appState.configService,
                voiceService: c.appState.voiceService,
                dataPath: db.currentDataPath,
              )
            : null;

        void onProgress(int current, int total, String stage) {
          if (!mounted) return;
          setState(() {
            _stage = '正在保存文件…';
            _progress = ((i + (total > 0 ? current / total : 0.8)) /
                    widget.sessions.length)
                .clamp(0.0, 0.98);
          });
        }

        final ok = switch (widget.format) {
          'json' => await service.exportToJson(target, all,
              filePath: savePath,
              onProgress: onProgress,
              exportAvatars: widget.exportAvatars,
              mediaOptions: mediaOptions),
          'html' => await service.exportToHtml(target, all,
              filePath: savePath,
              onProgress: onProgress,
              exportAvatars: widget.exportAvatars,
              mediaOptions: mediaOptions),
          'xlsx' => await service.exportToExcel(target, all,
              filePath: savePath,
              onProgress: onProgress,
              exportAvatars: widget.exportAvatars,
              mediaOptions: mediaOptions),
          'sql' => await service.exportToPostgreSQL(target, all,
              filePath: savePath,
              onProgress: onProgress,
              mediaOptions: mediaOptions),
          _ => false,
        };
        if (!mounted) return;
        setState(() {
          if (ok) {
            _done++;
            _messages += all.length;
          } else {
            _failed++;
          }
        });
      }
      if (!mounted) return;
      widget.onDone();
      setState(() {
        _status = _YzExportStatus.done;
        _progress = 1;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = _YzExportStatus.failed;
        _error = e.toString().replaceAll(RegExp(r'Exception: ?'), '');
      });
    }
  }

  Future<void> _openFolder() async {
    try {
      if (Platform.isWindows) {
        await Process.start('explorer', [widget.folder],
            mode: ProcessStartMode.detached);
      } else {
        await launchUrl(Uri.directory(widget.folder),
            mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Dialog(
      backgroundColor: p.bg2,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radiusMd)),
      child: SizedBox(
        width: 380,
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_status == _YzExportStatus.working) ...[
                SizedBox(
                  width: 58,
                  height: 58,
                  child: CircularProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    strokeWidth: 4,
                    color: p.brandSafe,
                    backgroundColor: p.bg3,
                  ),
                ),
                const SizedBox(height: 18),
                const Text('正在整理聊天记录',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                if (_current.isNotEmpty)
                  Text(_current,
                      style: TextStyle(fontSize: 12, color: p.fg1)),
                if (_stage.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(_stage, style: TextStyle(fontSize: 11, color: p.fg2)),
                ],
                const SizedBox(height: 14),
                Text('已完成 ${_done + _failed} / ${widget.sessions.length} 个会话 · $_messages 条消息',
                    style: TextStyle(fontSize: 11, color: p.fg2)),
              ] else if (_status == _YzExportStatus.done) ...[
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: p.brand10,
                    borderRadius: BorderRadius.circular(p.radiusMd),
                  ),
                  alignment: Alignment.center,
                  child: Icon(Icons.check_rounded, size: 30, color: p.brandFunc),
                ),
                const SizedBox(height: 16),
                const Text('导出完成',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text('成功 $_done 个会话 · $_messages 条消息${_failed > 0 ? ' · 跳过 $_failed 个' : ''}',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: p.fg1)),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: YzButton('看看导出的文件',
                          variant: YzButtonVariant.outline,
                          fullWidth: true,
                          onPressed: _openFolder),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: YzButton('完成',
                          fullWidth: true,
                          onPressed: () => Navigator.pop(context)),
                    ),
                  ],
                ),
              ] else ...[
                Icon(Icons.error_outline, size: 44, color: p.orange),
                const SizedBox(height: 14),
                const Text('这次没能导出',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(_error ?? '请稍后再试',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: p.fg1)),
                const SizedBox(height: 20),
                YzButton('知道了',
                    fullWidth: true,
                    onPressed: () => Navigator.pop(context)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
