// F-11 数据源档案：多档案增改删切、切换预检与隔离、旧配置自动迁移
// 只管理本机侧车记录与配置指针，绝不写/删/移动微信原始缓存
import 'dart:io';
import 'package:path/path.dart' as p;
import '../services/config_service.dart';
import '../yuzhan/services/workspace_db.dart';

class YzProfile {
  const YzProfile({
    required this.profileId,
    required this.displayName,
    required this.dbRoot,
    required this.manualWxid,
    required this.mode,
    this.decryptKey = '',
    this.imageXorKey = '',
    this.imageAesKey = '',
    this.lastConnectedAt = 0,
  });

  final String profileId;
  final String displayName;
  final String dbRoot;
  final String manualWxid;
  final String mode;
  final String decryptKey;
  final String imageXorKey;
  final String imageAesKey;
  final int lastConnectedAt;

  factory YzProfile.fromRow(Map<String, dynamic> row) => YzProfile(
        profileId: _s(row['profile_id']),
        displayName: _s(row['display_name']),
        dbRoot: _s(row['db_root']),
        manualWxid: _s(row['manual_wxid']),
        mode: _s(row['mode']).isEmpty ? 'backup' : _s(row['mode']),
        decryptKey: _s(row['decrypt_key']),
        imageXorKey: _s(row['image_xor_key']),
        imageAesKey: _s(row['image_aes_key']),
        lastConnectedAt: _i(row['last_connected_at']),
      );

  /// 配置导出必须剔除密钥明文
  Map<String, dynamic> toPortableMap() => {
        'profile_id': profileId,
        'display_name': displayName,
        'db_root': dbRoot,
        'manual_wxid': manualWxid,
        'mode': mode,
        'last_connected_at': lastConnectedAt,
      };

  static String _s(dynamic v) => v == null ? '' : v.toString();
  static int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
}

class YzProfileDraft {
  const YzProfileDraft({
    this.profileId = '',
    required this.displayName,
    required this.dbRoot,
    this.manualWxid = '',
    this.mode = 'backup',
    this.decryptKey = '',
    this.imageXorKey = '',
    this.imageAesKey = '',
  });

  final String profileId;
  final String displayName;
  final String dbRoot;
  final String manualWxid;
  final String mode;
  final String decryptKey;
  final String imageXorKey;
  final String imageAesKey;

  String get derivedProfileId =>
      WorkspaceDb.profileIdFor(manualWxid, dbRoot);
}

class YzProfilePreflight {
  const YzProfilePreflight({
    required this.ok,
    required this.issues,
    this.warnings = const [],
  });

  /// true 仅代表可安全保存/切换档案；False 时调用方必须拒绝切换
  final bool ok;
  final List<String> issues;
  final List<String> warnings;
}

class ProfileCatalog {
  ProfileCatalog(this.db, this.config);

  final WorkspaceDb db;
  final ConfigService config;

  /// 旧单值配置自动迁移为默认档案；已有档案时什么都不做
  Future<void> migrateFromLegacy() async {
    final existing = await db.getProfiles();
    if (existing.isNotEmpty) return;
    final dbRoot = (await config.getDatabasePath() ?? '').trim();
    if (dbRoot.isEmpty) return;
    final wxid = (await config.getManualWxid() ?? '').trim();
    final profileId = WorkspaceDb.profileIdFor(wxid, dbRoot);
    await db.upsertProfile(
      profileId: profileId,
      displayName: '我的微信',
      dbRoot: dbRoot,
      manualWxid: wxid,
      mode: await config.getDatabaseMode(),
      decryptKey: await config.getDecryptKey() ?? '',
      imageXorKey: await config.getImageXorKey() ?? '',
      imageAesKey: await config.getImageAesKey() ?? '',
    );
    await db.setActiveProfileId(profileId);
  }

  Future<List<YzProfile>> list() async =>
      (await db.getProfiles()).map(YzProfile.fromRow).toList();

  Future<YzProfile?> active() async {
    final id = await db.getActiveProfileId();
    if (id == null || id.isEmpty) return null;
    final row = await db.getProfile(id);
    return row == null ? null : YzProfile.fromRow(row);
  }

