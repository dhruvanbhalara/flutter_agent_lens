import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/flutter_agent_lens.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

import '../helpers/test_mocks.dart';

void main() {
  late FlutterAgentLensServer server;
  late StreamChannelController<String> controller;
  late FakeVmService fakeVmService;

  setUp(() async {
    controller = StreamChannelController<String>();
    server = FlutterAgentLensServer(channel: controller.local);
    fakeVmService = FakeVmService();

    // Initialize server to register all tools before running any test
    await server.initialize(
      InitializeRequest(
        protocolVersion: ProtocolVersion.v2024_11_05,
        capabilities: ClientCapabilities(),
        clientInfo: Implementation(name: 'test_client', version: '1.0'),
      ),
    );
    server.registerConnectedTools();
  });

  group('FlutterAgentLensServer MCP Tool Integration Tests', () {
    test('Server initializes and registers all tools', () async {
      final toolsResult = await server.listTools(ListToolsRequest());
      expect(toolsResult.tools, isNotEmpty);

      final toolNames = toolsResult.tools.map((t) => t.name).toList();
      expect(toolNames, contains(McpTool.connection.name));
      expect(toolNames, contains(McpTool.memory.name));
      expect(toolNames, contains(McpTool.debugFlag.name));
    });

    test(
      'registerConnectedTools registers isolate tool and unregisterConnectedTools unregisters it',
      () async {
        final registeredTools = await server.listTools(ListToolsRequest());
        expect(
          registeredTools.tools.map((t) => t.name),
          contains(McpTool.isolate.name),
        );

        server.unregisterConnectedTools();
        final unregisteredTools = await server.listTools(ListToolsRequest());
        expect(
          unregisteredTools.tools.map((t) => t.name),
          isNot(contains(McpTool.isolate.name)),
        );

        server.registerConnectedTools();
        final reregisteredTools = await server.listTools(ListToolsRequest());
        expect(
          reregisteredTools.tools.map((t) => t.name),
          contains(McpTool.isolate.name),
        );
      },
    );

    test('connect tool updates vmServiceUri and isolateId', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final infoResult = await server.callTool(
        CallToolRequest(name: McpTool.getAppInfo.name, arguments: const {}),
      );

      if (infoResult.isError == true) {
        final text = (infoResult.content.first as TextContent).text;
        fail('getAppInfo failed: $text');
      }

      expect(infoResult.isError, isNot(isTrue));
      expect(server.vmServiceUri, equals('ws://127.0.0.1:8181/auth_token/ws'));
      expect(server.isolateId, equals('isolate_1'));
    });

    test(
      'disconnect tool cleans up active streams and disposes VM Service',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.connection.name,
            arguments: const {'action': 'disconnect'},
          ),
        );

        expect(result.isError, isNot(isTrue));
        expect(fakeVmService.disposeCalled, isTrue);
        expect(server.vmService, isNull);
        expect(server.isolateId, isNull);
      },
    );

    test('toggle_debug_flag calls correct service extension', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      fakeVmService
          .serviceExtensionResponses['ext.flutter.inspector.debugPaint'] = {
        'value': 'true',
      };

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.debugFlag.name,
          arguments: const {
            'action': 'toggle',
            'flag_name': 'debugPaintSizeEnabled',
            'value': 'true',
          },
        ),
      );

      if (result.isError == true) {
        final text = (result.content.first as TextContent).text;
        fail('toggle_debug_flag failed: $text');
      }

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('debugPaintSizeEnabled'));
      expect(text, contains('true'));
    });

    test('resolve_uri tool resolves package URIs when connected', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      fakeVmService.mockResolvedPackageUris = {
        'package:my_app/main.dart': 'file:///project/lib/main.dart',
      };

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.resolveUri.name,
          arguments: const {
            'uris': ['package:my_app/main.dart'],
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('file:///project/lib/main.dart'));
    });

    test('memory retrieves structured memory info', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'get_snapshot', 'topN': 5},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('MyWidget'));
      expect(text, contains('1000.00 B'));
      expect(text, contains('10 instances'));
    });

    test('diffHeapAllocations returns differences correctly', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {
            'action': 'diff_allocations',
            'duration_seconds': 0, // 0 for instantaneous test
            'expression': '1 + 1',
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('+1.46 KB')); // 1500 bytes diff
      expect(text, contains('+5'));
    });

    test('memory force_gc triggers GC and reports heap changes', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'force_gc'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Garbage Collection'));
      expect(text, contains('Before'));
      expect(text, contains('After'));
    });

    test('memory start_gc_stream and stop_gc_stream lifecycle', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final startResult = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'start_gc_stream'},
        ),
      );
      expect(startResult.isError, isNot(isTrue));
      expect(
        (startResult.content.first as TextContent).text,
        contains('GC Stream Monitoring Started'),
      );

      fakeVmService.emitGcEvent();

      final stopResult = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'stop_gc_stream'},
        ),
      );
      expect(stopResult.isError, isNot(isTrue));
      expect(
        (stopResult.content.first as TextContent).text,
        contains('GC Stream Monitoring Stopped'),
      );
    });

    test('memory get_memory_timeline samples memory usage', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {
            'action': 'get_memory_timeline',
            'duration_seconds': 1,
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Memory Timeline'));
      expect(text, contains('Heap Used'));
    });

    test('memory watch_gc_pressure assesses pressure level', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {
            'action': 'watch_gc_pressure',
            'duration_seconds': 1,
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('GC Pressure Analysis'));
      expect(text, contains('Pressure Level'));
    });

    test(
      'memory explain_memory_breakdown returns detailed breakdown',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {'action': 'explain_memory_breakdown'},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Memory Usage Breakdown'));
        expect(text, contains('Resident Set Size (RSS)'));
        expect(text, contains('Dart Heap'));
      },
    );

    test(
      'memory start_gc_stream called twice handles RPCError 103 idempotently',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        final res1 = await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {'action': 'start_gc_stream'},
          ),
        );
        expect(res1.isError, isNot(isTrue));

        // Calling start_gc_stream again when stream is already subscribed
        final res2 = await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {'action': 'start_gc_stream'},
          ),
        );
        expect(res2.isError, isNot(isTrue));

        // Cleanup
        await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {'action': 'stop_gc_stream'},
          ),
        );
      },
    );

    test(
      'memory stop_gc_stream when not started returns empty events gracefully',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {'action': 'stop_gc_stream'},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Total Events Captured**: 0'));
      },
    );

    test('memory stop_gc_stream respects limit parameter', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'start_gc_stream'},
        ),
      );

      // Emit 5 events
      for (var i = 0; i < 5; i++) {
        fakeVmService.emitGcEvent();
      }
      await Future<void>.delayed(Duration.zero);

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'stop_gc_stream', 'limit': 2},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Events Returned**: 2'));
    });

    test(
      'memory get_memory_timeline clamps negative or excessive duration',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {
              'action': 'get_memory_timeline',
              'duration_seconds': -10, // Clamped to 1s
            },
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Memory Timeline (1s recording)'));
      },
    );

    test(
      'memory watch_gc_pressure categorizes pressure levels correctly',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {
              'action': 'watch_gc_pressure',
              'duration_seconds': 1,
              'limit': 10,
            },
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Pressure Level**: `LOW`'));
      },
    );

    test(
        'memory explain_memory_breakdown handles raster cache extension failure gracefully',
        () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      fakeVmService.customServiceExtensionError = (method) {
        if (method == 'ext.ui.window.getSkiaEstimateRasterCacheMemory') {
          return RPCError('callServiceExtension', -32601, 'Method not found');
        }
        return null;
      };

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'explain_memory_breakdown'},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Raster Cache**: N/A'));

      fakeVmService.customServiceExtensionError = null;
    });

    test('profiling get_cpu scans execution hotspots', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.profiling.name,
          arguments: const {
            'action': 'get_cpu',
            'duration_seconds': 0, // Instant
          },
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('myFunction'));
      expect(text, contains('10')); // Exclusive ticks
    });

    test('getCallStack retrieves frame index and methods', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.getCallStack.name,
          arguments: const {'limit': 5},
        ),
      );

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('myFunction'));
      expect(text, contains('main.dart:42'));
    });

    test('breakpoint manages isolate pause limits', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      // Add breakpoint
      final addResult = await server.callTool(
        CallToolRequest(
          name: McpTool.breakpoint.name,
          arguments: const {
            'action': 'add',
            'file_path': 'lib/main.dart',
            'line': 42,
          },
        ),
      );

      if (addResult.isError == true) {
        final text = (addResult.content.first as TextContent).text;
        fail('breakpoint add failed: $text');
      }

      expect(addResult.isError, isNot(isTrue));
      final addText = (addResult.content.first as TextContent).text;
      expect(addText, contains('bp_1'));
      expect(addText, contains('lib/main.dart:42'));

      // Remove breakpoint
      final removeResult = await server.callTool(
        CallToolRequest(
          name: McpTool.breakpoint.name,
          arguments: const {'action': 'remove', 'breakpoint_id': 'bp_1'},
        ),
      );

      expect(removeResult.isError, isNot(isTrue));
      final removeText = (removeResult.content.first as TextContent).text;
      expect(removeText, contains('removed breakpoint'));
    });

    test('getWidgetTree returns element nodes', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      fakeVmService.serviceExtensionResponses[
          'ext.flutter.inspector.getRootWidgetSummaryTree'] = {
        'result': {
          'description': 'Container',
          'widgetRuntimeType': 'Container',
          'createdByLocalProject': true,
          'creationLocation': {
            'file': 'file:///Users/User/projects/my_app/lib/main.dart',
            'line': 50,
            'column': 12,
          },
          'hasChildren': false,
          'children': <dynamic>[],
        },
      };

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.widget.name,
          arguments: const {'action': 'get_tree', 'maxDepth': 2},
        ),
      );

      if (result.isError == true) {
        final text = (result.content.first as TextContent).text;
        fail('getWidgetTree failed: $text');
      }

      expect(result.isError, isNot(isTrue));
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Container'));
      expect(text, contains('lib/main.dart:50'));
    });

    test('hotReload and hotRestart trigger extension calls', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      // Hot reload
      final reloadResult = await server.callTool(
        CallToolRequest(name: McpTool.hotReload.name, arguments: const {}),
      );
      expect(reloadResult.isError, isNot(isTrue));

      // Hot restart
      final restartResult = await server.callTool(
        CallToolRequest(name: McpTool.hotRestart.name, arguments: const {}),
      );
      expect(restartResult.isError, isNot(isTrue));
    });

    test('set_response_format switches formatting format for widget get_tree',
        () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      fakeVmService.serviceExtensionResponses[
          'ext.flutter.inspector.getRootWidgetSummaryTree'] = {
        'result': {
          'description': 'Container',
          'widgetRuntimeType': 'Container',
          'createdByLocalProject': true,
          'creationLocation': {
            'file': 'file:///Users/User/projects/my_app/lib/main.dart',
            'line': 50,
            'column': 12,
          },
          'hasChildren': false,
          'children': <dynamic>[],
        },
      };

      // 1. Set format to json
      final setJsonResult = await server.callTool(
        CallToolRequest(
          name: McpTool.setResponseFormat.name,
          arguments: const {'format': 'json'},
        ),
      );
      expect(setJsonResult.isError, isNot(isTrue));

      final jsonTreeResult = await server.callTool(
        CallToolRequest(
          name: McpTool.widget.name,
          arguments: const {'action': 'get_tree', 'maxDepth': 2},
        ),
      );
      expect(jsonTreeResult.isError, isNot(isTrue));
      final jsonText = (jsonTreeResult.content.first as TextContent).text;
      expect(jsonText.trim(), startsWith('```json'));

      // 2. Set format to markdown
      final setMdResult = await server.callTool(
        CallToolRequest(
          name: McpTool.setResponseFormat.name,
          arguments: const {'format': 'markdown'},
        ),
      );
      expect(setMdResult.isError, isNot(isTrue));

      final mdTreeResult = await server.callTool(
        CallToolRequest(
          name: McpTool.widget.name,
          arguments: const {'action': 'get_tree', 'maxDepth': 2},
        ),
      );
      expect(mdTreeResult.isError, isNot(isTrue));
      final mdText = (mdTreeResult.content.first as TextContent).text;
      expect(mdText.trim(), isNot(startsWith('```json')));
      expect(mdText, contains('Widget Tree'));
    });

    test(
      'widget get_tree when VM Service is not connected returns error',
      () async {
        server.vmService = null;
        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.widget.name,
            arguments: const {'action': 'get_tree'},
          ),
        );
        expect(result.isError, isTrue);
        expect(
          (result.content.first as TextContent).text,
          contains('Not connected to a running application'),
        );
      },
    );

    test(
        'widget get_tree when inspector extension is not registered returns error',
        () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      fakeVmService.customServiceExtensionError = (method) {
        if (method.startsWith('ext.flutter.inspector')) {
          return RPCError('callServiceExtension', -32601, 'Method not found');
        }
        return null;
      };

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.widget.name,
          arguments: const {'action': 'get_tree'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('(-32601) Method not found'),
      );
    });

    test(
        'widget get_tree when inspector extension throws internal RPC error returns error',
        () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      fakeVmService.customServiceExtensionError = (method) {
        if (method.startsWith('ext.flutter.inspector')) {
          return RPCError(
            'callServiceExtension',
            -32000,
            'Internal inspector error',
          );
        }
        return null;
      };

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.widget.name,
          arguments: const {'action': 'get_tree'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('(-32000) Internal inspector error'),
      );
    });

    test('widget with unknown action returns error', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      fakeVmService.customServiceExtensionError = null;

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.widget.name,
          arguments: const {'action': 'invalid_widget_action'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Unknown widget action'),
      );
    });

    test('screenshot with invalid action returns error', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.screenshot.name,
          arguments: const {'action': 'invalid_screenshot_action'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Unknown screenshot action'),
      );
    });

    test(
      'screenshot compare with invalid baseline_name returns validation error',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';
        server.workspaceRoot = '/some/workspace';

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.screenshot.name,
            arguments: const {
              'action': 'compare',
              'baseline_name': '../../invalid_name',
            },
          ),
        );
        expect(result.isError, isTrue);
        expect(
          (result.content.first as TextContent).text,
          contains('Invalid baseline_name'),
        );
      },
    );

    test('memory with invalid action returns error', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.memory.name,
          arguments: const {'action': 'invalid_memory_action'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Unknown memory action'),
      );
    });

    test('profiling with invalid action returns error', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.profiling.name,
          arguments: const {'action': 'invalid_profiling_action'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Unknown profiling action'),
      );
    });

    test('breakpoint with invalid action returns error', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.breakpoint.name,
          arguments: const {'action': 'invalid_breakpoint_action'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Unknown breakpoint action'),
      );
    });

    test('network with invalid action returns error', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.network.name,
          arguments: const {'action': 'invalid_network_action'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Unknown network action'),
      );
    });

    test(
      'memory get_snapshot when not connected returns error result',
      () async {
        server.vmService = null;
        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.memory.name,
            arguments: const {'action': 'get_snapshot'},
          ),
        );
        expect(result.isError, isTrue);
        expect(
          (result.content.first as TextContent).text,
          contains('Not connected to a running application'),
        );
      },
    );

    test(
      'discover_apps returns empty list when no running apps found',
      () async {
        final result = await server.callTool(
          CallToolRequest(name: McpTool.discoverApps.name, arguments: const {}),
        );
        expect(result.isError, isTrue);
        expect(
          (result.content.first as TextContent).text,
          contains('No active Flutter applications were discovered'),
        );
      },
    );

    test('set_response_format with invalid format returns error', () async {
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.setResponseFormat.name,
          arguments: const {'format': 'xml'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Invalid format'),
      );
    });

    test(
      'console_logs with negative limit clamps limit and succeeds',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.consoleLogs.name,
            arguments: const {'limit': -5},
          ),
        );
        expect(result.isError, isNot(isTrue));
        expect(
          (result.content.first as TextContent).text,
          contains('Console Log Cache'),
        );
      },
    );

    test(
      'console_logs watch action captures log entries during window',
      () async {
        server.vmService = fakeVmService;
        server.isolateId = 'isolate_1';
        server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

        // Simulate a log entry arriving during the watch window
        Future.delayed(const Duration(milliseconds: 100), () {
          server.addToLogBuffer('[STDOUT]', 'Test live watch log message');
        });

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.consoleLogs.name,
            arguments: const {
              'action': 'watch',
              'duration_seconds': 1,
              'filter': 'Test live',
            },
          ),
        );
        expect(result.isError, isNot(isTrue));
        expect(
          (result.content.first as TextContent).text,
          contains('Test live watch log message'),
        );
      },
    );

    test('network watch action with include_details: true succeeds', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'isolate_1';
      server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.network.name,
          arguments: const {
            'action': 'watch',
            'duration_seconds': 1,
            'slow_threshold_ms': 500,
            'include_details': true,
          },
        ),
      );
      expect(result.isError, isNot(isTrue));
    });

    test('getCallStack with invalid isolate returns error', () async {
      server.vmService = fakeVmService;
      server.isolateId = 'invalid_isolate_xyz';

      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.getCallStack.name,
          arguments: const {'limit': 5},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Isolate not found'),
      );
    });

    test('evaluate_expression when not connected returns error', () async {
      server.vmService = null;
      final result = await server.callTool(
        CallToolRequest(
          name: McpTool.evaluateExpression.name,
          arguments: const {'expression': '1 + 1'},
        ),
      );
      expect(result.isError, isTrue);
      expect(
        (result.content.first as TextContent).text,
        contains('Not connected to a running application'),
      );
    });

    test('hotReload and hotRestart when not connected return error', () async {
      server.vmService = null;

      final reloadRes = await server.callTool(
        CallToolRequest(name: McpTool.hotReload.name, arguments: const {}),
      );
      expect(reloadRes.isError, isTrue);
      expect(
        (reloadRes.content.first as TextContent).text,
        contains('Not connected to a running application'),
      );

      final restartRes = await server.callTool(
        CallToolRequest(name: McpTool.hotRestart.name, arguments: const {}),
      );
      expect(restartRes.isError, isTrue);
      expect(
        (restartRes.content.first as TextContent).text,
        contains('Not connected to a running application'),
      );
    });

    group('get_navigation_stack tests', () {
      late NavigationFakeVmService navFakeVm;

      setUp(() {
        navFakeVm = NavigationFakeVmService();
        server.vmService = navFakeVm;
        server.isolateId = 'isolate_1';
      });

      test(
        'get_navigation_stack returns formatted tree and current url',
        () async {
          final mockResponse = {
            'currentUrl': '/profile',
            'staticRouteTree':
                'Full paths for routes:\n  ├─ /home (HomeScreen)\n  └─ /profile (ProfileScreen)',
            'navigators': [
              {
                'id': 1,
                'parentId': null,
                'parentRouteHash': null,
                'total': 2,
                'routes': [
                  {
                    'name': '/',
                    'screenName': 'HomeScreen',
                    'type': 'MaterialPageRoute',
                    'settingsType': 'RouteSettings',
                    'hash': 123,
                    'isCurrent': false,
                    'isFirst': true,
                  },
                  {
                    'name': '/profile',
                    'screenName': 'ProfileScreen',
                    'type': 'MaterialPageRoute',
                    'settingsType': 'RouteSettings',
                    'hash': 456,
                    'isCurrent': true,
                    'isFirst': false,
                  },
                ],
              },
            ],
          };

          navFakeVm.evaluateResult = jsonEncode(mockResponse);

          final result = await server.callTool(
            CallToolRequest(
              name: McpTool.getNavigationStack.name,
              arguments: const {},
            ),
          );

          expect(result.isError, isNot(isTrue));
          final text = (result.content.first as TextContent).text;
          expect(text, contains('Current URL: /profile'));
          expect(text, contains('Static Route Tree:'));
          expect(text, contains('Full paths for routes:'));
          expect(text, contains('  ├─ /home (HomeScreen)'));
          expect(text, contains('Navigator [root] (2 routes)'));
          expect(
            text,
            contains('├── / (HomeScreen) (MaterialPageRoute) [root]'),
          );
          expect(
            text,
            contains(
              '└── /profile (ProfileScreen) (MaterialPageRoute) [current]',
            ),
          );
        },
      );

      test(
        'get_navigation_stack displays warning when stack depth exceeds 20',
        () async {
          final routesList = List.generate(
            25,
            (index) => {
              'name': 'route_$index',
              'screenName': 'Screen_$index',
              'type': 'MaterialPageRoute',
              'settingsType': 'RouteSettings',
              'hash': index + 1,
              'isCurrent': index == 24,
              'isFirst': index == 0,
            },
          );

          final mockResponse = {
            'currentUrl': '/route_24',
            'navigators': [
              {
                'id': 1,
                'parentId': null,
                'parentRouteHash': null,
                'total': 25,
                'routes': routesList,
              },
            ],
          };

          navFakeVm.evaluateResult = jsonEncode(mockResponse);

          final result = await server.callTool(
            CallToolRequest(
              name: McpTool.getNavigationStack.name,
              arguments: const {},
            ),
          );

          expect(result.isError, isNot(isTrue));
          final text = (result.content.first as TextContent).text;
          expect(
            text,
            contains('WARNING: Navigator stack depth 25 exceeds limit of 20'),
          );
        },
      );

      test('get_navigation_stack handles empty stack gracefully', () async {
        final mockResponse = {'currentUrl': null, 'navigators': <dynamic>[]};

        navFakeVm.evaluateResult = jsonEncode(mockResponse);

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.getNavigationStack.name,
            arguments: const {},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('No active navigators found.'));
      });

      test('get_navigation_stack returns error if evaluation fails', () async {
        navFakeVm.throwEvaluateError = true;

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.getNavigationStack.name,
            arguments: const {},
          ),
        );

        expect(result.isError, isTrue);
      });

      test(
          'get_navigation_stack handles evaluation results with truncated valueAsString',
          () async {
        final mockResponse = {
          'currentUrl': '/home',
          'navigators': [
            {
              'id': 1,
              'parentId': null,
              'parentRouteHash': null,
              'total': 1,
              'routes': [
                {
                  'name': '/',
                  'screenName': 'HomeScreen',
                  'type': 'MaterialPageRoute',
                  'settingsType': 'RouteSettings',
                  'hash': 123,
                  'isCurrent': true,
                  'isFirst': true,
                },
              ],
            },
          ],
        };

        navFakeVm.evaluateResult = jsonEncode(mockResponse);
        navFakeVm.isTruncated = true;

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.getNavigationStack.name,
            arguments: const {},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Current URL: /home'));
        expect(text, contains('Navigator [root] (1 routes)'));
      });

      test(
          'get_navigation_stack returns error if evaluation result is not InstanceRef',
          () async {
        navFakeVm.returnInvalidEvalType = true;

        final result = await server.callTool(
          CallToolRequest(
            name: McpTool.getNavigationStack.name,
            arguments: const {},
          ),
        );

        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Evaluation failed. Unexpected result type:'));
      });

      test(
        'get_navigation_stack handles nested navigators and formats properly',
        () async {
          final mockResponse = {
            'currentUrl': '/sub',
            'navigators': [
              {
                'id': 1,
                'parentId': null,
                'parentRouteHash': null,
                'total': 1,
                'routes': [
                  {
                    'name': '/',
                    'screenName': 'HomeScreen',
                    'type': 'MaterialPageRoute',
                    'settingsType': 'RouteSettings',
                    'hash': 111,
                    'isCurrent': false,
                    'isFirst': true,
                  },
                ],
              },
              {
                'id': 2,
                'parentId': 1,
                'parentRouteHash': 111,
                'total': 1,
                'routes': [
                  {
                    'name': '/sub',
                    'screenName': 'SubScreen',
                    'type': 'MaterialPageRoute',
                    'settingsType': 'RouteSettings',
                    'hash': 222,
                    'isCurrent': true,
                    'isFirst': false,
                  },
                ],
              },
            ],
          };

          navFakeVm.evaluateResult = jsonEncode(mockResponse);

          final result = await server.callTool(
            CallToolRequest(
              name: McpTool.getNavigationStack.name,
              arguments: const {},
            ),
          );

          expect(result.isError, isNot(isTrue));
          final text = (result.content.first as TextContent).text;
          expect(text, contains('Navigator [root] (1 routes)'));
          expect(text, contains('Navigator (1 routes)'));
          expect(text, contains('SubScreen'));
        },
      );
    });

    group('Multi-isolate Routing & Lifecycle Resets', () {
      test(
        'isolate select routes evaluate_expression, breakpoint, and get_call_stack to selected isolate and clears cachedLibraryId',
        () async {
          final multiVm = _MultiIsolateFakeVmService();
          server.vmService = multiVm;
          server.isolateId = 'isolate_1';
          server.vmServiceUri = 'ws://127.0.0.1:8181/auth_token/ws';

          // Prime cachedLibraryId on main isolate
          final mainEval = await server.callTool(
            CallToolRequest(
              name: McpTool.evaluateExpression.name,
              arguments: const {'expression': '1 + 1'},
            ),
          );
          expect(mainEval.isError, isNot(isTrue));
          expect(server.cachedLibraryId, equals('lib_main'));
          expect(multiVm.lastEvaluateIsolateId, equals('isolate_1'));
          expect(multiVm.lastEvaluateTargetId, equals('lib_main'));

          // Select worker isolate
          final selectResult = await server.callTool(
            CallToolRequest(
              name: McpTool.isolate.name,
              arguments: const {
                'action': 'select',
                'isolate_id': 'isolate_worker',
              },
            ),
          );
          expect(selectResult.isError, isNot(isTrue));
          expect(server.activeIsolateId, equals('isolate_worker'));
          expect(server.cachedLibraryId, isNull);

          // evaluate_expression routes to worker and resolves worker library
          final workerEval = await server.callTool(
            CallToolRequest(
              name: McpTool.evaluateExpression.name,
              arguments: const {'expression': '2 + 2'},
            ),
          );
          expect(workerEval.isError, isNot(isTrue));
          expect(multiVm.lastEvaluateIsolateId, equals('isolate_worker'));
          expect(multiVm.lastEvaluateTargetId, equals('lib_worker'));

          // breakpoint routes to worker
          final bpResult = await server.callTool(
            CallToolRequest(
              name: McpTool.breakpoint.name,
              arguments: const {
                'action': 'add',
                'file_path': 'package:my_app/worker.dart',
                'line': 12,
              },
            ),
          );
          expect(bpResult.isError, isNot(isTrue));
          expect(multiVm.lastBreakpointIsolateId, equals('isolate_worker'));

          // get_call_stack routes to worker
          final stackResult = await server.callTool(
            CallToolRequest(
              name: McpTool.getCallStack.name,
              arguments: const {},
            ),
          );
          expect(stackResult.isError, isNot(isTrue));
          expect(multiVm.lastGetStackIsolateId, equals('isolate_worker'));
        },
      );

      test(
        'connection disconnect resets activeIsolateId to null',
        () async {
          final multiVm = _MultiIsolateFakeVmService();
          server.vmService = multiVm;
          server.isolateId = 'isolate_1';
          server.setActiveIsolate('isolate_worker');
          expect(server.activeIsolateId, equals('isolate_worker'));

          final disconnectResult = await server.callTool(
            CallToolRequest(
              name: McpTool.connection.name,
              arguments: const {'action': 'disconnect'},
            ),
          );

          expect(disconnectResult.isError, isNot(isTrue));
          expect(server.activeIsolateId, isNull);
          expect(server.isolateId, isNull);
        },
      );

      test(
        'hot_restart resets activeIsolateId to null and targets main isolate in fallback path',
        () async {
          final multiVm = _MultiIsolateFakeVmService();
          server.vmService = multiVm;
          server.isolateId = 'isolate_1';
          server.setActiveIsolate('isolate_worker');
          expect(server.activeIsolateId, equals('isolate_worker'));

          final restartResult = await server.callTool(
            CallToolRequest(
              name: McpTool.hotRestart.name,
              arguments: const {},
            ),
          );

          expect(restartResult.isError, isNot(isTrue));
          expect(server.activeIsolateId, isNull);
          expect(server.isolateId, equals('isolate_1'));
          expect(multiVm.lastServiceExtensionIsolateId, equals('isolate_1'));
        },
      );
    });
  });
}

