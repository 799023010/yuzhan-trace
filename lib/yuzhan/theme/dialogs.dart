import 'package:flutter/material.dart';

/// 语栈桌面端统一使用无过渡弹窗：即时出现/关闭，不做缩放与淡入动画。
/// 与 showDialog 的参数语义保持一致，仅将 transitionDuration 置零。
Future<T?> yzShowDialog<T>({
  required BuildContext context,
  required Widget Function(BuildContext) builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor ?? Colors.black54,
    barrierLabel: barrierLabel ?? MaterialLocalizations.of(context).dialogLabel,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    transitionDuration: Duration.zero,
    pageBuilder: (ctx, _, __) => Builder(builder: (_) => builder(ctx)),
  );
}
