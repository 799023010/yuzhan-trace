// 独立预览窗口的只读文档解析：docx / xlsx / csv / html 转可显示内容
// 只读取本机已解析的原件副本，不写回、不改动微信原件。
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart' as xml;

class YzPreviewTable {
  const YzPreviewTable({required this.sheet, required this.rows});
  final String sheet;
  final List<List<String>> rows;
}

/// 将 docx 的 word/document.xml 按段落提取为纯文本
String docxToText(List<int> bytes) {
  try {
    final archive = ZipDecoder().decodeBytes(bytes);
    final entry = archive.files.firstWhere(
      (f) => f.name == 'word/document.xml',
      orElse: () => archive.files.firstWhere((f) => f.name.endsWith('.xml')),
    );
    final root = xml.XmlDocument.parse(decodeTextBytes(entry.content as List<int>));
    final out = <String>[];
    for (final p in root.findAllElements('w:p')) {
      final buf = StringBuffer();
      for (final node in p.descendants) {
        if (node is xml.XmlText) {
          buf.write(node.value);
        } else if (node is xml.XmlElement && node.name.local == 'tab') {
          buf.write('\t');
        }
      }
      final line = buf.toString().trimRight();
      if (line.isNotEmpty) out.add(line);
    }
    return out.join('\n');
  } catch (_) {
    return '';
  }
}

/// 将 csv 解析为二维数组（支持引号与逗号转义）
List<List<String>> csvToRows(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buf.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      row.add(buf.toString().trim());
      buf.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(buf.toString().trim());
      buf.clear();
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      buf.write(ch);
    }
  }
  row.add(buf.toString().trim());
  if (row.any((c) => c.isNotEmpty)) rows.add(row);
  return rows;
}

/// 将 xlsx 解析为工作表列表（sharedStrings + worksheet 单元格）
List<YzPreviewTable> xlsxToTables(List<int> bytes) {
  try {
    final archive = ZipDecoder().decodeBytes(bytes);
    final byName = <String, ArchiveFile>{
      for (final f in archive.files) f.name: f,
    };
    final strings = <String>[];
    final ss = byName['xl/sharedStrings.xml'];
    if (ss != null) {
      final root = xml.XmlDocument.parse(decodeTextBytes(ss.content as List<int>));
      for (final si in root.findAllElements('si')) {
        final buf = StringBuffer();
        for (final t in si.findAllElements('t')) {
          buf.write(t.innerText);
        }
        strings.add(buf.toString());
      }
    }
    final rels = <String, String>{};
    final relFile = byName['xl/_rels/workbook.xml.rels'];
    if (relFile != null) {
      final root = xml.XmlDocument.parse(decodeTextBytes(relFile.content as List<int>));
      for (final r in root.findAllElements('Relationship')) {
        final id = r.getAttribute('Id') ?? '';
        var target = r.getAttribute('Target') ?? '';
        if (target.startsWith('/')) {
          target = target.substring(1);
        } else if (!target.startsWith('xl/')) {
          target = 'xl/$target';
        }
        rels[id] = target;
      }
    }
    final sheetNames = <String, String>{};
    final wb = byName['xl/workbook.xml'];
    if (wb != null) {
      final root = xml.XmlDocument.parse(decodeTextBytes(wb.content as List<int>));
      for (final s in root.findAllElements('sheet')) {
        final name = s.getAttribute('name') ?? '工作表';
        final rid = s.getAttribute('r:id') ??
            s.getAttribute(
              '{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id',
            ) ??
            '';
        sheetNames[name] = rels[rid] ?? '';
      }
    }
    if (sheetNames.isEmpty) {
      byName.keys
          .where((k) => k.startsWith('xl/worksheets/sheet') && k.endsWith('.xml'))
          .forEach((k) => sheetNames[k.split('/').last] = k);
    }
    final tables = <YzPreviewTable>[];
    for (final entry in sheetNames.entries) {
      final file = byName[entry.value];
      if (file == null) continue;
      final root = xml.XmlDocument.parse(decodeTextBytes(file.content as List<int>));
      final rowsOut = <List<String>>[];
      for (final row in root.findAllElements('row')) {
        final cells = <String>[];
        for (final c in row.findAllElements('c')) {
          final ref = c.getAttribute('r') ?? '';
          final col = _colIndex(ref);
          while (cells.length < col) cells.add('');
          final type = c.getAttribute('t') ?? '';
          String value = '';
          if (type == 'inlineStr') {
            final buf = StringBuffer();
            for (final t in c.findAllElements('t')) {
              buf.write(t.innerText);
            }
            value = buf.toString();
          } else {
            final v = c.findElements('v').firstOrNull?.innerText ?? '';
            if (type == 's') {
              final idx = int.tryParse(v) ?? -1;
              if (idx >= 0 && idx < strings.length) value = strings[idx];
            } else {
              value = v;
            }
          }
          cells.add(value);
        }
        if (cells.any((x) => x.isNotEmpty)) rowsOut.add(cells);
      }
      tables.add(YzPreviewTable(sheet: entry.key, rows: rowsOut));
    }
    return tables;
  } catch (_) {
    return const [];
  }
}

int _colIndex(String ref) {
  var idx = 0;
  for (final codeUnit in ref.codeUnits) {
    if (codeUnit >= 65 && codeUnit <= 90) {
      idx = idx * 26 + (codeUnit - 64);
    } else if (codeUnit >= 97 && codeUnit <= 122) {
      idx = idx * 26 + (codeUnit - 96);
    } else {
      break;
    }
  }
  return idx > 0 ? idx - 1 : 0;
}

/// html 简易纯文本化
String htmlToText(String text) {
  return text
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</(p|div|tr|li|h[1-6])>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\n{2,}'), '\n')
      .trim();
}

String decodeTextBytes(List<int> bytes) {
  return const Utf8Decoder(allowMalformed: true).convert(bytes);
}
