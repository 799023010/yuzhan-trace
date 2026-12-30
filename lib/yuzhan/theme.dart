// 语栈 Trace 视觉令牌：shadcn neutral 语义骨架 + 微信绿品牌层（v1.0）
// 规则源：D:\WorkBuddy\软件\002 语栈Trace\语栈UI视觉规范-shadcn映射版-v1.0.md
// 颜色只在这里定义，业务组件一律通过 context.yz 读取，不硬编码主题色。
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

@immutable
class YuzhanPalette extends ThemeExtension<YuzhanPalette> {
  const YuzhanPalette({
    required this.bright,
    required this.brand,
    required this.brandFunc,
    required this.brandSafe,
    required this.onPrimary,
    required this.destructive,
    required this.brand10,
    required this.brand170,
    required this.nav,
    required this.navHover,
    required this.sessionBg,
    required this.sessionSelected,
    required this.msgBg,
    required this.mineBubble,
    required this.bg1,
    required this.bg2,
    required this.bg3,
    required this.fg0,
    required this.fg1,
    required this.fg2,
    required this.line,
    required this.orange,
    required this.overlay,
    required this.linkGreen,
    this.canvas = const Color(0xFFF4F4F5),
    this.sidebar = const Color(0xFFFAFAFA),
    this.radiusXs = 6,
    this.radiusSm = 8,
    this.radiusMd = 12,
    this.radiusLg = 16,
    this.bubbleEdge = const Color(0xFF8EE0B0),
    this.bubbleEdgeMine = const Color(0xFF5EC48C),
    this.bubbleEdgeHighlight = const Color(0xFF8EE0B0),
    this.navIconActive = const Color(0xFF20C770),
    this.navFg = const Color(0xFFB8B8B8),
    this.navFgActive = const Color(0xFFFFFFFF),
  });

  final bool bright;
  final Color brand;
  final Color brandFunc;
  final Color brandSafe;
  final Color onPrimary;
  final Color destructive;
  final Color brand10;
  final Color brand170;
  final Color nav;
  final Color navHover;
  final Color sessionBg;
  final Color sessionSelected;
  final Color msgBg;
  final Color mineBubble;
  final Color bg1;
  final Color bg2;
  final Color bg3;
  final Color fg0;
  final Color fg1;
  final Color fg2;
  final Color line;
  final Color orange;
  final Color overlay;
  final Color linkGreen;
  final Color canvas;
  final Color sidebar;

  /// 全局圆角令牌（xs/sm/md/lg = 6/8/12/16）
  final double radiusXs;
  final double radiusSm;
  final double radiusMd;
  final double radiusLg;

  /// 气泡 hover / 选中浅绿边
  final Color bubbleEdge;
  final Color bubbleEdgeMine;

  /// 搜索回跳 2px 浅绿外环
  final Color bubbleEdgeHighlight;

  /// 左导航：选中图标绿、未选中灰、选中白字
  final Color navIconActive;
  final Color navFg;
  final Color navFgActive;

  factory YuzhanPalette.light() => const YuzhanPalette(
        bright: true,
        brand: Color(0xFF07C160),
        brandFunc: Color(0xFF059A4C),
        brandSafe: Color(0xFF068843),
        onPrimary: Color(0xFFFFFFFF),
        destructive: Color(0xFFE7000B),
        brand10: Color(0xFFE8F7EE),
        brand170: Color(0xFFA8DFC0),
        nav: Color(0xFFFAFAFA),
        navHover: Color(0xFFF4F4F5),
        sessionBg: Color(0xFFFFFFFF),
        sessionSelected: Color(0xFFE8F7EE),
        msgBg: Color(0xFFFFFFFF),
        mineBubble: Color(0xFF95EC69),
        bg1: Color(0xFFFAFAFA),
        bg2: Color(0xFFFFFFFF),
        bg3: Color(0xFFF4F4F5),
        fg0: Color(0xFF09090B),
        fg1: Color(0xFF71717A),
        fg2: Color(0xFFA1A1AA),
        line: Color(0xFFE4E4E7),
        orange: Color(0xFFD97706),
        overlay: Color(0x66000000),
        linkGreen: Color(0xFF576B95),
        canvas: Color(0xFFF4F4F5),
        sidebar: Color(0xFFFAFAFA),
        radiusXs: 6,
        radiusSm: 8,
        radiusMd: 12,
        radiusLg: 16,
        bubbleEdge: Color(0xFF8EE0B0),
        bubbleEdgeMine: Color(0xFF5EC48C),
        bubbleEdgeHighlight: Color(0xFF8EE0B0),
        navIconActive: Color(0xFF20C770),
        navFg: Color(0xFF737373),
        navFgActive: Color(0xFF0A0A0A),
      );

