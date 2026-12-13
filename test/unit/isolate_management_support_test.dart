import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/mixins/isolate_management_support.dart';
import 'package:flutter_agent_lens/src/mixins/vm_connection_support.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart' as vm_service;

base class IsolateManagementMockServer extends MCPServer
    with ToolsSupport, VmConnectionSupport, IsolateManagementSupport {
  IsolateManagementMockServer(super.channel)
      : super.fromStreamChannel(
          implementation: Implementation(name: 'mock', version: '1.0'),
        );

  @override
  void registerConnectedTools() {}

  @override
  void unregisterConnectedTools() {}
}

class FakeVmServiceForIsolates extends vm_service.VmService {
  FakeVmServiceForIsolates() : super(const Stream<dynamic>.empty(), (msg) {});

  List<vm_service.IsolateRef> mockIsolates = [
    vm_service.IsolateRef(
      id: 'isolates/main',
      name: 'main',
      number: '1',
      isSystemIsolate: false,
    ),
    vm_service.IsolateRef(
      id: 'isolates/worker-1',
      name: 'worker',
      number: '2',
      isSystemIsolate: false,
    ),
  ];

  final Map<String, vm_service.Isolate> mockIsolateDetails = {};
  final List<String> pausedIsolateIds = [];
  final List<String> resumedIsolateIds = [];
  String? lastGetIsolateId;
  int getVmCallCount = 0;

  Exception? getVmError;
  Exception? pauseError;
  Exception? resumeError;
  Exception? getIsolateError;

  @override
  Future<vm_service.Success> streamListen(String streamId) async {
    return vm_service.Success();
  }

  @override
  Future<vm_service.VM> getVM() async {
    getVmCallCount++;
    if (getVmError != null) throw getVmError!;
    return vm_service.VM(
      name: 'vm',
      isolates: mockIsolates,
      systemIsolates: [],
    );
  }

  @override
  Future<vm_service.Success> pause(String isolateId) async {
    if (pauseError != null) throw pauseError!;
    pausedIsolateIds.add(isolateId);
    return vm_service.Success();
  }

  @override
  Future<vm_service.Success> resume(
    String isolateId, {
    String? step,
    int? frameIndex,
  }) async {
    if (resumeError != null) throw resumeError!;
    resumedIsolateIds.add(isolateId);
    return vm_service.Success();
  }

  @override
  Future<vm_service.Isolate> getIsolate(String isolateId) async {
    lastGetIsolateId = isolateId;
    if (getIsolateError != null) throw getIsolateError!;
    final detail = mockIsolateDetails[isolateId];
    if (detail != null) return detail;
    return vm_service.Isolate(
      id: isolateId,
      name: isolateId == 'isolates/worker-1' ? 'worker' : 'main',
      number: isolateId == 'isolates/worker-1' ? '2' : '1',
      isSystemIsolate: false,
      runnable: true,
      pauseEvent: vm_service.Event(
        kind: vm_service.EventKind.kResume,
        timestamp: 0,
      ),
      rootLib: vm_service.LibraryRef(
        id: 'libraries/0',
        uri: 'package:my_app/main.dart',
      ),
      libraries: [
        vm_service.LibraryRef(
          id: 'libraries/0',
          uri: 'package:my_app/main.dart',
        ),
        vm_service.LibraryRef(
          id: 'libraries/1',
          uri: 'package:my_app/worker.dart',
        ),
      ],
      extensionRPCs: [
        'ext.flutter.inspector.getRootWidgetTree',
        'ext.my_app.customRpc',
      ],
    );
  }
}

