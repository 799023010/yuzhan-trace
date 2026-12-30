import 'dart:typed_data';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../theme.dart';

/// 语栈统一头像：本地 head_image.db 字节优先，其次头像 URL，最后首字兜底。
/// 支持可选点击回调（用于弹出好友卡片）。
class YzAvatar extends StatelessWidget {
  const YzAvatar({
    super.key,
    this.bytes,
    this.imageUrl = '',
    required this.name,
    this.size = 36,
    this.radius = 6,
    this.onTap,
    this.tooltip,
  });

  final Uint8List? bytes;
  final String imageUrl;
  final String name;
  final double size;
  final double radius;
  final VoidCallback? onTap;
  final String? tooltip;

  String get _initial {
    final s = name.trim();
    return s.isEmpty ? '?' : s.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final fallback = Container(
      width: size,
      height: size,
      color: p.brand10,
      alignment: Alignment.center,
      child: Text(
        _initial,
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w600,
          color: p.brandFunc,
        ),
      ),
    );

    Widget image = fallback;
    final b = bytes;
    if (b != null && b.isNotEmpty) {
      image = Image.memory(
        b,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (size * 2).round().clamp(32, 256),
        errorBuilder: (_, _, _) {
          if (imageUrl.isNotEmpty) return _networkImage(imageUrl, fallback);
          return fallback;
        },
      );
    } else if (imageUrl.isNotEmpty) {
      image = _networkImage(imageUrl, fallback);
    }

    final content = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.brand10,
        borderRadius: BorderRadius.circular(radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: image,
    );

    Widget result = content;
    if (onTap != null) {
      result = Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: content,
        ),
      );
      if (tooltip != null && tooltip!.isNotEmpty) {
        result = Tooltip(message: tooltip!, child: result);
      }
    }
    return result;
  }

  Widget _networkImage(String url, Widget fallback) {
    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      memCacheWidth: (size * 2).round().clamp(32, 256),
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => fallback,
    );
  }
}
