import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:echotrace/utils/contact_extra_buffer.dart';

List<int> _varint(int v) {
  final out = <int>[];
  var x = v;
  while (x >= 0x80) {
    out.add((x & 0x7f) | 0x80);
    x >>= 7;
  }
  out.add(x);
  return out;
}

List<int> _tag(int number, int wire) => _varint((number << 3) | wire);

List<int> _strField(int number, String text) {
  final bytes = utf8.encode(text);
  return [..._tag(number, 2), ..._varint(bytes.length), ...bytes];
}

void main() {
  test('解析性别、签名、地区与微信标签 ID', () {
    final buf = <int>[
      ..._tag(2, 0), ..._varint(1),
      ..._strField(4, '慢慢来，比较快'),
      ..._strField(5, 'CN'),
      ..._strField(6, 'Heilongjiang'),
      ..._strField(7, 'Harbin'),
      ..._strField(30, '2,6'),
    ];
    final meta = ContactExtraBufferParser.parse(buf);
    expect(meta.genderCode, 1);
    expect(meta.genderText, '男');
    expect(meta.signature, '慢慢来，比较快');
    expect(meta.country, 'CN');
    expect(meta.regionText, '黑龙江 · 哈尔滨');
    expect(meta.labelIds, [2, 6]);
    expect(meta.withWechatTags(['同学朋友', '朋友']).wechatTags, ['同学朋友', '朋友']);
  });

  test('兼容逗号包裹的标签 ID 与英文地区', () {
    final buf = <int>[
      ..._tag(2, 0), ..._varint(2),
      ..._strField(6, 'Inner Mongolia'),
      ..._strField(7, 'Hulunbeier'),
      ..._strField(30, ',13,'),
    ];
    final meta = ContactExtraBufferParser.parse(buf);
    expect(meta.genderText, '女');
    expect(meta.regionText, '内蒙古 · 呼伦贝尔');
    expect(meta.labelIds, [13]);
  });

  test('空数据与坏字节容错，不抛异常', () {
    expect(ContactExtraBufferParser.parse(null).genderText, '');
    expect(ContactExtraBufferParser.parse([]).labelIds, isEmpty);
    final meta = ContactExtraBufferParser.parse([
      ..._tag(2, 0), ..._varint(1),
      ..._tag(30, 2), 99, 1, 2, // 声明长度 99 但数据不足
    ]);
    expect(meta.genderCode, 1);
    expect(meta.labelIds, isEmpty);
    expect(
      ContactExtraBufferParser.parse(Uint8List.fromList([0xff, 0xff, 0xff])).regionText,
      '',
    );
  });

  test('中国港澳台地区命名规范', () {
    expect(ContactExtraMeta.provinceNameZh('Hong Kong'), '中国香港');
    expect(ContactExtraMeta.provinceNameZh('Macao'), '中国澳门');
    expect(ContactExtraMeta.provinceNameZh('Taiwan'), '中国台湾');
    expect(ContactExtraMeta.countryNameZh('HK'), '中国香港');
  });
}
