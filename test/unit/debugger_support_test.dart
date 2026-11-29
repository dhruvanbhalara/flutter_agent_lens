import 'dart:async';
import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/src/constants/mcp_limits.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/mixins/debugger_support.dart';
import 'package:flutter_agent_lens/src/mixins/vm_connection_support.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart' as vm_service;

base class DebuggerMock extends MCPServer
    with ToolsSupport, VmConnectionSupport, DebuggerSupport {
  DebuggerMock(super.channel)
      : super.fromStreamChannel(
          implementation: Implementation(name: 'mock', version: '1.0'),
        );

  @override
  void registerConnectedTools() {}

  @override
  void unregisterConnectedTools() {}
}

class FakeVmServiceForDebugger extends vm_service.VmService {
  int? lastLimitRequested;

  FakeVmServiceForDebugger() : super(const Stream<dynamic>.empty(), (msg) {});

  @override
  Future<vm_service.Stack> getStack(
    String isolateId, {
    int? limit,
    String? idZoneId,
  }) async {
    lastLimitRequested = limit;
    final frameCount = limit ?? 100;
    return vm_service.Stack(
      frames: List.generate(
        frameCount,
        (i) => vm_service.Frame(
          index: i,
          function: vm_service.FuncRef(
            name: 'frameFunc$i',
            id: 'func_$i',
          ),
          location: vm_service.SourceLocation(
            script: vm_service.ScriptRef(
              uri: 'package:app/main.dart',
              id: 'script_1',
            ),
            line: i + 1,
            column: 1,
          ),
        ),
      ),
      messages: [],
    );
  }
}

void main() {
  late StreamChannelController<String> controller;
  late DebuggerMock mock;
  late FakeVmServiceForDebugger fakeVm;

  setUp(() {
    controller = StreamChannelController<String>();
    mock = DebuggerMock(controller.local);
    mock.registerDebuggerTools();
    fakeVm = FakeVmServiceForDebugger();
    mock.vmService = fakeVm;
    mock.isolateId = 'isolate_1';
  });

  group('DebuggerSupport get_call_stack limit tests', () {
    test('defaults limit to 20 frames when limit is unspecified', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: McpTool.getCallStack.name,
          arguments: const {},
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.lastLimitRequested, equals(McpLimits.defaultListLimit));
      expect(fakeVm.lastLimitRequested, equals(20));
    });

    test('clamps explicit limit to [1, 200]', () async {
      await mock.callTool(
        CallToolRequest(
          name: McpTool.getCallStack.name,
          arguments: const {'limit': 500},
        ),
      );
      expect(fakeVm.lastLimitRequested, equals(200));

      await mock.callTool(
        CallToolRequest(
          name: McpTool.getCallStack.name,
          arguments: const {'limit': 5},
        ),
      );
      expect(fakeVm.lastLimitRequested, equals(5));
    });

    test('full: true bypasses limit clamp', () async {
      await mock.callTool(
        CallToolRequest(
          name: McpTool.getCallStack.name,
          arguments: const {'full': true},
        ),
      );
      expect(fakeVm.lastLimitRequested, isNull);
    });
  });
}