void main() {
  late StreamChannelController<String> controller;
  late IsolateManagementMockServer server;
  late FakeVmServiceForIsolates fakeVm;

  setUp(() {
    controller = StreamChannelController<String>();
    server = IsolateManagementMockServer(controller.local);
    server.registerIsolateTools();
    fakeVm = FakeVmServiceForIsolates();
    server.vmService = fakeVm;
    server.isolateId = 'isolates/main';
  });

  tearDown(() async {
    await server.cleanupStreams();
  });

  group('IsolateManagementSupport list', () {
    test('queries getVM(), flags active isolate, and returns list in markdown',
        () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.getVmCallCount, equals(1));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('isolates/main'));
      expect(text, contains('isolates/worker-1'));
      expect(text, contains('active'));

      final isolates = result.structuredContent!['isolates']! as List<dynamic>;
      expect(isolates.length, equals(2));
      final mainEntry = isolates.firstWhere(
        (e) => (e as Map<String, dynamic>)['id'] == 'isolates/main',
      ) as Map<String, dynamic>;
      final workerEntry = isolates.firstWhere(
        (e) => (e as Map<String, dynamic>)['id'] == 'isolates/worker-1',
      ) as Map<String, dynamic>;
      expect(mainEntry['is_active'], isTrue);
      expect(workerEntry['is_active'], isFalse);
    });

    test('returns JSON format when responseFormat is json', () async {
      server.responseFormat = 'json';
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('```json'));
      final jsonStr =
          text.replaceAll('```json', '').replaceAll('```', '').trim();
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(decoded['active_isolate_id'], equals('isolates/main'));
      expect((decoded['isolates'] as List<dynamic>).length, equals(2));
    });

    test('returns isError: true when getVM() throws RPCError', () async {
      fakeVm.getVmError = vm_service.RPCError('getVM', 100, 'VM unavailable');
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('VM unavailable'));
    });
  });

  group('IsolateManagementSupport select', () {
    test('selects existing isolate and updates active isolate', () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'select',
            'isolate_id': 'isolates/worker-1',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(server.activeIsolateId, equals('isolates/worker-1'));
      expect(server.isolateId, equals('isolates/worker-1'));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('isolates/worker-1'));
    });

    test(
        'returns isError: true for nonexistent isolate without changing active',
        () async {
      server.setActiveIsolate('isolates/main');

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'select',
            'isolate_id': 'isolates/nonexistent',
          },
        ),
      );

      expect(result.isError, isTrue);
      expect(server.activeIsolateId, equals('isolates/main'));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('isolates/nonexistent'));
    });

    test('returns isError: true when isolate_id is missing', () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'select'},
        ),
      );

      expect(result.isError, isTrue);
    });
  });

  group('IsolateManagementSupport pause', () {
    test('calls vmService.pause with active isolate when isolate_id omitted',
        () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'pause'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.pausedIsolateIds, equals(['isolates/main']));
    });

    test('calls vmService.pause with explicit isolate_id', () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'pause',
            'isolate_id': 'isolates/worker-1',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.pausedIsolateIds, equals(['isolates/worker-1']));
    });

    test('handles RPCError gracefully', () async {
      fakeVm.pauseError = vm_service.RPCError('pause', 101, 'Already paused');
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'pause'},
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Already paused'));
    });
  });

  group('IsolateManagementSupport resume', () {
    test('calls vmService.resume with active isolate when isolate_id omitted',
        () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'resume'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.resumedIsolateIds, equals(['isolates/main']));
    });

    test('calls vmService.resume with explicit isolate_id', () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'resume',
            'isolate_id': 'isolates/worker-1',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.resumedIsolateIds, equals(['isolates/worker-1']));
    });

    test('handles RPCError gracefully', () async {
      fakeVm.resumeError = vm_service.RPCError('resume', 102, 'Not paused');
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'resume'},
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Not paused'));
    });
  });

  group('IsolateManagementSupport get_info', () {
    test('returns libraries, extensionRPCs, and rootLib in markdown format',
        () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'get_info',
            'isolate_id': 'isolates/worker-1',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.lastGetIsolateId, equals('isolates/worker-1'));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('package:my_app/main.dart'));
      expect(text, contains('package:my_app/worker.dart'));
      expect(text, contains('ext.my_app.customRpc'));
    });

    test('returns libraries, extensionRPCs, and rootLib in json format',
        () async {
      server.responseFormat = 'json';
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'get_info'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.lastGetIsolateId, equals('isolates/main'));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('```json'));
      final jsonStr =
          text.replaceAll('```json', '').replaceAll('```', '').trim();
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(decoded['root_lib'], equals('package:my_app/main.dart'));
      expect(
        decoded['libraries'],
        containsAll([
          'package:my_app/main.dart',
          'package:my_app/worker.dart',
        ]),
      );
      expect(
        decoded['extension_rpcs'],
        contains('ext.my_app.customRpc'),
      );
    });

    test('handles SentinelException gracefully', () async {
      fakeVm.getIsolateError = vm_service.SentinelException.parse(
        'getIsolate',
        vm_service.Sentinel(
          kind: vm_service.SentinelKind.kCollected,
          valueAsString: '<collected>',
        ).toJson(),
      );

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'get_info'},
        ),
      );

      expect(result.isError, isTrue);
    });

    test('handles RPCError gracefully', () async {
      fakeVm.getIsolateError =
          vm_service.RPCError('getIsolate', 105, 'Isolate not found');

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'get_info'},
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Isolate not found'));
    });
  });

  group('IsolateManagementSupport validation', () {
    test('returns isError: true for unknown action', () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'invalid_action'},
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('invalid_action'));
    });

    test('empty isolate_id returns validation error in pause, resume, get_info',
        () async {
      for (final action in ['pause', 'resume', 'get_info']) {
        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.isolate.name,
            arguments: {'action': action, 'isolate_id': ''},
          ),
        );

        expect(result.isError, isTrue, reason: 'action=$action');
        final text = (result.content.first as TextContent).text;
        expect(
          text,
          contains('Parameter isolate_id must not be empty.'),
          reason: 'action=$action',
        );
      }
    });
  });
}
