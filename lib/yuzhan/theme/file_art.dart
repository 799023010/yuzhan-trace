// 语栈 Trace 文件类型图标：按扩展名映射的 Material 图标 + 类型色 + 扩展名角标。
// 不依赖 CustomPaint/SVG 路径解析，避免 Windows Impeller 后端下路径绘制为空。
import 'package:flutter/material.dart';

import '../theme.dart';

/// 四档尺寸，保持与原 Plathix 图标一致的 56:64 比例。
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

class _FileArtMeta {
  final IconData icon;
  final Color color;
  final String label;

  const _FileArtMeta(this.icon, this.color, this.label);
}

const _red = Color(0xFFDC2626);
const _blue = Color(0xFF2563EB);
const _green = Color(0xFF15803D);
const _orange = Color(0xFFEA580C);
const _amber = Color(0xFFB45309);
const _indigo = Color(0xFF4F46E5);
const _pink = Color(0xFFDB2777);
const _sky = Color(0xFF0284C7);
const _violet = Color(0xFF7C3AED);
const _slate = Color(0xFF64748B);

const Map<String, _FileArtMeta> _byExt = {
  'pdf': _FileArtMeta(Icons.picture_as_pdf_outlined, _red, 'PDF'),
  'doc': _FileArtMeta(Icons.description_outlined, _blue, 'DOC'),
  'docx': _FileArtMeta(Icons.description_outlined, _blue, 'DOCX'),
  'rtf': _FileArtMeta(Icons.description_outlined, _blue, 'RTF'),
  'odt': _FileArtMeta(Icons.description_outlined, _blue, 'ODT'),
  'pages': _FileArtMeta(Icons.description_outlined, _blue, 'PAGES'),
  'xls': _FileArtMeta(Icons.table_chart_outlined, _green, 'XLS'),
  'xlsx': _FileArtMeta(Icons.table_chart_outlined, _green, 'XLSX'),
  'csv': _FileArtMeta(Icons.table_chart_outlined, _green, 'CSV'),
  'tsv': _FileArtMeta(Icons.table_chart_outlined, _green, 'TSV'),
  'ods': _FileArtMeta(Icons.table_chart_outlined, _green, 'ODS'),
  'numbers': _FileArtMeta(Icons.table_chart_outlined, _green, 'NUM'),
  'ppt': _FileArtMeta(Icons.slideshow_outlined, _orange, 'PPT'),
  'pptx': _FileArtMeta(Icons.slideshow_outlined, _orange, 'PPTX'),
  'odp': _FileArtMeta(Icons.slideshow_outlined, _orange, 'ODP'),
  'key': _FileArtMeta(Icons.slideshow_outlined, _orange, 'KEY'),
  'zip': _FileArtMeta(Icons.folder_zip_outlined, _amber, 'ZIP'),
  'rar': _FileArtMeta(Icons.folder_zip_outlined, _amber, 'RAR'),
  '7z': _FileArtMeta(Icons.folder_zip_outlined, _amber, '7Z'),
  'tar': _FileArtMeta(Icons.folder_zip_outlined, _amber, 'TAR'),
  'gz': _FileArtMeta(Icons.folder_zip_outlined, _amber, 'GZ'),
  'bz2': _FileArtMeta(Icons.folder_zip_outlined, _amber, 'BZ2'),
  'mp4': _FileArtMeta(Icons.video_file_outlined, _indigo, 'MP4'),
  'mov': _FileArtMeta(Icons.video_file_outlined, _indigo, 'MOV'),
  'avi': _FileArtMeta(Icons.video_file_outlined, _indigo, 'AVI'),
  'mkv': _FileArtMeta(Icons.video_file_outlined, _indigo, 'MKV'),
  'wmv': _FileArtMeta(Icons.video_file_outlined, _indigo, 'WMV'),
  'flv': _FileArtMeta(Icons.video_file_outlined, _indigo, 'FLV'),
  'webm': _FileArtMeta(Icons.video_file_outlined, _indigo, 'WEBM'),
  'mpeg': _FileArtMeta(Icons.video_file_outlined, _indigo, 'MPEG'),
  'mp3': _FileArtMeta(Icons.audio_file_outlined, _pink, 'MP3'),
  'wav': _FileArtMeta(Icons.audio_file_outlined, _pink, 'WAV'),
  'flac': _FileArtMeta(Icons.audio_file_outlined, _pink, 'FLAC'),
  'aac': _FileArtMeta(Icons.audio_file_outlined, _pink, 'AAC'),
  'm4a': _FileArtMeta(Icons.audio_file_outlined, _pink, 'M4A'),
  'ogg': _FileArtMeta(Icons.audio_file_outlined, _pink, 'OGG'),
  'wma': _FileArtMeta(Icons.audio_file_outlined, _pink, 'WMA'),
  'mid': _FileArtMeta(Icons.audio_file_outlined, _pink, 'MID'),
  'png': _FileArtMeta(Icons.image_outlined, _sky, 'PNG'),
  'jpg': _FileArtMeta(Icons.image_outlined, _sky, 'JPG'),
  'jpeg': _FileArtMeta(Icons.image_outlined, _sky, 'JPEG'),
  'gif': _FileArtMeta(Icons.image_outlined, _sky, 'GIF'),
  'webp': _FileArtMeta(Icons.image_outlined, _sky, 'WEBP'),
  'bmp': _FileArtMeta(Icons.image_outlined, _sky, 'BMP'),
  'heic': _FileArtMeta(Icons.image_outlined, _sky, 'HEIC'),
  'avif': _FileArtMeta(Icons.image_outlined, _sky, 'AVIF'),
  'svg': _FileArtMeta(Icons.image_outlined, _sky, 'SVG'),
  'ico': _FileArtMeta(Icons.image_outlined, _sky, 'ICO'),
  'tiff': _FileArtMeta(Icons.image_outlined, _sky, 'TIFF'),
  'raw': _FileArtMeta(Icons.image_outlined, _sky, 'RAW'),
  'psd': _FileArtMeta(Icons.image_outlined, _violet, 'PSD'),
  'ai': _FileArtMeta(Icons.image_outlined, _violet, 'AI'),
  'eps': _FileArtMeta(Icons.image_outlined, _violet, 'EPS'),
  'cdr': _FileArtMeta(Icons.image_outlined, _violet, 'CDR'),
  'fig': _FileArtMeta(Icons.image_outlined, _violet, 'FIG'),
  'sketch': _FileArtMeta(Icons.image_outlined, _violet, 'SKETCH'),
  'indd': _FileArtMeta(Icons.image_outlined, _violet, 'INDD'),
  'txt': _FileArtMeta(Icons.article_outlined, _slate, 'TXT'),
  'md': _FileArtMeta(Icons.article_outlined, _slate, 'MD'),
  'log': _FileArtMeta(Icons.article_outlined, _slate, 'LOG'),
  'json': _FileArtMeta(Icons.code_outlined, _slate, 'JSON'),
  'xml': _FileArtMeta(Icons.code_outlined, _slate, 'XML'),
  'yml': _FileArtMeta(Icons.code_outlined, _slate, 'YML'),
  'html': _FileArtMeta(Icons.code_outlined, _orange, 'HTML'),
  'htm': _FileArtMeta(Icons.code_outlined, _orange, 'HTML'),
  'css': _FileArtMeta(Icons.code_outlined, _blue, 'CSS'),
  'js': _FileArtMeta(Icons.code_outlined, _amber, 'JS'),
  'ts': _FileArtMeta(Icons.code_outlined, _blue, 'TS'),
  'py': _FileArtMeta(Icons.code_outlined, _blue, 'PY'),
  'php': _FileArtMeta(Icons.code_outlined, _violet, 'PHP'),
  'sql': _FileArtMeta(Icons.storage_outlined, _slate, 'SQL'),
  'tex': _FileArtMeta(Icons.article_outlined, _slate, 'TEX'),
  'epub': _FileArtMeta(Icons.menu_book_outlined, _green, 'EPUB'),
  'djvu': _FileArtMeta(Icons.menu_book_outlined, _green, 'DJVU'),
  'ttf': _FileArtMeta(Icons.text_fields, _violet, 'TTF'),
  'otf': _FileArtMeta(Icons.text_fields, _violet, 'OTF'),
  'woff': _FileArtMeta(Icons.text_fields, _violet, 'WOFF'),
  'woff2': _FileArtMeta(Icons.text_fields, _violet, 'WOFF2'),
};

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

  const YzFileArt.link({
    super.key,
    this.size = YzFileArtSize.md,
    this.color,
  })  : name = '',
        kind = 'link',
        ext = null;

  const YzFileArt.done({
    super.key,
    this.size = YzFileArtSize.md,
    this.color,
  })  : name = '',
        kind = 'done',
        ext = null;

  final String name;
  final String kind;
  final String? ext;
  final YzFileArtSize size;
  final Color? color;

  /// 按扩展名精确匹配，未命中时按资产类型兜底，绝不回退成头像。
  static String keyFor(String name, String kind) {
    final base = name.trim().replaceAll('\\', '/').split('/').last.toLowerCase();
    final dot = base.lastIndexOf('.');
    final candidate = dot > 0
        ? base.substring(dot + 1)
        : dot < 0
            ? base
            : null;
    if (candidate != null && _byExt.containsKey(candidate)) return candidate;
    return switch (kind.toLowerCase()) {
      'image' => 'jpg',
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
      return SizedBox(
        width: w,
        height: h,
        child: Center(
          child: Icon(
            isLink ? Icons.link_outlined : Icons.check_circle_outline,
            size: w * 0.62,
            color: color ?? (isLink ? p.linkGreen : p.brandFunc),
          ),
        ),
      );
    }

    final rawExt = (ext != null && ext!.trim().isNotEmpty)
        ? ext!.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '')
        : '';
    final key = _byExt.containsKey(rawExt) ? rawExt : keyFor(name, kind);
    final meta = _byExt[key] ?? _byExt['txt']!;
    final accent = color ?? meta.color;
    final showLabel = size != YzFileArtSize.sm;
    final radius = size == YzFileArtSize.hero ? 12.0 : 7.0;

    return SizedBox(
      width: w,
      height: h,
      child: Container(
        decoration: BoxDecoration(
          color: accent.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: accent.withValues(alpha: .22),
            width: 0.8,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: showLabel ? h * 0.10 : 0),
              child: Icon(
                meta.icon,
                size: w * (size == YzFileArtSize.hero ? 0.46 : 0.52),
                color: accent,
              ),
            ),
            if (showLabel)
              Positioned(
                bottom: h * 0.04,
                left: 0,
                right: 0,
                child: Text(
                  meta.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(
                    fontSize: size == YzFileArtSize.hero
                        ? 9
                        : size == YzFileArtSize.lg
                            ? 8
                            : 7,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    color: accent,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
