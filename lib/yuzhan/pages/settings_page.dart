// 设置：四张卡（账号与同步 / 外观与存档 / 备份 / 智能体连接）+「规则与能力」二级页
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../cli/mcp_stdio_server.dart';
import '../services/agent_contract.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/dialogs.dart';
import '../widgets/yz_avatar.dart';
import 'settings_advanced_page.dart';
import 'settings_m2_sections.dart';
import 'setup_wizard_page.dart';
import '../../services/app_path_service.dart';

class YzSettingsPage extends StatefulWidget {
  const YzSettingsPage({super.key});

  @override
  State<YzSettingsPage> createState() => _YzSettingsPageState();
}

class _YzSettingsPageState extends State<YzSettingsPage> {
  static const String _displayNickKey = 'yuzhan_display_nickname';

  String _displayNick = '';
  String _dbPath = '';
  String _docPath = '';
  bool _mcpEnabled = false;

  @override
  void initState() {
    super.initState();
    final c = context.read<YuzhanController>();
    _displayNick = c.selfNickname.isNotEmpty ? c.selfNickname : '我的微信';
    _load();
  }

  Future<void> _load() async {
    final c = context.read<YuzhanController>();
    final cfg = c.appState.configService;
    final dbPath = await cfg.getDatabasePath() ?? '';
    final docPath = await cfg.getDocumentsPath() ?? '';
    final mcpEnabled = await YzAgentContract(c).isMcpEnabled();
    String nick = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      nick = (prefs.getString(_displayNickKey) ?? '').trim();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _dbPath = dbPath;
      _docPath = docPath;
      _mcpEnabled = mcpEnabled;
      _displayNick = nick.isNotEmpty
          ? nick
          : (c.selfNickname.isNotEmpty ? c.selfNickname : '我的微信');
    });
  }

  Future<void> _openWizard() async {
    final c = context.read<YuzhanController>();
    final ok = await YzSetupWizard.show(context, controller: c, allowSkip: true);
    await _load();
    if (ok == true && mounted) {
      yzToast(context, '已连接本机微信记录，正在加载好友与聊天');
    }
  }

  Future<void> _rename() async {
    final c = context.read<YuzhanController>();
    final ctrl = TextEditingController(text: _displayNick);
    final name = await yzShowDialog<String>(
      context: context,
      builder: (ctx) {
        final p = ctx.yz;
        return AlertDialog(
          backgroundColor: p.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(p.radiusMd)),
          title: const Text('改个显示昵称',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: yzInputDecoration(p, hintText: '只在这台电脑上显示'),
                style: TextStyle(fontSize: 13, color: p.fg0),
              ),
              const SizedBox(height: 8),
              if (c.selfNickname.isNotEmpty && ctrl.text != c.selfNickname)
                InkWell(
                  onTap: () => ctrl.text = c.selfNickname,
                  child: Text('恢复微信真实昵称「${c.selfNickname}」',
                      style: TextStyle(fontSize: 11, color: p.brandFunc)),
                ),
            ],
          ),
          actions: [
            YzButton('取消',
                variant: YzButtonVariant.ghost,
                onPressed: () => Navigator.pop(ctx)),
            YzButton('保存',
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim())),
          ],
        );
      },
    );
    ctrl.dispose();
    if (name == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (name.isEmpty || name == c.selfNickname) {
      await prefs.remove(_displayNickKey);
    } else {
      await prefs.setString(_displayNickKey, name);
    }
    await _load();
  }

  Future<void> _pickDocsFolder() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择本机档案存放位置',
    );
    if (dir == null || !mounted) return;
    final cfg = context.read<YuzhanController>().appState.configService;
    await cfg.saveDocumentsPath(dir);
    AppPathService.setCustomDocumentsPath(dir);
    await _load();
    if (mounted) yzToast(context, '已更改本机档案位置');
  }

  String _fmtSyncTime(int epochSec) {
    final d = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    return '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  /// 一个开关统一控制 MCP：打开即一次性授权全部只读能力，关闭即全部失效。
  Future<void> _toggleMcp(bool value) async {
    final c = context.read<YuzhanController>();
    final agent = YzAgentContract(c);
    if (value) {
      final p = context.yz;
      final ok = await yzShowDialog<bool>(
        context: context,
        builder: (dctx) => AlertDialog(
          backgroundColor: p.bg2,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(p.radiusMd)),
          title: Text('允许智能体连接？',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600, color: p.fg0)),
          content: Text(
              '打开后，本机智能体可在后台只读查看聊天与已收好资料；'
              '不弹窗口、不改动微信原件、不会自动发送。随时可以关掉。',
              style: TextStyle(fontSize: 12, color: p.fg1, height: 1.7)),
          actions: [
            YzButton('取消',
                variant: YzButtonVariant.ghost,
                onPressed: () => Navigator.of(dctx).pop(false)),
            YzButton('打开', onPressed: () => Navigator.of(dctx).pop(true)),
          ],
        ),
      );
      if (ok != true) return;
      await agent.setMasterEnabled(true);
      await agent.setDesensitizeEnabled(true);
      for (final tool in agent.tools) {
        await agent.setToolEnabled(tool, true);
      }
      await agent.setMcpEnabled(true);
      if (mounted) yzToast(context, '已打开，可复制接入说明给智能体');
    } else {
      await agent.setMcpEnabled(false);
      await agent.revokeAll();
      if (mounted) yzToast(context, '已关闭智能体连接');
    }
    await _load();
  }

  Future<void> _copyMcpText() async {
    final text = YzMcpStdioServer.clientSetupText(Platform.resolvedExecutable);
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) yzToast(context, '已复制，粘贴给智能体即可');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 36),
      children: [
        YzPageHeader(
          title: '设置',
          subtitle: '只在这台电脑上生效，不改动微信原件。',
        ),
        const SizedBox(height: 20),
        _section(context, '账号与同步', [
          if (!c.connected) _firstRunGuide(p) else _rebindRow(p),
          _row(
            context,
            '我的昵称',
            Row(
              children: [
                YzAvatar(
                  bytes: c.avatarBytesFor(''),
                  imageUrl: c.selfAvatarUrl,
                  name: _displayNick,
                  size: 28,
                  radius: 6,
                ),
                const SizedBox(width: 9),
                Text(_displayNick,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: p.fg0)),
                const SizedBox(width: 8),
                YzButton('改名',
                    variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm,
                    onPressed: _rename),
              ],
            ),
          ),
          _row(
            context,
            '自动同步',
            Row(
              children: [
                Switch(
                  value: c.syncEnabled,
                  activeColor: p.brandSafe,
                  onChanged: (v) => c.setSyncSettings(enabled: v),
                ),
                const SizedBox(width: 6),
                if (c.syncEnabled) ...[
                  for (final m in [5, 15, 30, 60])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: YzFilterChip(
                        m >= 60 ? '${m ~/ 60} 小时' : '$m 分钟',
                        selected: c.syncIntervalMinutes == m,
                        onSelected: (_) => c.setSyncSettings(minutes: m),
                      ),
                    ),
                ] else
                  Text('已关闭', style: TextStyle(fontSize: 12, color: p.fg2)),
                const Spacer(),
                if (c.syncEnabled) ...[
                  Text(
                    c.syncing
                        ? '正在同步…'
                        : (c.lastSyncAt == null
                            ? '尚未同步'
                            : '上次：${_fmtSyncTime(c.lastSyncAt!)}'),
                    style: TextStyle(fontSize: 11, color: p.fg2),
                  ),
                  const SizedBox(width: 8),
                  YzButton('立即同步',
                      variant: YzButtonVariant.outline,
                      size: YzButtonSize.sm,
                      onPressed: c.syncing || !c.connected
                          ? null
                          : () => c.incrementalSync(silent: false)),
                ],
              ],
            ),
          ),
          FutureBuilder<List<dynamic>>(
            future: c.coreProfiles,
            builder: (context, snap) {
              final count = snap.data?.length ?? 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 6),
                  title: Text('切换微信账号（$count）',
                      style: TextStyle(fontSize: 12, color: p.fg1)),
                  trailing: Icon(Icons.expand_more, size: 18, color: p.fg2),
                  children: const [YzProfileSection()],
                ),
              );
            },
          ),
        ]),
        _section(context, '外观与存档', [
          _row(
            context,
            '外观',
            Row(
              children: [
                YzFilterChip('浅色',
                    selected: c.brightness == Brightness.light,
                    onSelected: (_) => setState(() => c.toggleTheme())),
                const SizedBox(width: 8),
                YzFilterChip('深色',
                    selected: c.brightness == Brightness.dark,
                    onSelected: (_) => setState(() => c.toggleTheme())),
              ],
            ),
          ),
          _row(
            context,
            '本机存档位置',
            Row(
              children: [
                Expanded(
                  child: Text(
                    _docPath.isEmpty ? '默认位置' : _docPath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.fg1),
                  ),
                ),
                const SizedBox(width: 8),
                YzButton('更改',
                    variant: YzButtonVariant.outline,
                    size: YzButtonSize.sm,
                    onPressed: _pickDocsFolder),
              ],
            ),
          ),
          _row(
            context,
            '已隐藏会话',
            Row(
              children: [
                YzBadge('${c.hiddenSessions.length} 个',
                    variant: YzBadgeVariant.neutral),
                const SizedBox(width: 8),
                YzButton('管理',
                    variant: YzButtonVariant.outline,
                    size: YzButtonSize.sm,
                    onPressed: _openHiddenManager),
                const SizedBox(width: 6),
                YzButton('全部恢复',
                    variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm,
                    onPressed: c.hiddenSessions.isEmpty
                        ? null
                        : () async {
                            final n = await c.restoreHiddenSessions();
                            if (mounted) yzToast(context, '已恢复 $n 个会话');
                          }),
              ],
            ),
          ),
        ]),
        _section(context, '备份', [
          YzBackupSection(maxItems: 3, showTech: false),
        ]),
        _section(context, '智能体连接（MCP）', [
          _row(
            context,
            '允许连接',
            Row(
              children: [
                Switch(
                  value: _mcpEnabled,
                  activeThumbColor: p.brandSafe,
                  onChanged: _toggleMcp,
                ),
                const SizedBox(width: 6),
                Text(_mcpEnabled ? '已打开' : '已关闭',
                    style: TextStyle(fontSize: 12, color: p.fg2)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '默认关闭。打开后，本机智能体可在后台只读查看聊天与已收好资料；'
              '不弹窗口、不改动微信原件、不会自动发送。',
              style: TextStyle(fontSize: 11, color: p.fg2, height: 1.6),
            ),
          ),
          _row(
            context,
            '接入方式',
            Row(
              children: [
                Expanded(
                  child: Text(
                    _mcpEnabled
                        ? '把说明粘贴给智能体，由它自行配置'
                        : '先打开上方开关',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.fg2),
                  ),
                ),
                const SizedBox(width: 8),
                YzButton('复制给智能体',
                    icon: Icons.copy_outlined,
                    variant: YzButtonVariant.outline,
                    size: YzButtonSize.sm,
                    onPressed: _mcpEnabled ? _copyMcpText : null),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 2),
        InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const YzAdvancedSettingsPage(),
            ),
          ),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Row(
              children: [
                Icon(Icons.tune_outlined, size: 15, color: p.fg2),
                const SizedBox(width: 8),
                Text('规则与能力',
                    style: TextStyle(fontSize: 12, color: p.fg1)),
                const Spacer(),
                Icon(Icons.chevron_right, size: 15, color: p.fg2),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 首次未连接：醒目引导卡，跳过之后仍留在设置页
  Widget _firstRunGuide(YuzhanPalette p) {
    return SizedBox(
      width: double.infinity,
      child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.brand10,
          borderRadius: BorderRadius.circular(p.radiusSm),
          border: Border.all(color: p.brandSafe.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('第一次用？3 步连上本机微信',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: p.fg0)),
            const SizedBox(height: 8),
            Text(
              '1. 选微信文件所在的位置（给常见位置提示，不用自己找）\n'
              '2. 自动识别并解密，进度看得见\n'
              '3. 连上后自动加载好友和聊天',
              style: TextStyle(fontSize: 11, color: p.fg1, height: 1.8),
            ),
            const SizedBox(height: 12),
            YzButton('开始连接',
                icon: Icons.link_outlined,
                onPressed: _openWizard),
          ],
        ),
      ),
      ),
    );
  }

  /// 已连接：一处入口完成换目录 / 换账号 / 重新绑定
  Widget _rebindRow(YuzhanPalette p) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('微信记录已连接',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.fg0)),
                    const SizedBox(height: 3),
                    Text(_dbPath.isEmpty ? '本机微信文件位置' : _dbPath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: p.fg2)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              YzButton('更换 / 重新绑定微信',
                  icon: Icons.swap_horiz_outlined,
                  variant: YzButtonVariant.outline,
                  size: YzButtonSize.sm,
                  onPressed: _openWizard),
            ],
          ),
          const SizedBox(height: 6),
          Text('微信搬到别的盘、换账号或微信升级后重新输密钥，都在这里办；旧账号的备注与标签会单独留着。',
              style: TextStyle(fontSize: 11, color: p.fg2, height: 1.5)),
        ],
      ),
    );
  }

  Future<void> _openHiddenManager() async {
    await yzShowDialog<void>(
      context: context,
      builder: (_) => const _YzHiddenSessionsDialog(),
    );
    if (mounted) await _load();
  }

  Widget _section(BuildContext context, String title, List<Widget> children) {
    final p = context.yz;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: YzCard(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  children[i],
                  if (i < children.length - 1)
                    Divider(height: 1, color: p.line),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, String label, Widget value,
      {double labelWidth = 110}) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
              width: labelWidth,
              child: Text(label, style: TextStyle(fontSize: 12, color: p.fg1))),
          Expanded(child: value),
        ],
      ),
    );
  }
}

