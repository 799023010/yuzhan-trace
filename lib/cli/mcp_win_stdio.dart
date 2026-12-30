// Windows MCP stdio 管道直读直写。
// 原因：Dart 的 dart:io stdin/stdout 在 Windows 上把非控制台句柄当 socket 处理，
// 对 MCP 客户端常用的匿名管道会抛 "Error retrieving socket type (句柄无效)"。
// 这里用 Win32 ReadFile/WriteFile 直接操作继承的 STD_INPUT/STD_OUTPUT 句柄，
// 后台 isolate 阻塞读取，不阻塞 Flutter 引擎主线程。
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

class YzMcpWinStdio {
  YzMcpWinStdio._();

  static const int stdInputHandle = -10;
  static const int stdOutputHandle = -11;
  static const int stdErrorHandle = -12;
  static const int _bufferSize = 4096;

  // 显式句柄（由 Windows runner 在 freopen_s 前捕获并透传）；<0 时回退 GetStdHandle
  static int _inHandle = stdInputHandle;
  static int _outHandle = stdOutputHandle;
  static int _errHandle = stdErrorHandle;

  static void configureFromArgs(List<String> args) {
    for (final arg in args) {
      if (!arg.startsWith('--mcp-handles=')) continue;
      final parts = arg.substring('--mcp-handles='.length).split(',');
      if (parts.length != 3) continue;
      final parsed = parts.map(int.tryParse).toList();
      if (parsed.every((v) => v != null)) {
        _inHandle = parsed[0]!;
        _outHandle = parsed[1]!;
        _errHandle = parsed[2]!;
      }
    }
  }

  static int _resolve(int stdHandleOrRaw) =>
      stdHandleOrRaw < 0 ? _getStdHandle(stdHandleOrRaw) : stdHandleOrRaw;

  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
  static final int Function(int) _getStdHandle = _kernel32.lookupFunction<
      IntPtr Function(Int32), int Function(int)>('GetStdHandle');
  static final int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, int)
      _readFile = _kernel32.lookupFunction<
          Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, IntPtr),
          int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, int)>(
      'ReadFile');
  static final int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, int)
      _writeFile = _kernel32.lookupFunction<
          Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, IntPtr),
          int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, int)>(
      'WriteFile');

  static int writeStdout(String text) =>
      _write(_outHandle, utf8.encode(text));

  static int writeStderr(String text) =>
      _write(_errHandle, utf8.encode(text));

  static int _write(int stdHandleOrRaw, List<int> bytes) {
    if (bytes.isEmpty) return 0;
    final handle = _resolve(stdHandleOrRaw);
    if (handle == 0 || handle == -1) return 0;
    final buf = calloc<Uint8>(bytes.length);
    final written = calloc<Uint32>();
    try {
      buf.asTypedList(bytes.length).setAll(0, bytes);
      final ok = _writeFile(handle, buf, bytes.length, written, 0);
      return ok == 0 ? 0 : written.value;
    } finally {
      calloc.free(buf);
      calloc.free(written);
    }
  }

  /// 按行返回 stdin 文本；stdin 关闭（EOF）时流结束。
  static Future<Stream<String>> stdinLines() async {
    final chunks = StreamController<List<int>>();
    final dataPort = ReceivePort();
    final readyPort = ReceivePort();
    await Isolate.spawn(_readerIsolate,
        <Object>[dataPort.sendPort, readyPort.sendPort, _inHandle]);
    await readyPort.first;
    readyPort.close();
    dataPort.listen(
      (message) {
        if (message == null) {
          if (!chunks.isClosed) chunks.close();
        } else if (message is Uint8List) {
          if (!chunks.isClosed) chunks.add(message);
        }
      },
      onDone: () {
        if (!chunks.isClosed) chunks.close();
      },
    );
    chunks.onCancel = () => dataPort.close();
    return chunks.stream.transform(utf8.decoder).transform(const LineSplitter());
  }

  static void _readerIsolate(List<Object> ports) {
    final dataPort = ports[0] as SendPort;
    final readyPort = ports[1] as SendPort;
    final handle = _resolve(ports[2] as int);
    readyPort.send(handle);
    if (handle == 0 || handle == -1) {
      dataPort.send(null);
      return;
    }
    final buf = calloc<Uint8>(_bufferSize);
    final read = calloc<Uint32>();
    try {
      while (true) {
        final ok = _readFile(handle, buf, _bufferSize, read, 0);
        final count = read.value;
        if (ok == 0 || count == 0) break;
        dataPort.send(Uint8List.fromList(buf.asTypedList(count)));
      }
    } catch (_) {
      // 客户端关闭管道时直接结束流
    } finally {
      calloc.free(buf);
      calloc.free(read);
      dataPort.send(null);
    }
  }
}