  /// 切换前预检：目录存在、能识别出微信记录痕迹、模式合法、密钥状态
  Future<YzProfilePreflight> preflight(YzProfileDraft draft) async {
    final issues = <String>[];
    final warnings = <String>[];
    final root = draft.dbRoot.trim();
    if (root.isEmpty) {
      issues.add('还没选择微信记录所在位置');
    } else {
      final dir = Directory(root);
      if (!await dir.exists()) {
        issues.add('选中的文件夹不存在，请重新选择');
      } else {
        final names = (await dir.list().toList())
            .map((e) => p.basename(e.path).toLowerCase())
            .toSet();
        final looksLikeWechat = names.contains('db_storage') ||
            names.contains('msg') ||
            names.contains('wechat files');
        if (!looksLikeWechat) {
          warnings.add('这个文件夹里没看到熟悉的记录结构，可能选错了位置');
        }
        if (draft.manualWxid.trim().isNotEmpty &&
            !root.toLowerCase().contains(draft.manualWxid.toLowerCase())) {
          warnings.add('当前选中的位置与填写的账号名对不上，连不上时可再核对');
        }
      }
    }
    if (!const ['backup', 'realtime'].contains(draft.mode)) {
      issues.add('读取方式不正确，请重新选择');
    }
    if (draft.mode == 'realtime' && draft.decryptKey.trim().isEmpty) {
      issues.add('实时读取需要填写密钥，暂时不能切换');
    }
    if (draft.decryptKey.trim().isEmpty) {
      warnings.add('还没有填写密钥，需要时请补充，否则可能无法整理新记录');
    }
    return YzProfilePreflight(
      ok: issues.isEmpty,
      issues: issues,
      warnings: warnings,
    );
  }

  Future<YzProfile> upsert(YzProfileDraft draft) async {
    final id = draft.profileId.isNotEmpty
        ? draft.profileId
        : draft.derivedProfileId;
    await db.upsertProfile(
      profileId: id,
      displayName: draft.displayName,
      dbRoot: draft.dbRoot,
      manualWxid: draft.manualWxid,
      mode: draft.mode,
      decryptKey: draft.decryptKey,
      imageXorKey: draft.imageXorKey,
      imageAesKey: draft.imageAesKey,
    );
    final saved = await db.getProfile(id);
    return YzProfile.fromRow(saved!);
  }

  Future<void> delete(String profileId) async {
    await db.deleteProfile(profileId);
    final activeId = await db.getActiveProfileId();
    if (activeId == profileId) {
      final rest = await list();
      if (rest.isNotEmpty) {
        await db.setActiveProfileId(rest.first.profileId);
      } else {
        await db.setMeta('active_profile_id', '');
      }
    }
  }

  /// 激活档案：只更新本机配置指针；调用方随后重连数据库并重建 ViewState
  Future<YzProfile> activate(String profileId) async {
    final row = await db.getProfile(profileId);
    if (row == null) throw StateError('找不到这个档案');
    final profile = YzProfile.fromRow(row);
    final check = await preflight(YzProfileDraft(
      displayName: profile.displayName,
      dbRoot: profile.dbRoot,
      manualWxid: profile.manualWxid,
      mode: profile.mode,
      decryptKey: profile.decryptKey,
      imageXorKey: profile.imageXorKey,
      imageAesKey: profile.imageAesKey,
    ));
    if (!check.ok) throw StateError(check.issues.join('；'));
    await config.saveDatabasePath(profile.dbRoot);
    await config.saveManualWxid(profile.manualWxid);
    await config.saveDatabaseMode(profile.mode);
    await config.saveDecryptKey(profile.decryptKey);
    await config.saveImageXorKey(profile.imageXorKey);
    await config.saveImageAesKey(profile.imageAesKey);
    await config.setConfigured(true);
    await db.setActiveProfileId(profile.profileId);
    return profile;
  }

  /// 导出配置：不含任何密钥明文
  Map<String, dynamic> exportPortable(List<YzProfile> profiles) => {
        'version': 1,
        'exported_at': DateTime.now().toIso8601String(),
        'profiles': profiles.map((p) => p.toPortableMap()).toList(),
      };

  /// 导入配置：恢复非密钥字段，密钥一律留空由用户重新填写
  Future<int> importPortable(Map<String, dynamic> data) async {
    final list = data['profiles'];
    if (list is! List) return 0;
    var count = 0;
    for (final item in list) {
      if (item is! Map) continue;
      final root = '${item['db_root'] ?? ''}'.trim();
      if (root.isEmpty) continue;
      final wxid = '${item['manual_wxid'] ?? ''}'.trim();
      final name = '${item['display_name'] ?? '我的微信'}'.trim();
      final mode = '${item['mode'] ?? 'backup'}';
      await db.upsertProfile(
        profileId: WorkspaceDb.profileIdFor(wxid, root),
        displayName: name,
        dbRoot: root,
        manualWxid: wxid,
        mode: const ['backup', 'realtime'].contains(mode) ? mode : 'backup',
      );
      count++;
    }
    return count;
  }
}
