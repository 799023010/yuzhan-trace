// 首次使用 / 重新绑定向导：在软件内完成微信目录定位、账号与输出目录选择、
// 密钥获取校验、批量解密与连接，全程无需外部脚本或 Agent。
import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/app_path_service.dart';
import '../services/wechat_setup_service.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/dialogs.dart';

class YzSetupWizard extends StatefulWidget {
  const YzSetupWizard({super.key, this.allowSkip = true});

  final bool allowSkip;

  static Future<bool?> show(
    BuildContext context, {
    required YuzhanController controller,
    bool allowSkip = true,
  }) {
    return yzShowDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ChangeNotifierProvider<YuzhanController>.value(
        value: controller,
        child: YzSetupWizard(allowSkip: allowSkip),
      ),
    );
  }

  @override
  State<YzSetupWizard> createState() => _YzSetupWizardState();
}

class _YzSetupWizardState extends State<YzSetupWizard> {
  static const _steps = [
    '定位微信文件夹',
    '选择账号与存放位置',
    '获取并校验密钥',
    '解密并连接',
  ];

  late final YuzhanController _c;
  late final WechatSetupService _service;

  int _step = 0;
  bool _busy = false;
  bool _detecting = false;
  String _status = '';

  final TextEditingController _rootCtrl = TextEditingController();
  final TextEditingController _outputCtrl = TextEditingController();
  final TextEditingController _keyCtrl = TextEditingController();
  final TextEditingController _xorCtrl = TextEditingController();
  final TextEditingController _aesCtrl = TextEditingController();

  List<WechatRootCandidate> _roots = [];
  List<WechatAccountCandidate> _accounts = [];
  String? _selectedRoot;
  WechatAccountCandidate? _selectedAccount;

  bool _privacyAccepted = false;
  bool? _keyValid;
  String _keyCheckNote = '';
  WechatDecryptProgress? _progress;
  final List<String> _log = [];

  @override
  void initState() {
    super.initState();
    _c = context.read<YuzhanController>();
    _service = WechatSetupService(appState: _c.appState, controller: _c);
    _bootstrap();
  }

  @override
  void dispose() {
    _rootCtrl.dispose();
    _outputCtrl.dispose();
    _keyCtrl.dispose();
    _xorCtrl.dispose();
    _aesCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final cfg = _c.appState.configService;
    _outputCtrl.text = await cfg.getDocumentsPath() ??
        await AppPathService.getDocumentsPath(configService: cfg);
    _keyCtrl.text = await cfg.getDecryptKey() ?? '';
    _xorCtrl.text = await cfg.getImageXorKey() ?? '';
    _aesCtrl.text = await cfg.getImageAesKey() ?? '';
    _privacyAccepted = await cfg.isPrivacyAccepted();
    final savedRoot = await cfg.getDatabasePath();
    if (savedRoot != null && savedRoot.isNotEmpty) {
      _rootCtrl.text = savedRoot;
    }
    if (mounted) setState(() {});
    await _detectRoots();
  }

  void _logLine(String s) {
    if (!mounted) return;
    setState(() {
      _status = s;
      _log.add(s);
      if (_log.length > 80) _log.removeAt(0);
    });
  }

