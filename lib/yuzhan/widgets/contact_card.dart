// 好友卡片弹窗与通讯录详情弹窗：微信资料只读（含 extra_buffer 扩展与本地头像），本机备注/标签/备忘只写侧车
import 'package:flutter/material.dart';
import '../../models/message.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../services/wechat_group_service.dart';
import 'yz_avatar.dart';
import 'contact_media_row.dart';
import '../theme/dialogs.dart';

/// 全局统一入口：按 username 打开好友卡片（所有聊天/图片/文件头像点击共用）
class YzContactCardLauncher {
  YzContactCardLauncher._();

  static Future<void> openByUsername(
    BuildContext context, {
    required YuzhanController controller,
    required String username,
    String fallbackName = '',
  }) async {
    if (username.isEmpty) return;
    final info = await controller.ensureContactInfo(
      username,
      fallbackName: fallbackName,
    );
    if (!context.mounted) return;
    await yzShowDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (_) => YzContactCardDialog(
        contact: info,
        controller: controller,
      ),
    );
  }
}

class YzContactCardDialog extends StatelessWidget {
  const YzContactCardDialog({
    super.key,
    required this.contact,
    required this.controller,
  });

  final YzContactInfo contact;
  final YuzhanController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Material(
        color: p.bg2,
        elevation: 12,
        shadowColor: Colors.black.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(p.radiusLg),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 460,
          height: 600,
          child: YzContactPopover(
            contact: contact,
            controller: controller,
            onClose: () => Navigator.of(context).pop(),
            onOpenFull: () {
              Navigator.of(context).pop();
              YzContactDetailDialog.show(
                context,
                contact: contact,
                controller: controller,
              );
            },
          ),
        ),
      ),
    );
  }
}

class YzContactPopover extends StatefulWidget {
  const YzContactPopover({
    super.key,
    required this.contact,
    required this.controller,
    this.onOpenFull,
    this.onClose,
  });

  final YzContactInfo contact;
  final YuzhanController controller;
  final VoidCallback? onOpenFull;
  final VoidCallback? onClose;

  /// 兼容旧调用：以居中卡片弹窗展示（含真实最近聊天）
  static Future<void> show(
    BuildContext context, {
    required Offset anchor,
    required YzContactInfo contact,
    required YuzhanController controller,
  }) {
    return yzShowDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.28),
      builder: (_) => YzContactCardDialog(
        contact: contact,
        controller: controller,
      ),
    );
  }

  @override
  State<YzContactPopover> createState() => _YzContactPopoverState();
}

class _YzContactPopoverState extends State<YzContactPopover> {
  late Future<YzContactActivity> _future;
  String _tab = 'recent';

  @override
  void initState() {
    super.initState();
    _future = widget.controller.loadContactActivity(widget.contact.key);
  }

