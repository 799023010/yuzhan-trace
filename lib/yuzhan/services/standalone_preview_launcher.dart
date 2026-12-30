// 独立预览窗口拉起器：主程序只读解析原件路径，交给单独进程弹窗展示
// 预览不嵌入主程序；微信原件只读，不写、不改、不删。
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models.dart';
import '../state.dart';

class YzStandalonePreviewLauncher {
  /// 打开独立预览窗口；items 为可切换的原件列表，startIndex 为起始位置
  static Future<bool> openItems(
    YuzhanController controller, {
    required List<YzLibraryItem> items,
    int startIndex = 0,
  }) async {
    if (items.isEmpty) return false;
    final start = startIndex.clamp(0, items.length - 1);
    // 只解析起始项及前后少量条目，并行解析避免语音逐条解码拖慢出窗
    final lo = (start - 12).clamp(0, items.length - 1);
    final hi = (start + 12).clamp(0, items.length - 1);
    final indices = List<int>.generate(hi - lo + 1, (i) => lo + i);
    final resolved = await Future.wait(
      indices.map((i) async {
        final it = items[i];
        String filePath = '';
        String kind = it.kind;
        try {
          final target = await controller.previewService
              .resolve(it, controller.profileId)
              .timeout(const Duration(seconds: 6));
          filePath = target.path;
          kind = target.kind;
        } catch (_) {}
        return <String, dynamic>{
          'name': it.name,
          'kind': kind,
          'path': filePath,
          'size': it.size,
          'sender': it.sender,
          'session': it.session,
          'time': it.time,
        };
      }),
    );
    final descriptor = {
      'startIndex': start - lo,
      'items': resolved,
    };
    final tempDir = Directory.systemTemp;
    final file = File(p.join(
      tempDir.path,
      'yuzhan_preview_${DateTime.now().microsecondsSinceEpoch}.json',
    ));
    await file.writeAsString(jsonEncode(descriptor));
    try {
      await Process.start(
        Platform.resolvedExecutable,
        ['--preview', file.path],
        mode: ProcessStartMode.detached,
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
