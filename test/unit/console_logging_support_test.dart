import 'dart:async';
import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/mixins/console_logging_support.dart';
import 'package:flutter_agent_lens/src/mixins/vm_connection_support.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart' as vm_service;

base class ConsoleLoggingMock extends MCPServer
    with ToolsSupport, VmConnectionSupport, ConsoleLoggingSupport {
  ConsoleLoggingMock(super.channel)
    : super.fromStreamChannel(
        implementation: Implementation(name: 'mock', version: '1.0'),
      );

  @override
  void registerConnectedTools() {}

  @override
  void unregisterConnectedTools() {}
}

class FakeVmServiceForLogging extends vm_service.VmService {
  final StreamController<vm_service.Event> _extensionController =
      StreamController<vm_service.Event>.broadcast();
  final List<String> listenedStreams = [];

  FakeVmServiceForLogging() : super(const Stream<dynamic>.empty(), (msg) {});

  @override
  Stream<vm_service.Event> get onExtensionEvent => _extensionController.stream;

  @override
  Future<vm_service.Success> streamListen(String streamId) async {
    if (listenedStreams.contains(streamId)) {
      throw vm_service.RPCError(
        'streamListen',
        103,
        'Stream already subscribed',
      );
    }
    listenedStreams.add(streamId);
    return vm_service.Success();
  }

  void emitFlutterError(Map<String, dynamic> data, {int? timestamp}) {
    _extensionController.add(
      vm_service.Event(
        kind: 'Extension',
        extensionKind: 'Flutter.Error',
        timestamp: timestamp ?? DateTime.now().millisecondsSinceEpoch,
        extensionData: vm_service.ExtensionData.parse(data),
      ),
    );
  }
}

void main() {
  late StreamChannelController<String> controller;
  late ConsoleLoggingMock mock;
  late FakeVmServiceForLogging fakeVm;

  setUp(() async {
    controller = StreamChannelController<String>();
    mock = ConsoleLoggingMock(controller.local);
    mock.registerLoggingTools();
    fakeVm = FakeVmServiceForLogging();
    mock.vmService = fakeVm;
    mock.isolateId = 'isolate_1';
    await mock.startLogging();
  });

  tearDown(() async {
    await mock.cleanupLogging();
  });

  group('ConsoleLoggingSupport Flutter.Error Tests', () {
    test('buffers Flutter.Error events in frameworkErrorBuffer', () async {
      fakeVm.emitFlutterError({
        'renderedErrorText': 'A RenderFlex overflowed by 20 pixels.',
        'library': 'rendering library',
        'className': 'FlutterError',
        'stack': '#0 Test (file.dart:1:1)',
      });

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(mock.frameworkErrorBuffer, hasLength(1));
      expect(
        mock.frameworkErrorBuffer.first.errorDescription,
        contains('RenderFlex overflowed'),
      );
      expect(
        mock.frameworkErrorBuffer.first.library,
        equals('rendering library'),
      );
    });

    test(
      'get_framework_errors action returns buffered errors in markdown and structured formats',
      () async {
        fakeVm.emitFlutterError({
          'renderedErrorText': 'Overflow on right side',
          'library': 'widgets library',
        });
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final result = await mock.callTool(
          CallToolRequest(
            name: McpTool.consoleLogs.name,
            arguments: const {'action': 'get_framework_errors'},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Overflow on right side'));
        expect(text, contains('widgets library'));
      },
    );

    test(
      'get_framework_errors returns empty notice when buffer is empty',
      () async {
        final result = await mock.callTool(
          CallToolRequest(
            name: McpTool.consoleLogs.name,
            arguments: const {'action': 'get_framework_errors'},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('No Flutter framework errors recorded'));
      },
    );

    test('ring buffer limits capacity to 100 items', () async {
      for (var i = 0; i < 110; i++) {
        fakeVm.emitFlutterError({'renderedErrorText': 'Error #$i'});
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(mock.frameworkErrorBuffer.length, equals(100));
      expect(
        mock.frameworkErrorBuffer.first.errorDescription,
        equals('Error #10'),
      );
      expect(
        mock.frameworkErrorBuffer.last.errorDescription,
        equals('Error #109'),
      );
    });
  });
}
