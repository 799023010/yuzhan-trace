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
    final height = size == YzButtonSize.sm ? 28.0 : 32.0;
    final fontSize = size == YzButtonSize.sm ? 11.0 : 12.0;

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
              Text(label, style: TextStyle(fontSize: fontSize, color: fg)),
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
  });

  final Widget? child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final double? radius;
  final double? width;
  final double? height;
  final AlignmentGeometry? alignment;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Container(
      width: width,
      height: height,
      alignment: alignment,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? p.bg2,
        borderRadius: BorderRadius.circular(radius ?? p.radiusSm),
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