  Future<void> _detectRoots() async {
    setState(() {
      _detecting = true;
      _status = '正在自动查找本机微信文件存储位置…';
    });
    try {
      final roots = await _service.detectRoots();
      if (!mounted) return;
      setState(() {
        _roots = roots;
        _detecting = false;
        if (roots.isNotEmpty && _selectedRoot == null) {
          _selectedRoot = roots.first.path;
          _rootCtrl.text = roots.first.path;
        }
        _status = roots.isEmpty
            ? '没有自动找到微信数据目录，请点「手动选择文件夹」指定微信文件存储位置。'
            : '已找到 ${roots.length} 个候选位置，确认后进入下一步。';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _detecting = false;
          _status = '自动探测失败：$e';
        });
      }
    }
  }

  Future<void> _pickRoot() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择微信文件存储位置（如 D:\\Wechat\\xwechat_files 或某个账号目录）',
    );
    if (dir == null || dir.isEmpty || !mounted) return;
    setState(() {
      _rootCtrl.text = dir;
      _selectedRoot = dir;
      _accounts = [];
      _selectedAccount = null;
      _keyValid = null;
    });
    await _scanAccounts();
  }

  Future<void> _pickOutput() async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择语栈存放解密副本的位置',
    );
    if (dir == null || dir.isEmpty || !mounted) return;
    setState(() => _outputCtrl.text = dir);
  }

  Future<void> _scanAccounts() async {
    final root = _rootCtrl.text.trim();
    if (root.isEmpty || !Directory(root).existsSync()) {
      if (mounted) setState(() => _status = '请先选择存在的微信文件夹');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在扫描账号目录…';
      _accounts = [];
      _selectedAccount = null;
    });
    try {
      final accounts = await _service.scanAccounts(
        root,
        outputDocumentsPath: _outputCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        if (accounts.isNotEmpty) _selectedAccount = accounts.first;
        _busy = false;
        _status = accounts.isEmpty
            ? '这个目录下没有找到包含 db_storage 的微信账号，请重新选择（通常是 xwechat_files 目录）。'
            : '找到 ${accounts.length} 个微信账号，请选择要读取的账号。';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '扫描失败：$e';
        });
      }
    }
  }

  Future<void> _goNext() async {
    if (_step == 0) {
      await _scanAccounts();
      if (_accounts.isEmpty) return;
      setState(() {
        _step = 1;
        _status = '';
      });
    } else if (_step == 1) {
      if (_selectedAccount == null) {
        setState(() => _status = '请先选择一个微信账号');
        return;
      }
      if (!_privacyAccepted) {
        setState(() => _status = '请先勾选隐私说明，再继续');
        return;
      }
      setState(() {
        _step = 2;
        _status = '';
        _keyCheckNote = '';
      });
    } else if (_step == 2) {
      final acc = _selectedAccount;
      if (acc == null) return;
      setState(() {
        _busy = true;
        _status = '正在校验密钥…';
      });
      final ok = await _service.validateKey(acc.dbStoragePath, _keyCtrl.text);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _keyValid = ok;
        _keyCheckNote = ok
            ? '密钥有效，可以用于解密本机微信数据库'
            : '密钥未通过校验，请重新获取或手动粘贴 64 位密钥';
      });
      if (!ok) return;
      setState(() {
        _step = 3;
        _status = '密钥校验通过，可以开始整理或直接使用已有副本';
      });
    }
  }

  Future<bool> _confirmCloseWeChat() async {
    return await yzShowDialog<bool>(
          context: context,
          builder: (dctx) => AlertDialog(
            title: const Text('需要短暂关闭并重启微信'),
            content: const Text(
              '提取数据库密钥需要重启微信并重新扫码登录。微信聊天记录本身不会被改动，密钥只保存在本机语栈配置里。\n\n是否继续？',
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(dctx).pop(false),
                  child: const Text('取消')),
              TextButton(
                  onPressed: () => Navigator.of(dctx).pop(true),
                  child: const Text('继续')),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _autoExtractKey() async {
    setState(() {
      _busy = true;
      _keyValid = null;
      _log.clear();
      _logLine('准备从微信进程获取密钥…');
    });
    try {
      final key = await _service.extractDatabaseKey(
        onProgress: _logLine,
        confirmCloseWeChat: _confirmCloseWeChat,
      );
      if (key == null) {
        if (mounted) setState(() => _status = '已取消获取密钥');
        return;
      }
      if (!mounted) return;
      setState(() => _keyCtrl.text = key);
      final acc = _selectedAccount;
      if (acc != null) {
        final ok = await _service.validateKey(acc.dbStoragePath, key);
        if (mounted) {
          setState(() {
            _keyValid = ok;
            _keyCheckNote = ok ? '自动获取的密钥校验通过' : '密钥校验未通过，请重试';
            _status = ok ? '密钥校验通过，可以进入下一步' : '密钥校验未通过';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = '获取密钥失败：$e';
          _keyValid = false;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _autoExtractImageKeys() async {
    final acc = _selectedAccount;
    if (acc == null) return;
    setState(() {
      _busy = true;
      _status = '正在获取图片密钥（可选）…';
    });
    try {
      final res = await _service.extractImageKeys(
        rootPath: _rootCtrl.text.trim(),
        wxid: acc.wxid,
        onProgress: _logLine,
      );
      if (!mounted) return;
      setState(() {
        if (res.xorKey != null) _xorCtrl.text = res.xorKey!;
        if (res.aesKey != null) _aesCtrl.text = res.aesKey!;
        _status = res.xorKey != null && res.aesKey != null
            ? '图片密钥已获取'
            : '图片密钥获取失败：${res.error ?? "未知原因"}（不影响聊天记录读取）';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish({required bool decrypt}) async {
    final acc = _selectedAccount;
    if (acc == null) return;
    final root = _rootCtrl.text.trim();
    final output = _outputCtrl.text.trim();
    final key = _keyCtrl.text.trim();
    if (output.isEmpty) {
      setState(() => _status = '请选择语栈存放解密副本的位置');
      return;
    }
    setState(() {
      _busy = true;
      _log.clear();
      _progress = null;
      _status = decrypt ? '开始解密数据库…' : '正在连接已有解密副本…';
    });
    try {
      if (decrypt) {
        await _service.decryptAll(
          account: acc,
          hexKey: key,
          outputDocumentsPath: output,
          skipExisting: true,
          onProgress: (pg) {
            _progress = pg;
            _logLine('[${pg.current}/${pg.total}] ${pg.fileName} · ${pg.message}');
          },
        );
      }
      _logLine('正在保存配置并连接语栈…');
      await _service.applyAndConnect(
        databasePath: root,
        outputDocumentsPath: output,
        account: acc,
        hexKey: key,
        imageXorKey: _xorCtrl.text.trim(),
        imageAesKey: _aesCtrl.text.trim(),
        privacyAccepted: _privacyAccepted,
      );
      if (!mounted) return;
      _logLine('连接成功，好友、头像与聊天记录即将加载');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = '失败：$e';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
      child: Material(
        color: p.bg2,
        borderRadius: BorderRadius.circular(p.radiusLg),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 780,
          height: 640,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(context, p),
              Divider(height: 1, color: p.line),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
                  child: _body(context, p),
                ),
              ),
              Divider(height: 1, color: p.line),
              _footer(context, p),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, YuzhanPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 20, 14),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: p.brand10,
              borderRadius: BorderRadius.circular(p.radiusSm),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.manage_accounts_outlined,
                size: 19, color: p.brandFunc),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('把本机微信记录接进语栈',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('第 ${_step + 1} / 4 步 · ${_steps[_step]}',
                    style: TextStyle(fontSize: 11, color: p.fg2)),
              ],
            ),
          ),
          if (widget.allowSkip && !_busy)
            YzButton('稍后再设置',
                variant: YzButtonVariant.ghost,
                size: YzButtonSize.sm,
                onPressed: () => Navigator.of(context).pop(false)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, YuzhanPalette p) {
    switch (_step) {
      case 0:
        return _stepRoot(context, p);
      case 1:
        return _stepAccount(context, p);
      case 2:
        return _stepKey(context, p);
      default:
        return _stepDecrypt(context, p);
    }
  }

  Widget _stepRoot(BuildContext context, YuzhanPalette p) {
    return ListView(
      children: [
        Text('语栈会自动读取微信 4.x 在本机保存的聊天数据库。先确认微信文件存储在哪里：',
            style: TextStyle(fontSize: 12, color: p.fg1, height: 1.6)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.bg1,
            borderRadius: BorderRadius.circular(p.radiusSm),
            border: Border.all(color: p.line),
          ),
          child: Text(
            '找不到的话，打开微信 → 左下角「三」→ 设置 → 文件管理 → 打开文件夹，'
            '再往上找到 xwechat_files 目录；也可以直接在下方手动选择。',
            style: TextStyle(fontSize: 11, color: p.fg1, height: 1.7),
          ),
        ),
        const SizedBox(height: 14),
        _label('自动探测到的位置'),
        const SizedBox(height: 6),
        if (_detecting)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_roots.isEmpty)
          Text('未探测到候选目录，请手动选择。',
              style: TextStyle(fontSize: 11, color: p.fg2))
        else
          ..._roots.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _selectCard(
                  p,
                  selected: _selectedRoot == r.path,
                  title: r.path,
                  subtitle: '${r.source} · ${r.accountCount} 个账号',
                  onTap: () => setState(() {
                    _selectedRoot = r.path;
                    _rootCtrl.text = r.path;
                  }),
                ),
              )),
        const SizedBox(height: 12),
        _label('或手动选择 / 输入路径'),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _rootCtrl,
                onChanged: (v) => setState(() => _selectedRoot = v.trim()),
                style: TextStyle(fontSize: 12, color: p.fg0),
                decoration: yzInputDecoration(p,
                    hintText: '例如 D:\\Wechat\\xwechat_files'),
              ),
            ),
            const SizedBox(width: 8),
            YzButton('浏览…',
                icon: Icons.folder_open_outlined,
                variant: YzButtonVariant.outline,
                onPressed: _pickRoot),
            const SizedBox(width: 8),
            YzButton('重新探测',
                variant: YzButtonVariant.ghost,
                onPressed: _detectRoots),
          ],
        ),
        const SizedBox(height: 12),
        Text(_status,
            style: TextStyle(fontSize: 11, color: p.fg1, height: 1.5)),
      ],
    );
  }

  Widget _stepAccount(BuildContext context, YuzhanPalette p) {
    return ListView(
      children: [
        _label('选择要读取的微信账号'),
        const SizedBox(height: 6),
        if (_busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_accounts.isEmpty)
          Text(_status, style: TextStyle(fontSize: 11, color: p.fg2))
        else
          ..._accounts.map((a) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _selectCard(
                  p,
                  selected: _selectedAccount?.dbStoragePath == a.dbStoragePath,
                  title: a.accountDirName,
                  subtitle: '微信 ID ${a.wxid} · ${a.dbCount} 个库 · ${a.sizeText}',
                  trailing: a.hasDecryptedCopy
                      ? YzBadge('已有解密副本', variant: YzBadgeVariant.green)
                      : null,
                  onTap: () => setState(() {
                    _selectedAccount = a;
                    _keyValid = null;
                  }),
                ),
              )),
        const SizedBox(height: 10),
        _label('解密副本存放在哪里（语栈自己用，不改微信原件）'),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _outputCtrl,
                style: TextStyle(fontSize: 12, color: p.fg0),
                decoration: yzInputDecoration(p,
                    hintText: '默认使用本机文档目录'),
              ),
            ),
            const SizedBox(width: 8),
            YzButton('浏览…',
                variant: YzButtonVariant.outline,
                onPressed: _pickOutput),
          ],
        ),
        if (_selectedAccount != null) ...[
          const SizedBox(height: 6),
          Text(
            '解密后的数据库将保存在：${_outputCtrl.text.trim()}\\EchoTrace\\${_selectedAccount!.wxid}',
            style: TextStyle(fontSize: 11, color: p.fg2),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: _privacyAccepted,
              onChanged: (v) => setState(() => _privacyAccepted = v ?? false),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '我已知晓：语栈仅在本机只读整理微信聊天记录与头像，不会修改或上传微信原件；'
                  '解密密钥仅保存在本机配置中，用于离线读取。',
                  style: TextStyle(fontSize: 11, color: p.fg1, height: 1.6),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(_status, style: TextStyle(fontSize: 11, color: p.fg1)),
      ],
    );
  }

  Widget _stepKey(BuildContext context, YuzhanPalette p) {
    return ListView(
      children: [
        Text('微信 4.x 的数据库是加密的，需要拿到本机密钥后才能整理。你可以让语栈自动获取，'
            '也可以自己粘贴已有的 64 位密钥。',
            style: TextStyle(fontSize: 12, color: p.fg1, height: 1.6)),
        const SizedBox(height: 12),
        Row(
          children: [
            YzButton('自动从微信获取密钥',
                icon: Icons.vpn_key_outlined,
                onPressed: _busy ? null : _autoExtractKey),
            const SizedBox(width: 8),
            YzButton('获取图片密钥（可选）',
                variant: YzButtonVariant.outline,
                onPressed: _busy ? null : _autoExtractImageKeys),
          ],
        ),
        const SizedBox(height: 10),
        _label('数据库密钥（64 位十六进制）'),
        const SizedBox(height: 6),
        TextField(
          controller: _keyCtrl,
          obscureText: false,
          style: TextStyle(fontSize: 12, color: p.fg0),
          decoration: yzInputDecoration(p, hintText: '粘贴 64 位 hex 密钥'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            YzButton('校验密钥',
                variant: YzButtonVariant.outline,
                size: YzButtonSize.sm,
                onPressed: _busy
                    ? null
                    : () async {
                        final acc = _selectedAccount;
                        if (acc == null) return;
                        setState(() => _busy = true);
                        final ok = await _service.validateKey(
                            acc.dbStoragePath, _keyCtrl.text);
                        if (!mounted) return;
                        setState(() {
                          _busy = false;
                          _keyValid = ok;
                          _keyCheckNote = ok
                              ? '密钥有效，可以用于解密本机微信数据库'
                              : '密钥未通过校验，请重新获取或手动粘贴 64 位密钥';
                        });
                      }),
            const SizedBox(width: 10),
            if (_keyValid != null)
              YzBadge(_keyValid! ? '校验通过' : '校验未通过',
                  variant: _keyValid!
                      ? YzBadgeVariant.green
                      : YzBadgeVariant.destructive),
          ],
        ),
        if (_keyCheckNote.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(_keyCheckNote,
              style: TextStyle(
                  fontSize: 11,
                  color: _keyValid == true ? p.brandFunc : p.destructive)),
        ],
        const SizedBox(height: 14),
        _label('图片密钥（可选，用于查看聊天图片原件）'),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _xorCtrl,
                style: TextStyle(fontSize: 12, color: p.fg0),
                decoration: yzInputDecoration(p, hintText: 'XOR 密钥'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _aesCtrl,
                style: TextStyle(fontSize: 12, color: p.fg0),
                decoration: yzInputDecoration(p, hintText: 'AES 密钥'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(_status,
            style: TextStyle(fontSize: 11, color: p.fg1, height: 1.5)),
        if (_log.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.bg1,
              borderRadius: BorderRadius.circular(p.radiusSm),
            ),
            height: 86,
            child: ListView(
              children: [for (final l in _log.skip(_log.length > 8 ? _log.length - 8 : 0)) Text(l, style: TextStyle(fontSize: 10, color: p.fg2))],
            ),
          ),
        ],
      ],
    );
  }

  Widget _stepDecrypt(BuildContext context, YuzhanPalette p) {
    final acc = _selectedAccount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        YzCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('准备就绪',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              _kv('微信文件位置', _rootCtrl.text.trim()),
              _kv('读取账号', acc?.accountDirName ?? ''),
              _kv('解密副本位置',
                  '${_outputCtrl.text.trim()}\\EchoTrace\\${acc?.wxid ?? ''}'),
              _kv('密钥状态', _keyValid == true ? '已校验' : '未校验（将直接尝试）'),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_progress != null) ...[
          Text(
            '正在整理 ${_progress!.current} / ${_progress!.total}：${_progress!.fileName}',
            style: TextStyle(fontSize: 11, color: p.fg1),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: _progress!.ratio,
              minHeight: 8,
              backgroundColor: p.bg3,
              color: p.brandSafe,
            ),
          ),
          const SizedBox(height: 12),
        ],
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.bg1,
              borderRadius: BorderRadius.circular(p.radiusSm),
              border: Border.all(color: p.line),
            ),
            child: _log.isEmpty
                ? Text(
                    '点下方按钮后，这里会实时显示每一份数据库的整理进度。\n'
                    '已有解密副本会自动跳过，不会重复解密。',
                    style: TextStyle(fontSize: 11, color: p.fg2, height: 1.7),
                  )
                : ListView(
                    children: [
                      for (final l in _log)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(l,
                              style: TextStyle(fontSize: 10, color: p.fg1)),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 10),
        Text(_status,
            style: TextStyle(fontSize: 11, color: p.fg1, height: 1.5)),
      ],
    );
  }

  Widget _kv(String k, String v) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
              width: 96,
              child: Text(k, style: TextStyle(fontSize: 11, color: p.fg2))),
          Expanded(
            child: Text(v,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.fg0)),
          ),
        ],
      ),
    );
  }

  Widget _label(String s) {
    final p = context.yz;
    return Text(s,
        style: TextStyle(
            fontSize: 11, fontWeight: FontWeight.w600, color: p.fg1));
  }

  Widget _selectCard(
    YuzhanPalette p, {
    required bool selected,
    required String title,
    required String subtitle,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(p.radiusSm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? p.brand10 : p.bg1,
            borderRadius: BorderRadius.circular(p.radiusSm),
            border: Border.all(color: selected ? p.brandSafe : p.line),
          ),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 16,
                color: selected ? p.brandFunc : p.fg2,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.fg0)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: p.fg2)),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, YuzhanPalette p) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Row(
        children: [
          if (_step > 0)
            YzButton('上一步',
                variant: YzButtonVariant.outline,
                onPressed: _busy ? null : () => setState(() => _step--)),
          const Spacer(),
          if (_step < 3) ...[
            YzButton('下一步',
                onPressed: _busy ? null : _goNext),
          ] else ...[
            if (_selectedAccount?.hasDecryptedCopy == true && !_busy)
              YzButton('已有副本，直接连接',
                  variant: YzButtonVariant.outline,
                  onPressed: () => _finish(decrypt: false)),
            const SizedBox(width: 8),
            YzButton('开始解密并连接',
                icon: Icons.lock_open_outlined,
                onPressed: _busy ? null : () => _finish(decrypt: true)),
          ],
        ],
      ),
    );
  }
}
