// 设置中心：微信记录与账号 / 界面 / 智能体只读协作（P2-8）/ 维护诊断
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../services/agent_contract.dart';
import 'settings_m2_sections.dart';
import '../../services/app_path_service.dart';

class YzSettingsPage extends StatefulWidget {
  const YzSettingsPage({super.key});

  @override
  State<YzSettingsPage> createState() => _YzSettingsPageState();
}

class _YzSettingsPageState extends State<YzSettingsPage> {
  static const String _displayNickKey = 'yuzhan_display_nickname';

  late final TextEditingController _dbPath;
  late final TextEditingController _displayNick;
  late final TextEditingController _xor;
  late final TextEditingController _aes;
  late final TextEditingController _docPath;
  late final YzAgentContract _agent;

  /// 仅用于保留既有连接配置，不在前台展示技术标识
  String _manualAccount = '';
  String _mode = 'backup';
  bool _tech = false;

  bool _agentMaster = false;
  bool _desensitize = true;
  final Set<String> _enabledTools = {};

  @override
  void initState() {
    super.initState();
    _dbPath = TextEditingController();
    _displayNick = TextEditingController();
    _xor = TextEditingController();
    _aes = TextEditingController();
    _docPath = TextEditingController();
    _agent = YzAgentContract(context.read<YuzhanController>());
    _load();
    _loadAgent();
  }

  Future<void> _load() async {
    final cfg = context.read<YuzhanController>().appState.configService;
    _dbPath.text = await cfg.getDatabasePath() ?? '';
    _manualAccount = await cfg.getManualWxid() ?? '';
    _xor.text = await cfg.getImageXorKey() ?? '';
    _aes.text = await cfg.getImageAesKey() ?? '';
    _docPath.text = await cfg.getDocumentsPath() ?? '';
    _mode = await cfg.getDatabaseMode();
    try {
      final prefs = await SharedPreferences.getInstance();
      final nick = (prefs.getString(_displayNickKey) ?? '').trim();
      _displayNick.text = nick.isNotEmpty ? nick : '我的微信';
    } catch (_) {
      _displayNick.text = '我的微信';
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadAgent() async {
    final master = await _agent.isMasterEnabled();
    final desensitize = await _agent.isDesensitizeEnabled();
    final enabled = <String>{};
    for (final tool in _agent.tools) {
      if (await _agent.isToolEnabled(tool)) enabled.add(tool);
    }
    if (mounted) {
      setState(() {
        _agentMaster = master;
        _desensitize = desensitize;
        _enabledTools
          ..clear()
          ..addAll(enabled);
      });
    }
  }

  @override
  void dispose() {
    _dbPath.dispose();
    _displayNick.dispose();
    _xor.dispose();
    _aes.dispose();
    _docPath.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final c = context.read<YuzhanController>();
    final cfg = c.appState.configService;
    await cfg.saveDatabasePath(_dbPath.text.trim());
    await cfg.saveManualWxid(_manualAccount);
    await cfg.saveImageXorKey(_xor.text.trim());
    await cfg.saveImageAesKey(_aes.text.trim());
    await cfg.saveDatabaseMode(_mode);
    final docs = _docPath.text.trim();
    if (docs.isEmpty) {
      await cfg.clearDocumentsPath();
      AppPathService.clearCache();
    } else {
      await cfg.saveDocumentsPath(docs);
      AppPathService.setCustomDocumentsPath(docs);
    }
    final nick = _displayNick.text.trim();
    if (nick.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_displayNickKey, nick);
      } catch (_) {}
    }
    await cfg.setConfigured(true);
    if (mounted) yzToast(context, '设置已保存，可以连接记录了');
    await c.connect();
  }

