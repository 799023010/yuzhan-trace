// F-17 联系人档案：别名、置顶、隐藏、分组、标签；只写语栈侧车按 profile_id 分域
import '../yuzhan/services/workspace_db.dart';

class ContactArchiveFields {
  const ContactArchiveFields({
    this.myRemark,
    this.tags,
    this.memo,
    this.pinned,
    this.hidden,
    this.group,
    this.clearGroups = false,
  });

  final String? myRemark;
  final List<String>? tags;
  final String? memo;
  final bool? pinned;
  final bool? hidden;
  final String? group;
  final bool clearGroups;
}

class ContactArchiveService {
  ContactArchiveService(this.db);

  final WorkspaceDb db;

  Future<void> updateFields(
    String profileId,
    String contactKey,
    ContactArchiveFields f,
  ) async {
    if (profileId.isEmpty || contactKey.isEmpty) return;
    await db.upsertContactProfile(
      profileId,
      contactKey,
      myRemark: f.myRemark,
      tags: f.tags,
      memo: f.memo,
      pinned: f.pinned,
      hidden: f.hidden,
    );
    if (f.clearGroups) {
      await db.clearContactGroups(profileId, contactKey);
    }
    final g = f.group?.trim() ?? '';
    if (g.isNotEmpty) {
      await db.upsertContactRelation(profileId, contactKey, g);
    }
  }

  /// 置顶优先、隐藏沉底；排序只依赖侧车标记，不改微信联系人顺序
  int compare(
    String profileId,
    String keyA,
    String nameA,
    String keyB,
    String nameB,
    Map<String, Map<String, dynamic>> profiles,
  ) {
    final a = profiles[keyA];
    final b = profiles[keyB];
    final pa = (a?['pinned'] as int? ?? 0) == 1 ? 1 : 0;
    final pb = (b?['pinned'] as int? ?? 0) == 1 ? 1 : 0;
    if (pa != pb) return pb - pa;
    final ha = (a?['hidden'] as int? ?? 0) == 1 ? 1 : 0;
    final hb = (b?['hidden'] as int? ?? 0) == 1 ? 1 : 0;
    if (ha != hb) return ha - hb;
    return nameA.compareTo(nameB);
  }
}
