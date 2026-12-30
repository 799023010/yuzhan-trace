/// 响应式文字大小计算
class ResponsiveTextSizes {
  final double screenHeight;
  final double screenWidth;

  ResponsiveTextSizes({required this.screenHeight, required this.screenWidth});

  /// 1. 页面主标题 - 最大且最突出
  /// 用于：页面大标题、年份显示等
  double get mainTitleSize => screenHeight > 700 ? 48.0 : 40.0;

  /// 2. 页面副标题/强调标题
  /// 用于：页面说明、数据标题等
  double get subTitleSize => screenHeight > 700 ? 36.0 : 32.0;

  /// 3. 卡片标题
  /// 用于：各个卡片中的标题
  double get cardTitleSize => screenHeight > 700 ? 28.0 : 24.0;

  /// 4. 数字显示 - 大号数字
  /// 用于：关键数据的主数字
  double get largeNumberSize => screenHeight > 700 ? 78.0 : 66.0;

  /// 5. 数字显示 - 中等数字
  /// 用于：次要数据的数字
  double get mediumNumberSize => screenHeight > 700 ? 52.0 : 46.0;

  /// 6. 数字显示 - 小号数字
  /// 用于：列表中的数字
  double get smallNumberSize => screenHeight > 700 ? 32.0 : 28.0;

  /// 7. 正文文字 - 大号
  /// 用于：主要描述文字
  double get bodyLargeSize => screenHeight > 700 ? 22.0 : 20.0;

  /// 8. 正文文字 - 标准
  /// 用于：常规描述、列表项等
  double get bodySize => screenHeight > 700 ? 18.0 : 16.0;

  /// 9. 正文文字 - 小号
  /// 用于：辅助说明文字
  double get bodySmallSize => screenHeight > 700 ? 14.0 : 13.0;

  /// 10. 标签文字 - 最小
  /// 用于：说明标签、时间戳等
  double get labelSize => screenHeight > 700 ? 12.0 : 11.0;
}
