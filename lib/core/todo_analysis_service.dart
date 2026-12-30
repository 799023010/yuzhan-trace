// F-28 本地规则增量识别：只写 todo_candidate「待审核」，绝不自动挂载待办（红线 9）
import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/message.dart';
import '../yuzhan/services/workspace_db.dart';
import 'core_settings.dart';
import 'message_locator.dart';

abstract final class TodoRules {
  static const List<String> timeWords = [
    '今天', '明天', '后天', '下周', '这周', '本周', '月底', '周前', '之前',
    '截止', '以前', '以内', '小时内', '天内', '点前', '号前', '日前', '之前',
  ];
  static const List<String> actionWords = [
    '记得', '麻烦', '发我', '给我', '核对', '确认', '提交', '整理', '安排',
    '准备', '回复', '转我', '发给你', '看一下', '处理', '补一下', '签一下',
  ];
}

class TodoAnalysisService {
  TodoAnalysisService(this.db, this.settings);

  final WorkspaceDb db;
  final CoreSettings settings;

  /// 增量扫描新消息，仅写入 todo_candidate；返回新增候选数（0 时前台完全静默）
  Future<int> analyzeIncremental(
    String profileId,
    List<Message> messages, {
    required String sessionId,
    String who = '',
    int limit = 3000,
  }) async {
    if (profileId.isEmpty || messages.isEmpty) return 0;
    if (!(await settings.load(profileId)).indexAutoTodoCandidates) return 0;
    var added = 0;
    for (final m in messages.take(limit)) {
      if (m.isSystemLike) continue;
      final quote = m.displayContent.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (quote.length < 4 || quote.length > 200 || quote.startsWith('[')) {
        continue;
      }
      final hasTime = TodoRules.timeWords.any(quote.contains);
      final hasAction = TodoRules.actionWords.any(quote.contains);
      if (!hasTime && !hasAction) continue;
      if (!hasTime || !hasAction) continue;

      final normalized = quote.toLowerCase().replaceAll(RegExp(r'[，。！？、,.!?\s]'), '');
      final fingerprint = sha256
          .convert(utf8.encode('$profileId|$sessionId|$normalized'))
          .toString()
          .substring(0, 32);
      final locator = MessageLocator.fromMessage(m,
          profileId: profileId, sessionId: sessionId);
      final title = quote.length > 60 ? '${quote.substring(0, 60)}…' : quote;
      final dt = m.createTimeDt;
      final day = '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      final speaker = who.trim().isEmpty ? '对方' : who.trim();
      final reason = '$speaker在 $day 提到「${quote.length > 24 ? '${quote.substring(0, 24)}…' : quote}」';
      final ok = await db.addTodoCandidate(
        profileId,
        'cand_$fingerprint',
        title,
        source: 'rule',
        who: speaker,
        sessionId: sessionId,
        sourceQuote: quote,
        reasonText: reason,
        dueAt: day,
        locatorKey: locator.canonicalKey,
        fingerprint: fingerprint,
      );
      if (ok) added++;
    }
    return added;
  }
}
