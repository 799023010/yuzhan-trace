// M4 · F-20/F-21/F-22：资料库检索增强、保存搜索、自定义集合与跨会话时间线
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/library_filter.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/dialogs.dart';

class YzLibraryM4Bar extends StatefulWidget {
  const YzLibraryM4Bar({super.key});

  @override
  State<YzLibraryM4Bar> createState() => _YzLibraryM4BarState();
}

class _YzLibraryM4BarState extends State<YzLibraryM4Bar> {
  bool _expanded = false;
  final TextEditingController _sender = TextEditingController();
  final TextEditingController _tags = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<YuzhanController>().loadLibraryMeta();
    });
  }

  @override
  void dispose() {
    _sender.dispose();
    _tags.dispose();
    super.dispose();
  }

  String _summary(YuzhanController c) {
    final parts = <String>[];
    if (c.libraryStartAt != null || c.libraryEndAt != null) parts.add('按时间');
    if (c.librarySessionFilter.isNotEmpty) parts.add('按会话');
    if (c.librarySenderFilter.isNotEmpty) parts.add('按发送人');
    if (c.libraryTagFilter.isNotEmpty) parts.add('按标签');
    if (c.activeCollectionId.isNotEmpty) {
      final col = c.libraryCollections
          .firstWhere((x) => x.id == c.activeCollectionId,
              orElse: () => YzUserCollection(id: '', name: '集合'));
      parts.add('集合「${col.name}」');
    }
    if (c.libraryTimelineMode) parts.add('跨会话时间线');
    return parts.isEmpty ? '更多筛选与集合' : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final sessionNames = <String, String>{
      for (final s in c.sessions) s.username: c.contactDisplayName(s.username),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: p.bg1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              YzButton(_summary(c),
                  icon: _expanded ? Icons.expand_less : Icons.tune_outlined,
                  variant: YzButtonVariant.ghost,
                  size: YzButtonSize.sm,
                  onPressed: () {
                    setState(() => _expanded = !_expanded);
                    if (_expanded) c.loadLibraryMeta();
                  }),
              const Spacer(),
              if (c.librarySavedSearches.isNotEmpty || _expanded)
                YzButton('清空筛选',
                    variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm,
                    onPressed: () => c.clearLibraryFilters()),
            ],
          ),
          if (_expanded) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _chip(p, '按时间', false, () async {
                  final now = DateTime.now();
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2000),
                    lastDate: now,
                    initialDateRange: c.libraryStartAt != null &&
                            c.libraryEndAt != null
                        ? DateTimeRange(
                            start: DateTime.fromMillisecondsSinceEpoch(
                                c.libraryStartAt! * 1000),
                            end: DateTime.fromMillisecondsSinceEpoch(
                                c.libraryEndAt! * 1000))
                        : null,
                  );
                  if (picked != null && mounted) {
                    c.libraryStartAt = DateTime(
                      picked.start.year,
                      picked.start.month,
                      picked.start.day,
                    ).millisecondsSinceEpoch ~/ 1000;
                    c.libraryEndAt = DateTime(
                      picked.end.year,
                      picked.end.month,
                      picked.end.day,
                      23,
                      59,
                      59,
                    ).millisecondsSinceEpoch ~/ 1000;
                    c.refreshLibraryUi();
                  }
                }),
                _dropdown(p, '会话', c.librarySessionFilter,
                    ['', ...sessionNames.keys.take(30)], (v) {
                  c.librarySessionFilter = v ?? '';
                  c.refreshLibraryUi();
                }, labelOf: (v) =>
                    v.isEmpty ? '全部会话' : (sessionNames[v] ?? v)),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _sender,
                    onChanged: (v) {
                      c.librarySenderFilter = v.trim();
                      c.refreshLibraryUi();
                    },
                    decoration: yzInputDecoration(p,
                        hintText: '发送人',
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    style: TextStyle(fontSize: 11, color: p.fg0),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _tags,
                    onChanged: (v) {
                      c.libraryTagFilter = v.trim();
                      c.refreshLibraryUi();
                    },
                    decoration: yzInputDecoration(p,
                        hintText: '标签（空格分隔）',
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    style: TextStyle(fontSize: 11, color: p.fg0),
                  ),
                ),
                _chip(p, '跨会话时间线', c.libraryTimelineMode, () {
                  c.libraryTimelineMode = !c.libraryTimelineMode;
                  c.refreshLibraryUi();
                }),
                YzButton('保存这次筛选',
                    icon: Icons.bookmark_add_outlined,
                    variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm,
                    onPressed: () => _saveSearch(context, c)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('我的集合',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.fg1)),
                const SizedBox(width: 8),
                _chip(p, '全部', c.activeCollectionId.isEmpty, () {
                  c.activeCollectionId = '';
                  c.refreshLibraryUi();
                }),
                for (final col in c.libraryCollections.take(8))
                  _chip(p, col.name, c.activeCollectionId == col.id, () {
                    c.activeCollectionId =
                        c.activeCollectionId == col.id ? '' : col.id;
                    c.refreshLibraryUi();
                  }),
                YzButton('新建集合',
                    icon: Icons.add,
                    variant: YzButtonVariant.ghost,
                    size: YzButtonSize.sm,
                    onPressed: () => _createCollection(context, c)),
                if (c.activeCollectionId.isNotEmpty)
                  YzButton('把当前结果加进来',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => _addVisibleToCollection(context, c)),
              ],
            ),
            if (c.librarySavedSearches.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in c.librarySavedSearches.take(8))
                    YzBadge(s.query,
                        variant: YzBadgeVariant.outline,
                        onTap: () {
                          c.libraryQuery = s.scope == 'library' ? s.query : '';
                          c.refreshLibraryUi();
                        },
                        onDeleted: () async {
                          await c.db.deleteSavedSearch(c.profileId, s.id);
                          await c.loadLibraryMeta();
                        }),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _saveSearch(BuildContext context, YuzhanController c) async {
    final parts = <String>[];
    if (c.libraryQuery.trim().isNotEmpty) parts.add(c.libraryQuery.trim());
    if (c.libraryStartAt != null || c.libraryEndAt != null) parts.add('按时间');
    if (c.librarySessionFilter.isNotEmpty) parts.add('会话');
    if (c.librarySenderFilter.isNotEmpty) parts.add('发送人 ${c.librarySenderFilter}');
    if (c.libraryTagFilter.isNotEmpty) parts.add('标签 ${c.libraryTagFilter}');
    if (c.libraryTimelineMode) parts.add('时间线');
    final text = parts.join(' · ');
    if (text.isEmpty) {
      if (mounted) yzToast(context, '先设一个筛选条件再保存吧');
      return;
    }
    await c.db.saveSearch(c.profileId, text, 'library');
    await c.loadLibraryMeta();
    if (mounted) yzToast(context, '这次筛选已存好，下次一点就能用');
  }

  Future<void> _createCollection(BuildContext context, YuzhanController c) async {
    final ctrl = TextEditingController();
    final ok = await yzShowDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.yz.bg2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ctx.yz.radiusMd),
          side: BorderSide(color: ctx.yz.line),
        ),
        title: const Text('新建集合',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: yzInputDecoration(ctx.yz, hintText: '给集合起个名字'),
        ),
        actions: [
          YzButton('取消',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.pop(ctx, false)),
          YzButton('建好',
              onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await c.db.upsertCollection(c.profileId, 'col_$now', ctrl.text.trim());
    await c.loadLibraryMeta();
    if (mounted) yzToast(context, '集合已建好，只在这台电脑上生效');
  }

  Future<void> _addVisibleToCollection(
      BuildContext context, YuzhanController c) async {
    final keys = c.filteredLibrary().map((i) => i.id).toList();
    if (keys.isEmpty) {
      if (mounted) yzToast(context, '当前没有可加入的内容');
      return;
    }
    await c.db.setCollectionItems(c.profileId, c.activeCollectionId, keys);
    await c.loadLibraryMeta();
    if (mounted) yzToast(context, '已把当前 ${keys.length} 条加进集合');
  }

  Widget _chip(
      YuzhanPalette p, String label, bool active, VoidCallback onTap) {
    return YzFilterChip(label, selected: active, onSelected: (_) => onTap());
  }

  Widget _dropdown(
    YuzhanPalette p,
    String hint,
    String value,
    List<String> items,
    ValueChanged<String?> onChanged, {
    String Function(String)? labelOf,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: p.bg2,
        borderRadius: BorderRadius.circular(p.radiusXs),
        border: Border.all(color: p.line),
      ),
      child: DropdownButton<String>(
        value: items.contains(value) ? value : items.first,
        underline: const SizedBox.shrink(),
        isDense: true,
        style: TextStyle(fontSize: 11, color: p.fg1),
        items: items
            .map((e) => DropdownMenuItem<String>(
                  value: e,
                  child: Text(labelOf == null ? e : labelOf(e)),
                ))
            .toList(),
        onChanged: onChanged,
      ),
    );
  }
}
