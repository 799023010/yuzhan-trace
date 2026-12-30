// 语栈 Trace 基础组件：shadcn/ui 语义映射（Button / Card / Badge / Input / IconButton）
// 规则源：D:\WorkBuddy\软件\002 语栈Trace\语栈UI视觉规范-shadcn映射版-v1.0.md
// 所有颜色一律取自 context.yz，不硬编码主题色。
import 'package:flutter/material.dart';

import '../theme.dart';

enum YzButtonVariant { primary, secondary, outline, ghost, destructive }
enum YzButtonSize { sm, md }

class YzButton extends StatelessWidget {
  const YzButton(
    this.label, {
    super.key,
    this.icon,
    this.variant = YzButtonVariant.primary,
    this.size = YzButtonSize.md,
    this.onPressed,
    this.tooltip,
    this.fullWidth = false,
  });

  final String label;
  final IconData? icon;
  final YzButtonVariant variant;
  final YzButtonSize size;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final Color bg;
    final Color fg;
    final Color? border;
    switch (variant) {
      case YzButtonVariant.primary:
        bg = p.brandSafe;
        fg = p.onPrimary;
        border = null;
      case YzButtonVariant.secondary:
        bg = p.bg3;
        fg = p.fg0;
        border = null;
      case YzButtonVariant.outline:
        bg = p.bg2;
        fg = p.fg0;
        border = p.line;
      case YzButtonVariant.ghost:
        bg = Colors.transparent;
        fg = p.fg0;
        border = null;
      case YzButtonVariant.destructive:
        bg = p.destructive;
        fg = p.onPrimary;
        border = null;
    }
    final padH = size == YzButtonSize.sm ? 10.0 : 14.0;
    final height = size == YzButtonSize.sm ? 28.0 : 34.0;
    final fontSize = size == YzButtonSize.sm ? 12.0 : 13.0;

    final child = Material(
      color: bg,
      borderRadius: BorderRadius.circular(p.radiusXs),
      child: InkWell(
        borderRadius: BorderRadius.circular(p.radiusXs),
        onTap: onPressed,
        child: Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: padH),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(p.radiusXs),
            border: border != null ? Border.all(color: border) : null,
          ),
          child: Row(
            mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment:
                fullWidth ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 6),
              ],
              Text(label,
                  style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w500,
                      color: fg)),
            ],
          ),
        ),
      ),
    );
    if (tooltip == null) return child;
    return Tooltip(message: tooltip!, child: child);
  }
}

class YzCard extends StatelessWidget {
  const YzCard({
    super.key,
    this.child,
    this.padding,
    this.color,
    this.radius,
    this.width,
    this.height,
    this.alignment,
    this.clipBehavior = Clip.none,
  });

  final Widget? child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final double? radius;
  final double? width;
  final double? height;
  final AlignmentGeometry? alignment;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Container(
      width: width,
      height: height,
      alignment: alignment,
      padding: padding,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: color ?? p.bg2,
        borderRadius: BorderRadius.circular(radius ?? p.radiusMd),
        border: Border.all(color: p.line),
      ),
      child: child,
    );
  }
}

enum YzBadgeVariant { neutral, green, orange, destructive, outline }

class YzBadge extends StatelessWidget {
  const YzBadge(
    this.text, {
    super.key,
    this.variant = YzBadgeVariant.neutral,
    this.onTap,
    this.onDeleted,
  });

