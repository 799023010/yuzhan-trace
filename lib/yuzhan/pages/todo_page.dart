// 待办：时间流 / 待审核 / 待办 / 已完成；识别结果只进待审核，唯一人工确认入口 acceptCandidate
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/frontend_copy.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';
import '../theme/dialogs.dart';

class YzTodoPage extends StatefulWidget {
  const YzTodoPage({super.key});

  @override
  State<YzTodoPage> createState() => _YzTodoPageState();
}

class _YzTodoPageState extends State<YzTodoPage> {
  String _tab = '待审核';
  String? _selectedId;
  bool _showIgnored = false;
  bool _showCanceled = false;

  static const List<String> _tabs = ['时间流', '待审核', '待办', '已完成'];

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    final candidates =
        c.todos.where((t) => t.status == YzTodoStatus.candidate).toList();
    final ignored =
        c.todos.where((t) => t.status == YzTodoStatus.ignored).toList();
    final todos = c.todos.where((t) => t.status == YzTodoStatus.todo).toList();
    final done = c.todos.where((t) => t.status == YzTodoStatus.done).toList();
    final canceled =
        c.todos.where((t) => t.status == YzTodoStatus.canceled).toList();
    final counts = <String, int>{
      '时间流': c.todos.length,
      '待审核': candidates.length,
      '待办': todos.length,
      '已完成': done.length + canceled.length,
    };

