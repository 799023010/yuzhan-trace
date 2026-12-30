// M2 设置增量：数据源档案、解析规则、索引策略、保存下载、任务中心
// 前台只说人话；哈希、profile_id、路径等技术字段一律不进常显层
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import '../../core/core_settings.dart';
import '../../core/profile_catalog.dart';
import '../../core/task_center.dart';
import '../../core/workspace_backup.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';

class YzProfileSection extends StatefulWidget {
  const YzProfileSection({super.key});

  @override
  State<YzProfileSection> createState() => _YzProfileSectionState();
}

class _YzProfileSectionState extends State<YzProfileSection> {
  List<YzProfile> _profiles = [];
  String? _activeId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = context.read<YuzhanController>();
    final list = await c.coreProfiles;
    final activeId = await c.core.db.getActiveProfileId();
    if (!mounted) return;
    setState(() {
      _profiles = list;
      _activeId = activeId ?? (list.isNotEmpty ? list.first.profileId : null);
      _loading = false;
    });
  }

  Future<void> _addCurrent() async {
    final c = context.read<YuzhanController>();
    final cfg = c.appState.configService;
    final dbRoot = (await cfg.getDatabasePath() ?? '').trim();
    if (dbRoot.isEmpty) {
      if (mounted) yzToast(context, '先选好微信记录所在位置，再存成档案');
      return;
    }
    final nick = await _promptNick(context, defaultName: '我的微信');
    if (nick == null || !mounted) return;
    await c.upsertCoreProfile(YzProfileDraft(
      displayName: nick,
      dbRoot: dbRoot,
      manualWxid: (await cfg.getManualWxid() ?? '').trim(),
      mode: await cfg.getDatabaseMode(),
      decryptKey: await cfg.getDecryptKey() ?? '',
      imageXorKey: await cfg.getImageXorKey() ?? '',
      imageAesKey: await cfg.getImageAesKey() ?? '',
    ));
    await _load();
    if (mounted) yzToast(context, '已存好这个档案');
  }

  Future<void> _activate(YzProfile profile) async {
    final c = context.read<YuzhanController>();
    final check = await c.preflightCoreProfile(YzProfileDraft(
      displayName: profile.displayName,
      dbRoot: profile.dbRoot,
      manualWxid: profile.manualWxid,
      mode: profile.mode,
      decryptKey: profile.decryptKey,
      imageXorKey: profile.imageXorKey,
      imageAesKey: profile.imageAesKey,
    ));
    if (!mounted) return;
    final issues = [...check.issues, ...check.warnings];
    if (check.ok && issues.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: context.yz.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(context.yz.radiusMd)),
          title: const Text('切换前确认'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('切换后当前界面会换成「${profile.displayName}」的内容，之前的备注和标注不会混在一起。'),
              const SizedBox(height: 8),
              for (final s in issues) Text('· $s', style: const TextStyle(fontSize: 12)),
            ],
          ),
          actions: [
            YzButton('先不切换',
                variant: YzButtonVariant.ghost,
                onPressed: () => Navigator.pop(d, false)),
            YzButton('继续切换',
                onPressed: () => Navigator.pop(d, true)),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    if (!check.ok) {
      yzToast(context, issues.join('；'));
      return;
    }
    try {
      await c.activateCoreProfile(profile.profileId);
      await _load();
      if (mounted) yzToast(context, '已切换到「${profile.displayName}」');
    } catch (_) {
      if (mounted) yzToast(context, '这个档案还没就绪，检查位置与密钥后再试');
    }
  }

  Future<void> _delete(YzProfile profile) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: context.yz.bg2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.yz.radiusMd)),
        title: const Text('移除这个档案？'),
        content: Text(
            '只移除「${profile.displayName}」在本机的记录，微信里的聊天和文件完全不动。'),
        actions: [
          YzButton('取消',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.pop(d, false)),
          YzButton('移除',
              variant: YzButtonVariant.destructive,
              onPressed: () => Navigator.pop(d, true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<YuzhanController>().deleteCoreProfile(profile.profileId);
    await _load();
    if (mounted) yzToast(context, '已移除档案记录，微信原件未改动');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('已保存的档案（不同账号分开存放，不会混在一起）',
                    style: TextStyle(fontSize: 12, color: p.fg1)),
              ),
              YzButton('存当前为档案',
                  icon: Icons.add,
                  variant: YzButtonVariant.outline,
                  size: YzButtonSize.sm,
                  onPressed: _addCurrent),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('正在读取…', style: TextStyle(fontSize: 12)),
            )
          else if (_profiles.isEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('还没有单独保存档案；连接后点「存当前为档案」即可。',
                  style: TextStyle(fontSize: 11, color: p.fg2)),
            )
          else
            for (final prof in _profiles) ...[
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(prof.displayName,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              if (prof.profileId == _activeId) ...[
                                const SizedBox(width: 8),
                                const YzBadge('当前',
                                    variant: YzBadgeVariant.green),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            prof.lastConnectedAt > 0
                                ? '上次打开：${_fmt(prof.lastConnectedAt)}'
                                : '还没打开过',
                            style: TextStyle(fontSize: 11, color: p.fg2),
                          ),
                        ],
                      ),
                    ),
                    if (prof.profileId != _activeId)
                      YzButton('切换',
                          variant: YzButtonVariant.ghost,
                          size: YzButtonSize.sm,
                          onPressed: () => _activate(prof)),
                    YzIconButton(
                      icon: Icons.delete_outline,
                      tooltip: '移除档案',
                      size: 16,
                      onPressed: () => _delete(prof),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.line),
            ],
        ],
      ),
    );
  }

  String _fmt(int sec) {
    final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
  }

  Future<String?> _promptNick(BuildContext context,
      {required String defaultName}) async {
    final ctrl = TextEditingController(text: defaultName);
    return await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: d.yz.bg2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(d.yz.radiusMd)),
        title: const Text('给这个档案起个名字'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: yzInputDecoration(d.yz, hintText: '例如：张三的微信'),
        ),
        actions: [
          YzButton('取消',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.pop(d)),
          YzButton('保存',
              onPressed: () => Navigator.pop(d, ctrl.text.trim())),
        ],
      ),
    );
  }
}

