import 'package:flutter_test/flutter_test.dart';
import 'package:echotrace/models/message.dart';
import 'package:echotrace/yuzhan/widgets/contact_media_row.dart';

Message _msg({
  required int localId,
  required String content,
  String display = '',
  int localType = 1,
}) =>
    Message(
      localId: localId,
      serverId: 9001,
      localType: localType,
      sortSeq: 1,
      realSenderId: 0,
      createTime: 1766620800,
      status: 0,
      uploadStatus: 0,
      downloadStatus: 0,
      serverSeq: 0,
      originSource: 0,
      source: 'msg',
      messageContent: content,
      compressContent: '',
      packedInfoData: const [],
      parsedContent: display.isEmpty ? content : display,
    );

void main() {
  test('联系人文件行解析 XML 文件名与扩展名', () {
    final m = _msg(
      localId: 1,
      content: '<msg><fileattachment><title>未标题-1</title><fileext>zip</fileext></fileattachment></msg>',
      display: '[文件] 未标题-1.zip',
    );
    expect(YzContactMediaHelper.fileName(m), '未标题-1.zip');
    expect(YzContactMediaHelper.kindOf(m), 'file');
    expect(YzContactMediaHelper.tagOf('file'), '文件');
    expect(YzContactMediaHelper.isPreviewable(m), isTrue);
  });

  test('联系人文件行支持纯显示文本文件名', () {
    final m = _msg(localId: 2, content: '', display: '[文件] 合同.pdf');
    expect(YzContactMediaHelper.fileName(m), '合同.pdf');
    expect(YzContactMediaHelper.kindOf(m), 'file');
    expect(YzContactMediaHelper.isPreviewable(m), isTrue);
  });

  test('联系人图片与语音均标记为可独立预览', () {
    final img = _msg(localId: 3, content: '', display: '[图片]', localType: 3);
    expect(YzContactMediaHelper.kindOf(img), 'image');
    expect(YzContactMediaHelper.tagOf('image'), '图片');
    expect(YzContactMediaHelper.isPreviewable(img), isTrue);

    final voice = _msg(localId: 4, content: '', display: '[语音 10.1秒]', localType: 34);
    expect(YzContactMediaHelper.kindOf(voice), 'voice');
    expect(YzContactMediaHelper.tagOf('voice'), '语音');
    expect(YzContactMediaHelper.isPreviewable(voice), isTrue);
  });

  test('普通文本消息不显示预览按钮', () {
    final m = _msg(localId: 5, content: '你好', display: '你好');
    expect(YzContactMediaHelper.kindOf(m), 'file');
    expect(YzContactMediaHelper.isPreviewable(m), isFalse);
  });
}