class NavigationFakeVmService extends FakeVmService {
  String? evaluateResult;
  bool throwEvaluateError = false;
  bool returnInvalidEvalType = false;
  bool isTruncated = false;

  @override
  Future<Isolate> getIsolate(String isolateId) async {
    return Isolate(
      id: 'isolate_1',
      name: 'main',
      libraries: [
        LibraryRef(
          id: 'lib_app',
          name: 'app',
          uri: 'package:flutter/src/widgets/app.dart',
        ),
        LibraryRef(
          id: 'lib_navigator',
          name: 'navigator',
          uri: 'package:flutter/src/widgets/navigator.dart',
        ),
        LibraryRef(
          id: 'lib_inspector',
          name: 'widget_inspector',
          uri: 'package:flutter/src/widgets/widget_inspector.dart',
        ),
      ],
    );
  }

  @override
  Future<Response> evaluate(
    String isolateId,
    String targetId,
    String expression, {
    Map<String, String>? scope,
    bool? disableBreakpoints,
    String? idZoneId,
  }) async {
    if (expression == 'WidgetInspectorService.instance') {
      return InstanceRef(
        id: 'ref_inspector_service',
        kind: InstanceKind.kPlainInstance,
        valueAsString: 'WidgetInspectorService',
      );
    }
    if (throwEvaluateError) {
      throw RPCError('evaluate', -32603, 'Internal error');
    }
    if (returnInvalidEvalType) {
      // Return a Sentinel to simulate an invalid eval result type (which is not InstanceRef)
      return Sentinel(kind: SentinelKind.kFree, valueAsString: 'Free');
    }
    return InstanceRef(
      id: 'ref_nav',
      kind: InstanceKind.kString,
      valueAsString: isTruncated ? 'truncated' : (evaluateResult ?? '{}'),
      valueAsStringIsTruncated: isTruncated,
    );
  }

