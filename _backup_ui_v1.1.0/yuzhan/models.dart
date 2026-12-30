// 语栈前端数据模型（只读聚合结果 + 本机管理数据）
import 'package:flutter/material.dart';
import '../models/contact.dart';
import '../models/message.dart';

enum YzModule {
  chat('聊天', Icons.chat_bubble_outline),
  contacts('通讯录', Icons.perm_contact_calendar_outlined),
  library('资料库', Icons.folder_open_outlined),
  todo('待办', Icons.checklist_outlined),
  analytics('数据分析', Icons.bar_chart_outlined),
  exportLog('导出记录', Icons.ios_share_outlined),
  settings('设置', Icons.settings_outlined),
  about('关于', Icons.info_outline);

  const YzModule(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum YzLibraryTab {
  favorite('收藏'),
  file('文件'),
  image('图片'),
  link('链接'),
  voice('语音'),
  saved('已存好');

  const YzLibraryTab(this.label);
  final String label;
}

/// 顶栏唯一搜索的范围（D3）
enum YzSearchScope {
  all('全部'),
  currentSession('当前会话'),
  sessions('会话'),
  contacts('联系人'),
  library('资料库');

  const YzSearchScope(this.label);
  final String label;
}

/// 顶栏全局搜索命中结果
class YzGlobalSearchResult {
  const YzGlobalSearchResult({
    required this.scope,
    required this.title,
    required this.subtitle,
    this.messageId,
    this.sessionId,
    this.contactKey,
    this.libraryItemId,
  });

  final YzSearchScope scope;
  final String title;
  final String subtitle;
  final String? messageId;
  final String? sessionId;
  final String? contactKey;
  final String? libraryItemId;
}

enum YzTodoStatus { candidate, todo, done, ignored, canceled }

/// 联系人聚合视图：微信资料只读，本机标记只写侧车
class YzContactInfo {
  YzContactInfo({
    required this.key,
    required this.displayName,
    this.contact,
    this.myRemark = '',
    this.tags = const [],
    this.memo = '',
    this.nickName = '',
    this.alias = '',
    this.description = '',
    this.pinyin = '',
    this.typeText = '好友',
    this.sourceText = '微信通讯录',
    this.relationText = '好友',
    this.firstAt = '',
    this.lastAt = '',
    this.messageCount = 0,
    this.fileCount = 0,
    this.groupNames = const [],
    this.recentText = '',
    this.avatarUrl = '',
    this.sayings = const [],
    this.files = const [],
    this.pinned = false,
    this.hidden = false,
  });

  final String key;
  final String displayName;
  final Contact? contact;
  final String myRemark;
  final List<String> tags;
  final String memo;
  final String nickName;
  final String alias;
  final String description;
  final String pinyin;
  final String typeText;
  final String sourceText;
  final String relationText;
  final String firstAt;
  final String lastAt;
  final int messageCount;
  final int fileCount;
  final List<String> groupNames;
  final String recentText;
  final String avatarUrl;
  final List<YzSaying> sayings;
  final List<YzLibraryItem> files;
  final bool pinned;
  final bool hidden;

  bool get isQuiet =>
      sayings.isEmpty && files.isEmpty && groupNames.isEmpty;

  String get initial {
    final s = displayName.trim();
    return s.isEmpty ? '?' : s.substring(0, 1).toUpperCase();
  }
}

class YzSaying {
  const YzSaying({required this.text, required this.time, required this.session});
  final String text;
  final String time;
  final String session;
}

/// 资料库统一条目
class YzLibraryItem {
  const YzLibraryItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.text,
    required this.sender,
    required this.session,
    required this.sessionId,
    required this.time,
    this.size = '',
    this.saved = false,
    this.favorite = false,
    this.mark = '',
    this.message,
    this.contactKey,
    this.urlCanonical = '',
    this.occurrences = 1,
  });

  final String id;
  final String kind; // file / image / link / voice（仅搜索命中临时项可为 message）
  final String name;
  final String text;
  final String sender;
  final String session;
  final String sessionId;
  final String time;
  final String size;
  final bool saved;
  final bool favorite;
  final String mark;
  final Message? message; // 仅用于回溯定位原消息
  final String? contactKey;
  final String urlCanonical;
  final int occurrences;

  bool get isPreviewable =>
      kind == 'file' ||
      kind == 'image' ||
      kind == 'voice' ||
      (message != null && kind != 'link');
  String get ext {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  YzLibraryItem copyWith({
    bool? saved,
    bool? favorite,
    String? mark,
    int? occurrences,
  }) =>
      YzLibraryItem(
        id: id,
        kind: kind,
        name: name,
        text: text,
        sender: sender,
        session: session,
        sessionId: sessionId,
        time: time,
        size: size,
        saved: saved ?? this.saved,
        favorite: favorite ?? this.favorite,
        mark: mark ?? this.mark,
        message: message,
        contactKey: contactKey,
        urlCanonical: urlCanonical,
        occurrences: occurrences ?? this.occurrences,
      );
}

/// 待办条目（候选永不自动挂载为待办，F-28）
class YzTodoItem {
  const YzTodoItem({
    required this.id,
    required this.title,
    required this.status,
    required this.createdAt,
    this.source = '',
    this.dueAt = '',
    this.who = '',
    this.sessionId = '',
    this.sourceQuote = '',
    this.reasonText = '',
    this.locatorKey = '',
    this.note = '',
  });

  final String id;
  final String title;
  final YzTodoStatus status;
  final String createdAt;
  final String source;
  final String dueAt;
  final String who;
  final String sessionId;
  final String sourceQuote;
  final String reasonText;
  final String locatorKey;
  final String note;

  YzTodoItem copyWith({
    String? title,
    YzTodoStatus? status,
    String? dueAt,
    String? note,
  }) =>
      YzTodoItem(
        id: id,
        title: title ?? this.title,
        status: status ?? this.status,
        createdAt: createdAt,
        source: source,
        dueAt: dueAt ?? this.dueAt,
        who: who,
        sessionId: sessionId,
        sourceQuote: sourceQuote,
        reasonText: reasonText,
        locatorKey: locatorKey,
        note: note ?? this.note,
      );
}

/// 文件预览目标
class YzPreviewTarget {
  const YzPreviewTarget({
    this.id = '',
    required this.name,
    required this.kind,
    this.path = '',
    this.size = '',
    this.time = '',
    this.sender = '',
    this.session = '',
    this.sessionId = '',
    this.message,
    this.saved = false,
    this.mark = '',
  });

  final String id; // 与 YzLibraryItem.id / asset_key / saved_file.file_key 一致
  final String name;
  final String kind; // image / voice / file / video / zip / text / pdf / office
  final String path;
  final String size;
  final String time;
  final String sender;
  final String session;
  final String sessionId;
  final Message? message;
  final bool saved;
  final String mark;
}
