import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:echotrace/cli/mcp_stdio_server.dart';
import 'package:echotrace/yuzhan/services/agent_contract.dart';

void main() {
  group('语栈 MCP stdio 协议', () {
    test('无 --mcp 参数时继续正常启动', () async {
      expect(await YzMcpStdioServer().tryHandle(['--help']), isNull);
      expect(await YzMcpStdioServer().tryHandle([]), isNull);
    });

    test('initialize 协商版本并声明只读工具能力', () async {
      final server = YzMcpStdioServer();
      final raw = await server.handleLine(jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-06-18'},
      }));
      final resp = jsonDecode(raw!) as Map<String, dynamic>;
      expect(resp['jsonrpc'], '2.0');
      expect(resp['id'], 1);
      final result = resp['result'] as Map<String, dynamic>;
      expect(result['protocolVersion'], '2025-06-18');
      expect((result['serverInfo'] as Map)['name'], 'yuzhan-trace');
      expect((result['capabilities'] as Map).containsKey('tools'), isTrue);
      expect(result['instructions'], contains('只读'));
    });

    test('通知类消息不返回响应', () async {
      final server = YzMcpStdioServer();
      expect(
        await server.handleLine(jsonEncode({
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        })),
        isNull,
      );
    });

    test('tools/list 只暴露 7 个已实现的只读工具', () async {
      final server = YzMcpStdioServer();
      final resp = jsonDecode(
        (await server.handleLine(jsonEncode({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/list',
        })))!,
      ) as Map<String, dynamic>;
      final tools = (resp['result'] as Map)['tools'] as List;
      expect(tools.length, YzAgentContract.implementedTools.length);
      expect(
        tools.map((t) => (t as Map)['name']).toSet(),
        YzAgentContract.implementedTools.toSet(),
      );
      for (final t in tools) {
        final schema = (t as Map)['inputSchema'] as Map;
        expect(schema['type'], 'object');
        expect(schema['properties'], isA<Map>());
      }
      // 未建设工单接口绝不暴露
      expect(
        tools.map((t) => (t as Map)['name']),
        isNot(contains(YzAgentContract.toolGetTicketContext)),
      );
    });

    test('错误请求返回标准 JSON-RPC 错误码', () async {
      final server = YzMcpStdioServer();
      final parseErr = jsonDecode((await server.handleLine('{bad json'))!)
          as Map<String, dynamic>;
      expect((parseErr['error'] as Map)['code'], -32700);

      final methodErr = jsonDecode(
        (await server.handleLine(jsonEncode({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/execute',
        })))!,
      ) as Map<String, dynamic>;
      expect((methodErr['error'] as Map)['code'], -32601);
    });

    test('未启动服务时 tools/call 安全拒绝且不外泄', () async {
      final server = YzMcpStdioServer();
      final resp = jsonDecode(
        (await server.handleLine(jsonEncode({
          'jsonrpc': '2.0',
          'id': 4,
          'method': 'tools/call',
          'params': {'name': 'list_sessions', 'arguments': {}},
        })))!,
      ) as Map<String, dynamic>;
      final result = resp['result'] as Map<String, dynamic>;
      expect(result['isError'], isTrue);
      expect(result.containsKey('structuredContent'), isFalse);
      final content = (result['content'] as List).first as Map;
      expect(jsonDecode(content['text'] as String)['ok'], isFalse);
    });

    test('客户端配置片段正确转义 Windows 路径', () {
      final json = YzMcpStdioServer.clientConfigJson(r'C:\Users\DELL\语栈\echotrace.exe');
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      final entry = (decoded['mcpServers'] as Map)['yuzhan-trace'] as Map;
      expect(entry['command'], r'C:\Users\DELL\语栈\echotrace.exe');
      expect(entry['args'], ['--mcp']);
    });

    test('复制给智能体的接入说明含只读边界与可解析配置', () {
      const exe = r'D:\WorkBuddy\软件\002 语栈Trace\交付\语栈Trace-Windows-v1.2.0-shadcn\echotrace.exe';
      final text = YzMcpStdioServer.clientSetupText(exe);
      expect(text, contains('只读 MCP 接入信息'));
      expect(text, contains('设置 → 智能体连接（MCP）'));
      expect(text, contains('不改动原件'));
      expect(text, contains('tools/list'));
      final start = text.indexOf('{');
      final end = text.lastIndexOf('}');
      expect(start, greaterThan(0));
      final decoded = jsonDecode(text.substring(start, end + 1)) as Map<String, dynamic>;
      final entry = (decoded['mcpServers'] as Map)['yuzhan-trace'] as Map;
      expect(entry['command'], exe);
      expect(entry['args'], ['--mcp']);
    });
  });
}
