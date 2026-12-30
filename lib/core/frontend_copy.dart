// F-29 前台文案过滤层：后台状态枚举 → 用户文案映射；技术字段绝不进主界面
import '../yuzhan/models.dart';

abstract final class FrontendCopy {
  static String status(YzTodoStatus s) {
    switch (s) {
      case YzTodoStatus.candidate:
        return '待审核';
      case YzTodoStatus.todo:
        return '待办';
      case YzTodoStatus.done:
        return '已完成';
      case YzTodoStatus.ignored:
        return '已忽略';
      case YzTodoStatus.canceled:
        return '已取消';
    }
  }

  static String candidateBadge(int count) {
    if (count <= 0) return '';
    final n = count > 99 ? '99+' : '$count';
    return '待审核 $n 条';
  }

  static const String saved = '已存好';
  static const String saving = '正在整理';
  static const String needConfirm = '需要你确认';
  static const String missing = '还没存好';

  /// 主界面禁用词：技术字段一律不进常显层
  static const List<String> forbiddenWords = [
    'profile_id',
    'local_id',
    'sort_seq',
    'server_id',
    'sha256',
    'fingerprint',
    'candidate',
    'workspace.db',
    '规则 ID',
    '置信度',
    '索引重建',
    '解密中',
    'database_mode',
    'readonly_report',
  ];

  static List<String> check(String text) => forbiddenWords
      .where((w) => text.toLowerCase().contains(w.toLowerCase()))
      .toList();
}