/// 已隐藏会话管理：恢复 / 彻底删除（后者永久不再显示，微信原件不动）
class _YzHiddenSessionsDialog extends StatefulWidget {
  const _YzHiddenSessionsDialog();

  @override
  State<_YzHiddenSessionsDialog> createState() =>
      _YzHiddenSessionsDialogState();
}

class _YzHiddenSessionsDialogState extends State<_YzHiddenSessionsDialog> {
  List<String> _keys = [];
  Map<String, Map<String, dynamic>> _profiles = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = context.read<YuzhanController>();
    final profiles = await c.db.getContactProfiles(c.profileId);
    final keys = profiles.entries
        .where((e) => (e.value['hidden'] as int? ?? 0) == 1)
        .map((e) => e.key)
        .toList()
      ..sort((a, b) => (profiles[b]?['updated_at'] as int? ?? 0)
          .compareTo(profiles[a]?['updated_at'] as int? ?? 0));
    if (!mounted) return;
    setState(() {
      _profiles = profiles;
      _keys = keys;
      _loading = false;
    });
  }

  String _nameFor(YuzhanController c, String key) {
    final prof = _profiles[key] ?? const {};
    final remark = '${prof['my_remark'] ?? ''}'.trim();
    if (remark.isNotEmpty) return remark;
    final name = c.contactDisplayName(key);
    return name.isEmpty || name == key ? key : name;
  }

  Future<void> _confirmDelete(YuzhanController c, String name, String key) async {
    final p = context.yz;
    final ok = await yzShowDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.bg2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.radiusMd)),
        title: const Text('彻底删除这个会话？',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        content: Text(
            '删掉「$name」后，语栈里再也看不到这个会话，也不能恢复；微信里的聊天原件完全不动。',
            style: TextStyle(fontSize: 12, color: p.fg1, height: 1.7)),
        actions: [
          YzButton('再想想',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.pop(ctx, false)),
          YzButton('彻底删除',
              variant: YzButtonVariant.destructive,
              onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await c.permanentlyDeleteSession(key);
    await _load();
    if (mounted) yzToast(context, '已从语栈彻底删除，微信原件未改动');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    return Dialog(
      backgroundColor: p.bg2,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radiusMd)),
      child: SizedBox(
        width: 440,
        height: 480,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('已隐藏会话（${_keys.length}）',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.fg0)),
                  const Spacer(),
                  YzButton('全部恢复',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: _keys.isEmpty
                          ? null
                          : () async {
                              final n = await c.restoreHiddenSessions();
                              await _load();
                              if (mounted) yzToast(context, '已恢复 $n 个会话');
                            }),
                  YzIconButton(
                    icon: Icons.close,
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('「恢复」放回会话列表；「彻底删除」永久不显示，微信原件不动。',
                  style: TextStyle(fontSize: 11, color: p.fg2)),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: p.bg1,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.line),
                  ),
                  child: _loading
                      ? Center(
                          child: Text('正在读取…',
                              style: TextStyle(fontSize: 12, color: p.fg2)))
                      : _keys.isEmpty
                          ? Center(
                              child: Text('没有隐藏的会话',
                                  style: TextStyle(
                                      fontSize: 12, color: p.fg2)))
                          : ListView.separated(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              itemCount: _keys.length,
                              separatorBuilder: (_, _) =>
                                  Divider(height: 1, color: p.line),
                              itemBuilder: (_, i) {
                                final key = _keys[i];
                                final name = _nameFor(c, key);
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  child: Row(
                                    children: [
                                      YzAvatar(
                                        bytes: c.avatarBytesFor(key),
                                        imageUrl: c.avatarUrlFor(key),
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
                                      YzButton('恢复',
                                          variant: YzButtonVariant.outline,
                                          size: YzButtonSize.sm,
                                          onPressed: () async {
                                            await c.restoreSession(key);
                                            await _load();
                                          }),
                                      const SizedBox(width: 4),
                                      YzButton('彻底删除',
                                          variant: YzButtonVariant.ghost,
                                          size: YzButtonSize.sm,
                                          onPressed: () =>
                                              _confirmDelete(c, name, key)),
                                    ],
                                  ),
                                );
                              },
                            ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
