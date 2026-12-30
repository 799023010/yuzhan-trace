// M4 · F-31：分析口径人话化与三维度只读计算（纯函数、零 IO、宿主无关）
// 所有结论附可跳回原消息的 F-19 定位键；禁止玄学指标与实现词。
import 'dart:convert';
import 'library_filter.dart';

class YzInsight {
  const YzInsight({
    required this.id,
    required this.dimension,
    required this.title,
    required this.plainText,
    required this.basis,
    required this.evidence,
    this.value = 0,
  });

  final String id;
  final String dimension;
  final String title;
  final String plainText;
  final String basis;
  final List<String> evidence;
  final int value;

  Map<String, dynamic> toJson() => {
        'id': id,
        'dimension': dimension,
        'title': title,
        'plain_text': plainText,
        'basis': basis,
        'evidence': evidence,
        'value': value,
      };
}

/// F-29 / F-31 禁用词：玄学指标、实现词与不可证伪表述
const List<String> yzInsightForbiddenWords = [
  '情感分',
  '亲密度',
  '人格',
  '画像',
  '匹配度',
  '缘分',
  '玄学',
  '置信度',
  '模型',
  '规则 ID',
  '规则ID',
  '算法分',
  '预测你',
  'AI 评分',
  'AI评分',
  '概率为',
];

bool yzHasForbiddenInsightWord(String text) {
  final lower = text.toLowerCase();
  return yzInsightForbiddenWords.any((w) => lower.contains(w.toLowerCase()));
}

/// 维度一：按人 / 群 / 时间互动
/// 行字段：session_id / session_title / is_group / create_time / locator_key
List<YzInsight> yzInteractionInsights(
  Iterable<Map<String, dynamic>> messages, {
  int topN = 6,
}) {
  final rows = messages.toList();
  if (rows.isEmpty) return const [];
  final bySession = <String, _SessionAgg>{};
  final byMonth = <String, int>{};
  for (final r in rows) {
    final sid = '${r['session_id'] ?? ''}';
    if (sid.isEmpty) continue;
    final t = _int(r['create_time'] ?? r['createTime']);
    final key = '${r['locator_key'] ?? r['locatorKey'] ?? ''}';
    final agg = bySession.putIfAbsent(sid, () => _SessionAgg(
          id: sid,
          title: '${r['session_title'] ?? sid}',
          isGroup: r['is_group'] == true || r['is_group'] == 1,
        ));
    agg.count++;
    if (t > agg.lastTime) {
      agg.lastTime = t;
      if (key.isNotEmpty) agg.evidence = key;
    } else if (agg.evidence.isEmpty && key.isNotEmpty) {
      agg.evidence = key;
    }
    final dt = DateTime.fromMillisecondsSinceEpoch(t * 1000);
    final month = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
    byMonth[month] = (byMonth[month] ?? 0) + 1;
  }
  final sorted = bySession.values.toList()
    ..sort((a, b) {
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : a.title.compareTo(b.title);
    });
  final insights = <YzInsight>[];
  for (final a in sorted.take(topN)) {
    final kind = a.isGroup ? '群聊' : '好友';
    insights.add(YzInsight(
      id: 'interaction_${a.id}',
      dimension: '按人与群互动',
      title: a.title,
      plainText: '这个$kind一共聊了 ${a.count} 条，最近一次是 ${_day(a.lastTime)}。',
      basis: '按当前范围内该会话的消息条数统计，最近时间取最后一条消息。',
      evidence: a.evidence.isEmpty ? const [] : [a.evidence],
      value: a.count,
    ));
  }
  if (byMonth.isNotEmpty) {
    final entry = byMonth.entries.reduce(
        (a, b) => a.value >= b.value ? a : b);
    Map<String, dynamic>? sample;
    for (final r in rows) {
      final t = _int(r['create_time'] ?? r['createTime']);
      final d = DateTime.fromMillisecondsSinceEpoch(t * 1000);
      if ('${d.year}-${d.month.toString().padLeft(2, '0')}' == entry.key) {
        sample = r;
        break;
      }
    }
    final key = sample == null
        ? ''
        : '${sample['locator_key'] ?? sample['locatorKey'] ?? ''}';
    insights.add(YzInsight(
      id: 'interaction_active_month',
      dimension: '按时间互动',
      title: '聊得最多的月份',
      plainText: '${entry.key} 这个月消息最多，共 ${entry.value} 条。',
      basis: '按消息发生月份分组计数，只统计当前范围内可见消息。',
      evidence: key.isEmpty ? const [] : [key],
      value: entry.value,
    ));
  }
  return insights;
}

