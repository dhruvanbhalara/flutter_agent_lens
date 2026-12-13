import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/src/mixins/debug_flag_support.dart';
import 'package:flutter_agent_lens/src/mixins/vm_connection_support.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart' as vm_service;

base class DebugFlagMock extends MCPServer
    with ToolsSupport, VmConnectionSupport, DebugFlagSupport {
  DebugFlagMock(super.channel)
    : super.fromStreamChannel(
        implementation: Implementation(name: 'mock', version: '1.0'),
      );

  @override
  void registerConnectedTools() {}

  @override
  void unregisterConnectedTools() {}
}

class FakeVmServiceForDebugFlags extends vm_service.VmService {
  String? lastExtensionCalled;
  Map<String, dynamic>? lastArgs;
  List<String> mockExtensionRPCs = [
    'ext.flutter.inspector.show',
    'ext.flutter.debugPaint',
  ];
  bool throwRpcError = false;

  FakeVmServiceForDebugFlags() : super(const Stream<dynamic>.empty(), (msg) {});

  @override
  Future<vm_service.Isolate> getIsolate(
    String isolateId, {
    int? isolateGroupIndex,
  }) async {
    return vm_service.Isolate(
      id: isolateId,
      name: 'main',
      extensionRPCs: mockExtensionRPCs,
    );
  }

  @override
  Future<vm_service.Response> callServiceExtension(
    String method, {
    String? isolateId,
    Map<String, dynamic>? args,
  }) async {
    if (throwRpcError) {
      throw vm_service.RPCError(
        'callServiceExtension',
        103,
        'Service extension not found',
      );
    }
    lastExtensionCalled = method;
    lastArgs = args;
    return vm_service.Response.parse({'result': 'success'})!;
  }
}

