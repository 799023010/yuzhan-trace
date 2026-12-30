// 好友卡片浮层与通讯录详情弹窗：微信资料只读，本机备注/标签/备忘只写侧车
import 'package:flutter/material.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';

class YzContactPopover extends StatelessWidget {
  const YzContactPopover({
    super.key,
    required this.contact,
    required this.controller,
    this.onOpenFull,
  });

  final YzContactInfo contact;
  final YuzhanController controller;
  final VoidCallback? onOpenFull;

  static Future<void> show(
    BuildContext context, {
    required Offset anchor,
    required YzContactInfo contact,
    required YuzhanController controller,
  }) {
    final overlay = Overlay.of(context);
    final p = context.yz;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => entry.remove(),
              behavior: HitTestBehavior.translucent,
            ),
          ),
          Positioned(
            left: anchor.dx.clamp(8.0, 800.0),
            top: anchor.dy.clamp(8.0, 480.0),
            child: Material(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(p.radiusMd),
                side: BorderSide(color: p.line),
              ),
              child: SizedBox(
                width: 320,
                child: YzContactPopover(
                  contact: contact,
                  controller: controller,
                  onOpenFull: () {
                    entry.remove();
                    YzContactDetailDialog.show(
                      context,
                      contact: contact,
                      controller: controller,
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(entry);
    return Future.value();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = contact;
    final quiet = c.isQuiet;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.bg2,
        borderRadius: BorderRadius.circular(p.radiusMd),
        border: Border.all(color: p.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Avatar(c, 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(
                      '${c.typeText} · ${c.relationText}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.fg1),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (c.nickName.isNotEmpty && c.nickName != c.displayName)
            _line(context, '微信昵称', c.nickName),
          if (c.alias.isNotEmpty) _line(context, '微信号', c.alias),
          if (c.description.isNotEmpty)
            _line(context, '个性签名', c.description, maxLines: 2),
          if (c.memo.isNotEmpty) _line(context, '我记的', c.memo, maxLines: 2),
          if (c.tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                children: [for (final t in c.tags.take(3)) YzTag(t)],
              ),
            ),
          const SizedBox(height: 10),
          if (quiet)
            Text(
              c.typeText == '公众号'
                  ? '微信里有这个公众号，还没有聊天记录。'
                  : '通讯录里有，还没有聊天记录。',
              style: TextStyle(fontSize: 11, color: p.fg1),
            )
          else ...[
            if (c.recentText.isNotEmpty)
              Text(
                '最近：${c.recentText}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.fg1, height: 1.5),
              ),
            const SizedBox(height: 4),
            Text(
              '聊过 ${c.messageCount} 条 · ${c.fileCount} 个文件',
              style: TextStyle(fontSize: 11, color: p.fg2),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: YzButton('查看完整档案',
                    variant: YzButtonVariant.outline,
                    size: quiet ? YzButtonSize.sm : YzButtonSize.md,
                    fullWidth: true,
                    onPressed: onOpenFull),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, String label, String value,
      {int maxLines = 1}) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Text(label,
                style: TextStyle(fontSize: 11, color: p.fg2)),
          ),
          Expanded(
            child: Text(value,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.fg0, height: 1.45)),
          ),
        ],
      ),
    );
  }
}

class YzContactDetailDialog extends StatefulWidget {
  const YzContactDetailDialog({
    super.key,
    required this.contact,
    required this.controller,
  });

  final YzContactInfo contact;
  final YuzhanController controller;

  static Future<void> show(
    BuildContext context, {
    required YzContactInfo contact,
    required YuzhanController controller,
  }) {
    final p = context.yz;
    return showDialog<void>(
      context: context,
      barrierColor: p.overlay,
      builder: (_) => YzContactDetailDialog(
        contact: contact,
        controller: controller,
      ),
    );
  }

  @override
  State<YzContactDetailDialog> createState() => _YzContactDetailDialogState();
}

class _YzContactDetailDialogState extends State<YzContactDetailDialog> {
  late String _tab;
  bool _editing = false;
  late TextEditingController _remark;
  late TextEditingController _tags;
  late TextEditingController _memo;
  late TextEditingController _group;
  late bool _pinned;
  late bool _hidden;

  @override
  void initState() {
    super.initState();
    _tab = widget.contact.isQuiet ? 'profile' : 'sayings';
    _remark = TextEditingController(text: widget.contact.myRemark);
    _tags = TextEditingController(text: widget.contact.tags.join(' '));
    _memo = TextEditingController(text: widget.contact.memo);
    _group = TextEditingController(text: widget.contact.groupNames.join(' '));
    _pinned = widget.contact.pinned;
    _hidden = widget.contact.hidden;
  }

  @override
  void dispose() {
    _remark.dispose();
    _tags.dispose();
    _memo.dispose();
    _group.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = widget.contact;
    final quiet = c.isQuiet;
    final tabs = quiet
        ? <List<String>>[]
        : [
            ['sayings', 'TA 说过什么'],
            ['files', 'TA 发过的文件'],
            ['groups', '共同群'],
          ];
    return Dialog(
      backgroundColor: p.bg2,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.radiusLg),
        side: BorderSide(color: p.line),
      ),
      child: SizedBox(
        width: 600,
        height: 680,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  _Avatar(c, 48),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.displayName,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text(
                          '${c.typeText} · ${c.relationText}',
                          style: TextStyle(fontSize: 12, color: p.fg1),
                        ),
                        if (c.tags.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Wrap(
                              spacing: 6,
                              children: [
                                for (final t in c.tags) YzTag(t),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  YzButton('编辑备注',
                      icon: Icons.edit_outlined,
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => setState(() => _editing = !_editing)),
                  YzIconButton(
                    icon: Icons.close,
                    tooltip: '关闭',
                    size: 18,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.line),
            Expanded(
              child: Column(
                children: [
                  if (_editing) _editForm(context),
                  SizedBox(
                    height: 300,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                      child: _profileSection(context),
                    ),
                  ),
                  if (!quiet) ...[
                    Divider(height: 1, color: p.line),
                    SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          for (final t in tabs)
                            Expanded(
                              child: InkWell(
                                onTap: () => setState(() => _tab = t[0]),
                                child: Center(
                                  child: Text(
                                    t[1],
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _tab == t[0]
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                      color: _tab == t[0]
                                          ? p.brandFunc
                                          : p.fg1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: p.line),
                    Expanded(child: _tabBody(context)),
                  ] else
                    Expanded(
                      child: YzEmpty(
                        '这里暂时只有资料',
                        desc: c.typeText == '公众号'
                            ? '微信里有这个公众号，但这份记录里还没有聊天或文件。'
                            : '通讯录里有${c.displayName}，但这份记录里还没有 TA 的聊天、文件和共同群。',
                        icon: Icons.perm_contact_calendar_outlined,
                        action: YzButton('写一句备忘',
                            variant: YzButtonVariant.outline,
                            size: YzButtonSize.sm,
                            onPressed: () => setState(() => _editing = true)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _editForm(BuildContext context) {
    final p = context.yz;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      color: p.bg1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('我在这里记的',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _remark,
            decoration: const InputDecoration(hintText: '我的备注（只在这台电脑上显示）'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _tags,
            decoration: const InputDecoration(hintText: '标签，用空格分开'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _memo,
            decoration: const InputDecoration(hintText: '一句备忘'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _group,
            decoration: const InputDecoration(hintText: '分组，用空格分开（可留空）'),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 14,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                      value: _pinned,
                      onChanged: (v) =>
                          setState(() => _pinned = v ?? false)),
                  Text('置顶', style: TextStyle(fontSize: 12, color: p.fg0)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                      value: _hidden,
                      onChanged: (v) =>
                          setState(() => _hidden = v ?? false)),
                  Text('在通讯录里隐藏',
                      style: TextStyle(fontSize: 12, color: p.fg0)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('只存在这台电脑上，不会改动你的微信资料。',
                  style: TextStyle(fontSize: 11, color: p.fg2)),
              const Spacer(),
              YzButton('取消',
                  variant: YzButtonVariant.ghost,
                  onPressed: () => setState(() => _editing = false)),
              YzButton('保存',
                onPressed: () async {
                  final groups = _group.text
                      .trim()
                      .split(RegExp(r'\s+'))
                      .where((s) => s.isNotEmpty)
                      .toList();
                  await widget.controller.updateContactProfile(
                    widget.contact.key,
                    myRemark: _remark.text.trim(),
                    tags: _tags.text.trim().split(RegExp(r'\s+')),
                    memo: _memo.text.trim(),
                    pinned: _pinned,
                    hidden: _hidden,
                    group: groups.isEmpty ? null : groups.first,
                    clearGroups: true,
                  );
                  if (context.mounted) {
                    if (_hidden) {
                      Navigator.pop(context);
                      yzToast(context, '已隐藏，可在「已隐藏」里找回');
                    } else {
                      setState(() => _editing = false);
                      yzToast(context, '备注已保存，只在这台电脑上生效');
                    }
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title, {String? sub}) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(title,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          if (sub != null) ...[
            const SizedBox(width: 6),
            Text(sub, style: TextStyle(fontSize: 11, color: p.fg2)),
          ],
        ],
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v, {bool mono = false}) {
    final p = context.yz;
    if (v.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 76, child: Text(k, style: TextStyle(fontSize: 11, color: p.fg2))),
          Expanded(
            child: SelectableText(
              v,
              style: TextStyle(
                  fontSize: 11,
                  color: p.fg0,
                  fontFamily: mono ? 'Consolas' : null,
                  height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileSection(BuildContext context) {
    final p = context.yz;
    final c = widget.contact;
    final c0 = c.contact;
    final wx = <Widget>[
      if (c0 != null) ...[
        _kv(context, '微信备注', c0.remark),
        _kv(context, '微信昵称', c0.nickName),
        _kv(context, '微信号', c0.alias, mono: true),
        _kv(context, '个性签名', c0.description),
        _kv(
            context,
            '拼音写法',
            [c0.remarkQuanPin, c0.quanPin, c0.pinYinInitial]
                .where((s) => s.isNotEmpty)
                .join(' · ')),
        _kv(context, '联系人类型', c.typeText),
        _kv(context, '关系', c.relationText),
        _kv(context, '出现在', c.sourceText),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, '微信里的资料', sub: '只读，不改动微信'),
        ...wx.where((w) => w is! SizedBox),
        const SizedBox(height: 14),
        _sectionTitle(context, '我在这里记的', sub: '只存在这台电脑上'),
        _kv(context, '我的备注', c.myRemark),
        _kv(context, '标签', c.tags.join(' · ')),
        _kv(context, '一句备忘', c.memo),
        if (!c.isQuiet) ...[
          const SizedBox(height: 14),
          _sectionTitle(context, '互动概览', sub: '从聊天记录只读汇总'),
          _kv(context, '最近互动', c.lastAt),
          if (c.groupNames.isNotEmpty)
            _kv(context, '共同群', '${c.groupNames.length} 个'),
          _kv(context, '记录', '聊过 ${c.messageCount} 条 · ${c.fileCount} 个文件'),
          if (c.recentText.isNotEmpty) _kv(context, '最近一句', c.recentText),
        ],
        const SizedBox(height: 6),
        Text('手机号、地区、性别、生日等资料微信本地库里没有，不会显示。',
            style: TextStyle(fontSize: 11, color: p.fg2)),
      ],
    );
  }

  Widget _tabBody(BuildContext context) {
    final p = context.yz;
    final c = widget.contact;
    if (_tab == 'sayings') {
      if (c.sayings.isEmpty) {
        return YzEmpty('还没有找到 TA 说过的话',
            desc: '补进新记录后，这里会自动多起来。', icon: Icons.chat_bubble_outline);
      }
      return ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: c.sayings.length,
        separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
        itemBuilder: (_, i) {
          final s = c.sayings[i];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${s.time} · ${s.session}',
                    style: TextStyle(fontSize: 11, color: p.fg2)),
                const SizedBox(height: 4),
                Text(s.text, style: TextStyle(fontSize: 12, color: p.fg0)),
              ],
            ),
          );
        },
      );
    }
    if (_tab == 'files') {
      if (c.files.isEmpty) {
        return YzEmpty('暂时没有文件',
            desc: 'TA 发过的图片和文件会收在这里。', icon: Icons.folder_open_outlined);
      }
      return ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: c.files.length,
        separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
        itemBuilder: (_, i) => ListTile(
          dense: true,
          leading: Icon(Icons.insert_drive_file_outlined,
              size: 18, color: p.brandFunc),
          title: Text(c.files[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(c.files[i].time,
              style: TextStyle(fontSize: 11, color: p.fg2)),
        ),
      );
    }
    if (c.groupNames.isEmpty) {
      return YzEmpty('还没有共同群', icon: Icons.groups_outlined);
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: c.groupNames.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
      itemBuilder: (_, i) => ListTile(
        dense: true,
        leading: Icon(Icons.group_outlined, size: 18, color: p.fg1),
        title: Text(c.groupNames[i]),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.c, this.size);
  final YzContactInfo c;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.brand10,
        borderRadius: BorderRadius.circular(p.radiusSm),
      ),
      alignment: Alignment.center,
      child: Text(
        c.initial,
        style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.w600,
            color: p.brandFunc),
      ),
    );
  }
}
