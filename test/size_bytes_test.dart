import 'package:flutter_test/flutter_test.dart';
import 'package:echotrace/core/size_bytes.dart';

void main() {
  group('yzParseSizeBytes', () {
    test('无单位按字节处理', () {
      expect(yzParseSizeBytes('512'), 512);
      expect(yzParseSizeBytes(' 512 B '), 512);
    });

    test('支持 KB/MB/GB 与大小写', () {
      expect(yzParseSizeBytes('1 KB'), 1024);
      expect(yzParseSizeBytes('1.5kb'), 1536);
      expect(yzParseSizeBytes('2 MB'), 2 * 1024 * 1024);
      expect(yzParseSizeBytes('1 GB'), 1024 * 1024 * 1024);
    });

    test('非法或空输入返回 0', () {
      expect(yzParseSizeBytes(''), 0);
      expect(yzParseSizeBytes('未知'), 0);
    });
  });
}
