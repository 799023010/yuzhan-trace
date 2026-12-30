// 通讯录：好友卡片平铺网格 + 筛选 + 详情弹窗（搜索词由顶栏同步到 controller.contactQuery）
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../widgets/contact_card.dart';

class YzContactsPage extends StatefulWidget {
  const YzContactsPage({super.key});

  @override
  State<YzContactsPage> createState() => _YzContactsPageState();
}

class _YzContactsPageState extends State<YzContactsPage> {
  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final q = c.contactQuery.trim().toLowerCase();
    final showHidden = c.contactFilter == '已隐藏';
    final items = c.contacts.values.where((x) {
      if (showHidden) {
        if (!x.hidden) return false;
      } else if (x.hidden) {
        return false;
      }
      if (c.contactFilter == '联系人' &&
          (x.typeText.contains('群') || x.typeText.contains('公众号'))) {
        return false;
      }
      if (c.contactFilter == '有备注' &&
          x.myRemark.isEmpty &&
          x.contact?.remark.isEmpty != false) {
        return false;
      }
      if (c.contactFilter == '还没聊过' && !x.isQuiet) return false;
      if (q.isEmpty) return true;
      return [x.displayName, x.nickName, x.alias, x.pinyin, ...x.tags]
          .any((s) => s.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return a.displayName.compareTo(b.displayName);
      });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Row(
            children: [
              for (final f in ['全部', '联系人', '有备注', '还没聊过', '已隐藏'])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: YzFilterChip(
                    f,
                    selected: c.contactFilter == f,
                    onSelected: (_) =>
                        setState(() => c.contactFilter = f),
                  ),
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
              YzBadge('共 ${items.length} 位'),
            ],
          ),
        ),
        Divider(height: 1, color: p.line),
        Expanded(
          child: items.isEmpty
              ? YzEmpty('没有找到这个人',
                  desc: '换个关键词或筛选条件试试。',
                  icon: Icons.person_search_outlined)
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
                      itemCount: items.length,
                      itemBuilder: (_, i) => _friendCard(context, c, items[i]),
                    );
                  },
                ),
        ),
      ],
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
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: p.brand10,
                    borderRadius: BorderRadius.circular(p.radiusXs),
                  ),
                  alignment: Alignment.center,
                  child: Text(x.initial,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: p.brandFunc)),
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
                      Text(x.typeText,
                          maxLines: 1,
                          style: TextStyle(fontSize: 11, color: p.fg2)),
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
            if (x.tags.isNotEmpty)
              Wrap(
                spacing: 5,
                children: [for (final t in x.tags.take(2)) YzTag(t)],
              )
            else
              const SizedBox(height: 22),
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
