// 数据分析页 KPI 卡片：标题 + 右上图标 + 数值 + 克制状态胶囊 + 低对比度迷你趋势带
import 'package:flutter/material.dart';
import '../theme.dart';

/// 带轻微 hover 反馈的 KPI 卡：上浮 1.5px、边框略深、图标底色略深
class YzAnalyticsKpiCard extends StatefulWidget {
  const YzAnalyticsKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.footnote,
    this.statusText,
    this.sparkline,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? footnote;
  final String? statusText;
  final Widget? sparkline;

  @override
  State<YzAnalyticsKpiCard> createState() => _YzAnalyticsKpiCardState();
}

class _YzAnalyticsKpiCardState extends State<YzAnalyticsKpiCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final borderColor = _hover
        ? Color.lerp(p.line, p.fg2, 0.45) ?? p.line
        : p.line;
    final iconBg = Color.lerp(p.bg3, p.fg2, _hover ? 0.18 : 0) ?? p.bg3;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        transform:
            Matrix4.translationValues(0, _hover ? -1.5 : 0, 0),
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
        decoration: BoxDecoration(
          color: p.bg2,
          borderRadius: BorderRadius.circular(p.radiusMd),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: p.fg1,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(p.radiusSm),
                  ),
                  alignment: Alignment.center,
                  child: Icon(widget.icon, size: 15, color: p.fg1),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              widget.value,
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.7,
                height: 1.12,
                color: p.fg0,
              ),
            ),
            if (widget.footnote != null || widget.statusText != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  if (widget.statusText != null) ...[
                    YzAnalyticsStatusPill(widget.statusText!),
                    const SizedBox(width: 6),
                  ],
                  if (widget.footnote != null)
                    Flexible(
                      child: Text(
                        widget.footnote!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: p.fg1),
                      ),
                    ),
                ],
              ),
            ],
            if (widget.sparkline != null) ...[
              const SizedBox(height: 10),
              SizedBox(height: 30, child: widget.sparkline),
            ],
          ],
        ),
      ),
    );
  }
}

/// 克制的状态胶囊：小圆点 + 低对比度底色
class YzAnalyticsStatusPill extends StatelessWidget {
  const YzAnalyticsStatusPill(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: p.bg3,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: p.brandSafe.withValues(alpha: 0.85),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: p.fg1,
            ),
          ),
        ],
      ),
    );
  }
}

/// 近 12 个月消息量迷你柱状，高亮最近一根
class YzMiniMonthBars extends StatelessWidget {
  const YzMiniMonthBars({
    super.key,
    required this.values,
    required this.labels,
  });

  final List<int> values;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final max = values.fold<int>(0, (a, b) => a > b ? a : b);
    final last = values.length - 1;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (int i = 0; i < values.length; i++) ...[
          if (i > 0) const SizedBox(width: 3),
          Expanded(
            child: Tooltip(
              message: '${labels[i]}：${values[i]} 条',
              child: TweenAnimationBuilder<double>(
                tween: Tween(
                  begin: 0,
                  end: max > 0 ? (values[i] / max).clamp(0.08, 1.0) : 0.08,
                ),
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeOutCubic,
                builder: (context, factor, _) {
                  return Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: 30 * factor,
                      decoration: BoxDecoration(
                        color: i == last
                            ? p.brandSafe
                            : p.brand.withValues(alpha: p.bright ? 0.24 : 0.38),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 按月活跃天数迷你点阵：每月 4 个圆点表示当月活跃密度
class YzMiniActiveDots extends StatelessWidget {
  const YzMiniActiveDots({
    super.key,
    required this.activeDays,
    required this.monthLengths,
    required this.labels,
  });

  /// 每月有聊天的天数
  final List<int> activeDays;
  /// 每月总天数
  final List<int> monthLengths;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final last = activeDays.length - 1;
    return Row(
      children: [
        for (int m = 0; m < activeDays.length; m++) ...[
          if (m > 0) const SizedBox(width: 4),
          Expanded(
            child: Tooltip(
              message: '${labels[m]}：${activeDays[m]} 天有聊天',
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int k = 0; k < 4; k++) ...[
                    if (k > 0) const SizedBox(height: 3),
                    Builder(builder: (context) {
                      final ratio = monthLengths[m] > 0
                          ? activeDays[m] / monthLengths[m]
                          : 0.0;
                      final level = (ratio * 4).round().clamp(0, 4);
                      final lit = k < level;
                      final alpha = m == last
                          ? (lit ? 0.95 : 0.14)
                          : (lit ? 0.42 + k * 0.08 : 0.12);
                      return Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: lit
                              ? p.brandSafe.withValues(alpha: alpha)
                              : p.fg2.withValues(alpha: 0.22),
                          shape: BoxShape.circle,
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 近 30 天日均折线，带柔和绿色渐变面积
class YzMiniLineArea extends StatelessWidget {
  const YzMiniLineArea({
    super.key,
    required this.values,
    this.labels = const [],
  });

  final List<double> values;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return CustomPaint(
      size: Size.infinite,
      painter: _MiniLinePainter(
        values: values,
        color: p.brandSafe,
        labels: labels,
      ),
    );
  }
}

class _MiniLinePainter extends CustomPainter {
  _MiniLinePainter({
    required this.values,
    required this.color,
    required this.labels,
  });

  final List<double> values;
  final Color color;
  final List<String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.width <= 0 || size.height <= 0) return;
    final padX = 2.0;
    final padY = 3.0;
    final max = values.fold<double>(0, (a, b) => a > b ? a : b);
    final w = size.width - padX * 2;
    final h = size.height - padY * 2;
    final pts = <Offset>[];
    for (int i = 0; i < values.length; i++) {
      final x = padX + w * i / (values.length - 1);
      final y = padY + h * (1 - (max > 0 ? values[i] / max : 0));
      pts.add(Offset(x, y));
    }

    final area = Path()
      ..moveTo(pts.first.dx, size.height)
      ..lineTo(pts.first.dx, pts.first.dy);
    for (final pt in pts.skip(1)) {
      area.lineTo(pt.dx, pt.dy);
    }
    area..lineTo(pts.last.dx, size.height)..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.24),
            color.withValues(alpha: 0.01),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final pt in pts.skip(1)) {
      line.lineTo(pt.dx, pt.dy);
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(pts.last, 2.1, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _MiniLinePainter old) =>
      old.values != values || old.color != color;
}

/// 最近 7 天是否有聊天的小圆点
class YzMiniWeekDots extends StatelessWidget {
  const YzMiniWeekDots({
    super.key,
    required this.active,
    this.labels = const [],
  });

  final List<bool> active;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Row(
      children: [
        for (int i = 0; i < active.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: labels.length == active.length
                  ? '${labels[i]}：${active[i] ? '有聊天' : '没有聊天'}'
                  : (active[i] ? '有聊天' : '没有聊天'),
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 320),
                  width: active[i] ? 10 : 7,
                  height: active[i] ? 10 : 7,
                  decoration: BoxDecoration(
                    color: active[i]
                        ? p.brandSafe.withValues(
                            alpha: i == active.length - 1 ? 0.95 : 0.72)
                        : p.bg3,
                    border: active[i]
                        ? null
                        : Border.all(color: p.line),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
