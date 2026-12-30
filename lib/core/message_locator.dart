// F-19 稳定消息定位键：账号 + 会话ID + 消息来源 + local_id + sort_seq + create_time + server_id
// 纯函数、宿主无关；供 M2 归档清单、M3 标注与待审核溯源共用
import '../models/message.dart';

class MessageLocator {
  const MessageLocator({
    required this.profileId,
    required this.sessionId,
    required this.source,
    required this.localId,
    required this.sortSeq,
    required this.createTime,
    required this.serverId,
  });

  final String profileId;
  final String sessionId;
  final String source;
  final int localId;
  final int sortSeq;
  final int createTime;
  final int serverId;

  /// 七要素 canonical 键；空字段用 '-' 占位，分隔符固定不省略
  String get canonicalKey => [
        'v1',
        _seg(profileId),
        _seg(sessionId),
        _seg(source),
        '$localId',
        '$sortSeq',
        '$createTime',
        '$serverId',
      ].join('|');

  /// M1 既有 `msg_<session>_<localId>_<createTime>` 兼容键
  String get legacyKey => 'msg_${sessionId}_${localId}_$createTime';

  /// profile_id 本身含 '|'（wxid|dbRoot），必须转义避免破坏 8 段结构
  static String _seg(String raw) {
    final clean = raw.trim().replaceAll('%', '%25').replaceAll('|', '%7C');
    return clean.isEmpty ? '-' : clean;
  }

  static String _unseg(String raw) {
    if (raw == '-') return '';
    return raw.replaceAll('%7C', '|').replaceAll('%25', '%');
  }

  factory MessageLocator.fromMessage(
    Message message, {
    required String profileId,
    required String sessionId,
  }) =>
      MessageLocator(
        profileId: profileId,
        sessionId: sessionId,
        source: message.source,
        localId: message.localId,
        sortSeq: message.sortSeq,
        createTime: message.createTime,
        serverId: message.serverId,
      );

  static MessageLocator? parse(String key) {
    final parts = key.split('|');
    if (parts.length != 8 || parts.first != 'v1') return null;
    final localId = int.tryParse(parts[4]);
    final sortSeq = int.tryParse(parts[5]);
    final createTime = int.tryParse(parts[6]);
    final serverId = int.tryParse(parts[7]);
    if (localId == null || sortSeq == null || createTime == null || serverId == null) {
      return null;
    }
    return MessageLocator(
      profileId: _unseg(parts[1]),
      sessionId: _unseg(parts[2]),
      source: _unseg(parts[3]),
      localId: localId,
      sortSeq: sortSeq,
      createTime: createTime,
      serverId: serverId,
    );
  }

  /// 同一条消息在只读库中的匹配判据（优先完整七要素，缺项时回退三要素）
  bool matches(Message m) {
    if (m.localId != localId || m.createTime != createTime) return false;
    if (source.isNotEmpty && m.source != source) return false;
    if (serverId > 0 && m.serverId != serverId) return false;
    return true;
  }

  /// 从既有 `msg_<session>_<localId>_<createTime>` 解析出会话与消息三要素
  static ({String sessionId, int localId, int createTime})? parseLegacy(
      String key) {
    if (!key.startsWith('msg_')) return null;
    final parts = key.substring(4).split('_');
    if (parts.length < 3) return null;
    final createTime = int.tryParse(parts.last);
    final localId = int.tryParse(parts[parts.length - 2]);
    if (createTime == null || localId == null) return null;
    return (
      sessionId: parts.sublist(0, parts.length - 2).join('_'),
      localId: localId,
      createTime: createTime,
    );
  }

  @override
  String toString() => canonicalKey;
}
