// 语栈 Trace 文件图标：Plathix File Icons 原 SVG 几何直绘（零新依赖）
// 数据来自 assets/plathix/file-icons.json 与 assets/plathix/icons/<category>/<ext>.svg，
// 由 plathix_icon_data.dart 预解析为 84 枚 PlathixShape 常量表。
// 透明、无背景、无边框、零动效、零投影；仅「链接」「完成对勾」用线性 Icon。
import 'package:flutter/material.dart';

import '../theme.dart';
import 'plathix_icon_data.dart';

/// 四档尺寸，严格按原 SVG viewBox 0 0 56 64（56:64）等比。
enum YzFileArtSize { sm, md, lg, hero }

extension YzFileArtSizeExt on YzFileArtSize {
  double get width => switch (this) {
        YzFileArtSize.sm => 31.5,
        YzFileArtSize.md => 38.5,
        YzFileArtSize.lg => 59.5,
        YzFileArtSize.hero => 98,
      };

  double get height => switch (this) {
        YzFileArtSize.sm => 36,
        YzFileArtSize.md => 44,
        YzFileArtSize.lg => 68,
        YzFileArtSize.hero => 112,
      };
}

/// 按扩展名精确匹配 Plathix 原 SVG 几何，无扩展名时按 kind 兜底：
/// image→png、voice→mp3、video→mp4、其他→txt。
class YzFileArt extends StatelessWidget {
  const YzFileArt(
    this.name, {
    super.key,
    this.kind = 'file',
    this.ext,
    this.size = YzFileArtSize.md,
    this.color,
  });

  const YzFileArt.sm(
    this.name, {
    super.key,
    this.kind = 'file',
    this.ext,
    this.color,
  }) : size = YzFileArtSize.sm;

  const YzFileArt.lg(
    this.name, {
    super.key,
    this.kind = 'file',
    this.ext,
    this.color,
  }) : size = YzFileArtSize.lg;

  const YzFileArt.hero(
    this.name, {
    super.key,
    this.kind = 'file',
    this.ext,
    this.color,
  }) : size = YzFileArtSize.hero;

  /// 仅「链接」使用线性 Icon。
  const YzFileArt.link({
    super.key,
    this.size = YzFileArtSize.md,
    this.color,
  })  : name = '',
        kind = 'link',
        ext = null;

  /// 仅「完成对勾」使用线性 Icon。
  const YzFileArt.done({
    super.key,
    this.size = YzFileArtSize.md,
    this.color,
  })  : name = '',
        kind = 'done',
        ext = null;

  /// 文件名或扩展名；kind 为资产类型（file/image/voice/video/link/done）。
  final String name;
  final String kind;
  final String? ext;
  final YzFileArtSize size;

  /// 仅用于「链接」「完成对勾」线性 Icon 的描边色覆盖。
  final Color? color;

  static String keyFor(String name, String kind) {
    final base = name.trim().replaceAll('\\', '/').split('/').last.toLowerCase();
    final dot = base.lastIndexOf('.');
    final candidate = dot > 0 ? base.substring(dot + 1) : dot < 0 ? base : null;
    if (candidate != null && plathixIconShapes.containsKey(candidate)) {
      return candidate;
    }
    return switch (kind.toLowerCase()) {
      'image' => 'png',
      'voice' => 'mp3',
      'video' => 'mp4',
      _ => 'txt',
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final w = size.width;
    final h = size.height;
    final k = kind.toLowerCase();
    if (k == 'link' || k == 'done' || k == 'check') {
      final isLink = k == 'link';
      final iconSize = w * 0.62;
      return SizedBox(
        width: w,
        height: h,
        child: Center(
          child: Icon(
            isLink ? Icons.link_outlined : Icons.check_circle_outline,
            size: iconSize,
            color: color ?? (isLink ? p.linkGreen : p.brandFunc),
          ),
        ),
      );
    }

    final key = (ext != null && ext!.trim().isNotEmpty)
        ? (plathixIconShapes.containsKey(ext!.trim().toLowerCase())
            ? ext!.trim().toLowerCase()
            : keyFor(name, kind))
        : keyFor(name, kind);
    final shapes = plathixIconShapes[key] ?? plathixIconShapes['txt']!;

    return SizedBox(
      width: w,
      height: h,
      child: CustomPaint(
        painter: _PlathixIconPainter(shapes),
        size: Size(w, h),
      ),
    );
  }
}

class _PlathixIconPainter extends CustomPainter {
  const _PlathixIconPainter(this.shapes);

  static const double _vbW = 56;
  static const double _vbH = 64;
  static final Map<String, Path> _pathCache = <String, Path>{};

  final List<PlathixShape> shapes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _vbW, size.height / _vbH);
    for (final s in shapes) {
      final c = Color(s.color);
      final paint = Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..color = c.withValues(alpha: (c.a / 255.0) * s.opacity);
      canvas.save();
      if (s.tx != 0 || s.ty != 0) canvas.translate(s.tx, s.ty);
      if (s.scale != 1) canvas.scale(s.scale);
      if (s.kind == 'rect' && s.w > 0 && s.h > 0) {
        final rect = Rect.fromLTWH(s.x, s.y, s.w, s.h);
        if (s.rx > 0) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(s.rx)),
            paint,
          );
        } else {
          canvas.drawRect(rect, paint);
        }
      } else if (s.kind == 'path' && s.d != null && s.d!.isNotEmpty) {
        canvas.drawPath(_parsePath(s.d!), paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PlathixIconPainter oldDelegate) =>
      oldDelegate.shapes != shapes;

  static Path _parsePath(String d) =>
      _pathCache.putIfAbsent(d, () => parseSvgPath(d));
}