  factory YuzhanPalette.dark() => const YuzhanPalette(
        bright: false,
        brand: Color(0xFF20C770),
        brandFunc: Color(0xFF20C770),
        brandSafe: Color(0xFF20C770),
        onPrimary: Color(0xFF0A0A0A),
        destructive: Color(0xFFFF6467),
        brand10: Color(0xFF1C3A2B),
        brand170: Color(0xFF2F7A53),
        nav: Color(0xFF111113),
        navHover: Color(0xFF27272A),
        sessionBg: Color(0xFF18181B),
        sessionSelected: Color(0xFF1C3A2B),
        msgBg: Color(0xFF18181B),
        mineBubble: Color(0xFF3EB575),
        bg1: Color(0xFF121214),
        bg2: Color(0xFF18181B),
        bg3: Color(0xFF27272A),
        fg0: Color(0xFFFAFAFA),
        fg1: Color(0xFFA1A1AA),
        fg2: Color(0xFF71717A),
        line: Color(0xFF27272A),
        orange: Color(0xFFF59E0B),
        overlay: Color(0x99000000),
        linkGreen: Color(0xFF8FA9D5),
        canvas: Color(0xFF09090B),
        sidebar: Color(0xFF111113),
        radiusXs: 6,
        radiusSm: 8,
        radiusMd: 12,
        radiusLg: 16,
        bubbleEdge: Color(0xFF3E8E63),
        bubbleEdgeMine: Color(0xFF7ED9A8),
        bubbleEdgeHighlight: Color(0xFF3E8E63),
        navIconActive: Color(0xFF20C770),
        navFg: Color(0xFFA1A1A1),
        navFgActive: Color(0xFFFAFAFA),
      );

  @override
  YuzhanPalette copyWith({
    bool? bright,
    Color? brand,
    Color? brandFunc,
    Color? brandSafe,
    Color? onPrimary,
    Color? destructive,
    Color? brand10,
    Color? brand170,
    Color? nav,
    Color? navHover,
    Color? sessionBg,
    Color? sessionSelected,
    Color? msgBg,
    Color? mineBubble,
    Color? bg1,
    Color? bg2,
    Color? bg3,
    Color? fg0,
    Color? fg1,
    Color? fg2,
    Color? line,
    Color? orange,
    Color? overlay,
    Color? linkGreen,
    Color? canvas,
    Color? sidebar,
    double? radiusXs,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    Color? bubbleEdge,
    Color? bubbleEdgeMine,
    Color? bubbleEdgeHighlight,
    Color? navIconActive,
    Color? navFg,
    Color? navFgActive,
  }) =>
      YuzhanPalette(
        bright: bright ?? this.bright,
        brand: brand ?? this.brand,
        brandFunc: brandFunc ?? this.brandFunc,
        brandSafe: brandSafe ?? this.brandSafe,
        onPrimary: onPrimary ?? this.onPrimary,
        destructive: destructive ?? this.destructive,
        brand10: brand10 ?? this.brand10,
        brand170: brand170 ?? this.brand170,
        nav: nav ?? this.nav,
        navHover: navHover ?? this.navHover,
        sessionBg: sessionBg ?? this.sessionBg,
        sessionSelected: sessionSelected ?? this.sessionSelected,
        msgBg: msgBg ?? this.msgBg,
        mineBubble: mineBubble ?? this.mineBubble,
        bg1: bg1 ?? this.bg1,
        bg2: bg2 ?? this.bg2,
        bg3: bg3 ?? this.bg3,
        fg0: fg0 ?? this.fg0,
        fg1: fg1 ?? this.fg1,
        fg2: fg2 ?? this.fg2,
        line: line ?? this.line,
        orange: orange ?? this.orange,
        overlay: overlay ?? this.overlay,
        linkGreen: linkGreen ?? this.linkGreen,
        canvas: canvas ?? this.canvas,
        sidebar: sidebar ?? this.sidebar,
        radiusXs: radiusXs ?? this.radiusXs,
        radiusSm: radiusSm ?? this.radiusSm,
        radiusMd: radiusMd ?? this.radiusMd,
        radiusLg: radiusLg ?? this.radiusLg,
        bubbleEdge: bubbleEdge ?? this.bubbleEdge,
        bubbleEdgeMine: bubbleEdgeMine ?? this.bubbleEdgeMine,
        bubbleEdgeHighlight: bubbleEdgeHighlight ?? this.bubbleEdgeHighlight,
        navIconActive: navIconActive ?? this.navIconActive,
        navFg: navFg ?? this.navFg,
        navFgActive: navFgActive ?? this.navFgActive,
      );

