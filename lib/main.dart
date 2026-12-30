// 应用入口：处理 CLI 导出参数，创建全局 AppState 并启动 UI
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'cli/cli_export_runner.dart';
import 'cli/mcp_stdio_server.dart';
import 'cli/standalone_preview_app.dart';
import 'yuzhan/state.dart';
import 'providers/app_state.dart';
import 'yuzhan/pages/shell.dart';
import 'yuzhan/theme.dart';
import 'services/config_service.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final mcpMode = args.contains('--mcp');

  // 独立预览窗口：单独进程与窗口，不初始化主程序数据库与界面
  final previewIdx = args.indexOf('--preview');
  if (previewIdx >= 0 && previewIdx + 1 < args.length) {
    final descriptor =
        YzStandalonePreviewDescriptor.fromFile(args[previewIdx + 1]);
    runApp(YzStandalonePreviewApp(descriptor: descriptor));
    return;
  }

  FlutterError.onError = (details) {
    if (!mcpMode) FlutterError.presentError(details);
    stderr.writeln('[yuzhan] ${details.exception}');
    unawaited(ConfigService().markLaunchCrashed());
  };

  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    if (mcpMode) stderr.writeln('[yuzhan] $error');
    unawaited(ConfigService().markLaunchCrashed());
    return false;
  };

  // 只读 MCP（stdio）：默认关闭、无窗口，stdout 仅供 JSON-RPC 帧使用
  final mcpExitCode = await YzMcpStdioServer().tryHandle(args);
  if (mcpExitCode != null) {
    exit(mcpExitCode);
  }

  final cliRunner = CliExportRunner();
  final cliExitCode = await cliRunner.tryHandle(args);
  if (cliExitCode != null) {
    exit(cliExitCode);
  }

  runApp(const YuzhanApp());
}

class YuzhanApp extends StatelessWidget {
  const YuzhanApp({super.key});

  @override
  Widget build(BuildContext context) {
    // 控制器提到 MaterialApp 之上，使弹窗/右键菜单等新路由继承用户选择的主题
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>(
          create: (_) {
            final appState = AppState();
            // 异步初始化，避免阻塞界面渲染；后端提层与只读链路保持不变
            appState.initialize();
            return appState;
          },
        ),
        ChangeNotifierProvider<YuzhanController>(
          create: (context) {
            final controller = YuzhanController(context.read<AppState>());
            Future.microtask(controller.initialize);
            return controller;
          },
        ),
      ],
      child: Consumer<YuzhanController>(
        builder: (context, c, _) => MaterialApp(
          title: '语栈·Trace',
          debugShowCheckedModeBanner: false,
          theme: yuzhanTheme(c.brightness),
          darkTheme: yuzhanTheme(Brightness.dark),
          themeMode: ThemeMode.light,
          home: const YuzhanShell(),
        ),
      ),
    );
  }
}
