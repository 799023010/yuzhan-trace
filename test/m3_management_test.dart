// M3 管理工作层回归测试：F-19 定位键 / F-16 备份恢复 / F-17 联系人档案 /
// F-18 消息标注 / F-28 待审核不自动挂载 / F-29 前台文案
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echotrace/core/annotation_service.dart';
import 'package:echotrace/core/contact_archive_service.dart';
import 'package:echotrace/core/core_settings.dart';
import 'package:echotrace/core/frontend_copy.dart';
import 'package:echotrace/core/message_locator.dart';
import 'package:echotrace/core/todo_analysis_service.dart';
import 'package:echotrace/core/workspace_backup.dart';
import 'package:echotrace/models/message.dart';
import 'package:echotrace/services/config_service.dart';
import 'package:echotrace/yuzhan/models.dart';
import 'package:echotrace/yuzhan/services/workspace_db.dart';

Message _msg({
  required int localId,
  required String content,
  int createTime = 1766620800,
  int serverId = 9001,
  int sortSeq = 12,
  String source = 'msg',
}) =>
    Message(
      localId: localId,
      serverId: serverId,
      localType: 1,
      sortSeq: sortSeq,
      realSenderId: 0,
      createTime: createTime,
      status: 0,
      uploadStatus: 0,
      downloadStatus: 0,
      serverSeq: 0,
      originSource: 0,
      source: source,
      messageContent: content,
      compressContent: '',
      packedInfoData: const [],
      parsedContent: content,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late WorkspaceDb db;
  late ConfigService cfg;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('yz_m3_test_');
    SharedPreferences.setMockInitialValues({'documents_path': temp.path});
    cfg = ConfigService();
    db = WorkspaceDb(configService: cfg);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('F-19 七要素定位键可解析并兼容既有 msg_ 键', () {
    final m = _msg(localId: 42, content: '明天前把清单发我');
    final loc = MessageLocator.fromMessage(m,
        profileId: 'wxid_a|D:/wechat', sessionId: 'wxid_b');
    expect(loc.canonicalKey.split('|').length, 8);
    expect(
        loc.canonicalKey.startsWith('v1|wxid_a%7CD:/wechat|wxid_b|msg|42|12|'),
        isTrue);
    final parsed = MessageLocator.parse(loc.canonicalKey);
    expect(parsed, isNotNull);
    expect(parsed!.profileId, 'wxid_a|D:/wechat');
    expect(parsed.localId, 42);
    expect(parsed.sortSeq, 12);
    expect(parsed.serverId, 9001);
    expect(parsed.sessionId, 'wxid_b');
    expect(parsed.legacyKey, 'msg_wxid_b_42_1766620800');
    expect(parsed.matches(m), isTrue);
    expect(MessageLocator.parseLegacy(parsed.legacyKey)?.localId, 42);
    expect(MessageLocator.parse('bad|key'), isNull);
  });

  test('F-16 备份带清单校验，恢复回到备份时状态并自动留恢复前备份', () async {
    final p1 = 'wxid_a|D:/wechat';
    await db.upsertProfile(
      profileId: p1,
      displayName: '张三的微信',
      dbRoot: 'D:/wechat',
      manualWxid: 'wxid_a',
      mode: 'backup',
    );
    await db.upsertContactProfile(p1, 'wxid_b', myRemark: '备份时的备注');
    final backup = WorkspaceBackup(db, config: cfg);
    final first = await backup.backup();
    expect(File(p.join(first.directory, 'workspace.db')).existsSync(), isTrue);
    expect(first.tableCounts.containsKey('contact_profile'), isTrue);
    expect(first.profileIds, contains(p1));

    // 备份后修改侧车
    await db.upsertContactProfile(p1, 'wxid_b', myRemark: '改动后的备注');
    expect((await db.getContactProfiles(p1))['wxid_b']?['my_remark'], '改动后的备注');

    await backup.restore(first.directory, onReopen: () async {
      await db.close();
      await db.open();
    });
    expect((await db.getContactProfiles(p1))['wxid_b']?['my_remark'], '备份时的备注');
    final list = await backup.list();
    expect(list.length, 2);
    expect(list.any((b) => b.label == '恢复前自动备份'), isTrue);

    // 篡改备份文件必须拒绝恢复
    final tampered = File(p.join(first.directory, 'workspace.db'));
    await tampered.writeAsString('tampered');
    await expectLater(
      backup.restore(first.directory),
      throwsA(isA<StateError>()),
    );
  });

  test('F-17 联系人置顶/隐藏/分组按 profile_id 分域', () async {
    final p1 = 'wxid_a|D:/wechat';
    final p2 = 'wxid_b|D:/wechat';
    final svc = ContactArchiveService(db);
    await svc.updateFields(
        p1,
        'wxid_c',
        const ContactArchiveFields(
          myRemark: '老王',
          tags: ['重要'],
          pinned: true,
          hidden: false,
          group: '客户',
        ));
    final profiles1 = await db.getContactProfiles(p1);
    final profiles2 = await db.getContactProfiles(p2);
    expect(profiles1['wxid_c']?['pinned'], 1);
    expect(profiles1['wxid_c']?['hidden'], 0);
    expect(profiles2.isEmpty, isTrue);
    expect(await db.getContactGroups(p1, 'wxid_c'), ['客户']);
    expect(await db.getContactGroups(p2, 'wxid_c'), isEmpty);

    await svc.updateFields(
        p1, 'wxid_c', const ContactArchiveFields(hidden: true));
    expect((await db.getContactProfiles(p1))['wxid_c']?['hidden'], 1);
    expect((await db.getContactProfiles(p1))['wxid_c']?['pinned'], 1);
    expect(
      svc.compare(p1, 'wxid_c', '老王', 'wxid_d', '小李', profiles1),
      lessThan(0),
    );
  });

  test('F-18 消息备注/标签只写侧车且按档案隔离', () async {
    final p1 = 'wxid_a|D:/wechat';
    final p2 = 'wxid_b|D:/wechat';
    final svc = AnnotationService(db);
    final key = 'msg_wxid_b_42_1766620800';
    final original = _msg(localId: 42, content: '原始消息文本');
    await svc.setNote(p1, key, '合同要跟一遍');
    await svc.setTags(p1, key, ['合同', '跟进']);
    await svc.setFavorite(p1, key, true);

    final a = await svc.get(p1, key);
    final b = await svc.get(p2, key);
    expect(a.note, '合同要跟一遍');
    expect(a.tags, ['合同', '跟进']);
    expect(a.favorite, isTrue);
    expect(b.note, '');
    expect(b.tags, isEmpty);
    expect(original.displayContent, '原始消息文本');
  });

  test('F-28 增量识别只写待审核，去重且唯一人工确认入口才写待办', () async {
    final p1 = 'wxid_a|D:/wechat';
    final settings = CoreSettings(db);
    final svc = TodoAnalysisService(db, settings);
    final m = _msg(localId: 7, content: '明天之前把清单发我核对一下');
    final list = [m];

    final first = await svc.analyzeIncremental(p1, list,
        sessionId: 'wxid_b', who: '老王');
    expect(first, 1);
    // 同样内容再次增量：指纹去重，返回 0 且完全静默
    expect(
        await svc.analyzeIncremental(p1, list,
            sessionId: 'wxid_b', who: '老王'),
        0);

    var todos = await db.getTodos(p1);
    expect(todos.length, 1);
    expect(todos.first.status, YzTodoStatus.candidate);
    expect(todos.first.sourceQuote, '明天之前把清单发我核对一下');
    expect(todos.first.reasonText, contains('老王'));
    expect(todos.first.who, '老王');
    expect(todos.first.locatorKey,
        MessageLocator.fromMessage(m, profileId: p1, sessionId: 'wxid_b').canonicalKey);

    // 忽略 → 找回 → 人工收进待办
    await db.updateTodoCandidate(p1, todos.first.id,
        status: YzTodoStatus.ignored);
    expect((await db.getTodos(p1)).first.status, YzTodoStatus.ignored);
    expect(await svc.analyzeIncremental(p1, list,
        sessionId: 'wxid_b', who: '老王'), 0);
    await db.updateTodoCandidate(p1, todos.first.id,
        status: YzTodoStatus.candidate);
    await db.acceptTodoCandidate(p1, todos.first);
    todos = await db.getTodos(p1);
    expect(todos.first.status, YzTodoStatus.todo);
    expect(todos.first.sourceQuote, '明天之前把清单发我核对一下');

    await db.setTodoStatus(p1, todos.first.id, YzTodoStatus.done);
    expect((await db.getTodos(p1)).first.status, YzTodoStatus.done);
    await db.setTodoStatus(p1, todos.first.id, YzTodoStatus.canceled);
    expect((await db.getTodos(p1)).first.status, YzTodoStatus.canceled);
  });

  test('F-29 前台人话文案不含实现词', () {
    expect(FrontendCopy.candidateBadge(0), '');
    expect(FrontendCopy.candidateBadge(3), '待审核 3 条');
    expect(FrontendCopy.candidateBadge(120), '待审核 99+ 条');
    expect(FrontendCopy.status(YzTodoStatus.candidate), '待审核');
    expect(FrontendCopy.status(YzTodoStatus.canceled), '已取消');
    expect(FrontendCopy.check('待审核 3 条 · 已收进待办'), isEmpty);
    expect(FrontendCopy.check('profile_id=wxid_a|sha256=abc'), isNotEmpty);
  });
}