  @override
  YuzhanPalette lerp(ThemeExtension<YuzhanPalette>? other, double t) {
    if (other is! YuzhanPalette) return this;
    return YuzhanPalette(
      bright: t < 0.5 ? bright : other.bright,
      brand: Color.lerp(brand, other.brand, t)!,
      brandFunc: Color.lerp(brandFunc, other.brandFunc, t)!,
      brandSafe: Color.lerp(brandSafe, other.brandSafe, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      brand10: Color.lerp(brand10, other.brand10, t)!,
      brand170: Color.lerp(brand170, other.brand170, t)!,
      nav: Color.lerp(nav, other.nav, t)!,
      navHover: Color.lerp(navHover, other.navHover, t)!,
      sessionBg: Color.lerp(sessionBg, other.sessionBg, t)!,
      sessionSelected: Color.lerp(sessionSelected, other.sessionSelected, t)!,
      msgBg: Color.lerp(msgBg, other.msgBg, t)!,
      mineBubble: Color.lerp(mineBubble, other.mineBubble, t)!,
      bg1: Color.lerp(bg1, other.bg1, t)!,
      bg2: Color.lerp(bg2, other.bg2, t)!,
      bg3: Color.lerp(bg3, other.bg3, t)!,
      fg0: Color.lerp(fg0, other.fg0, t)!,
      fg1: Color.lerp(fg1, other.fg1, t)!,
      fg2: Color.lerp(fg2, other.fg2, t)!,
      line: Color.lerp(line, other.line, t)!,
      orange: Color.lerp(orange, other.orange, t)!,
      overlay: Color.lerp(overlay, other.overlay, t)!,
      linkGreen: Color.lerp(linkGreen, other.linkGreen, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      radiusXs: lerpDouble(radiusXs, other.radiusXs, t) ?? radiusXs,
      radiusSm: lerpDouble(radiusSm, other.radiusSm, t) ?? radiusSm,
      radiusMd: lerpDouble(radiusMd, other.radiusMd, t) ?? radiusMd,
      radiusLg: lerpDouble(radiusLg, other.radiusLg, t) ?? radiusLg,
      bubbleEdge: Color.lerp(bubbleEdge, other.bubbleEdge, t)!,
      bubbleEdgeMine: Color.lerp(bubbleEdgeMine, other.bubbleEdgeMine, t)!,
      bubbleEdgeHighlight:
          Color.lerp(bubbleEdgeHighlight, other.bubbleEdgeHighlight, t)!,
      navIconActive: Color.lerp(navIconActive, other.navIconActive, t)!,
      navFg: Color.lerp(navFg, other.navFg, t)!,
      navFgActive: Color.lerp(navFgActive, other.navFgActive, t)!,
    );
  }
}

extension YuzhanContext on BuildContext {
  YuzhanPalette get yz =>
      Theme.of(this).extension<YuzhanPalette>() ?? YuzhanPalette.light();
}

ThemeData yuzhanTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final p = dark ? YuzhanPalette.dark() : YuzhanPalette.light();
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: p.brandSafe,
      onPrimary: p.onPrimary,
      secondary: p.brandFunc,
      onSecondary: p.onPrimary,
      error: p.destructive,
      onError: Colors.white,
      surface: p.bg2,
      onSurface: p.fg0,
    ),
    scaffoldBackgroundColor: p.canvas,
    fontFamily: 'HarmonyOS Sans SC',
    extensions: <ThemeExtension<dynamic>>[p],
    dividerColor: p.line,
    splashFactory: NoSplash.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.windows: _YzNoTransitionBuilder(),
        TargetPlatform.android: _YzNoTransitionBuilder(),
        TargetPlatform.iOS: _YzNoTransitionBuilder(),
        TargetPlatform.macOS: _YzNoTransitionBuilder(),
        TargetPlatform.linux: _YzNoTransitionBuilder(),
        TargetPlatform.fuchsia: _YzNoTransitionBuilder(),
      },
    ),
    cardTheme: CardThemeData(
      color: p.bg2,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.radiusSm),
        side: BorderSide(color: p.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.bg2,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.radiusMd),
        side: BorderSide(color: p.line),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.bg2,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(p.radiusSm),
        side: BorderSide(color: p.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: p.bg2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.radiusXs),
        borderSide: BorderSide(color: p.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.radiusXs),
        borderSide: BorderSide(color: p.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(p.radiusXs),
        borderSide: BorderSide(color: p.brandSafe, width: 1.2),
      ),
      hintStyle: TextStyle(fontSize: 12, color: p.fg2),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.brandSafe,
        foregroundColor: p.onPrimary,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radiusXs),
        ),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.fg0,
        side: BorderSide(color: p.line),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.radiusXs),
        ),
        textStyle: const TextStyle(fontSize: 12),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: p.nav,
        borderRadius: BorderRadius.circular(p.radiusXs),
        border: Border.all(color: p.line),
      ),
      textStyle: TextStyle(fontSize: 11, color: p.fg0),
    ),
  );
}

