// 资料库：左侧分类 + 右侧列表｜具体内容（D1 收藏消息仅搜索命中、D2 链接不跳转不默认存好）
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/file_art.dart';
import '../widgets/contact_card.dart';
import '../services/standalone_preview_launcher.dart';
import '../widgets/yz_avatar.dart';
import 'library_m4_sections.dart';

class YzLibraryPage extends StatefulWidget {
  const YzLibraryPage({super.key});

  @override
  State<YzLibraryPage> createState() => _YzLibraryPageState();
}

class _YzLibraryPageState extends State<YzLibraryPage> {
  bool _showDetail = false;
  bool _backfilling = false;
  final Map<String, Future<String>> _thumbPaths = {};
  String _thumbProfile = '';

  Future<void> _openStandalonePreview(
      BuildContext context, YuzhanController c, YzLibraryItem it) async {
    final pool = c.filteredLibrary().where((x) => x.isPreviewable).toList();
    final idx = pool.indexWhere((x) => x.id == it.id);
    final items = idx >= 0 ? pool : [it];
    final ok = await YzStandalonePreviewLauncher.openItems(
      c,
      items: items,
      startIndex: idx >= 0 ? idx : 0,
    );
    if (!ok && context.mounted) {
      yzToast(context, '独立预览窗口启动失败，可稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    if (_thumbProfile != c.profileId) {
      _thumbPaths.clear();
      _thumbProfile = c.profileId;
    }
    final items = c.filteredLibrary();
    final selected =
        items.where((x) => x.id == c.selectedLibraryId).firstOrNull;
    final mainTabs = [
      YzLibraryTab.favorite,
      YzLibraryTab.file,
      YzLibraryTab.image,
      YzLibraryTab.link,
    ];
    const extraTabs = [YzLibraryTab.voice, YzLibraryTab.saved];

    return Row(
      children: [
        Container(
          width: 196,
          color: p.bg1,
          child: Column(
            children: [
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('按内容找',
                    style: TextStyle(fontSize: 11, color: p.fg2)),
              ),
              const SizedBox(height: 6),
              for (final tab in mainTabs) _navItem(c, tab),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('补充',
                    style: TextStyle(fontSize: 11, color: p.fg2)),
              ),
              const SizedBox(height: 6),
              for (final tab in extraTabs) _navItem(c, tab),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '已存好 ${c.savedFiles.length} 份原件\n只复制副本，不改微信原件。',
                  style: TextStyle(fontSize: 10, color: p.fg2, height: 1.6),
                ),
              ),
            ],
          ),
        ),
        VerticalDivider(width: 1, color: p.line),
        Expanded(
          child: Column(
            children: [
              SizedBox(
                height: 52,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Text(c.libraryTab.label,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                      if (c.libraryQuery.trim().isNotEmpty) ...[
                        const SizedBox(width: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: YzBadge('搜索「${c.libraryQuery.trim()}」',
                              variant: YzBadgeVariant.green),
                        ),
                        YzButton('清空',
                            variant: YzButtonVariant.ghost,
                            size: YzButtonSize.sm,
                            onPressed: () => c.setLibraryQuery('')),
                      ],
                      const Spacer(),
                      YzButton(_backfilling ? '补存中…' : '批量补存',
                          icon: Icons.archive_outlined,
                          variant: YzButtonVariant.ghost,
                          size: YzButtonSize.sm,
                          onPressed: _backfilling
                              ? null
                              : () => _batchBackfill(context, c, items)),
                      YzButton(c.libraryBatch ? '完成' : '多选',
                          variant: YzButtonVariant.outline,
                          size: YzButtonSize.sm,
                          onPressed: () => setState(() {
                            c.libraryBatch = !c.libraryBatch;
                            c.libraryChecked.clear();
                          })),
                      YzButton(_showDetail ? '收起内容' : '显示内容',
                          icon: _showDetail
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          variant: YzButtonVariant.ghost,
                          size: YzButtonSize.sm,
                          onPressed: () =>
                              setState(() => _showDetail = !_showDetail)),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: p.line),
              _chips(c),
              const YzLibraryM4Bar(),
              Divider(height: 1, color: p.line),
              if (c.libraryBatch)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  color: p.bg1,
                  child: Row(
                    children: [
                      YzBadge('已选 ${c.libraryChecked.length} 条',
                          variant: YzBadgeVariant.outline),
                      const Spacer(),
                      YzButton('下载所选',
                          variant: YzButtonVariant.ghost,
                          size: YzButtonSize.sm,
                          onPressed: () async {
                          final chosen = items
                              .where((it) => c.libraryChecked.contains(it.id))
                              .toList();
                          if (chosen.isEmpty) return;
                          final targets = <YzPreviewTarget>[];
                          for (final it in chosen) {
                            final t = await c.previewService
                                .resolve(it, c.profileId);
                            if (t.path.isNotEmpty) targets.add(t);
                          }
                          final ok = await c.downloadTargets(targets);
                          if (!context.mounted) return;
                          yzToast(context, ok
                              ? '已放本机下载目录，附清单，原件保持不变'
                              : '这次没能下载，可以稍后重试');
                          setState(() {
                            c.libraryBatch = false;
                            c.libraryChecked.clear();
                          });
                        }),
                      YzButton('存好所选',
                          variant: YzButtonVariant.ghost,
                          size: YzButtonSize.sm,
                          onPressed: () async {
                          var count = 0;
                          for (final it in items) {
                            if (it.kind == 'link' || it.kind == 'message') {
                              continue;
                            }
                            if (!c.libraryChecked.contains(it.id)) continue;
                            final t = await c.previewService
                                .resolve(it, c.profileId);
                            if (await c.saveOriginalTarget(t)) count++;
                          }
                          setState(() {
                            c.libraryBatch = false;
                            c.libraryChecked.clear();
                          });
                          if (context.mounted) {
                            yzToast(context, count > 0
                                ? '已存好 $count 份原件，微信里的不动'
                                : '这次没能存好，可以稍后重试');
                          }
                        }),
                    ],
                  ),
                ),
              Expanded(
                child: items.isEmpty
                    ? YzEmpty('这里还没有内容',
                        desc: c.libraryQuery.isNotEmpty
                            ? '换个关键词，或清空筛选看看。'
                            : '在聊天里存好文件或收藏内容，就会收在这里。',
                        icon: Icons.folder_open_outlined)
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount: items.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: p.line),
                        itemBuilder: (_, i) => _row(context, c, items[i]),
                      ),
              ),
            ],
          ),
        ),
        if (_showDetail) ...[
          VerticalDivider(width: 1, color: p.line),
          SizedBox(
            width: 320,
            child: Column(
              children: [
                SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        const Text('具体内容',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        YzIconButton(
                          icon: Icons.close,
                          tooltip: '收起内容',
                          size: 16,
                          onPressed: () => setState(() => _showDetail = false),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: p.line),
                Expanded(
                  child: selected == null
                      ? YzEmpty('选一条看看具体内容',
                          desc: '点列表里的任意一条，这里会显示来源、预览和原件信息。',
                          icon: Icons.info_outline)
                      : _detail(context, c, selected),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  int _count(YuzhanController c, YzLibraryTab tab) {
    switch (tab) {
      case YzLibraryTab.favorite:
        return c.libraryItems.where((it) => c.isFavorite(it.id)).length;
      case YzLibraryTab.file:
        return c.libraryItems.where((it) => it.kind == 'file').length;
      case YzLibraryTab.image:
        return c.libraryItems.where((it) => it.kind == 'image').length;
      case YzLibraryTab.link:
        return c.libraryItems.where((it) => it.kind == 'link').length;
      case YzLibraryTab.voice:
        return c.libraryItems.where((it) => it.kind == 'voice').length;
      case YzLibraryTab.saved:
        return c.libraryItems.where((it) => c.isSaved(it.id)).length;
    }
  }

  Widget _navItem(YuzhanController c, YzLibraryTab tab) {
    final p = context.yz;
    final active = c.libraryTab == tab;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: InkWell(
        onTap: () => setState(() {
          c.libraryTab = tab;
          c.libraryChip = '全部';
          c.libraryBatch = false;
          c.libraryChecked.clear();
        }),
        borderRadius: BorderRadius.circular(p.radiusXs),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: active ? p.brand10 : null,
            borderRadius: BorderRadius.circular(p.radiusSm),
          ),
          child: Row(
            children: [
              Icon(_iconOf(tab), size: 16,
                  color: active ? p.brandFunc : p.fg1),
              const SizedBox(width: 10),
              Expanded(
                child: Text(tab.label,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                        color: active ? p.brandFunc : p.fg1)),
              ),
              Text('${_count(c, tab)}',
                  style: TextStyle(fontSize: 11, color: p.fg2)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chips(YuzhanController c) {
    final chips = c.libraryTab == YzLibraryTab.file
        ? ['全部格式', 'PDF', '表格', '文档', '压缩包']
        : ['全部', '已存好', '未存好'];
    if (!chips.contains(c.libraryChip)) c.libraryChip = chips.first;
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => YzFilterChip(
            chips[i],
            selected: c.libraryChip == chips[i],
            onSelected: (_) => setState(() => c.libraryChip = chips[i]),
          ),
        ),
      ),
    );
  }

  /// 批量补存：对当前筛选结果中「未存好」且本机能找到原件的条目逐份复制副本
  Future<void> _batchBackfill(
      BuildContext context, YuzhanController c, List<YzLibraryItem> items) async {
    final pending = items
        .where((it) =>
            it.kind != 'link' && it.kind != 'message' && !c.isSaved(it.id))
        .take(100)
        .toList();
    if (pending.isEmpty) {
      if (context.mounted) yzToast(context, '当前列表里没有需要补存的原件');
      return;
    }
    setState(() => _backfilling = true);
    var saved = 0;
    for (final it in pending) {
      try {
        final t = await c.previewService.resolve(it, c.profileId);
        if (t.path.isNotEmpty && await c.saveOriginalTarget(t)) saved++;
      } catch (_) {}
    }
    if (mounted) setState(() => _backfilling = false);
    if (context.mounted) {
      yzToast(context, saved > 0
          ? '这次补存了 $saved 份原件，微信里的不动'
          : '这 ${pending.length} 条在本机没找到原件，可打开原消息后再试');
    }
  }

  Widget _row(BuildContext context, YuzhanController c, YzLibraryItem it) {
    final p = context.yz;
    final active = c.selectedLibraryId == it.id;
    final isLink = it.kind == 'link';
    final isMsgHit = it.kind == 'message';
    final url = it.urlCanonical.isNotEmpty ? it.urlCanonical : it.text;
    return InkWell(
      onTap: () {
        if (c.libraryBatch && !isLink && !isMsgHit) {
          setState(() {
            c.libraryChecked.contains(it.id)
                ? c.libraryChecked.remove(it.id)
                : c.libraryChecked.add(it.id);
          });
          return;
        }
        setState(() {
          c.selectedLibraryId = it.id;
          _showDetail = true;
        });
      },
      child: Container(
        color: active ? p.brand10 : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (c.libraryBatch && !isLink && !isMsgHit)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(
                  c.libraryChecked.contains(it.id)
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: 18,
                  color: c.libraryChecked.contains(it.id)
                      ? p.brandFunc
                      : p.fg2,
                ),
              ),
            SizedBox(
              width: 40,
              height: 46,
              child: isMsgHit
                  ? Center(
                      child: Icon(Icons.chat_bubble_outline,
                          size: 22, color: p.brandFunc))
                  : _thumbOf(c, it, compact: true),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMsgHit
                        ? [it.sender, it.session]
                            .where((s) => s.isNotEmpty)
                            .join(' · ')
                        : (it.name.isNotEmpty ? it.name : it.text),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 3),
                  if (isLink)
                    Text(
                      url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.linkGreen),
                    )
                  else if (isMsgHit)
                    Text(
                      it.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: p.fg1),
                    )
                  else
                    Row(
                      children: [
                        YzAvatar(
                          bytes: c.avatarBytesFor(it.senderKey),
                          imageUrl: c.avatarUrlFor(it.senderKey),
                          name: it.sender,
                          size: 18,
                          radius: 3,
                          onTap: it.senderKey.isNotEmpty
                              ? () => YzContactCardLauncher.openByUsername(
                                    context,
                                    controller: c,
                                    username: it.senderKey,
                                    fallbackName: it.sender,
                                  )
                              : null,
                          tooltip: '查看发送人好友卡片',
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: GestureDetector(
                            onTap: it.senderKey.isEmpty
                                ? null
                                : () => YzContactCardLauncher.openByUsername(
                                      context,
                                      controller: c,
                                      username: it.senderKey,
                                      fallbackName: it.sender,
                                    ),
                            child: Text(
                              [it.sender, it.session]
                                  .where((s) => s.isNotEmpty)
                                  .join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: p.fg1),
                            ),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (isLink) '出现 ${it.occurrences} 次',
                      if (isMsgHit) '收藏的消息',
                      it.time,
                      if (!isLink && !isMsgHit) it.size,
                    ]
                        .where((s) => s.isNotEmpty)
                        .join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: p.fg2),
                  ),
                ],
              ),
            ),
            if (isLink)
              const YzBadge('网页链接', variant: YzBadgeVariant.outline)
            else if (isMsgHit)
              const YzBadge('收藏的消息', variant: YzBadgeVariant.green)
            else ...[
              if (it.isPreviewable)
                YzButton('预览',
                    variant: YzButtonVariant.outline,
                    size: YzButtonSize.sm,
                    onPressed: () => _openStandalonePreview(context, c, it)),
              const SizedBox(width: 6),
              YzBadge(c.isSaved(it.id) ? '已存好' : '未存好',
                  variant: c.isSaved(it.id)
                      ? YzBadgeVariant.green
                      : YzBadgeVariant.orange),
            ],
          ],
        ),
      ),
    );
  }

  Widget _detail(BuildContext context, YuzhanController c, YzLibraryItem it) {
    final p = context.yz;
    final isLink = it.kind == 'link';
    final isMsgHit = it.kind == 'message';
    final url = it.urlCanonical.isNotEmpty ? it.urlCanonical : it.text;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          YzCard(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            color: p.bg1,
            radius: p.radiusMd,
            alignment: Alignment.center,
            child: InkWell(
              onTap: it.isPreviewable
                  ? () => _openStandalonePreview(context, c, it)
                  : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isMsgHit)
                    Icon(Icons.chat_bubble_outline, size: 62, color: p.brandFunc)
                  else
                    _thumbOf(c, it, compact: false),
                  const SizedBox(height: 12),
                  Text(
                    isMsgHit
                        ? '收藏的聊天消息'
                        : isLink
                            ? '网页链接 · 不会自动打开'
                            : it.isPreviewable
                                ? '点开预览原件 · 只看，不改动微信原件'
                                : '只看，不改动微信原件',
                    style: TextStyle(fontSize: 12, color: p.fg2),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isMsgHit
                ? '收藏的消息'
                : (it.name.isNotEmpty ? it.name : (isLink ? url : '一条内容')),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          if (isLink)
            YzBadge('网页链接 · 出现 ${it.occurrences} 次',
                variant: YzBadgeVariant.outline)
          else if (isMsgHit)
            const YzBadge('收藏的消息', variant: YzBadgeVariant.green)
          else
            YzBadge(c.isSaved(it.id) ? '已存好' : '未存好',
                variant: c.isSaved(it.id)
                    ? YzBadgeVariant.green
                    : YzBadgeVariant.orange),
          const SizedBox(height: 14),
          if (isLink) ...[
            const Text('网页地址',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SelectableText(
              url,
              style: TextStyle(fontSize: 11, color: p.linkGreen, height: 1.6),
            ),
            const SizedBox(height: 14),
          ],
          if (isMsgHit) ...[
            const Text('说了什么',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            YzCard(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              color: p.bg1,
              child: Text(it.name,
                  style: TextStyle(fontSize: 12, color: p.fg0, height: 1.6)),
            ),
            const SizedBox(height: 14),
          ],
          const Text('来自这条消息',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          _kv(context, '来自', it.session),
          _kv(context, '发送人', it.sender,
              leading: YzAvatar(
                bytes: c.avatarBytesFor(it.senderKey),
                imageUrl: c.avatarUrlFor(it.senderKey),
                name: it.sender,
                size: 22,
                radius: 4,
                onTap: it.senderKey.isEmpty
                    ? null
                    : () => YzContactCardLauncher.openByUsername(
                          context,
                          controller: c,
                          username: it.senderKey,
                          fallbackName: it.sender,
                        ),
              ),
              onTap: it.senderKey.isEmpty
                  ? null
                  : () => YzContactCardLauncher.openByUsername(
                        context,
                        controller: c,
                        username: it.senderKey,
                        fallbackName: it.sender,
                      )),
          _kv(context, '时间', it.time),
          if (it.size.isNotEmpty && !isLink && !isMsgHit)
            _kv(context, '大小', it.size),
          const Spacer(),
          Row(
            children: [
              if (it.isPreviewable)
                Expanded(
                  child: YzButton('预览',
                      icon: Icons.visibility_outlined,
                      fullWidth: true,
                      onPressed: () => _openStandalonePreview(context, c, it)),
                ),
              if (it.isPreviewable && !isLink && !isMsgHit)
                const SizedBox(width: 8),
              if (!isLink && !isMsgHit)
                Expanded(
                  child: c.isSaved(it.id)
                      ? YzButton('已存好',
                          icon: Icons.check_circle_outline,
                          variant: YzButtonVariant.outline,
                          fullWidth: true,
                          onPressed: null)
                      : YzButton('存好',
                          icon: Icons.archive_outlined,
                          variant: YzButtonVariant.outline,
                          fullWidth: true,
                          onPressed: () async {
                            final t = await c.previewService
                                .resolve(it, c.profileId);
                            final ok = await c.saveOriginalTarget(t);
                            if (context.mounted) {
                              yzToast(context, ok
                                  ? '已存好，原件保持不变'
                                  : '这份原件还没找到，先查看原消息试试');
                            }
                          }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          YzButton(c.isFavorite(it.id) ? '已收藏' : '收藏',
              icon: c.isFavorite(it.id) ? Icons.star : Icons.star_border,
              variant: YzButtonVariant.outline,
              fullWidth: true,
              onPressed: () async {
                await c.toggleFavorite(it.id);
                if (context.mounted) {
                  yzToast(context,
                      c.isFavorite(it.id) ? '已收进收藏' : '已取消收藏');
                }
              }),
          if (it.message != null) ...[
            const SizedBox(height: 8),
            YzButton('查看原消息',
                icon: Icons.link_outlined,
                variant: YzButtonVariant.ghost,
                fullWidth: true,
                onPressed: () => c.locateMessage(it.message!, it.sessionId)),
          ],
        ],
      ),
    );
  }

  /// 图片格式直接显示本机缩略图（F-38 等比不裁切）；其它文件用透明无底色的 Plathix 图标
  Widget _thumbOf(YuzhanController c, YzLibraryItem it,
      {required bool compact}) {
    if (it.kind != 'image') {
      if (it.kind == 'link') {
        return YzFileArt.link(
          size: compact ? YzFileArtSize.md : YzFileArtSize.hero,
        );
      }
      return YzFileArt(
        it.name,
        kind: it.kind,
        size: compact ? YzFileArtSize.md : YzFileArtSize.hero,
      );
    }
    final key = '${c.profileId}:${it.id}';
    final future = _thumbPaths.putIfAbsent(key, () async {
      try {
        final target = await c.previewService.resolve(it, c.profileId);
        return target.kind == 'image' ? target.path : '';
      } catch (_) {
        return '';
      }
    });
    return FutureBuilder<String>(
      future: future,
      builder: (_, snap) {
        final path = snap.data ?? '';
        if (path.isNotEmpty && File(path).existsSync()) {
          return ConstrainedBox(
            constraints: compact
                ? const BoxConstraints(maxWidth: 38.5, maxHeight: 44)
                : const BoxConstraints(maxWidth: 272, maxHeight: 260),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(context.yz.radiusSm),
              child: Image.file(
                File(path),
                width: compact ? null : double.infinity,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => YzFileArt(
                  it.name,
                  kind: 'image',
                  size: compact ? YzFileArtSize.md : YzFileArtSize.hero,
                ),
              ),
            ),
          );
        }
        return YzFileArt(
          it.name,
          kind: 'image',
          size: compact ? YzFileArtSize.md : YzFileArtSize.hero,
        );
      },
    );
  }

  Widget _kv(BuildContext context, String k, String v,
      {VoidCallback? onTap, Widget? leading}) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
              width: 48,
              child: Text(k, style: TextStyle(fontSize: 11, color: p.fg2))),
          if (leading != null) ...[
            leading,
            const SizedBox(width: 6),
          ],
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(4),
              child: Text(v,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11,
                      color: onTap != null ? p.brandFunc : p.fg0,
                      decoration: onTap != null
                          ? TextDecoration.underline
                          : null)),
            ),
          ),
        ],
      ),
    );
  }

  IconData _iconOf(YzLibraryTab tab) {
    switch (tab) {
      case YzLibraryTab.favorite:
        return Icons.star_outline;
      case YzLibraryTab.image:
        return Icons.image_outlined;
      case YzLibraryTab.file:
        return Icons.description_outlined;
      case YzLibraryTab.link:
        return Icons.link_outlined;
      case YzLibraryTab.voice:
        return Icons.graphic_eq_outlined;
      case YzLibraryTab.saved:
        return Icons.archive_outlined;
    }
  }
}