  Future<void> _pick(String which) async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: which == 'db'
          ? '选择本机微信记录所在位置（只读）'
          : '选择本机档案存放位置',
    );
    if (dir == null || !mounted) return;
    setState(() {
      if (which == 'db') _dbPath.text = dir;
      if (which == 'docs') _docPath.text = dir;
    });
  }

  Future<bool> _confirmAgent(String title, String content) async {
    final p = context.yz;
    return await showDialog<bool>(
          context: context,
          builder: (dctx) => AlertDialog(
            backgroundColor: p.bg2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(p.radiusMd),
            ),
            title: Text(title,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: p.fg0)),
            content: Text(content,
                style: TextStyle(fontSize: 12, color: p.fg1, height: 1.6)),
            actions: [
              YzButton('取消',
                  variant: YzButtonVariant.ghost,
                  onPressed: () => Navigator.of(dctx).pop(false)),
              YzButton('确认',
                  onPressed: () => Navigator.of(dctx).pop(true)),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _toggleMaster(bool value) async {
    if (value) {
      await _agent.setMasterEnabled(
        true,
        confirm: (_) => _confirmAgent(
          '开启智能体只读能力？',
          '默认全部关闭；开启后仍需逐项授权具体能力。只能读取已收好的本机内容，不会自动发送，也不会改动原件。',
        ),
      );
    } else {
      final ok = await _confirmAgent(
        '关闭智能体只读能力？',
        '关闭后所有已授权能力都会暂停，随时可以再开启。',
      );
      if (!ok) return;
      await _agent.setMasterEnabled(false);
    }
    await _loadAgent();
  }

  Future<void> _toggleTool(String tool, bool value) async {
    await _agent.setToolEnabled(
      tool,
      value,
      confirm: (_) => _confirmAgent(
        value ? '允许开启这项能力？' : '关闭这项能力？',
        '${_agent.describeTool(tool)}。仅只读，不会改动原件，也不会自动发送。',
      ),
    );
    await _loadAgent();
  }

  Future<void> _toggleDesensitize(bool value) async {
    if (!value) {
      final ok = await _confirmAgent(
        '关闭隐私遮挡？',
        '关闭后，手机号与证件号等信息可能原样出现在授权结果里。',
      );
      if (!ok) return;
    }
    await _agent.setDesensitizeEnabled(value);
    await _loadAgent();
  }

  Future<void> _revokeAll() async {
    final ok = await _confirmAgent(
      '全部关闭并撤销授权？',
      '会关闭总开关和所有已授权能力，只保留本机操作记录。',
    );
    if (!ok) return;
    await _agent.revokeAll();
    await _loadAgent();
    if (mounted) yzToast(context, '已全部关闭');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 36),
      children: [
        const Text('设置',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('换一份记录、改显示昵称、调整界面与智能体授权；所有改动只在这台电脑上生效。',
            style: TextStyle(fontSize: 12, color: p.fg1)),
        const SizedBox(height: 18),
        _section(context, '数据源与账号', [
          _row(
            context,
            '显示昵称',
            TextField(
              controller: _displayNick,
              decoration: yzInputDecoration(p,
                  hintText: '顶栏显示的名字，只在这台电脑上生效'),
            ),
          ),
          _fieldRow(
            context,
            '微信记录所在位置',
            _dbPath,
            hint: '只读打开，不会改动微信里的任何记录',
            pick: () => _pick('db'),
          ),
          _row(
            context,
            '看这份记录的方式',
            Row(
              children: [
                for (final m in [
                  ['backup', '先看已存副本'],
                  ['realtime', '直接看本机'],
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: YzFilterChip(m[1],
                        selected: _mode == m[0],
                        onSelected: (_) => setState(() => _mode = m[0])),
                  ),
              ],
            ),
          ),
          _row(
            context,
            '连接状态',
            Row(
              children: [
                YzBadge(c.connected ? '已连上' : '还没连上',
                    variant:
                        c.connected ? YzBadgeVariant.green : YzBadgeVariant.orange),
                const SizedBox(width: 10),
                YzButton(c.busy ? '连接中…' : '保存并连接',
                    variant: YzButtonVariant.outline,
                    onPressed: c.busy ? null : _save),
              ],
            ),
          ),
          const YzProfileSection(),
        ]),
        Text('不同账号的查看内容分开保存，不会混在一起；微信里的记录只读，不会改动。',
            style: TextStyle(fontSize: 11, color: p.fg2, height: 1.6)),
        const SizedBox(height: 18),
        const YzCorePolicySections(),
        _section(context, '界面与本机档案', [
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
            '左侧导航',
            YzButton(c.navCollapsed ? '展开导航' : '收起导航',
                variant: YzButtonVariant.ghost,
                size: YzButtonSize.sm,
                onPressed: c.toggleNav),
          ),
          _fieldRow(
            context,
            '本机档案位置',
            _docPath,
            hint: '存好与下载的本机副本放这里',
            pick: () => _pick('docs'),
          ),
        ]),
        _section(context, '智能体只读协作', [
          _row(
            context,
            '总开关',
            Switch(value: _agentMaster, onChanged: _toggleMaster),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(140, 0, 0, 10),
            child: Text(
              '默认全部关闭；需要时逐项授权，一次只给最小权限。\n所有能力只读、不会自动发送、不改动原件。',
              style: TextStyle(fontSize: 11, color: p.fg2, height: 1.6),
            ),
          ),
          for (final tool in _agent.tools)
            _row(
              context,
              _agent.describeTool(tool),
              Align(
                alignment: Alignment.centerRight,
                child: Switch(
                  value: _agentMaster && _enabledTools.contains(tool),
                  onChanged: _agentMaster ? (v) => _toggleTool(tool, v) : null,
                ),
              ),
              labelWidth: 260,
            ),
          _row(
            context,
            '隐私遮挡',
            Align(
              alignment: Alignment.centerRight,
              child: Switch(
                value: _desensitize,
                onChanged: _toggleDesensitize,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(140, 0, 0, 10),
            child: Text('手机号、证件号等信息默认遮挡。',
                style: TextStyle(fontSize: 11, color: p.fg2)),
          ),
          _row(
            context,
            '撤销授权',
            YzButton('全部关闭',
                variant: YzButtonVariant.outline,
                size: YzButtonSize.sm,
                onPressed: _revokeAll),
          ),
        ]),
        _section(context, '维护与诊断', [
          _row(
            context,
            '本机档案库',
            Text(c.db.path,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.fg1)),
          ),
          _row(
            context,
            '重新整理',
            YzButton('重新读取',
                variant: YzButtonVariant.outline,
                size: YzButtonSize.sm,
                onPressed: c.busy ? null : c.reloadAll),
          ),
          _row(context, '最近任务', const YzTaskCenterSection()),
          _row(context, '本机备份', const YzBackupSection()),
          _row(
            context,
            '关于与免责声明',
            YzButton('前往「关于」页',
                variant: YzButtonVariant.ghost,
                size: YzButtonSize.sm,
                onPressed: () => c.setModule(YzModule.about)),
          ),
          _row(
            context,
            '技术详情',
            YzButton(_tech ? '收起' : '查看技术详情',
                icon: Icons.expand_more,
                variant: YzButtonVariant.ghost,
                size: YzButtonSize.sm,
                onPressed: () => setState(() => _tech = !_tech)),
          ),
          if (_tech)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: YzCard(
                color: p.bg1,
                radius: p.radiusXs,
                padding: const EdgeInsets.all(12),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldRow(
                    context,
                    '图片还原密钥',
                    _xor,
                    hint: '只用于把微信图片还原成可看的图',
                    obscure: true,
                  ),
                  _fieldRow(
                    context,
                    '图片辅助密钥',
                    _aes,
                    hint: '可选，按微信版本填写',
                    obscure: true,
                  ),
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: c.core.db.getReadonlyReports(c.profileId, limit: 1),
                    builder: (context, snap) {
                      final r = snap.data?.isNotEmpty == true
                          ? snap.data!.first
                          : null;
                      return SelectableText(
                        'profile_id: ${c.profileId}\n'
                        'database_mode: $_mode\n'
                        'connected: ${c.connected}\n'
                        'sessions: ${c.sessions.length}\n'
                        'contacts: ${c.contacts.length}\n'
                        'library_items: ${c.libraryItems.length}\n'
                        'workspace_db: ${c.db.path}\n'
                        'readonly_last_equal: ${r == null ? '未核对' : r['equal'] == 1}\n'
                        'readonly_last_hash: ${r == null ? '' : r['before_hash']}',
                        style:
                            TextStyle(fontSize: 11, color: p.fg1, height: 1.7),
                      );
                    },
                  ),
                ],
              ),
              ),
            ),
        ]),
      ],
    );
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
      {double labelWidth = 140}) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(label,
                style: TextStyle(fontSize: 12, color: p.fg1)),
          ),
          Expanded(child: value),
        ],
      ),
    );
  }

  Widget _fieldRow(
    BuildContext context,
    String label,
    TextEditingController ctrl, {
    String? hint,
    bool obscure = false,
    VoidCallback? pick,
  }) {
    return _row(
      context,
      label,
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: ctrl,
              obscureText: obscure,
              decoration: yzInputDecoration(context.yz, hintText: hint),
            ),
          ),
          if (pick != null) ...[
            const SizedBox(width: 8),
            YzButton('选择',
                variant: YzButtonVariant.outline,
                size: YzButtonSize.sm,
                onPressed: pick),
          ],
        ],
      ),
    );
  }
}