/// 统一的小标签（中性档为主，不滥用彩色）
class YzTag extends StatelessWidget {
  const YzTag(
    this.text, {
    super.key,
    this.green = false,
    this.orange = false,
    this.onTap,
  });

  final String text;
  final bool green;
  final bool orange;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final color = green ? p.brandFunc : orange ? p.orange : p.fg1;
    final bg = green
        ? p.brand10
        : orange
            ? p.orange.withValues(alpha: 0.12)
            : p.bg3;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(p.radiusXs),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(p.radiusXs),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 11, color: color, height: 1.2),
        ),
      ),
    );
  }
}

/// 统一空态（48 线性图标 + 人话标题 + 人话说明 + 可选动作）
class YzEmpty extends StatelessWidget {
  const YzEmpty(
    this.title, {
    super.key,
    this.desc,
    this.icon = Icons.inbox_outlined,
    this.action,
  });

  final String title;
  final String? desc;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: p.fg2, weight: 300),
            const SizedBox(height: 12),
            Text(title, style: TextStyle(fontSize: 14, color: p.fg0)),
            if (desc != null) ...[
              const SizedBox(height: 4),
              Text(
                desc!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: p.fg1, height: 1.5),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 人话提示条
void yzToast(BuildContext context, String message) {
  final p = context.yz;
  final overlay = Overlay.of(context);
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: 0,
      right: 0,
      bottom: 28,
      child: Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: p.nav,
              borderRadius: BorderRadius.circular(p.radiusXs),
            ),
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: p.fg0),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future.delayed(const Duration(milliseconds: 2200), () {
    if (entry.mounted) entry.remove();
  });
}

/// 语栈桌面端统一关闭页面切换过渡：所有路由直接跳转，不做滑动/淡入动画
class _YzNoTransitionBuilder extends PageTransitionsBuilder {
  const _YzNoTransitionBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}