class YzCorePolicySections extends StatefulWidget {
  const YzCorePolicySections({super.key});

  @override
  State<YzCorePolicySections> createState() => _YzCorePolicySectionsState();
}

class _YzCorePolicySectionsState extends State<YzCorePolicySections> {
  late YzCoreSettings _cfg;
  final TextEditingController _maxMessages = TextEditingController();
  final TextEditingController _indexPages = TextEditingController();
  final TextEditingController _todoLimit = TextEditingController();
  final TextEditingController _downloadDir = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    _maxMessages.dispose();
    _indexPages.dispose();
    _todoLimit.dispose();
    _downloadDir.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = context.read<YuzhanController>();
    _cfg = await c.coreSettings;
    if (!mounted) return;
    _maxMessages.text = '${_cfg.parseMaxMessages}';
    _indexPages.text = '${_cfg.indexIncrementalPages}';
    _todoLimit.text = '${_cfg.indexTodoScanLimit}';
    _downloadDir.text = _cfg.downloadDirectory;
    setState(() => _loaded = true);
  }

  Future<void> _save() async {
    final c = context.read<YuzhanController>();
    await c.updateCoreSettings((old) => old.copyWith(
          parsePageSize: _cfg.parsePageSize,
          parseMaxMessages: int.tryParse(_maxMessages.text.trim()) ??
              old.parseMaxMessages,
          parseIncludeVoice: _cfg.parseIncludeVoice,
          parseIncludeImage: _cfg.parseIncludeImage,
          indexIncrementalPages:
              int.tryParse(_indexPages.text.trim()) ?? old.indexIncrementalPages,
          indexTodoScanLimit:
              int.tryParse(_todoLimit.text.trim()) ?? old.indexTodoScanLimit,
          indexAutoTodoCandidates: _cfg.indexAutoTodoCandidates,
          saveIncludeMedia: _cfg.saveIncludeMedia,
          saveExportFormat: _cfg.saveExportFormat,
          downloadDirectory: _downloadDir.text.trim(),
        ));
    if (mounted) yzToast(context, '已保存，下次整理就按这个来');
  }

  Widget _toggle(BuildContext context, String label, bool value,
          ValueChanged<bool> onChanged) =>
      Row(
        children: [
          Expanded(
              child: Text(label,
                  style: TextStyle(fontSize: 12, color: context.yz.fg1))),
          Switch(value: value, onChanged: onChanged),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      _load();
      return const Padding(
          padding: EdgeInsets.all(12),
          child: Text('正在读取…', style: TextStyle(fontSize: 12)));
    }
    final p = context.yz;
    return Column(
      children: [
        _block(context, '解析规则', [
          _row(context, '每次读取条数', DropdownButton<int>(
            value: _cfg.parsePageSize,
            borderRadius: BorderRadius.circular(p.radiusXs),
            dropdownColor: p.bg2,
            items: const [
              DropdownMenuItem(value: 50, child: Text('50 条')),
              DropdownMenuItem(value: 100, child: Text('100 条')),
              DropdownMenuItem(value: 200, child: Text('200 条')),
            ],
            onChanged: (v) =>
                setState(() => _cfg = _cfg.copyWith(parsePageSize: v ?? 100)),
          )),
          _row(context, '一次最多整理', SizedBox(
            width: 120,
            child: TextField(
              controller: _maxMessages,
              keyboardType: TextInputType.number,
              decoration: yzInputDecoration(p, suffixText: '条'),
            ),
          )),
          _toggle(context, '一并还原图片', _cfg.parseIncludeImage,
              (v) => setState(() => _cfg = _cfg.copyWith(parseIncludeImage: v))),
          _toggle(context, '一并还原语音', _cfg.parseIncludeVoice,
              (v) => setState(() => _cfg = _cfg.copyWith(parseIncludeVoice: v))),
        ]),
        _block(context, '索引策略', [
          _row(context, '每次增量翻页', SizedBox(
            width: 120,
            child: TextField(
              controller: _indexPages,
              keyboardType: TextInputType.number,
              decoration: yzInputDecoration(p, suffixText: '页'),
            ),
          )),
          _row(context, '待办最多回看', SizedBox(
            width: 120,
            child: TextField(
              controller: _todoLimit,
              keyboardType: TextInputType.number,
              decoration: yzInputDecoration(p, suffixText: '条'),
            ),
          )),
          _toggle(context, '收好新消息后自动找待办候选（只进待审核）',
              _cfg.indexAutoTodoCandidates,
              (v) => setState(
                  () => _cfg = _cfg.copyWith(indexAutoTodoCandidates: v))),
          Padding(
            padding: const EdgeInsets.fromLTRB(140, 0, 0, 10),
            child: Text('只会放进「待审核」，需要你亲自收进待办，绝不自动添加。',
                style: TextStyle(fontSize: 11, color: p.fg2)),
          ),
        ]),
        _block(context, '保存与下载', [
          _toggle(context, '存好聊天时一并保存原件', _cfg.saveIncludeMedia,
              (v) => setState(() => _cfg = _cfg.copyWith(saveIncludeMedia: v))),
          _row(context, '聊天清单格式', DropdownButton<String>(
            value: _cfg.saveExportFormat,
            borderRadius: BorderRadius.circular(p.radiusXs),
            dropdownColor: p.bg2,
            items: const [
              DropdownMenuItem(value: 'jsonl', child: Text('逐行清单（推荐）')),
              DropdownMenuItem(value: 'json', child: Text('整份清单')),
              DropdownMenuItem(value: 'csv', child: Text('表格')),
            ],
            onChanged: (v) => setState(
                () => _cfg = _cfg.copyWith(saveExportFormat: v ?? 'jsonl')),
          )),
          _row(context, '下载放到哪里', Row(
            children: [
              Expanded(
                  child: TextField(
                controller: _downloadDir,
                decoration: yzInputDecoration(p,
                    hintText: '留空则使用系统下载文件夹'),
              )),
              const SizedBox(width: 8),
              YzButton('选择',
                  variant: YzButtonVariant.outline,
                  size: YzButtonSize.sm,
                  onPressed: () async {
                    final dir = await FilePicker.platform.getDirectoryPath(
                        dialogTitle: '选择下载原件的位置');
                    if (dir != null && mounted) {
                      setState(() => _downloadDir.text = dir);
                    }
                  }),
            ],
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(140, 0, 0, 10),
            child: Text('同名原件会自动加序号，绝不覆盖已有文件；微信里的原件不动。',
                style: TextStyle(fontSize: 11, color: p.fg2)),
          ),
          _row(
            context,
            '让设置生效',
            Align(
              alignment: Alignment.centerLeft,
              child: YzButton('保存设置', onPressed: _save),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _block(BuildContext context, String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(title,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: YzCard(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: children),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          SizedBox(
              width: 140,
              child: Text(label,
                  style: TextStyle(fontSize: 12, color: context.yz.fg1))),
          Expanded(child: value),
        ]),
      );
}

class YzTaskCenterSection extends StatelessWidget {
  const YzTaskCenterSection({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final tasks = c.coreTasks.take(8).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tasks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('还没有存好或下载任务；在聊天或资料库里点「存好 / 下载」就会记在这里。',
                style: TextStyle(fontSize: 11, color: p.fg2)),
          )
        else
          for (final t in tasks) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                      YzBadge(t.statusCopy,
                          variant: t.status == YzTaskStatus.done
                              ? YzBadgeVariant.green
                              : t.status == YzTaskStatus.failed
                                  ? YzBadgeVariant.destructive
                                  : YzBadgeVariant.neutral),
                      if (t.status == YzTaskStatus.failed) ...[
                        const SizedBox(width: 8),
                        YzButton('重试',
                            variant: YzButtonVariant.ghost,
                            size: YzButtonSize.sm,
                            onPressed: () => c.retryCoreTask(t.taskId)),
                      ],
                    ],
                  ),
                  if (t.status == YzTaskStatus.running && t.total > 0) ...[
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                        value: t.progress / 100.0,
                        color: p.brandSafe,
                        backgroundColor: p.bg3),
                  ],
                  if (t.detail.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(t.detail,
                        style: TextStyle(fontSize: 11, color: p.fg2)),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: p.line),
          ],
      ],
    );
  }
}

