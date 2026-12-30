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
    this.wechatTags = const [],
    this.region = '',
    this.gender = '',
    this.signature = '',
    this.updatedAt = 0,
  });

  final String key;
  final String displayName;
  final Contact? contact;
  final String myRemark;
  final List<String> tags; // 语栈本地标签（侧车）
  final List<String> wechatTags; // 微信原生标签（contact_label）
  final String region;
  final String gender;
  final String signature;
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
  /// 最近更新时间（epoch 秒，取最近一次聊天时间），用于按最近更新排序
  final int updatedAt;

  bool get isQuiet =>
      sayings.isEmpty && files.isEmpty && groupNames.isEmpty && recentText.isEmpty;

  String get initial {
    final s = displayName.trim();
    return s.isEmpty ? '?' : s.characters.first.toUpperCase();
  }

  YzContactInfo copyWithMeta({
    List<String>? wechatTags,
    String? region,
    String? gender,
    String? signature,
  }) =>
      YzContactInfo(
        key: key,
        displayName: displayName,
        contact: contact,
        myRemark: myRemark,
        tags: tags,
        wechatTags: wechatTags ?? this.wechatTags,
        region: region ?? this.region,
        gender: gender ?? this.gender,
        signature: signature ?? this.signature,
        memo: memo,
        nickName: nickName,
        alias: alias,
        description: description,
        pinyin: pinyin,
        typeText: typeText,
        sourceText: sourceText,
        relationText: relationText,
        firstAt: firstAt,
        lastAt: lastAt,
        messageCount: messageCount,
        fileCount: fileCount,
        groupNames: groupNames,
        recentText: recentText,
        avatarUrl: avatarUrl,
        sayings: sayings,
        files: files,
        pinned: pinned,
        hidden: hidden,
        updatedAt: updatedAt,
      );
}

/// 好友卡片按需读取的近期互动数据（来自真实消息库）
class YzContactActivity {
  const YzContactActivity({
    this.loading = false,
    this.loaded = false,
    this.hasDirectSession = false,
    this.messageCount = 0,
    this.recentMessages = const [],
    this.mediaMessages = const [],
    this.error,
  });

  final bool loading;
  final bool loaded;
  final bool hasDirectSession;
  final int messageCount;
  final List<Message> recentMessages; // 最新在前
  final List<Message> mediaMessages; // 图片/文件等，最新在前
  final String? error;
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
    this.senderUsername = '',
    this.urlCanonical = '',
    this.occurrences = 1,
    this.updatedAt = 0,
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
  final String? contactKey; // 发送人 username（与通讯录 key 对齐）
  final String senderUsername;
  final String urlCanonical;
  final int occurrences;
  /// 最近更新时间（epoch 秒，取原消息时间或本机文件修改时间）
  final int updatedAt;

  /// 发送人在微信库中的 username，用于头像与好友卡片关联
  String get senderKey =>
      (contactKey ?? '').isNotEmpty ? contactKey! : senderUsername;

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
        senderUsername: senderUsername,
        urlCanonical: urlCanonical,
        occurrences: occurrences ?? this.occurrences,
        updatedAt: updatedAt,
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
    this.senderUsername = '',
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
  final String senderUsername;
  final String session;
  final String sessionId;
  final Message? message;
  final bool saved;
  final String mark;

  /// 发送人 username，用于好友卡片关联
  String get senderKey => senderUsername;
}