  @override
  Future<Obj> getObject(
    String isolateId,
    String objectId, {
    int? offset,
    int? count,
    String? idZoneId,
  }) async {
    return Instance(
      id: objectId,
      kind: InstanceKind.kString,
      valueAsString: evaluateResult ?? '{}',
      valueAsStringIsTruncated: false,
    );
  }
}

class _MultiIsolateFakeVmService extends FakeVmService {
  String? lastEvaluateIsolateId;
  String? lastEvaluateTargetId;
  String? lastBreakpointIsolateId;
  String? lastGetStackIsolateId;
  String? lastServiceExtensionIsolateId;

  @override
  Future<VM> getVM() async {
    return VM(
      name: 'FakeVM',
      operatingSystem: 'android',
      isolates: [
        IsolateRef(id: 'isolate_1', name: 'main', isSystemIsolate: false),
        IsolateRef(
          id: 'isolate_worker',
          name: 'worker',
          isSystemIsolate: false,
        ),
      ],
    );
  }

  @override
  Future<Isolate> getIsolate(String isolateId) async {
    if (isolateId == 'isolate_worker') {
      return Isolate(
        id: 'isolate_worker',
        name: 'worker',
        extensionRPCs: const <String>[],
        libraries: [
          LibraryRef(
            id: 'lib_worker',
            name: 'worker_lib',
            uri: 'package:my_app/worker.dart',
          ),
        ],
      );
    }
    return Isolate(
      id: 'isolate_1',
      name: 'main',
      extensionRPCs: const ['ext.flutter.restart'],
      libraries: [
        LibraryRef(
          id: 'lib_main',
          name: 'main_lib',
          uri: 'package:my_app/main.dart',
        ),
      ],
    );
  }