/// F-16 侧车备份与恢复：前台说人话；技术详情收进折叠区
class YzBackupSection extends StatefulWidget {
  const YzBackupSection({super.key});

  @override
  State<YzBackupSection> createState() => _YzBackupSectionState();
}

class _YzBackupSectionState extends State<YzBackupSection> {
  List<YzBackupInfo> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final c = context.read<YuzhanController>();
    try {
      final items = await c.listWorkspaceBackups();
      if (mounted) setState(() {
        _items = items;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('备注、标签、待审核和本机档案都可以存一份备份。',
                style: TextStyle(fontSize: 11, color: p.fg2)),
            const Spacer(),
            YzButton('现在备份',
                icon: Icons.backup_outlined,
                variant: YzButtonVariant.outline,
                size: YzButtonSize.sm,
                onPressed: () async {
                  c.enqueueBackup(c.profileId);
                  yzToast(context, '正在整理备份，稍后可在「最近任务」查看');
                  await Future<void>.delayed(const Duration(milliseconds: 600));
                  if (mounted) await _load();
                }),
          ],
        ),
        const SizedBox(height: 8),
        if (_loading)
          Text('正在查看备份…', style: TextStyle(fontSize: 11, color: p.fg2))
        else if (_items.isEmpty)
          Text('还没有备份，点「现在备份」存一份。',
              style: TextStyle(fontSize: 11, color: p.fg2))
        else
          for (final b in _items.take(5)) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            '${b.label} · ${b.createdTime.month.toString().padLeft(2, '0')}-${b.createdTime.day.toString().padLeft(2, '0')} ${b.createdTime.hour.toString().padLeft(2, '0')}:${b.createdTime.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text('恢复前会自动备份当前内容，微信里的记录不会改动。',
                            style: TextStyle(fontSize: 10, color: p.fg2)),
                      ],
                    ),
                  ),
                  YzButton('用这份恢复',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => _confirmRestore(context, c, b)),
                ],
              ),
            ),
            Divider(height: 1, color: p.line),
          ],
        const SizedBox(height: 6),
        ExpansionTile(
          title: Text('查看技术详情',
              style: TextStyle(fontSize: 11, color: p.fg2)),
          tilePadding: EdgeInsets.zero,
          children: [
            SelectableText(
              _items.isEmpty
                  ? 'backup_count: 0'
                  : _items
                      .map((b) =>
                          '${b.label} | ${b.dbSha256} | ${b.tableCounts.length} tables | ${b.directory}')
                      .join('\n'),
              style: TextStyle(fontSize: 10, color: p.fg1, height: 1.6),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmRestore(
      BuildContext context, YuzhanController c, YzBackupInfo info) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.yz.bg2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ctx.yz.radiusMd)),
        title: const Text('用这份备份恢复？'),
        content: const Text(
            '会先自动保存一份当前内容，再把备注、标签、待办和待审核换回备份时的样子。微信里的聊天记录不会被改动。'),
        actions: [
          YzButton('再想想',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.pop(ctx, false)),
          YzButton('确认恢复',
              onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await c.restoreWorkspace(info.directory);
      if (context.mounted) {
        yzToast(context, '已恢复好，恢复前的版本也留了一份');
        await _load();
      }
    } catch (e) {
      if (context.mounted) yzToast(context, '恢复没完成，当前内容没有丢');
    }
  }
}