/// SVG path 子集解析器：M m L l H h V v Q q A a Z z，
/// 支持省略重复参数、逗号/空格分隔、紧邻负号与单字符 arc 标志。
Path parseSvgPath(String d) {
  final path = Path();
  final r = _PathReader(d);
  String? cmd;
  double cx = 0, cy = 0, sx = 0, sy = 0;

  while (true) {
    final next = r.peekCommand();
    if (next != null) {
      cmd = next;
      r.advance();
    }
    if (cmd == null) break;
    if (cmd == 'Z' || cmd == 'z') {
      path.close();
      cx = sx;
      cy = sy;
      cmd = null;
      continue;
    }

    final upper = cmd.toUpperCase();
    final rel = cmd != upper;
    var first = true;
    while (!r.done && !r.peekIsCommand()) {
      switch (upper) {
        case 'M':
          final x = r.number();
          final y = r.number();
          final px = rel ? cx + x : x;
          final py = rel ? cy + y : y;
          if (first) {
            path.moveTo(px, py);
            sx = px;
            sy = py;
          } else {
            path.lineTo(px, py);
          }
          cx = px;
          cy = py;
        case 'L':
          final x = r.number();
          final y = r.number();
          cx = rel ? cx + x : x;
          cy = rel ? cy + y : y;
          path.lineTo(cx, cy);
        case 'H':
          final x = r.number();
          cx = rel ? cx + x : x;
          path.lineTo(cx, cy);
        case 'V':
          final y = r.number();
          cy = rel ? cy + y : y;
          path.lineTo(cx, cy);
        case 'Q':
          final x1 = r.number();
          final y1 = r.number();
          final x = r.number();
          final y = r.number();
          final c1x = rel ? cx + x1 : x1;
          final c1y = rel ? cy + y1 : y1;
          final px = rel ? cx + x : x;
          final py = rel ? cy + y : y;
          path.quadraticBezierTo(c1x, c1y, px, py);
          cx = px;
          cy = py;
        case 'A':
          final rx = r.number().abs();
          final ry = r.number().abs();
          final rotation = r.number();
          final largeArc = r.flag() != 0;
          final clockwise = r.flag() != 0;
          final x = r.number();
          final y = r.number();
          final px = rel ? cx + x : x;
          final py = rel ? cy + y : y;
          if (rx == 0 || ry == 0 || (px == cx && py == cy)) {
            path.lineTo(px, py);
          } else {
            path.arcToPoint(
              Offset(px, py),
              radius: Radius.elliptical(rx, ry),
              rotation: rotation,
              largeArc: largeArc,
              clockwise: clockwise,
            );
          }
          cx = px;
          cy = py;
        default:
          throw FormatException('Unsupported SVG path command "$cmd"');
      }
      if (first) {
        first = false;
        if (upper == 'M') cmd = rel ? 'l' : 'L';
      }
    }
  }
  return path;
}

class _PathReader {
  _PathReader(this.s);

  final String s;
  int i = 0;

  bool get done => i >= s.length;

  void advance() => i++;

  void _skipSep() {
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c == 32 || c == 44 || c == 9 || c == 10 || c == 13) {
        i++;
      } else {
        break;
      }
    }
  }

  bool _isCommand(int c) {
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
  }

  String? peekCommand() {
    _skipSep();
    if (done) return null;
    return _isCommand(s.codeUnitAt(i)) ? s[i] : null;
  }

  bool peekIsCommand() {
    _skipSep();
    if (done) return false;
    return _isCommand(s.codeUnitAt(i));
  }

  double number() {
    _skipSep();
    final start = i;
    if (i < s.length && (s[i] == '+' || s[i] == '-')) i++;
    var count = 0;
    while (i < s.length && _isDigit(s.codeUnitAt(i))) {
      i++;
      count++;
    }
    if (i < s.length && s[i] == '.') {
      i++;
      while (i < s.length && _isDigit(s.codeUnitAt(i))) {
        i++;
        count++;
      }
    }
    if (count == 0) {
      throw FormatException('Expected number at $start in "$s"');
    }
    if (i < s.length && (s[i] == 'e' || s[i] == 'E')) {
      final expStart = i;
      i++;
      if (i < s.length && (s[i] == '+' || s[i] == '-')) i++;
      final expDigitsStart = i;
      while (i < s.length && _isDigit(s.codeUnitAt(i))) {
        i++;
      }
      if (i == expDigitsStart) i = expStart;
    }
    return double.parse(s.substring(start, i));
  }

  int flag() {
    _skipSep();
    if (!done && (s[i] == '0' || s[i] == '1')) {
      final v = int.parse(s[i]);
      i++;
      return v;
    }
    return number().round();
  }

  static bool _isDigit(int c) => c >= 48 && c <= 57;
}
