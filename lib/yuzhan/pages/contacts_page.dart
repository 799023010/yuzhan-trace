// 通讯录：好友卡片平铺网格 + 筛选 + 详情弹窗（搜索词由顶栏同步到 controller.contactQuery）
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../widgets/contact_card.dart';
import '../widgets/yz_avatar.dart';

class YzContactsPage extends StatefulWidget {
  const YzContactsPage({super.key});

  @override
  State<YzContactsPage> createState() => _YzContactsPageState();
}

class _YzContactsPageState extends State<YzContactsPage> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final q = c.contactQuery.trim().toLowerCase();
    final showHidden = c.contactFilter == '已隐藏';
    final showGroups = c.contactFilter == '微信群';
    final items = c.contacts.values.where((x) {
      if (showHidden) {
        if (!x.hidden) return false;
      } else if (x.hidden) {
        return false;
      }
      if (c.contactFilter == '联系人' && x.relationText != '好友') {
        return false;
      }
      if (c.contactFilter == '有备注' &&
          x.myRemark.isEmpty &&
          x.contact?.remark.isEmpty != false) {
        return false;
      }
      if (c.contactFilter == '还没聊过' && !x.isQuiet) return false;
      if (q.isEmpty) return true;
      return [
        x.displayName,
        x.nickName,
        x.alias,
        x.pinyin,
        x.region,
        x.signature,
        ...x.tags,
        ...x.wechatTags,
      ].any((s) => s.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        final ts = b.updatedAt.compareTo(a.updatedAt);
        return ts != 0 ? ts : a.displayName.compareTo(b.displayName);
      });
    final groupItems = !showGroups
        ? <YzContactInfo>[]
        : c.groupInfos.values.where((g) {
            if (q.isEmpty) return true;
            final members = c.groups[g.key]?.memberUsernames ?? const <String>[];
            return [
              g.displayName,
              g.alias,
              g.recentText,
              ...members.map((m) => c.groupMemberNames[m] ?? ''),
            ].any((s) => s.toLowerCase().contains(q));
          }).toList()
          ..sort((a, b) {
            final ts = b.updatedAt.compareTo(a.updatedAt);
            return ts != 0 ? ts : a.displayName.compareTo(b.displayName);
          });
    final count = showGroups ? groupItems.length : items.length;

    if (_searchCtrl.text != c.contactQuery) _searchCtrl.text = c.contactQuery;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
          child: YzPageHeader(
            title: '通讯录',
            subtitle: '按好友、微信群、备注与标签找到你想找的人',
            trailing: [
              SizedBox(
                width: 220,
                height: 34,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => c.setContactQuery(v)),
                  style: TextStyle(fontSize: 12, color: p.fg0),
                  decoration: yzInputDecoration(p,
                      hintText: '搜索昵称、群名、备注、微信号、地区、标签…',
                      prefixIcon: Icon(Icons.search, size: 15, color: p.fg2),
                      contentPadding: EdgeInsets.symmetric(vertical: 0)),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Row(
            children: [
              YzTabs<String>(
                options: const [
                  ('全部', '全部'),
                  ('联系人', '联系人'),
                  ('微信群', '微信群'),
                  ('有备注', '有备注'),
                  ('还没聊过', '还没聊过'),
                  ('已隐藏', '已隐藏'),
                ],
                value: c.contactFilter,
                onChanged: (v) => setState(() => c.contactFilter = v),
              ),
              if (q.isNotEmpty) ...[
                const SizedBox(width: 6),
                YzBadge('搜索「${c.contactQuery.trim()}」',
                    variant: YzBadgeVariant.green),
                const SizedBox(width: 6),
                YzButton(
                  '清空',
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: () => c.setContactQuery(''),
                ),
              ],
              const Spacer(),
              YzBadge(showGroups ? '共 $count 个群' : '共 $count 位'),
            ],
          ),
        ),
        Divider(height: 1, color: p.line),
        Expanded(
          child: (showGroups ? groupItems.isEmpty : items.isEmpty)
              ? (c.contactsError != null
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        YzEmpty('通讯录加载遇到问题',
                            desc: c.contactsError,
                            icon: Icons.error_outline),
                        const SizedBox(height: 12),
                        YzButton('重新加载通讯录',
                            icon: Icons.refresh,
                            variant: YzButtonVariant.outline,
                            onPressed: () => c.loadContacts()),
                      ],
                    )
                  : YzEmpty(
                      showGroups
                          ? (c.groupInfos.isEmpty ? '暂未读取到微信群' : '没有找到这个群')
                          : (c.contacts.isEmpty ? '通讯录暂未读取到记录' : '没有找到这个人'),
                      desc: showGroups
                          ? '微信群名和群成员来自本机微信数据库，非好友群成员已归档到群中。'
                          : (c.contacts.isEmpty
                              ? '点下方按钮重新读取本地通讯录数据库。'
                              : '换个关键词或筛选条件试试。'),
                      icon: showGroups
                          ? Icons.groups_outlined
                          : Icons.person_search_outlined))
              : LayoutBuilder(
                  builder: (context, box) {
                    final cols = box.maxWidth >= 1180
                        ? 5
                        : box.maxWidth >= 900
                            ? 4
                            : 3;
                    return GridView.builder(
                      padding: const EdgeInsets.all(20),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisExtent: 152,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemCount: showGroups ? groupItems.length : items.length,
                      itemBuilder: (_, i) => showGroups
                          ? _groupCard(context, c, groupItems[i])
                          : _friendCard(context, c, items[i]),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _groupCard(BuildContext context, YuzhanController c, YzContactInfo g) {
    final p = context.yz;
    final group = c.groups[g.key];
    final members = group?.memberUsernames ?? const <String>[];
    final avatars = members.take(4).toList();
    void open() => YzContactCardLauncher.openByUsername(
          context,
          controller: c,
          username: g.key,
          fallbackName: g.displayName,
        );
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(p.radiusSm),
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(p.radiusSm),
        child: YzCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: avatars.length >= 2
                        ? GridView.count(
                            crossAxisCount: 2,
                            mainAxisSpacing: 2,
                            crossAxisSpacing: 2,
                            children: [
                              for (final m in avatars)
                                YzAvatar(
                                  bytes: c.avatarBytesFor(m),
                                  imageUrl: c.avatarUrlFor(m),
                                  name: c.contactDisplayName(m),
                                  size: 19,
                                  radius: 3,
                                  onTap: open,
                                ),
                            ],
                          )
                        : YzAvatar(
                            bytes: c.avatarBytesFor(g.key),
                            imageUrl: c.avatarUrlFor(g.key),
                            name: g.initial,
                            size: 40,
                            radius: p.radiusXs,
                            onTap: open,
                            tooltip: '查看微信群与成员',
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          [
                            '${group?.memberCount ?? 0} 位成员',
                            if (g.alias.isNotEmpty) '群号 ${g.alias}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.fg2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 5,
                runSpacing: 4,
                children: [
                  YzTag('微信群'),
                  if (c.groupMemberships.isNotEmpty)
                    YzTag('${avatars.take(3).map((m) => c.contactDisplayName(m)).join('、')}'),
                ],
              ),
              const Spacer(),
              if (g.recentText.isEmpty)
                Text('还没有聊天记录',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.fg1, height: 1.4))
              else ...[
                Text(g.recentText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.fg1, height: 1.4)),
                const SizedBox(height: 6),
                Text(g.lastAt, style: TextStyle(fontSize: 10, color: p.fg2)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _friendCard(BuildContext context, YuzhanController c, YzContactInfo x) {
    final p = context.yz;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(p.radiusSm),
      child: InkWell(
      onTap: () => YzContactDetailDialog.show(
          context, contact: x, controller: c),
      borderRadius: BorderRadius.circular(p.radiusSm),
      child: YzCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                YzAvatar(
                  bytes: c.avatarBytesFor(x.key),
                  imageUrl: c.avatarUrlFor(x.key),
                  name: x.initial,
                  size: 40,
                  radius: p.radiusXs,
                  onTap: () => YzContactCardLauncher.openByUsername(
                    context,
                    controller: c,
                    username: x.key,
                    fallbackName: x.displayName,
                  ),
                  tooltip: '查看好友卡片与最近聊天',
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(x.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600)),
                          ),
                          if (x.pinned) ...[
                            const SizedBox(width: 4),
                            Icon(Icons.push_pin, size: 12, color: p.brandFunc),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (x.alias.isNotEmpty) '微信号 ${x.alias}',
                          if (x.region.isNotEmpty) x.region,
                          if (x.alias.isEmpty && x.region.isEmpty) x.typeText,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: p.fg2),
                      ),
                    ],
                  ),
                ),
                YzIconButton(
                  tooltip: x.pinned ? '取消置顶' : '置顶这个人',
                  icon: x.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  size: 15,
                  color: x.pinned ? p.brandFunc : p.fg2,
                  onPressed: () =>
                      c.updateContactProfile(x.key, pinned: !x.pinned),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                for (final t in [...x.wechatTags, ...x.tags].take(3))
                  YzTag(t),
              ],
            ),
            const Spacer(),
            if (x.isQuiet)
              Text(
                x.typeText.contains('公众号')
                    ? '微信里有，还没有聊天记录'
                    : '通讯录里有，还没有聊天记录',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.fg1, height: 1.4),
              )
            else ...[
              Text(x.recentText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.fg1, height: 1.4)),
              const SizedBox(height: 6),
              Text('聊过 ${x.messageCount} 条 · ${x.fileCount} 个文件',
                  style: TextStyle(fontSize: 10, color: p.fg2)),
            ],
          ],
        ),
      ),
      ),
    );
  }
}