  final String text;
  final YzBadgeVariant variant;
  final VoidCallback? onTap;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final Color bg;
    final Color fg;
    final Color? border;
    switch (variant) {
      case YzBadgeVariant.neutral:
        bg = p.bg3;
        fg = p.fg1;
        border = null;
      case YzBadgeVariant.green:
        bg = p.brand10;
        fg = p.brandFunc;
        border = null;
      case YzBadgeVariant.orange:
        bg = p.orange.withValues(alpha: 0.18);
        fg = p.orange;
        border = null;
      case YzBadgeVariant.destructive:
        bg = p.destructive.withValues(alpha: 0.12);
        fg = p.destructive;
        border = null;
      case YzBadgeVariant.outline:
        bg = Colors.transparent;
        fg = p.fg1;
        border = p.line;
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(p.radiusXs),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(p.radiusXs),
          border: border != null ? Border.all(color: border) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
            if (onDeleted != null) ...[
              const SizedBox(width: 4),
              GestureDetector(
                onTap: onDeleted,
                child: Icon(Icons.close, size: 11, color: fg),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class YzIconButton extends StatelessWidget {
  const YzIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 18,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 30,
        height: 30,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(p.radiusSm),
          child: InkWell(
            borderRadius: BorderRadius.circular(p.radiusSm),
            onTap: onPressed,
            child: Icon(icon, size: size, color: color ?? p.fg1),
          ),
        ),
      ),
    );
  }
}

/// shadcn Toggle / Tabs 语义：选中为次级填充 + 1px 细边框，未选中透明。
class YzFilterChip extends StatelessWidget {
  const YzFilterChip(
    this.label, {
    super.key,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(p.radiusXs),
      child: InkWell(
        borderRadius: BorderRadius.circular(p.radiusXs),
        onTap: enabled ? () => onSelected(!selected) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? p.bg3 : Colors.transparent,
            borderRadius: BorderRadius.circular(p.radiusXs),
            border: Border.all(color: selected ? p.line : Colors.transparent),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w500 : FontWeight.normal,
              color: !enabled ? p.fg2 : selected ? p.fg0 : p.fg1,
            ),
          ),
        ),
      ),
    );
  }
}

InputDecoration yzInputDecoration(
  YuzhanPalette p, {
  String? hintText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  String? suffixText,
  EdgeInsetsGeometry? contentPadding,
  bool dense = true,
}) {
  return InputDecoration(
    hintText: hintText,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    suffixText: suffixText,
    contentPadding: contentPadding,
    isDense: dense,
    filled: true,
    fillColor: p.bg2,
    hintStyle: TextStyle(fontSize: 12, color: p.fg2),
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
  );
}


/// shadcn/ui Tabs：灰色槽底（muted）+ 白色选中滑块（background）
class YzTabs<T> extends StatelessWidget {
  const YzTabs({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.bg3,
        borderRadius: BorderRadius.circular(p.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in options) ...[
            _tabItem(p, opt),
            if (opt != options.last) const SizedBox(width: 2),
          ],
        ],
      ),
    );
  }

  Widget _tabItem(YuzhanPalette p, (T, String) opt) {
    final selected = opt.$1 == value;
    return Material(
      color: selected ? p.bg2 : Colors.transparent,
      borderRadius: BorderRadius.circular(p.radiusXs),
      child: InkWell(
        borderRadius: BorderRadius.circular(p.radiusXs),
        onTap: selected ? null : () => onChanged(opt.$1),
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(p.radiusXs),
            border: selected ? Border.all(color: p.line) : null,
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              opt.$2,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? p.fg0 : p.fg1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// shadcn 页面头：大标题（字距收紧）+ 副标题说明 + 右侧操作区
class YzPageHeader extends StatelessWidget {
  const YzPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final List<Widget>? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: p.fg0,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: TextStyle(fontSize: 13, color: p.fg1)),
              ],
            ],
          ),
        ),
        if (trailing != null && trailing!.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < trailing!.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                trailing![i],
              ],
            ],
          ),
      ],
    );
  }
}

/// shadcn 仪表盘 KPI 指标卡：右上小图标盒 + 大数字 + 底部说明徽标
class YzStatCard extends StatelessWidget {
  const YzStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.footnote,
    this.badge,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? footnote;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return YzCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: p.fg1,
                  ),
                ),
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: p.bg3,
                  borderRadius: BorderRadius.circular(p.radiusSm),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 16, color: p.fg1),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
              height: 1.1,
              color: p.fg0,
            ),
          ),
          if (footnote != null || badge != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (badge != null)
                  YzBadge(badge!, variant: YzBadgeVariant.green),
                if (footnote != null)
                  Text(footnote!,
                      style: TextStyle(fontSize: 12, color: p.fg1)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
