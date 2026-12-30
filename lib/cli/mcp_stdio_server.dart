// 语栈 Trace 只读 MCP（stdio）服务
// 纪律：默认关闭；复用 YzAgentContract 的逐项授权、脱敏、审计；
// 只走 JSON-RPC 2.0 换行分隔流，不创建窗口，不写微信原件，不自动发送。
// 需要界面人工确认的大批量/原件路径操作在 stdio 模式下一律拒绝（fail closed）。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'mcp_win_stdio.dart';
import '../providers/app_state.dart';
import '../yuzhan/services/agent_contract.dart';
import '../yuzhan/state.dart';

class YzMcpStdioServer {
  YzMcpStdioServer({YzAgentContract? contract})
      : _contractOverride = contract;

  static const String serverName = 'yuzhan-trace';
  static const String serverVersion = '1.2.0';
  static const String metaMcpEnabled = YzAgentContract.metaMcpEnabled;

  static const List<String> supportedProtocolVersions = [
    '2025-06-18',
    '2025-03-26',
    '2024-11-05',
  ];

  final YzAgentContract? _contractOverride;
  YzAgentContract? _contract;
  String _protocolVersion = '2024-11-05';

  /// 供设置页生成客户端配置片段使用。
  static String clientConfigJson(String exePath) {
    final escaped = exePath.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    return '{\n'
        '  "mcpServers": {\n'
        '    "$serverName": {\n'
        '      "command": "$escaped",\n'
        '      "args": ["--mcp"]\n'
        '    }\n'
        '  }\n'
        '}';
  }

  /// 供设置页一键复制给智能体的完整接入说明（用户无需看懂，交给智能体自行配置）。
  static String clientSetupText(String exePath) {
    return '这是本机「语栈·Trace」的只读 MCP 接入信息，请根据情况自行配置：\n'
        '- 用途：只读查询本机微信聊天记录与已收好资料，不改动原件、不发送消息、不联网。\n'
        '- 前提：用户已在语栈「设置 → 智能体连接（MCP）」打开开关；未打开时服务会拒绝调用。\n'
        '- 请按以下 stdio 配置添加 MCP server：\n'
        '${clientConfigJson(exePath)}\n'
        '- 连接后可用能力自行查看 tools/list（全部只读）；需要人工确认的操作会被直接拒绝。\n'
        '- 若用户关闭开关，请停止调用。';
  }