  void _reload() {
    setState(() {
      _future = widget.controller.loadContactActivity(widget.contact.key);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = widget.contact;
    final c0 = c.contact;
    final isGroup = c.key.toLowerCase().contains('@chatroom');
    final group = widget.controller.groups[c.key];
    final myGroups = widget.controller.groupMemberships[c.key] ?? const <String>[];
    final wxidText = c.alias.isNotEmpty
        ? c.alias
        : (c.key.contains('@') ? '' : c.key);
    return Container(
      decoration: BoxDecoration(
        color: p.bg2,
        border: Border.all(color: p.line),
        borderRadius: BorderRadius.circular(p.radiusLg),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                YzAvatar(
                  bytes: widget.controller.avatarBytesFor(c.key),
                  imageUrl: c.avatarUrl,
                  name: c.displayName,
                  size: 52,
                  radius: 10,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: p.fg0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          YzBadge(c.typeText, variant: YzBadgeVariant.outline),
                          if (c.relationText != c.typeText)
                            YzBadge(c.relationText,
                                variant: YzBadgeVariant.green),
                          if (isGroup && group != null)
                            YzBadge('${group.memberCount} 位成员',
                                variant: YzBadgeVariant.green),
                        ],
                      ),
                      if (c.region.isNotEmpty || c.gender.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            [c.region, c.gender]
                                .where((s) => s.isNotEmpty)
                                .join(' · '),
                            style: TextStyle(fontSize: 12, color: p.fg1),
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.onClose != null)
                  YzIconButton(
                    icon: Icons.close,
                    tooltip: '关闭',
                    size: 18,
                    onPressed: widget.onClose,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (c.nickName.isNotEmpty && c.nickName != c.displayName)
                  _line(context, '微信昵称', c.nickName),
                if (wxidText.isNotEmpty) _line(context, '微信号', wxidText, mono: true),
                if (c0 != null && c0.remark.isNotEmpty && c0.remark != c.displayName)
                  _line(context, '微信备注', c0.remark),
                if (c.signature.isNotEmpty)
                  _line(context, '个性签名', c.signature, maxLines: 2),
                if (c.wechatTags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 58,
                          child: Text('微信标签',
                              style: TextStyle(fontSize: 11, color: p.fg2)),
                        ),
                        Expanded(
                          child: Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              for (final t in c.wechatTags.take(5))
                                YzTag(t),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (c.tags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 58,
                          child: Text('本地标签',
                              style: TextStyle(fontSize: 11, color: p.fg2)),
                        ),
                        Expanded(
                          child: Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [for (final t in c.tags.take(4)) YzTag(t)],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: YzTabs<String>(
                options: [
                  ('recent', '最近聊天'),
                  if (isGroup) ('members', '群成员'),
                  if (!isGroup && myGroups.isNotEmpty)
                    ('groups', '所在微信群'),
                  ('files', '图片与文件'),
                  ('profile', '全部资料'),
                ],
                value: _tab,
                onChanged: (v) => setState(() => _tab = v),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: p.line),
          Expanded(
            child: FutureBuilder<YzContactActivity>(
              future: _future,
              builder: (context, snap) {
                final data = snap.data;
                if (data == null) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(height: 10),
                        Text('正在读取最近聊天…',
                            style: TextStyle(fontSize: 12, color: p.fg2)),
                      ],
                    ),
                  );
                }
                if (_tab == 'profile') return _allProfile(context, c);
                if (_tab == 'members' && group != null) {
                  return _groupMembersList(context, c, group);
                }
                if (_tab == 'groups') {
                  return _myGroupsList(context, c, myGroups);
                }
                if (_tab == 'files') {
                  return _mediaList(context, c, data);
                }
                return _recentList(context, c, data);
              },
            ),
          ),
          Divider(height: 1, color: p.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            child: FutureBuilder<YzContactActivity>(
              future: _future,
              builder: (context, snap) {
                final canChat = snap.data?.hasDirectSession ??
                    c.recentText.isNotEmpty;
                return Row(
                  children: [
                    Expanded(
                      child: YzButton(
                        canChat ? '打开会话' : '无单聊会话',
                        icon: canChat
                            ? Icons.chat_bubble_outline
                            : Icons.info_outline,
                        variant: canChat
                            ? YzButtonVariant.primary
                            : YzButtonVariant.secondary,
                        size: YzButtonSize.sm,
                        fullWidth: true,
                        onPressed: canChat
                            ? () async {
                                Navigator.of(context).pop();
                                await widget.controller
                                    .openContactChat(c.key);
                              }
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: YzButton(
                        '完整档案',
                        variant: YzButtonVariant.outline,
                        size: YzButtonSize.sm,
                        fullWidth: true,
                        onPressed: widget.onOpenFull ??
                            () => YzContactDetailDialog.show(
                                  context,
                                  contact: c,
                                  controller: widget.controller,
                                ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _recentList(
      BuildContext context, YzContactInfo c, YzContactActivity data) {
    final p = context.yz;
    if (data.error != null) {
      return YzEmpty('最近聊天读取失败',
          desc: data.error, icon: Icons.error_outline);
    }
    if (data.recentMessages.isEmpty) {
      return YzEmpty(
        '还没有找到和 TA 的聊天',
        desc: data.hasDirectSession
            ? '这个单聊里暂时没有消息。'
            : '通讯录或群成员里有这个人，但没有找到 TA 最近的发言。',
        icon: Icons.chat_bubble_outline,
        action: canOpenChat(data)
            ? YzButton('打开会话',
                variant: YzButtonVariant.outline,
                size: YzButtonSize.sm,
                onPressed: () async {
                  widget.onClose?.call();
                  await widget.controller.openContactChat(c.key);
                })
            : null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
          child: Row(
            children: [
              Text(
                data.hasDirectSession
                    ? '单聊共 ${data.messageCount} 条 · 最近 ${data.recentMessages.length} 条（新→旧）'
                    : 'TA 最近的发言（跨群聊/会话）',
                style: TextStyle(fontSize: 11, color: p.fg2),
              ),
              const Spacer(),
              InkWell(
                onTap: _reload,
                child: Icon(Icons.refresh, size: 14, color: p.fg2),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
            itemCount: data.recentMessages.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final m = data.recentMessages[i];
              final senderId = m.isSend == 1
                  ? (m.myWxid ?? '')
                  : (m.senderUsername ?? '');
              final senderName = m.isSend == 1
                  ? '我'
                  : (senderId.isNotEmpty
                      ? widget.controller.contactDisplayName(senderId)
                      : c.displayName);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  YzAvatar(
                    bytes: widget.controller.avatarBytesFor(senderId),
                    imageUrl: widget.controller.avatarUrlFor(senderId),
                    name: senderName,
                    size: 28,
                    radius: 5,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$senderName · ${_fmtTime(m.createTimeDt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10, color: p.fg2),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: m.isSend == 1 ? p.mineBubble : p.bg1,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            m.displayContent.isEmpty
                                ? m.lastMessageTypeDescriptionFallback
                                : m.displayContent,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12, color: p.fg0, height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  bool canOpenChat(YzContactActivity data) => data.hasDirectSession;

  Widget _mediaList(
      BuildContext context, YzContactInfo c, YzContactActivity data) {
    final p = context.yz;
    final items = data.mediaMessages.isNotEmpty
        ? data.mediaMessages
        : const <Message>[];
    if (items.isEmpty) {
      return YzEmpty('最近记录里还没有图片或文件',
          desc: '打开完整会话可浏览更早的文件与图片。',
          icon: Icons.folder_open_outlined);
    }
    final ctrl = widget.controller;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
      itemBuilder: (_, i) => YzContactMediaRow(
        message: items[i],
        controller: ctrl,
        allMessages: items,
        contactKey: c.key,
        timeLabel: _fmtTime(items[i].createTimeDt),
        sessionId: data.hasDirectSession ? c.key : '',
      ),
    );
  }

  /// 群成员列表：非好友群成员归档在这里展示，点击可查看其资料与群内发言
  Widget _groupMembersList(
      BuildContext context, YzContactInfo c, YzWechatGroup group) {
    final p = context.yz;
    final ctrl = widget.controller;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
      itemCount: group.memberUsernames.length,
      separatorBuilder: (_, __) => Divider(height: 1, color: p.line),
      itemBuilder: (_, i) {
        final m = group.memberUsernames[i];
        final isFriend = ctrl.contacts.containsKey(m);
        final name = ctrl.contactDisplayName(m);
        return InkWell(
          onTap: () => YzContactCardLauncher.openByUsername(
            context,
            controller: ctrl,
            username: m,
            fallbackName: name,
          ),
          borderRadius: BorderRadius.circular(p.radiusXs),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                YzAvatar(
                  bytes: ctrl.avatarBytesFor(m),
                  imageUrl: ctrl.avatarUrlFor(m),
                  name: name,
                  size: 32,
                  radius: p.radiusXs,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: p.fg0)),
                      const SizedBox(height: 2),
                      Text(
                        ctrl.groupMemberNames[m] != null &&
                                ctrl.groupMemberNames[m] != name
                            ? '${ctrl.groupMemberNames[m]} · ${isFriend ? '好友' : '群成员'}'
                            : (isFriend ? '通讯录好友' : '群成员（非好友）'),
                        style: TextStyle(fontSize: 10, color: p.fg2),
                      ),
                    ],
                  ),
                ),
                if (!isFriend)
                  YzBadge('群成员', variant: YzBadgeVariant.outline),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 某人所在的微信群列表
  Widget _myGroupsList(
      BuildContext context, YzContactInfo c, List<String> groupKeys) {
    final p = context.yz;
    final ctrl = widget.controller;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
      itemCount: groupKeys.length,
      separatorBuilder: (_, __) => Divider(height: 1, color: p.line),
      itemBuilder: (_, i) {
        final key = groupKeys[i];
        final g = ctrl.groups[key];
        final name = g?.name ?? ctrl.contactDisplayName(key);
        return InkWell(
          onTap: () => YzContactCardLauncher.openByUsername(
            context,
            controller: ctrl,
            username: key,
            fallbackName: name,
          ),
          borderRadius: BorderRadius.circular(p.radiusXs),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                YzAvatar(
                  bytes: ctrl.avatarBytesFor(key),
                  imageUrl: ctrl.avatarUrlFor(key),
                  name: name,
                  size: 32,
                  radius: p.radiusXs,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: p.fg0)),
                      const SizedBox(height: 2),
                      Text('${g?.memberCount ?? 0} 位成员 · ${g?.shortId ?? ''}',
                          style: TextStyle(fontSize: 10, color: p.fg2)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, size: 16, color: p.fg2),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _allProfile(BuildContext context, YzContactInfo c) {
    final p = context.yz;
    final c0 = c.contact;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kv('微信昵称', c0?.nickName ?? c.nickName),
          _kv('微信备注', c0?.remark ?? ''),
          _kv('微信号', c.alias),
          _kv('内部账号', c.key),
          _kv('地区', c.region),
          _kv('性别', c.gender),
          _kv('个性签名', c.signature),
          _kv('微信标签', c.wechatTags.join(' · ')),
          _kv('联系人类型', c.typeText),
          _kv('关系', c.relationText),
          _kv('出现在', c.sourceText),
          if (c.groupNames.isNotEmpty) _kv('本机分组', c.groupNames.join(' · ')),
          const Divider(height: 24),
          _kv('我的备注', c.myRemark),
          _kv('本地标签', c.tags.join(' · ')),
          _kv('一句备忘', c.memo),
          const SizedBox(height: 12),
          Text('微信资料只读展示；本地备注与标签只保存在这台电脑上。',
              style: TextStyle(fontSize: 11, color: p.fg2)),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    if (v.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 70,
              child: Text(k, style: const TextStyle(fontSize: 11, color: Colors.grey))),
          Expanded(
            child: SelectableText(v,
                style: const TextStyle(fontSize: 12, height: 1.5)),
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, String label, String value,
      {int maxLines = 1, bool mono = false}) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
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
                style: TextStyle(
                  fontSize: 11,
                  color: p.fg0,
                  fontFamily: mono ? 'Consolas' : null,
                  height: 1.45,
                )),
          ),
        ],
      ),
    );
  }

  static String _fmtTime(DateTime dt) =>
      '${dt.year.toString().substring(2)}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

extension on Message {
  String get lastMessageTypeDescriptionFallback {
    if (isImageMessage) return '[图片]';
    if (isVideoMessage) return '[视频]';
    if (isVoiceMessage) return '[语音]';
    return '[消息]';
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
    return yzShowDialog<void>(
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
  late Future<YzContactActivity> _activityFuture;

  @override
  void initState() {
    super.initState();
    _tab = 'sayings';
    _remark = TextEditingController(text: widget.contact.myRemark);
    _tags = TextEditingController(text: widget.contact.tags.join(' '));
    _memo = TextEditingController(text: widget.contact.memo);
    _group = TextEditingController(text: widget.contact.groupNames.join(' '));
    _pinned = widget.contact.pinned;
    _hidden = widget.contact.hidden;
    _activityFuture = widget.controller.loadContactActivity(widget.contact.key);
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
    final tabs = [
      ['sayings', 'TA 说过什么'],
      ['files', '图片与文件'],
      ['profile', '全部资料'],
    ];
    return Dialog(
      backgroundColor: p.bg2,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.radiusLg),
        side: BorderSide(color: p.line),
      ),
      child: SizedBox(
        width: 620,
        height: 680,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  YzAvatar(
                    bytes: widget.controller.avatarBytesFor(c.key),
                    imageUrl: c.avatarUrl,
                    name: c.displayName,
                    size: 48,
                    radius: 10,
                  ),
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
                          [c.typeText, c.relationText, c.region]
                              .where((s) => s.isNotEmpty)
                              .join(' · '),
                          style: TextStyle(fontSize: 12, color: p.fg1),
                        ),
                        if (c.wechatTags.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Wrap(
                              spacing: 5,
                              runSpacing: 4,
                              children: [
                                for (final t in c.wechatTags.take(4)) YzTag(t),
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
              child: _editing
                  ? SingleChildScrollView(child: _editForm(context))
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                          child: _compactProfile(context),
                        ),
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
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compactProfile(BuildContext context) {
    final c = widget.contact;
    return Wrap(
      spacing: 20,
      runSpacing: 6,
      children: [
        if (c.alias.isNotEmpty) _miniKv('微信号', c.alias),
        if (c.region.isNotEmpty) _miniKv('地区', c.region),
        if (c.gender.isNotEmpty) _miniKv('性别', c.gender),
        if (c.signature.isNotEmpty) _miniKv('签名', c.signature),
        _miniKv('我的备注', c.myRemark.isEmpty ? '—' : c.myRemark),
        if (c.tags.isNotEmpty) _miniKv('本地标签', c.tags.join(' ')),
      ],
    );
  }

  Widget _miniKv(String k, String v) {
    return Text('$k：$v',
        style: const TextStyle(fontSize: 11, color: Colors.grey));
  }

  Widget _editForm(BuildContext context) {
    final p = context.yz;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      color: p.bg1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('我在这里记的',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _remark,
            decoration: const InputDecoration(hintText: '我的备注（只在这台电脑上显示）'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _tags,
            decoration: const InputDecoration(hintText: '本地标签，用空格分开'),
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

  Widget _tabBody(BuildContext context) {
    return FutureBuilder<YzContactActivity>(
      future: _activityFuture,
      builder: (context, snap) {
        final p = context.yz;
        final data = snap.data;
        final c = widget.contact;
        if (data == null) {
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        if (_tab == 'profile') {
          final c0 = c.contact;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _detailKv('微信昵称', c0?.nickName ?? c.nickName),
              _detailKv('微信备注', c0?.remark ?? ''),
              _detailKv('微信号', c.alias),
              _detailKv('内部账号', c.key),
              _detailKv('地区', c.region),
              _detailKv('性别', c.gender),
              _detailKv('个性签名', c.signature),
              _detailKv('微信标签', c.wechatTags.join(' · ')),
              _detailKv('联系人类型', c.typeText),
              _detailKv('关系', c.relationText),
              _detailKv('出现在', c.sourceText),
              _detailKv('我的备注', c.myRemark),
              _detailKv('本地标签', c.tags.join(' · ')),
              _detailKv('一句备忘', c.memo),
              const SizedBox(height: 12),
              Text('资料来自本机解密 contact.db / extra_buffer / contact_label，只读不修改微信。',
                  style: TextStyle(fontSize: 11, color: p.fg2)),
            ],
          );
        }
        final msgs = _tab == 'sayings'
            ? data.recentMessages
            : data.mediaMessages;
        if (msgs.isEmpty) {
          return YzEmpty(
            _tab == 'sayings' ? '还没有找到 TA 说过的话' : '暂时没有图片或文件',
            desc: '补进新记录后，这里会自动更新。',
            icon: Icons.chat_bubble_outline,
          );
        }
        if (_tab == 'files') {
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: msgs.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
            itemBuilder: (_, i) => YzContactMediaRow(
              message: msgs[i],
              controller: widget.controller,
              allMessages: msgs,
              contactKey: c.key,
              timeLabel: YzContactMediaHelper.fmtTime(msgs[i].createTimeDt),
              senderLabel: msgs[i].isSend == 1 ? '我' : c.displayName,
              showSender: true,
              sessionId: data.hasDirectSession ? c.key : '',
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: msgs.length,
          separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
          itemBuilder: (_, i) {
            final m = msgs[i];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${m.isSend == 1 ? '我' : c.displayName} · ${YzContactMediaHelper.fmtTime(m.createTimeDt)}',
                    style: TextStyle(fontSize: 11, color: p.fg2),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    m.displayContent,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.fg0, height: 1.5),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _detailKv(String k, String v) {
    if (v.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 76,
              child: Text(k,
                  style: const TextStyle(fontSize: 12, color: Colors.grey))),
          Expanded(
            child: SelectableText(v,
                style: const TextStyle(fontSize: 12, height: 1.5)),
          ),
        ],
      ),
    );
  }
}
