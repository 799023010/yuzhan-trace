// 数据分析页图表组件：半环发收仪表、迷你洞察行
import 'dart:math';
import 'package:flutter/material.dart';
import '../theme.dart';

/// 双方消息占比半环仪表：左段「对方」浅绿，右段「我发」深绿，中心显示百分比
class YzSendReceiveGauge extends StatelessWidget {
  const YzSendReceiveGauge({
    super.key,
    required this.mineCount,
    required this.theirCount,
    required this.mineColor,
    required this.theirColor,
  });

  final int mineCount;
  final int theirCount;
  final Color mineColor;
  final Color theirColor;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final total = mineCount + theirCount;
    final mineRatio = total > 0 ? mineCount / total : 0.5;
    final theirRatio = 1 - mineRatio;
    final minePct = (mineRatio * 100).toStringAsFixed(0);
    final theirPct = (theirRatio * 100).toStringAsFixed(0);
    return SizedBox(
      width: double.infinity,
      height: 118,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _HalfGaugePainter(
                mineRatio: mineRatio,
                theirRatio: theirRatio,
                mineColor: mineColor,
                theirColor: theirColor,
                trackColor: p.bg3,
              ),
            ),
          ),
          Positioned(
            bottom: 2,
            left: 0,
            right: 0,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '对方 $theirPct%',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: theirColor,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(':',
                          style: TextStyle(fontSize: 14, color: p.fg2)),
                    ),
                    Text(
                      '我 $minePct%',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: mineColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '我发 $mineCount 条 · 收到 $theirCount 条',
                  style: TextStyle(fontSize: 11, color: p.fg1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HalfGaugePainter extends CustomPainter {
  _HalfGaugePainter({
    required this.mineRatio,
    required this.theirRatio,
    required this.mineColor,
    required this.theirColor,
    required this.trackColor,
  });

  final double mineRatio;
  final double theirRatio;
  final Color mineColor;
  final Color theirColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 16);
    final radius = (size.width / 2 - 18).clamp(48.0, 104.0);
    final rect = Rect.fromCircle(center: center, radius: radius);
    const stroke = 13.0;
    const gap = 0.016;

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt
      ..style = PaintingStyle.stroke;
    canvas.drawArc(rect, pi, pi, false, trackPaint);

    final theirSweep = (pi * theirRatio - gap).clamp(0.0, pi);
    if (theirSweep > 0.01) {
      canvas.drawArc(
        rect,
        pi,
        theirSweep,
        false,
        Paint()
          ..color = theirColor
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt
          ..style = PaintingStyle.stroke,
      );
    }
    final mineStart = pi + pi * theirRatio + gap;
    final mineSweep = (pi * mineRatio - gap).clamp(0.0, pi);
    if (mineSweep > 0.01) {
      canvas.drawArc(
        rect,
        mineStart,
        mineSweep,
        false,
        Paint()
          ..color = mineColor
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HalfGaugePainter old) =>
      old.mineRatio != mineRatio ||
      old.theirRatio != theirRatio ||
      old.mineColor != mineColor ||
      old.theirColor != theirColor ||
      old.trackColor != trackColor;
}

/// 一行紧凑洞察：小图标 + 标签 + 数值
class YzAnalyticsInsightTile extends StatelessWidget {
  const YzAnalyticsInsightTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: p.bg1,
        borderRadius: BorderRadius.circular(p.radiusXs),
        border: Border.all(color: p.line.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(fontSize: 11.5, color: p.fg1)),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.fg0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