  /// 检测到 --mcp 时接管本进程，退出前不返回；否则返回 null 继续正常启动。
  Future<int?> tryHandle(List<String> args) async {
    if (!args.contains('--mcp')) return null;

    // 保证 stdout 只有 JSON-RPC 帧，任何 Flutter/Dart 日志一律走 stderr。
    final useWinPipe = Platform.isWindows;
    if (useWinPipe) YzMcpWinStdio.configureFromArgs(args);
    void log(String message) {
      if (useWinPipe) {
        YzMcpWinStdio.writeStderr('[yuzhan-mcp] $message\n');
      } else {
        stderr.writeln('[yuzhan-mcp] $message');
      }
    }

    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null && message.isNotEmpty) log(message);
    };
    WidgetsFlutterBinding.ensureInitialized();

    try {
      final contract = await _bootstrap();
      if (contract == null) {
        log('MCP 未开启：请先在语栈「设置 → 智能体连接（MCP）」中打开开关。');
        return 2;
      }
      _contract = contract;
      log('只读服务已就绪（默认关闭人工确认类操作）');

      final lines = useWinPipe
          ? await YzMcpWinStdio.stdinLines()
          : stdin.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        String? response;
        try {
          response = await handleLine(trimmed);
        } catch (e) {
          log('处理请求失败: $e');
        }
        if (response != null) {
          if (useWinPipe) {
            YzMcpWinStdio.writeStdout('$response\n');
          } else {
            stdout.writeln(response);
          }
        }
      }
      return 0;
    } catch (e, stack) {
      log('启动失败: $e\n$stack');
      return 1;
    }
  }

  /// 只做只读初始化，不触发 reloadAll/generateTodoCandidates 等侧车写入。
  Future<YzAgentContract?> _bootstrap() async {
    if (_contractOverride != null) {
      return (await _contractOverride.isMcpEnabled())
          ? _contractOverride
          : null;
    }
    final appState = AppState();
    await appState.initialize();
    final controller = YuzhanController(appState);
    await controller.db.open();
    controller.profileId = await controller.db.getProfileId();
    final contract = YzAgentContract(controller, caller: 'mcp');
    if (!await contract.isMcpEnabled()) return null;
    if (appState.databaseService.isConnected) {
      await controller.loadGroups();
      await controller.loadSessions();
      await controller.loadContacts();
    }
    return contract;
  }

  /// 处理一行 JSON-RPC，返回响应字符串；通知消息返回 null。
  Future<String?> handleLine(String line) async {
    Object? request;
    try {
      request = jsonDecode(line);
    } catch (_) {
      return _encode(_error(null, -32700, '请求不是有效的 JSON'));
    }
    if (request is! Map) {
      return _encode(_error(null, -32600, '请求格式不正确'));
    }
    final Map<String, dynamic> req = Map<String, dynamic>.from(request);
    final Object? id = req['id'];
    final bool isNotification = !req.containsKey('id');
    final String? method = req['method'] is String ? req['method'] as String : null;
    final Map<String, dynamic> params = req['params'] is Map
        ? Map<String, dynamic>.from(req['params'] as Map)
        : <String, dynamic>{};

    if (method == null) {
      return isNotification
          ? null
          : _encode(_error(id, -32600, '缺少方法名'));
    }

    // 通知类消息一律不回包（含 notifications/initialized、notifications/cancelled）
    if (method.startsWith('notifications/')) return null;

    final result = await _dispatch(method, params, id, isNotification);
    if (isNotification) return null;
    return _encode(result);
  }

  Future<Map<String, dynamic>> _dispatch(
    String method,
    Map<String, dynamic> params,
    Object? id,
    bool isNotification,
  ) async {
    switch (method) {
      case 'initialize':
        final requested = params['protocolVersion'];
        _protocolVersion = requested is String &&
                supportedProtocolVersions.contains(requested)
            ? requested
            : supportedProtocolVersions.first;
        return _ok(id, {
          'protocolVersion': _protocolVersion,
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {
            'name': serverName,
            'version': serverVersion,
          },
          'instructions':
              '语栈 Trace 本地只读服务。仅可读取已授权的本机聊天内容；不能修改、删除、发送或改动微信原件。'
              '涉及更大范围读取、原件位置与整理导出的操作需要桌面端人工确认，接口模式下会直接拒绝。',
        });

      case 'ping':
        return _ok(id, <String, dynamic>{});

      case 'tools/list':
        return _ok(id, {'tools': toolDefinitions.values.toList()});

      case 'tools/call':
        return await _handleToolCall(id, params);

      case 'resources/list':
        return _ok(id, {'resources': <dynamic>[]});

      case 'prompts/list':
        return _ok(id, {'prompts': <dynamic>[]});

      case 'logging/setLevel':
        return _ok(id, <String, dynamic>{});

      default:
        return _error(id, -32601, '不支持的方法: $method');
    }
  }

  Future<Map<String, dynamic>> _handleToolCall(
    Object? id,
    Map<String, dynamic> params,
  ) async {
    final name = params['name'];
    if (name is! String || name.isEmpty) {
      return _error(id, -32602, '缺少工具名称');
    }
    final rawArgs = params['arguments'];
    if (rawArgs != null && rawArgs is! Map) {
      return _error(id, -32602, '工具参数必须是对象');
    }
    final args = rawArgs is Map
        ? Map<String, dynamic>.from(rawArgs)
        : <String, dynamic>{};
    final contract = _contract;
    if (contract == null) {
      return _toolResult(id, <String, dynamic>{
        'ok': false,
        'reason': '本地只读服务尚未就绪',
      }, isError: true);
    }
    if (!await contract.isMcpEnabled()) {
      return _toolResult(id, <String, dynamic>{
        'ok': false,
        'reason': 'MCP 已关闭，请在语栈「设置 → 智能体连接（MCP）」中重新开启',
      }, isError: true);
    }
    if (!toolDefinitions.containsKey(name)) {
      return _toolResult(id, <String, dynamic>{
        'ok': false,
        'reason': '不支持这个操作',
      }, isError: true);
    }

    final result = await contract.invoke(
      name,
      args,
      confirm: (action) async {
        final msg = '[yuzhan-mcp] 需界面人工确认，已按默认拒绝: $action\n';
        if (Platform.isWindows) {
          YzMcpWinStdio.writeStderr(msg);
        } else {
          stderr.writeln(msg.trimRight());
        }
        return false;
      },
    );
    return _toolResult(id, result, isError: result['ok'] != true);
  }

  Map<String, dynamic> _toolResult(
    Object? id,
    Map<String, dynamic> result, {
    required bool isError,
  }) {
    final body = <String, dynamic>{
      'content': [
        {'type': 'text', 'text': jsonEncode(result)},
      ],
    };
    if (isError) {
      body['isError'] = true;
    } else {
      body['structuredContent'] = result;
    }
    return _ok(id, body);
  }

  static Map<String, dynamic> _ok(Object? id, Map<String, dynamic> result) =>
      <String, dynamic>{
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      };

  static Map<String, dynamic> _error(Object? id, int code, String message) =>
      <String, dynamic>{
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };

  static String _encode(Map<String, dynamic> obj) => jsonEncode(obj);

  /// MCP 工具清单：与 YzAgentContract 逐项授权一一对应，全部只读。
  static Map<String, Map<String, dynamic>> get toolDefinitions =>
      <String, Map<String, dynamic>>{
        YzAgentContract.toolListProfiles: _tool(
          YzAgentContract.toolListProfiles,
          YzAgentContract.toolDescriptions[YzAgentContract.toolListProfiles]!,
          <String, dynamic>{},
        ),
        YzAgentContract.toolListSessions: _tool(
          YzAgentContract.toolListSessions,
          '查看会话名称与最近消息摘要（按最近更新排序）',
          <String, dynamic>{
            'limit': _intProp('返回条数，1~100，超过 100 需桌面端确认', 50, 1, 200),
            'offset': _intProp('从第几条开始', 0, 0, 100000),
            'query': _strProp('按会话名称或摘要筛选'),
            'all': _boolProp('是否读取全部会话'),
          },
        ),
        YzAgentContract.toolSearchMessages: _tool(
          YzAgentContract.toolSearchMessages,
          '按关键词查找聊天内容（单次最多 100 条）',
          <String, dynamic>{
            'query': _strProp('要查找的关键词'),
            'limit': _intProp('返回条数，1~100', 50, 1, 200),
            'offset': _intProp('从第几条开始', 0, 0, 100000),
            'sessionId': _strProp('限定在指定会话内查找'),
          },
          required: ['query'],
        ),
        YzAgentContract.toolGetContext: _tool(
          YzAgentContract.toolGetContext,
          '查看某条消息前后的聊天内容',
          <String, dynamic>{
            'sessionId': _strProp('会话标识'),
            'anchor': _strProp('消息标识或本地消息号'),
            'before': _intProp('往前几条', 10, 0, 50),
            'after': _intProp('往后几条', 10, 0, 50),
            'offset': _intProp('未指定 anchor 时的起始位置', 0, 0, 100000),
          },
          required: ['sessionId'],
        ),
        YzAgentContract.toolListMedia: _tool(
          YzAgentContract.toolListMedia,
          '查看已收好的图片与聊天中的文件、语音（默认只看本机副本）',
          <String, dynamic>{
            'kind': _strProp('类型：all / image / file / voice / video'),
            'limit': _intProp('返回条数，1~100', 50, 1, 200),
            'offset': _intProp('从第几条开始', 0, 0, 100000),
            'sessionId': _strProp('指定会话'),
            'scanSessions': _boolProp('是否跨会话扫描（需桌面端确认）'),
            'maxScanSessions': _intProp('最多扫描几个会话', 10, 1, 20),
          },
        ),
        YzAgentContract.toolGetOriginalFile: _tool(
          YzAgentContract.toolGetOriginalFile,
          '查看已收好文件在本机的位置（原件位置需桌面端确认）',
          <String, dynamic>{
            'id': _strProp('媒体条目标识'),
            'fileKey': _strProp('已收好文件的标识'),
            'sessionId': _strProp('会话标识'),
            'messageId': _strProp('消息标识'),
            'includeOriginalPath': _boolProp('是否请求原件只读位置（需确认）'),
          },
        ),
        YzAgentContract.toolExportBundle: _tool(
          YzAgentContract.toolExportBundle,
          '整理所选内容供确认（stdio 模式需人工确认，默认拒绝）',
          <String, dynamic>{
            'sessionIds': <String, dynamic>{
              'type': 'array',
              'items': <String, dynamic>{'type': 'string'},
              'description': '要整理的会话标识列表',
            },
            'limit': _intProp('每个会话最多几条', 50, 1, 200),
            'includeMedia': _boolProp('是否包含媒体清单', true),
          },
        ),
      };

  static Map<String, dynamic> _tool(
    String name,
    String description,
    Map<String, dynamic> properties, {
    List<String> required = const [],
  }) {
    final schema = <String, dynamic>{
      'type': 'object',
      'properties': properties,
    };
    if (required.isNotEmpty) schema['required'] = required;
    return {
      'name': name,
      'description': description,
      'inputSchema': schema,
    };
  }

  static Map<String, dynamic> _strProp(String desc) =>
      <String, dynamic>{'type': 'string', 'description': desc};

  static Map<String, dynamic> _boolProp(String desc, [bool def = false]) =>
      <String, dynamic>{'type': 'boolean', 'description': desc, 'default': def};

  static Map<String, dynamic> _intProp(
    String desc,
    int def,
    int min,
    int max,
  ) =>
      <String, dynamic>{
        'type': 'integer',
        'description': desc,
        'default': def,
        'minimum': min,
        'maximum': max,
      };
}