/// 维度二：文件类型分布
/// 行字段：name / locator_key / size_bytes
List<YzInsight> yzFileTypeInsights(Iterable<Map<String, dynamic>> assets) {
  final rows = assets.toList();
  if (rows.isEmpty) return const [];
  final byCategory = <String, _CategoryAgg>{};
  for (final r in rows) {
    final name = '${r['name'] ?? ''}';
    final cat = yzFileCategory(name);
    final key = '${r['locator_key'] ?? r['locatorKey'] ?? ''}';
    final agg = byCategory.putIfAbsent(cat, () => _CategoryAgg(name: cat));
    agg.count++;
    agg.bytes += _int(r['size_bytes'] ?? r['sizeBytes'] ?? r['size']);
    if (agg.evidence.isEmpty && key.isNotEmpty) agg.evidence = key;
  }
  final sorted = byCategory.values.toList()
    ..sort((a, b) {
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
  return sorted
      .map((a) => YzInsight(
            id: 'filetype_${a.name}',
            dimension: '文件类型分布',
            title: a.name,
            plainText: '共 ${a.count} 个，在 ${rows.length} 个原件里占 ${a.count} 个，合计 ${_size(a.bytes)}。',
            basis: '按文件名扩展名归类计数，不读取文件内容、不做内容识别。',
            evidence: a.evidence.isEmpty ? const [] : [a.evidence],
            value: a.count,
          ))
      .toList();
}

/// 维度三：待办完成情况
/// 行字段：status(candidate/todo/done/ignored/canceled) / title / locator_key
List<YzInsight> yzTodoCompletionInsights(Iterable<Map<String, dynamic>> items) {
  final rows = items.toList();
  final counts = <String, int>{
    'candidate': 0,
    'todo': 0,
    'done': 0,
    'ignored': 0,
    'canceled': 0,
  };
  String? doneEvidence;
  String? todoEvidence;
  for (final r in rows) {
    final s = '${r['status'] ?? ''}';
    if (!counts.containsKey(s)) continue;
    counts[s] = counts[s]! + 1;
    final key = '${r['locator_key'] ?? r['locatorKey'] ?? ''}';
    if (s == 'done' && doneEvidence == null && key.isNotEmpty) {
      doneEvidence = key;
    }
    if (s == 'todo' && todoEvidence == null && key.isNotEmpty) {
      todoEvidence = key;
    }
  }
  final total = rows.length;
  if (total == 0) {
    return [
      YzInsight(
        id: 'todo_empty',
        dimension: '待办完成情况',
        title: '还没有待办',
        plainText: '现在没有待审核或待办，保持这样就好。',
        basis: '统计本机侧车待审核与待办条目。',
        evidence: const [],
      )
    ];
  }
  final evidence = <String>[
    if (doneEvidence != null) doneEvidence,
    if (todoEvidence != null) todoEvidence,
  ];
  return [
    YzInsight(
      id: 'todo_done',
      dimension: '待办完成情况',
      title: '已完成',
      plainText: '已完成 ${counts['done']} 件，共 ${total} 件；还有 ${counts['todo']} 件待办、${counts['candidate']} 件待审核。',
      basis: '按本机侧车条目的当前状态计数，忽略与已取消单独统计。',
      evidence: evidence,
      value: counts['done']!,
    ),
    YzInsight(
      id: 'todo_review',
      dimension: '待办完成情况',
      title: '需要你确认',
      plainText: '待审核 ${counts['candidate']} 件，已忽略 ${counts['ignored']} 件，已取消 ${counts['canceled']} 件。',
      basis: '待审核是本地整理出的候选，需你亲自收进待办；忽略的可随时找回。',
      evidence: const [],
      value: counts['candidate']!,
    ),
  ];
}

/// 汇总三维度并做禁用词自检（发现违规即抛错，杜绝玄学文案漏出）
List<YzInsight> yzAllInsights({
  required Iterable<Map<String, dynamic>> messages,
  required Iterable<Map<String, dynamic>> assets,
  required Iterable<Map<String, dynamic>> todos,
}) {
  final all = <YzInsight>[
    ...yzInteractionInsights(messages),
    ...yzFileTypeInsights(assets),
    ...yzTodoCompletionInsights(todos),
  ];
  for (final i in all) {
    if (yzHasForbiddenInsightWord('${i.title} ${i.plainText} ${i.basis}')) {
      throw StateError('分析文案包含禁用词：${i.id}');
    }
  }
  return all;
}

class _SessionAgg {
  _SessionAgg({required this.id, required this.title, required this.isGroup});
  final String id;
  final String title;
  final bool isGroup;
  int count = 0;
  int lastTime = 0;
  String evidence = '';
}

class _CategoryAgg {
  _CategoryAgg({required this.name});
  final String name;
  int count = 0;
  int bytes = 0;
  String evidence = '';
}

int _int(dynamic v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

String _day(int sec) {
  if (sec <= 0) return '时间未记录';
  final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String _size(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

// 防止 lint 报未使用导入：jsonEncode 供上层序列化 YzInsight.toJson 使用
String yzEncodeInsights(List<YzInsight> insights) =>
    jsonEncode(insights.map((i) => i.toJson()).toList());