void main() {
  late StreamChannelController<String> controller;
  late DebugFlagMock mock;
  late FakeVmServiceForDebugFlags fakeVm;

  setUp(() {
    controller = StreamChannelController<String>();
    mock = DebugFlagMock(controller.local);
    mock.registerDebugFlagTools();
    fakeVm = FakeVmServiceForDebugFlags();
    mock.vmService = fakeVm;
    mock.isolateId = 'isolate_1';
  });

  group('DebugFlagSupport Unit Tests', () {
    test('toggle debugPaintSizeEnabled successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'debugPaintSizeEnabled',
            'value': 'true',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.lastExtensionCalled, equals('ext.flutter.debugPaint'));
      expect(fakeVm.lastArgs?['enabled'], equals('true'));
    });

    test('toggle debugPaintBaselinesEnabled successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'debugPaintBaselinesEnabled',
            'value': 'false',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(
        fakeVm.lastExtensionCalled,
        equals('ext.flutter.debugPaintBaselinesEnabled'),
      );
      expect(fakeVm.lastArgs?['enabled'], equals('false'));
    });

    test('toggle repaintRainbow successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'repaintRainbow',
            'value': 'true',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.lastExtensionCalled, equals('ext.flutter.repaintRainbow'));
      expect(fakeVm.lastArgs?['enabled'], equals('true'));
    });

    test('toggle invertOversizedImages successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'invertOversizedImages',
            'value': 'true',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(
        fakeVm.lastExtensionCalled,
        equals('ext.flutter.invertOversizedImages'),
      );
      expect(fakeVm.lastArgs?['enabled'], equals('true'));
    });

    test('toggle timeDilation with double value successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'timeDilation',
            'value': '5.0',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.lastExtensionCalled, equals('ext.flutter.timeDilation'));
      expect(fakeVm.lastArgs?['timeDilation'], equals('5.0'));
    });

    test(
      'toggle action with unsupported flag name returns validation error',
      () async {
        final result = await mock.callTool(
          CallToolRequest(
            name: 'debug_flag',
            arguments: const {
              'action': 'toggle',
              'flag_name': 'unsupported_flag',
              'value': 'true',
            },
          ),
        );

        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Unsupported debug flag'));
      },
    );

    test(
      'toggle_package_widgets when workspaceRoot is not configured returns error',
      () async {
        mock.workspaceRoot = null;
        final result = await mock.callTool(
          CallToolRequest(
            name: 'debug_flag',
            arguments: const {
              'action': 'toggle_package_widgets',
              'enabled': true,
            },
          ),
        );

        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Workspace root is not configured'));
      },
    );

    test('unknown debug flag action returns error', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {'action': 'unknown_flag_action'},
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Unknown debug flag action'));
    });

    test(
      'list_extensions returns registered service extensions from mockExtensionRPCs',
      () async {
        final result = await mock.callTool(
          CallToolRequest(
            name: 'debug_flag',
            arguments: const {'action': 'list_extensions'},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Registered Service Extensions (2)'));
        expect(text, contains('- `ext.flutter.debugPaint`'));
        expect(text, contains('- `ext.flutter.inspector.show`'));
      },
    );

    test('list_extensions returns json format when requested', () async {
      mock.responseFormat = 'json';
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {'action': 'list_extensions'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      final data = jsonDecode(text) as Map<String, dynamic>;
      expect(data['count'], equals(2));
      expect(
        data['extensions'],
        equals(['ext.flutter.debugPaint', 'ext.flutter.inspector.show']),
      );
    });

    test('list_extensions handles empty extensions list gracefully', () async {
      fakeVm.mockExtensionRPCs = [];
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {'action': 'list_extensions'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Registered Service Extensions (0)'));
      expect(text, contains('No registered service extensions found.'));
    });

    test('toggle profilePlatformChannels successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'profilePlatformChannels',
            'value': 'true',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(
        fakeVm.lastExtensionCalled,
        equals('ext.flutter.profilePlatformChannels'),
      );
      expect(fakeVm.lastArgs?['enabled'], equals('true'));
    });

    test('toggle profileWidgetBuilds successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'profileWidgetBuilds',
            'value': 'true',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(
        fakeVm.lastExtensionCalled,
        equals('ext.flutter.profileWidgetBuilds'),
      );
      expect(fakeVm.lastArgs?['enabled'], equals('true'));
    });

    test('toggle profileUserWidgetBuilds successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'profileUserWidgetBuilds',
            'value': 'false',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(
        fakeVm.lastExtensionCalled,
        equals('ext.flutter.profileUserWidgetBuilds'),
      );
      expect(fakeVm.lastArgs?['enabled'], equals('false'));
    });

    test('toggle profileRenderObjectPaints successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'profileRenderObjectPaints',
            'value': 'true',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(
        fakeVm.lastExtensionCalled,
        equals('ext.flutter.profileRenderObjectPaints'),
      );
      expect(fakeVm.lastArgs?['enabled'], equals('true'));
    });

    test('toggle profileRenderObjectLayouts successfully', () async {
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'toggle',
            'flag_name': 'profileRenderObjectLayouts',
            'value': 'true',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(
        fakeVm.lastExtensionCalled,
        equals('ext.flutter.profileRenderObjectLayouts'),
      );
      expect(fakeVm.lastArgs?['enabled'], equals('true'));
    });

    test(
      'list_extensions returns not connected when vmService is null',
      () async {
        mock.vmService = null;
        final result = await mock.callTool(
          CallToolRequest(
            name: 'debug_flag',
            arguments: const {'action': 'list_extensions'},
          ),
        );

        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Not connected to a running application'));
      },
    );

    test(
      'call_extension passes extension_name and params to vmService and returns response',
      () async {
        final result = await mock.callTool(
          CallToolRequest(
            name: 'debug_flag',
            arguments: const {
              'action': 'call_extension',
              'extension_name': 'ext.flutter.debugPaint',
              'params': {'enabled': 'true'},
            },
          ),
        );

        expect(result.isError, isNot(isTrue));
        expect(fakeVm.lastExtensionCalled, equals('ext.flutter.debugPaint'));
        expect(fakeVm.lastArgs?['enabled'], equals('true'));
        final text = (result.content.first as TextContent).text;
        expect(
          text,
          contains('Service Extension Result: `ext.flutter.debugPaint`'),
        );
        expect(text, contains('"result": "success"'));
      },
    );

    test('call_extension returns json format when requested', () async {
      mock.responseFormat = 'json';
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'call_extension',
            'extension_name': 'ext.flutter.debugPaint',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      expect(fakeVm.lastExtensionCalled, equals('ext.flutter.debugPaint'));
      final text = (result.content.first as TextContent).text;
      final data = jsonDecode(text) as Map<String, dynamic>;
      expect(data['result'], equals('success'));
    });

    test(
      'call_extension returns an error if extension_name is missing',
      () async {
        final result = await mock.callTool(
          CallToolRequest(
            name: 'debug_flag',
            arguments: const {'action': 'call_extension'},
          ),
        );

        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(text, contains('extension_name'));
      },
    );

    test(
      'call_extension returns not connected when vmService is null',
      () async {
        mock.vmService = null;
        final result = await mock.callTool(
          CallToolRequest(
            name: 'debug_flag',
            arguments: const {
              'action': 'call_extension',
              'extension_name': 'ext.flutter.debugPaint',
            },
          ),
        );

        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Not connected to a running application'));
      },
    );

    test('call_extension handles RPCError gracefully', () async {
      fakeVm.throwRpcError = true;
      final result = await mock.callTool(
        CallToolRequest(
          name: 'debug_flag',
          arguments: const {
            'action': 'call_extension',
            'extension_name': 'ext.flutter.nonExistent',
          },
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('RPCError invoking ext.flutter.nonExistent'));
    });
  });
}