    return Row(
      children: [
        Container(
          width: 196,
          color: p.bg1,
          child: Column(
            children: [
              const SizedBox(height: 14),
              for (final t in _tabs)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: InkWell(
                    onTap: () => setState(() {
                      _tab = t;
                      _selectedId = null;
                    }),
                    borderRadius: BorderRadius.circular(p.radiusXs),
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: _tab == t ? p.brand10 : null,
                        borderRadius: BorderRadius.circular(p.radiusSm),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(t,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: _tab == t
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: _tab == t ? p.brandFunc : p.fg1)),
                          ),
                          if (t == '待审核' && counts[t]! > 0)
                            YzBadge('${counts[t]} 条',
                                variant: YzBadgeVariant.orange),
                          if (t != '待审核' && counts[t]! > 0)
                            Text('${counts[t]}',
                                style: TextStyle(fontSize: 11, color: p.fg2)),
                        ],
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '可能要办的事会先放到「待审核」，\n由你确认后才会挂到待办里。',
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                child: Row(
                  children: [
                    Text(_tab,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    if (_tab == '时间流')
                      Text('按时间看全部事项',
                          style: TextStyle(fontSize: 11, color: p.fg2)),
                    const Spacer(),
                    YzButton('添加一件事',
                        icon: Icons.add,
                        variant: YzButtonVariant.outline,
                        size: YzButtonSize.sm,
                        onPressed: () => _editDialog(context, c, null)),
                  ],
                ),
              ),
              Divider(height: 1, color: p.line),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _list(context, c, candidates, todos, done,
                          ignored, canceled),
                    ),
                    if (_selectedId != null) ...[
                      VerticalDivider(width: 1, color: p.line),
                      SizedBox(
                        width: 340,
                        child: _detail(context, c),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<YzTodoItem> _visibleList(
    YuzhanController c,
    List<YzTodoItem> candidates,
    List<YzTodoItem> todos,
    List<YzTodoItem> done,
    List<YzTodoItem> ignored,
    List<YzTodoItem> canceled,
  ) {
    switch (_tab) {
      case '待审核':
        return candidates;
      case '待办':
        return todos;
      case '已完成':
        return [...done, ...canceled];
      default:
        final all = [...c.todos];
        all.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return all;
    }
  }

  Widget _list(
    BuildContext context,
    YuzhanController c,
    List<YzTodoItem> candidates,
    List<YzTodoItem> todos,
    List<YzTodoItem> done,
    List<YzTodoItem> ignored,
    List<YzTodoItem> canceled,
  ) {
    final list = _visibleList(c, candidates, todos, done, ignored, canceled);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (list.isEmpty)
          YzEmpty(
            _tab == '待审核' ? '没有需要你确认的事情' : '这里还没有内容',
            desc: _tab == '待审核'
                ? '整理记录时，可能要办的事会先放到这里，等你确认。'
                : '手动加一条，或从待审核里确认一条。',
            icon: Icons.checklist_outlined,
          )
        else
          for (final t in list) ...[
            _card(context, c, t),
            const SizedBox(height: 8),
          ],
        if (_tab == '待审核' && ignored.isNotEmpty) ...[
          const SizedBox(height: 6),
          ExpansionTile(
            title: Text('已忽略（${ignored.length}）',
                style: TextStyle(fontSize: 12, color: context.yz.fg2)),
            tilePadding: EdgeInsets.zero,
            children: [
              for (final t in ignored)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _card(context, c, t),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _card(BuildContext context, YuzhanController c, YzTodoItem t) {
    final p = context.yz;
    final isCandidate = t.status == YzTodoStatus.candidate;
    final isIgnored = t.status == YzTodoStatus.ignored;
    final isDone = t.status == YzTodoStatus.done;
    final isCanceled = t.status == YzTodoStatus.canceled;
    final selected = _selectedId == t.id;
    return InkWell(
      onTap: () => setState(() => _selectedId = t.id),
      borderRadius: BorderRadius.circular(p.radiusSm),
      child: YzCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        color: selected ? p.bg3 : p.bg2,
        radius: p.radiusSm,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isCandidate)
                  Container(
                    width: 4,
                    height: 36,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                        color: p.orange,
                        borderRadius: BorderRadius.circular(2)),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.title,
                          style: TextStyle(
                              fontSize: 13,
                              color: isDone || isCanceled || isIgnored
                                  ? p.fg2
                                  : p.fg0,
                              decoration: isDone || isCanceled
                                  ? TextDecoration.lineThrough
                                  : null)),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (t.who.isNotEmpty) t.who,
                          if (t.createdAt.isNotEmpty) t.createdAt,
                          if (t.dueAt.isNotEmpty) '提到 ${t.dueAt}',
                        ].join(' · '),
                        style: TextStyle(fontSize: 10, color: p.fg2),
                      ),
                    ],
                  ),
                ),
                YzBadge(FrontendCopy.status(t.status),
                    variant: isCandidate
                        ? YzBadgeVariant.orange
                        : isDone
                            ? YzBadgeVariant.green
                            : YzBadgeVariant.neutral),
              ],
            ),
            if (t.sourceQuote.isNotEmpty) ...[
              const SizedBox(height: 8),
              YzCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                color: p.bg1,
                radius: p.radiusXs,
                child: Text('「${t.sourceQuote}」',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.fg1, height: 1.4)),
              ),
            ],
            if (t.reasonText.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(t.reasonText,
                  style: TextStyle(fontSize: 11, color: p.fg2, height: 1.4)),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isCandidate) ...[
                  YzButton('收进待办',
                      size: YzButtonSize.sm,
                      onPressed: () async {
                        await c.acceptCandidate(t);
                        if (context.mounted) {
                          yzToast(context, '已收进待办');
                        }
                      }),
                  YzButton('改一下',
                      variant: YzButtonVariant.outline,
                      size: YzButtonSize.sm,
                      onPressed: () => _editDialog(context, c, t)),
                  YzButton('忽略',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () async {
                        await c.updateCandidate(t.id,
                            status: YzTodoStatus.ignored);
                        if (context.mounted) {
                          yzToast(context, '已忽略，可在折叠区找回');
                        }
                      }),
                ],
                if (isIgnored)
                  YzButton('找回',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => c.updateCandidate(t.id,
                          status: YzTodoStatus.candidate)),
                if (t.locatorKey.isNotEmpty || t.sessionId.isNotEmpty)
                  YzButton('查看原消息',
                      icon: Icons.open_in_new,
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () async {
                        final ok = await c.locateTodoSource(t);
                        if (context.mounted && !ok) {
                          yzToast(context, '这条消息已不在当前档案');
                        }
                      }),
                if (t.status == YzTodoStatus.todo || isDone) ...[
                  YzButton('改一下',
                      variant: YzButtonVariant.outline,
                      size: YzButtonSize.sm,
                      onPressed: () => _editDialog(context, c, t)),
                  YzButton(isDone ? '恢复' : '完成',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => c.setTodoStatus(
                          t.id,
                          isDone ? YzTodoStatus.todo : YzTodoStatus.done)),
                  YzButton('取消待办',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () async {
                        await c.setTodoStatus(t.id, YzTodoStatus.canceled);
                        if (context.mounted) {
                          yzToast(context, '已取消待办');
                        }
                      }),
                ],
                if (isCanceled || isDone)
                  YzButton('移除',
                      variant: YzButtonVariant.ghost,
                      size: YzButtonSize.sm,
                      onPressed: () => c.removeTodo(t.id)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detail(BuildContext context, YuzhanController c) {
    final p = context.yz;
    YzTodoItem? t;
    for (final item in c.todos) {
      if (item.id == _selectedId) {
        t = item;
        break;
      }
    }
    if (t == null) {
      return Center(
        child: Text('点一条事项看来源原话',
            style: TextStyle(fontSize: 12, color: p.fg2)),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(t.title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        YzBadge(FrontendCopy.status(t.status),
            variant: t.status == YzTodoStatus.candidate
                ? YzBadgeVariant.orange
                : t.status == YzTodoStatus.done
                    ? YzBadgeVariant.green
                    : YzBadgeVariant.neutral),
        const SizedBox(height: 16),
        _kv(context, '谁说的', t.who.isEmpty ? '未记录' : t.who),
        _kv(context, '时间', t.createdAt),
        if (t.dueAt.isNotEmpty) _kv(context, '提到', t.dueAt),
        if (t.note.isNotEmpty) _kv(context, '我的备注', t.note),
        const SizedBox(height: 14),
        Text('来源原话',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        YzCard(
          padding: const EdgeInsets.all(12),
          child: Text(
            t.sourceQuote.isEmpty ? '这条事项没有来源原话' : '「${t.sourceQuote}」',
            style: TextStyle(fontSize: 12, color: p.fg0, height: 1.6),
          ),
        ),
        if (t.reasonText.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(t.reasonText,
              style: TextStyle(fontSize: 11, color: p.fg2, height: 1.5)),
        ],
        const SizedBox(height: 14),
        if (t.locatorKey.isNotEmpty || t.sessionId.isNotEmpty)
          YzButton('定位到原消息',
              icon: Icons.open_in_new,
              variant: YzButtonVariant.outline,
              fullWidth: true,
              onPressed: () async {
                final ok = await c.locateTodoSource(t!);
                if (context.mounted && !ok) {
                  yzToast(context, '这条消息已不在当前档案');
                }
              }),
      ],
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final p = context.yz;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 64,
              child: Text(k, style: TextStyle(fontSize: 11, color: p.fg2))),
          Expanded(
              child: Text(v, style: TextStyle(fontSize: 11, color: p.fg0))),
        ],
      ),
    );
  }

  Future<void> _editDialog(
      BuildContext context, YuzhanController c, YzTodoItem? item) async {
    final title = TextEditingController(text: item?.title ?? '');
    final due = TextEditingController(text: item?.dueAt ?? '');
    final note = TextEditingController(text: item?.note ?? '');
    final isCandidate = item?.status == YzTodoStatus.candidate;
    final ok = await yzShowDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.yz.bg2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ctx.yz.radiusMd),
          side: BorderSide(color: ctx.yz.line),
        ),
        title: Text(item == null ? '添加一件事' : '改一下'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: title,
                autofocus: true,
                decoration: yzInputDecoration(ctx.yz, hintText: '要办什么')),
            const SizedBox(height: 8),
            TextField(
                controller: due,
                decoration:
                    yzInputDecoration(ctx.yz, hintText: '时间（可留空）')),
            const SizedBox(height: 8),
            TextField(
                controller: note,
                decoration:
                    yzInputDecoration(ctx.yz, hintText: '备注（可留空）')),
          ],
        ),
        actions: [
          YzButton('取消',
              variant: YzButtonVariant.ghost,
              onPressed: () => Navigator.pop(ctx, false)),
          YzButton(item == null
              ? '加进待办'
              : isCandidate
                  ? '保存候选'
                  : '保存', onPressed: () {
            if (title.text.trim().isEmpty) return;
            Navigator.pop(ctx, true);
          }),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (item == null) {
      await c.addManualTodo(title.text, dueAt: due.text, note: note.text);
      yzToast(context, '已加进待办');
    } else if (isCandidate) {
      await c.updateCandidate(item.id,
          title: title.text, dueAt: due.text, note: note.text);
      yzToast(context, '已改好，仍在待审核里等你确认');
    } else {
      await c.updateTodoItem(item.id,
          title: title.text, dueAt: due.text, note: note.text);
      yzToast(context, '已改好');
    }
  }
}
