import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echotrace/cli/preview_document_parsers.dart';
import 'package:echotrace/cli/standalone_preview_app.dart';

List<int> _zip(Map<String, String> files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile(e.key, utf8.encode(e.value).length, utf8.encode(e.value)));
  }
  return ZipEncoder().encode(archive)!;
}

void main() {
  test('CSV 支持逗号与引号转义', () {
    final rows = csvToRows('名称,备注\n"甲公司","含,逗号"\n乙公司,正常');
    expect(rows.length, 3);
    expect(rows[1], ['甲公司', '含,逗号']);
    expect(rows[2], ['乙公司', '正常']);
  });

  test('DOCX 按段落提取文本', () {
    final bytes = _zip({
      'word/document.xml':
          '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:body><w:p><w:r><w:t>第一段</w:t></w:r></w:p>'
          '<w:p><w:r><w:t>第二段</w:t></w:r></w:p></w:body></w:document>',
    });
    expect(docxToText(bytes), '第一段\n第二段');
  });

  test('XLSX 解析共享字符串与单元格', () {
    final bytes = _zip({
      'xl/sharedStrings.xml':
          '<sst><si><t>品名</t></si><si><t>卷纸</t></si></sst>',
      'xl/workbook.xml':
          '<workbook><sheets><sheet name="明细" sheetId="1" '
          'r:id="rId1" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels':
          '<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/worksheets/sheet1.xml':
          '<worksheet><sheetData><row r="1">'
          '<c r="A1" t="s"><v>0</v></c><c r="B1" t="inlineStr"><is><t>数量</t></is></c>'
          '</row><row r="2"><c r="A2" t="s"><v>1</v></c><c r="B2"><v>12</v></c></row>'
          '</sheetData></worksheet>',
    });
    final tables = xlsxToTables(bytes);
    expect(tables.length, 1);
    expect(tables.first.sheet, '明细');
    expect(tables.first.rows[0], ['品名', '数量']);
    expect(tables.first.rows[1], ['卷纸', '12']);
  });

  test('HTML 简易转纯文本', () {
    expect(htmlToText('<p>甲&amp;乙</p><br><b>丙</b>'), '甲&乙\n丙');
  });

  test('独立预览描述文件解析', () {
    final f = File('${Directory.systemTemp.path}/yz_preview_test_${DateTime.now().microsecondsSinceEpoch}.json');
    f.writeAsStringSync(jsonEncode({
      'startIndex': 1,
      'items': [
        {'name': 'a.pdf', 'kind': 'pdf', 'path': 'C:/a.pdf'},
        {'name': 'b.png', 'kind': 'image', 'path': 'C:/b.png'},
      ],
    }));
    addTearDown(() => f.deleteSync());
    final d = YzStandalonePreviewDescriptor.fromFile(f.path);
    expect(d.items.length, 2);
    expect(d.startIndex, 1);
    expect(d.items[1].name, 'b.png');
  });
}
