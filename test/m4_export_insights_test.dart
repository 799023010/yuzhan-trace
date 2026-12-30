// M4 导出与整理强化回归测试：
// F-20 检索过滤 / F-21 集合与时间线 / F-31 打包体量、清单、三维度与留痕分域
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echotrace/core/analytics_insights.dart';
import 'package:echotrace/core/export_manifest.dart';
import 'package:echotrace/core/library_filter.dart';
import 'package:echotrace/services/config_service.dart';
import 'package:echotrace/yuzhan/services/workspace_db.dart';

const int _day = 86400;

Map<String, dynamic> _asset({
  required String id,
  required String name,
  required String sessionId,
  required int createTime,
  String sender = '张三',
  bool saved = false,
  List<String> tags = const [],
  String locatorKey = '',
}) =>
    {
      'id': id,
      'name': name,
      'keyword': '$name $sender',
      'session_id': sessionId,
      'time_sec': createTime,
      'sender': sender,
      'kind': 'file',
      'saved': saved,
      'favorite': false,
      'tags': tags,
      'size_bytes': 2048,
      'locator_key': locatorKey,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late WorkspaceDb db;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('yz_m4_test_');
    SharedPreferences.setMockInitialValues({'documents_path': temp.path});
    db = WorkspaceDb(configService: ConfigService());
    await db.open();
  });

  tearDown(() async {
    await db.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('F-20 多维检索与文件归类按确定性口径生效', () {
    final rows = [
      _asset(
          id: 'a1',
          name: '合同.pdf',
          sessionId: 'wxid_a',
          createTime: 1000 * _day,
          sender: '张三',
          saved: true,
          tags: const ['重要']),
      _asset(
          id: 'a2',
          name: '报价表.xlsx',
          sessionId: 'wxid_b',
          createTime: 1010 * _day,
          sender: '李四',
          tags: const ['重要', '财务']),
      _asset(
          id: 'a3',
          name: '现场.jpg',
          sessionId: 'wxid_a',
          createTime: 1020 * _day,
          sender: '张三'),
    ];
    expect(yzFileCategory('合同.PDF'), 'PDF');
    expect(yzFileCategory('报价表.xlsx'), '表格');
    expect(yzFileCategory('现场.jpg'), '图片');
    expect(yzFileCategory('语音.amr'), '语音');

    final f = YzLibraryFilter(
      keyword: '合同',
      startAt: 999 * _day,
      endAt: 1001 * _day,
      sessionId: 'wxid_a',
      sender: '张三',
      tags: const ['重要'],
      savedOnly: true,
    );
    final hit = f.apply(rows);
    expect(hit.length, 1);
    expect(hit.first['id'], 'a1');

    final byCategory =
        YzLibraryFilter(category: '表格').apply(rows).map((r) => r['id']).toList();
    expect(byCategory, ['a2']);
  });

  test('F-21 跨会话时间线按时间倒序，搜索与集合行可映射', () {
    final timeline = yzBuildTimeline([
      {
        'id': 'x1',
        'title': '早的',
        'time_sec': 1000,
        'session_id': 's1',
        'locator_key': 'k1',
      },
      {
        'id': 'x2',
        'title': '晚的',
        'time_sec': 3000,
        'session_id': 's2',
        'locator_key': 'k2',
      },
      {
        'id': 'x3',
        'title': '中间',
        'time_sec': 2000,
        'session_id': 's3',
        'locator_key': 'k3',
      },
    ]);
    expect(timeline.map((e) => e.title).toList(), ['晚的', '中间', '早的']);
    expect(timeline.first.locatorKey, 'k2');

    final search = YzSavedSearch.fromRow({
      'id': 'library_合同',
      'query': '合同',
      'scope': 'library',
      'created_at': 123,
    });
    expect(search.query, '合同');
    final col = YzUserCollection.fromRow(
      {'id': 'col_1', 'name': '重要资料', 'created_at': 123},
      itemKeys: const ['a1'],
    );
    expect(col.withItems(const ['a1', 'a2']).itemKeys.length, 2);
  });

  test('F-31 导出前体量预览与范围过滤，0 命中可被识别', () {
    final messages = [
      {
        'session_id': 's1',
        'create_time': 1000,
        'content': '你好',
        'tags': const ['重要'],
      },
      {
        'session_id': 's2',
        'create_time': 2000,
        'content': '收到',
        'tags': const ['普通'],
      },
    ];
    final assets = [
      _asset(
          id: 'a1',
          name: '合同.pdf',
          sessionId: 's1',
          createTime: 1000,
          saved: true,
          tags: const ['重要']),
      _asset(
          id: 'a2',
          name: '草稿.pdf',
          sessionId: 's2',
          createTime: 2000,
          saved: false),
    ];
    final scope = YzExportScope(
      sessionIds: const ['s1'],
      tags: const ['重要'],
      savedOnly: true,
      format: 'zip',
    );
    final preview = yzEstimateExportPreview(
      scope: scope,
      allMessages: messages,
      allAssets: assets,
    );
    expect(preview.sessionCount, 1);
    expect(preview.messageCount, 1);
    expect(preview.assetCount, 1);
    expect(preview.isEmpty, isFalse);
    expect(preview.humanText(), contains('1 条消息'));
    expect(yzFilterExportMessages(messages, scope).first['content'], '你好');

    final empty = yzEstimateExportPreview(
      scope: YzExportScope(sessionIds: const ['不存在'], format: 'json'),
      allMessages: messages,
      allAssets: assets,
    );
    expect(empty.isEmpty, isTrue);
    expect(YzExportScope.isValidFormat('zip'), isTrue);
    expect(YzExportScope.isValidFormat('exe'), isFalse);
  });

  test('F-31 打包清单与消息 JSONL 保留来源定位与校验值', () {
    final messages = [
      {
        'locator_key': 'v1|p|s1|msg|1|1|100|9',
        'session_id': 's1',
        'sender': '张三',
        'create_time': 100,
        'content': '明天前把清单发我',
        'kind': 'text',
      }
    ];
    final assets = [
      _asset(
          id: 'a1',
          name: '合同.pdf',
          sessionId: 's1',
          createTime: 100,
          locatorKey: 'v1|p|s1|msg|1|1|100|9'),
    ];
    final scope = YzExportScope(sessionIds: const ['s1'], format: 'zip');
    final manifest = jsonDecode(yzBuildExportManifest(
      scope: scope,
      messages: messages,
      assets: assets,
      outputSha256: 'abc123',
      readonlyEqual: true,
      createdAt: 1766660000,
    )) as Map<String, dynamic>;
    expect(manifest['readonly_equal'], true);
    expect(manifest['output_sha256'], 'abc123');
    expect(manifest['messages'][0]['locator_key'], messages.first['locator_key']);
    expect(manifest['assets'][0]['name'], '合同.pdf');

    final jsonl = yzBuildMessagesJsonl(messages).trim();
    final one = jsonDecode(jsonl) as Map<String, dynamic>;
    expect(one['content'], '明天前把清单发我');
  });

  test('F-31 三维度分析每条结论有口径与来源，且无禁用词', () {
    final messages = [
      for (var i = 0; i < 3; i++)
        {
          'session_id': 'wxid_a',
          'session_title': '张三',
          'is_group': false,
          'create_time': 1766620800 + i * 60,
          'locator_key': 'v1|p|wxid_a|msg|$i|1|1766620800|9',
        },
      for (var i = 0; i < 2; i++)
        {
          'session_id': 'chatroom_1',
          'session_title': '项目群',
          'is_group': true,
          'create_time': 1766707200 + i * 60,
          'locator_key': 'v1|p|chatroom_1|msg|$i|1|1766707200|9',
        },
    ];
    final assets = [
      {'name': '合同.pdf', 'locator_key': 'k_pdf', 'size_bytes': 4096},
      {'name': '报价.xlsx', 'locator_key': 'k_xls', 'size_bytes': 2048},
      {'name': '合同2.pdf', 'locator_key': 'k_pdf2', 'size_bytes': 4096},
    ];
    final todos = [
      {'status': 'done', 'locator_key': 'k_done'},
      {'status': 'todo', 'locator_key': 'k_todo'},
      {'status': 'candidate', 'locator_key': 'k_cand'},
      {'status': 'ignored', 'locator_key': ''},
    ];
    final insights = yzAllInsights(
      messages: messages,
      assets: assets,
      todos: todos,
    );
    expect(insights.map((i) => i.dimension).toSet(), {
      '按人与群互动',
      '按时间互动',
      '文件类型分布',
      '待办完成情况',
    });
    for (final i in insights) {
      expect(i.basis.isNotEmpty, isTrue);
      expect(yzHasForbiddenInsightWord('${i.title} ${i.plainText} ${i.basis}'),
          isFalse);
    }
    final interaction = insights.firstWhere((i) => i.title == '张三');
    expect(interaction.value, 3);
    expect(interaction.evidence, isNotEmpty);
    final pdf = insights.firstWhere((i) => i.title == 'PDF');
    expect(pdf.value, 2);
    expect(pdf.plainText, contains('2 个'));
    final todo = insights.firstWhere((i) => i.id == 'todo_done');
    expect(todo.plainText, contains('已完成 1 件'));
    expect(yzEncodeInsights(insights), contains('按人与群互动'));
  });

  test('侧车 schema v5：导出留痕与集合按档案隔离', () async {
    final p1 = 'wxid_a|D:/wechat';
    final p2 = 'wxid_b|D:/wechat';
    final row = YzExportRecord(
      id: 'exp_1',
      title: '1 个会话 · 网页（HTML）',
      scope: const YzExportScope(format: 'html'),
      format: 'html',
      filePath: p.join(temp.path, 'out.html'),
      sizeBytes: 128,
      messageCount: 3,
      assetCount: 0,
      sha256: 'deadbeef',
      readonlyEqual: true,
      createdAt: 1766620800,
    );
    await db.upsertExportRecord(row.toRow(p1));
    expect((await db.getExportRecords(p1)).length, 1);
    expect((await db.getExportRecords(p2)).isEmpty, isTrue);

    await db.upsertCollection(p1, 'col_1', '重要资料');
    await db.toggleCollectionItem(p1, 'col_1', 'asset_1');
    await db.toggleCollectionItem(p1, 'col_1', 'asset_2');
    expect((await db.getAllCollectionItems(p1))['col_1']?.length, 2);
    await db.toggleCollectionItem(p1, 'col_1', 'asset_1');
    expect((await db.getAllCollectionItems(p1))['col_1'], ['asset_2']);
    await db.setCollectionItems(p1, 'col_1', const ['a', 'b', 'c']);
    expect((await db.getAllCollectionItems(p1))['col_1']?.length, 3);
    expect((await db.getCollections(p2)).isEmpty, isTrue);

    await db.saveSearch(p1, '合同 表格', 'library');
    expect((await db.getSavedSearches(p1)).length, 1);
    await db.deleteSavedSearch(p1, 'library_合同 表格');
    expect((await db.getSavedSearches(p1)).isEmpty, isTrue);
  });
}
