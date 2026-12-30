// 统一只读解析调度：按设置生效页大小/上限/媒体策略，并产出 F-19 稳定定位键
import '../models/chat_session.dart';
import '../models/message.dart';
import '../services/database_service.dart';
import 'core_settings.dart';
import 'task_center.dart';

/// F-19 稳定消息定位键：账号 + 会话 + 来源 + local_id + sort_seq + create_time + server_id
String yzStableMessageKey(
    String profileId, String sessionId, Message m) {
  return [
    profileId,
    sessionId,
    m.originSource,
    m.localId,
    m.sortSeq,
    m.createTime,
    m.serverId,
  ].join('|');
}

class YzParsedRange {
  const YzParsedRange({
    required this.messages,
    required this.keys,
    required this.scanned,
    this.truncated = false,
  });

  /// 时间正序（旧 → 新）
  final List<Message> messages;
  final List<String> keys;
  final int scanned;
  final bool truncated;
}

class ParseScheduler {
  ParseScheduler(this.database, this.settings, this.taskCenter);

  final DatabaseService database;
  final CoreSettings settings;
  final TaskCenter taskCenter;

  /// 仅用于无档案上下文时的默认值读取；实际保存任务始终按 profileId 取策略
  Future<YzCoreSettings> get config async => settings.load('');

  Future<List<ChatSession>> loadSessions() => database.getSessions();

  /// 单页只读拉取，返回按时间正序的消息（供 UI 分页复用）
  Future<List<Message>> loadMessagesPage(
    String sessionId, {
    required int limit,
    required int offset,
  }) async {
    final fetched = await database.getMessages(
      sessionId,
      limit: limit.clamp(1, 500),
      offset: offset < 0 ? 0 : offset,
    );
    return fetched.reversed.toList();
  }

  /// 按时间范围收集消息：从最新往旧分页，直到早于 fromSec 或触及 maxMessages
  Future<YzParsedRange> collectRange(
    String profileId,
    String sessionId, {
    int? fromSec,
    int? toSec,
    int? maxMessages,
    YzCoreSettings? effective,
    YzTaskProgress? progress,
  }) async {
    final cfg = effective ?? await config;
    final pageSize = (cfg.parsePageSize * 2).clamp(50, 500);
    final limit = (maxMessages ?? cfg.parseMaxMessages).clamp(1, 50000);
    final collected = <Message>[];
    final seen = <String>{};
    var offset = 0;
    var truncated = false;

    while (collected.length < limit) {
      final page = await database.getMessages(
        sessionId,
        limit: pageSize,
        offset: offset,
      );
      if (page.isEmpty) break;
      var stop = false;
      for (final m in page) {
        if (toSec != null && m.createTime > toSec) continue;
        if (fromSec != null && m.createTime < fromSec) {
          stop = true;
          break;
        }
        final key = yzStableMessageKey(profileId, sessionId, m);
        if (seen.add(key)) collected.add(m);
        if (collected.length >= limit) {
          truncated = true;
          break;
        }
      }
      offset += page.length;
      progress?.report(collected.length, limit, '已整理 ${collected.length} 条');
      if (stop || page.length < pageSize || truncated) break;
    }
    collected.sort((a, b) => a.createTime.compareTo(b.createTime));
    return YzParsedRange(
      messages: collected,
      keys: collected
          .map((m) => yzStableMessageKey(profileId, sessionId, m))
          .toList(),
      scanned: offset,
      truncated: truncated,
    );
  }

  bool shouldIncludeMedia(Message m, YzCoreSettings cfg) {
    if (!cfg.saveIncludeMedia) return false;
    if (m.isImageMessage) return cfg.parseIncludeImage;
    if (m.isVoiceMessage) return cfg.parseIncludeVoice;
    return true;
  }
}
