// F-18 消息标注：收藏、备注、标签；只写侧车，原始消息一字不改
import '../yuzhan/services/workspace_db.dart';

class MessageAnnotation {
  const MessageAnnotation({
    this.favorite = false,
    this.saved = false,
    this.note = '',
    this.tags = const [],
  });

  final bool favorite;
  final bool saved;
  final String note;
  final List<String> tags;
}

class AnnotationService {
  AnnotationService(this.db);

  final WorkspaceDb db;

  Future<void> setNote(
      String profileId, String msgKey, String note) async {
    await db.setAnnotation(profileId, msgKey, note: note.trim());
  }

  Future<void> setTags(
      String profileId, String msgKey, List<String> tags) async {
    await db.setAnnotation(profileId, msgKey, tags: tags);
  }

  Future<void> setFavorite(
      String profileId, String msgKey, bool favorite) async {
    await db.setAnnotation(profileId, msgKey, favorite: favorite);
  }

  Future<MessageAnnotation> get(
      String profileId, String msgKey) async {
    final rows = await db.getAnnotations(profileId);
    final row = rows[msgKey];
    if (row == null) return const MessageAnnotation();
    return MessageAnnotation(
      favorite: (row['favorite'] as int? ?? 0) == 1,
      saved: (row['saved'] as int? ?? 0) == 1,
      note: row['note'] as String? ?? '',
      tags: db.decodeTags(row['tags_json'] as String? ?? '[]'),
    );
  }
}
