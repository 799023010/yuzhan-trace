// M2 内核闭环回归测试：档案隔离 / 策略分域 / 只读哈希 / 原件不覆盖 / 清单 / 任务重试
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echotrace/core/archive_service.dart';
import 'package:echotrace/core/core_settings.dart';
import 'package:echotrace/core/download_service.dart';
import 'package:echotrace/core/profile_catalog.dart';
import 'package:echotrace/core/readonly_verifier.dart';
import 'package:echotrace/core/task_center.dart';
import 'package:echotrace/services/config_service.dart';
import 'package:echotrace/services/database_service.dart';
import 'package:echotrace/yuzhan/models.dart';
import 'package:echotrace/yuzhan/services/workspace_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late WorkspaceDb db;
  late ConfigService cfg;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('yz_m2_test_');
    SharedPreferences.setMockInitialValues({'documents_path': temp.path});
    cfg = ConfigService();
    db = WorkspaceDb(configService: cfg);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('profile_id 按账号与目录分域', () {
    final a = WorkspaceDb.profileIdFor('wxid_a', 'D:/wechat');
    final b = WorkspaceDb.profileIdFor('wxid_b', 'D:/wechat');
    final c = WorkspaceDb.profileIdFor('wxid_a', 'D:/other');
    expect(a, isNot(b));
    expect(a, isNot(c));
    expect(a, 'wxid_a|D:/wechat');
  });

  test('内核策略按 profile_id 隔离且未配置时回退默认值', () async {
    final s = CoreSettings(db);
    await s.update('p1', (v) => v.copyWith(parsePageSize: 200));
    expect((await s.load('p1')).parsePageSize, 200);
    expect((await s.load('p2')).parsePageSize, YzCoreSettings.defaults.parsePageSize);
  });

  test('旧单值配置自动迁移为默认档案，导出配置不含密钥', () async {
    final fakeRoot = Directory(p.join(temp.path, 'legacy_wechat'))
      ..createSync(recursive: true);
    await cfg.saveDatabasePath(fakeRoot.path);
    await cfg.saveManualWxid('wxid_legacy');
    await cfg.saveDecryptKey('SUPER_SECRET_KEY');
    final catalog = ProfileCatalog(db, cfg);
    await catalog.migrateFromLegacy();
    final list = await catalog.list();
    expect(list.length, 1);
    expect(list.first.displayName, '我的微信');
    expect(await db.getActiveProfileId(), list.first.profileId);
    final exported = jsonEncode(catalog.exportPortable(list));
    expect(exported.contains('SUPER_SECRET_KEY'), isFalse);
    expect(exported.contains('decrypt_key'), isFalse);
  });

  test('切换前预检对不存在目录给出人话问题并拒绝切换', () async {
    final catalog = ProfileCatalog(db, cfg);
    final check = await catalog.preflight(const YzProfileDraft(
      displayName: '测试',
      dbRoot: 'Z:/不存在的目录_xyz',
      mode: 'backup',
    ));
    expect(check.ok, isFalse);
    expect(check.issues.join(), contains('文件夹不存在'));
  });

  test('只读哈希前后一致，原始文件被改动时可发现', () async {
    final file = File(p.join(temp.path, 'msg.db'))
      ..writeAsBytesSync([1, 2, 3, 4]);
    final verifier = ReadOnlyVerifier(db);
    final before = await verifier.snapshot('p1', files: [file.path]);
    expect(before.checkedFiles, 1);
    final after = await verifier.verify(
      'p1',
      before: before,
      files: [file.path],
    );
    expect(after.equal, isTrue);
    final next = await verifier.snapshot('p1', files: [file.path]);
    file.writeAsBytesSync([1, 2, 3, 9]);
    final changed = await verifier.snapshot('p1', files: [file.path]);
    expect(changed.beforeHash, isNot(next.beforeHash));
    final reports = await db.getReadonlyReports('p1');
    expect(reports.isNotEmpty, isTrue);
  });

  test('原件同名复制不覆盖并生成独立 SHA-256', () async {
    final dir = Directory(p.join(temp.path, 'files'))
      ..createSync(recursive: true);
    final src1 = File(p.join(temp.path, 'a1.txt'))
      ..writeAsStringSync('first');
    final src2 = File(p.join(temp.path, 'a2.txt'))
      ..writeAsStringSync('second');
    final c1 = await ArchiveService.copyUnique(src1, dir, '合同.txt');
    final c2 = await ArchiveService.copyUnique(src2, dir, '合同.txt');
    expect(p.basename(c1.path), '合同.txt');
    expect(p.basename(c2.path), '合同(1).txt');
    expect(await c1.readAsString(), 'first');
    expect(await c2.readAsString(), 'second');
    expect(await ReadOnlyVerifier.hashFile(c1),
        isNot(await ReadOnlyVerifier.hashFile(c2)));
  });

  test('下载原件附清单与校验，同名不覆盖', () async {
    final src = File(p.join(temp.path, 'photo.jpg'))
      ..writeAsBytesSync([9, 8, 7, 6]);
    final out = Directory(p.join(temp.path, 'downloads'))
      ..createSync(recursive: true);
    final service = DownloadService(
      db: db,
      config: cfg,
      database: DatabaseService(),
      settings: CoreSettings(db),
      verifier: ReadOnlyVerifier(db),
    );
    final target = YzPreviewTarget(
      id: 'asset_1',
      name: 'photo.jpg',
      kind: 'image',
      path: src.path,
      sender: '张三',
      session: '测试会话',
    );
    for (var i = 0; i < 2; i++) {
      final result = await service.downloadOriginals(
        profileId: 'p1',
        targets: [target],
        outputDir: out.path,
      );
      expect(result.detail, contains('已下载 1 个原件'));
      expect(result.readonlyEqual, isTrue);
    }
    final names = (await out.list().toList())
        .map((e) => p.basename(e.path))
        .toList()
      ..sort();
    expect(names.contains('photo.jpg'), isTrue);
    expect(names.contains('photo(1).jpg'), isTrue);
    final manifests = names.where((n) => n.startsWith('download_manifest_')).toList();
    expect(manifests.length, 2);
    final manifest = jsonDecode(
        await File(p.join(out.path, manifests.first)).readAsString());
    expect(manifest['count'], 1);
    expect(manifest['files'][0]['sha256'],
        await ReadOnlyVerifier.hashFile(src));
    expect(manifest['readonly_check']['equal'], isTrue);
  });

  test('任务中心失败留痕且可按原工厂重试', () async {
    final center = TaskCenter(db);
    var attempt = 0;
    YzTaskAction action(YzCoreTask _) => (progress) async {
          attempt++;
          if (attempt == 1) {
            throw const FileSystemException('Access denied', 'readonly');
          }
          return const YzTaskResult(detail: '已存好');
        };
    final id = center.enqueue(
      profileId: 'p1',
      kind: YzTaskKind.save,
      title: '存好这段聊天',
      action: action(const YzCoreTask(
          profileId: 'p1',
          taskId: 'dummy',
          kind: YzTaskKind.save,
          status: YzTaskStatus.queued,
          title: '',
          createdAt: 0)),
      retryFactory: action,
    );
    final failed = await center.awaitTask(id);
    expect(failed?.status, YzTaskStatus.failed);
    expect(failed?.error, contains('权限'));
    expect(failed?.error.contains('disk denied'), isFalse);
    final retryId = await center.retry('p1', id);
    final done = await center.awaitTask(retryId);
    expect(done?.status, YzTaskStatus.done);
    expect(done?.retryOf, id);
  });
}