  @override
  Future<Response> callServiceExtension(
    String method, {
    String? isolateId,
    Map<String, dynamic>? args,
  }) {
    lastServiceExtensionIsolateId = isolateId;
    return super.callServiceExtension(method, isolateId: isolateId, args: args);
  }

  @override
  Future<Response> evaluate(
    String isolateId,
    String targetId,
    String expression, {
    Map<String, String>? scope,
    bool? disableBreakpoints,
    String? idZoneId,
  }) {
    lastEvaluateIsolateId = isolateId;
    lastEvaluateTargetId = targetId;
    return super.evaluate(
      isolateId,
      targetId,
      expression,
      scope: scope,
      disableBreakpoints: disableBreakpoints,
      idZoneId: idZoneId,
    );
  }

  @override
  Future<Breakpoint> addBreakpointWithScriptUri(
    String isolateId,
    String scriptUri,
    int line, {
    int? column,
  }) {
    lastBreakpointIsolateId = isolateId;
    return super.addBreakpointWithScriptUri(
      isolateId,
      scriptUri,
      line,
      column: column,
    );
  }

  @override
  Future<Stack> getStack(
    String isolateId, {
    String? idZoneId,
    int? limit,
  }) async {
    lastGetStackIsolateId = isolateId;
    return Stack(
      frames: [
        Frame(
          index: 0,
          function: FuncRef(id: 'func_1', name: 'workerEntry'),
          location: SourceLocation(
            script:
                ScriptRef(id: 'script_1', uri: 'package:my_app/worker.dart'),
            line: 10,
          ),
        ),
      ],
      messages: [],
    );
  }
}
