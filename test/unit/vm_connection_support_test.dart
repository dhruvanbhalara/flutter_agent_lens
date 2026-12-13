import 'dart:async';

import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/mixins/connection_support.dart';
import 'package:flutter_agent_lens/src/mixins/console_logging_support.dart';
import 'package:flutter_agent_lens/src/mixins/vm_connection_support.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

import '../helpers/test_mocks.dart';

base class VmConnectionSupportMock extends MCPServer
    with ToolsSupport, VmConnectionSupport {
  VmConnectionSupportMock(super.channel)
      : super.fromStreamChannel(
          implementation: Implementation(name: 'mock', version: '1.0'),
        );

  @override
  void registerConnectedTools() {}

  @override
  void unregisterConnectedTools() {}
}

void main() {
  late StreamChannelController<String> controller;
  late VmConnectionSupportMock mock;

  setUp(() {
    controller = StreamChannelController<String>();
    mock = VmConnectionSupportMock(controller.local);
  });

  group('VmConnectionSupport Utility Tests', () {
    test('isDtdUri checks for DTD vs direct VM connection', () {
      // Direct VM connection uris
      expect(mock.isDtdUri('ws://127.0.0.1:8181/auth_token/ws'), isFalse);
      expect(mock.isDtdUri('http://127.0.0.1:8181/auth_token/ws'), isFalse);
      expect(mock.isDtdUri('ws://127.0.0.1:8181/auth_token/ws/'), isFalse);
      expect(mock.isDtdUri('http://127.0.0.1:8181/mock-secret-token'), isFalse);

      // DTD uris
      expect(mock.isDtdUri('http://127.0.0.1:8181'), isTrue);
      expect(mock.isDtdUri('ws://127.0.0.1:8181'), isTrue);
    });

    test('normalizeToWsUri converts http/https/ws schemes properly', () {
      expect(
        mock.normalizeToWsUri('http://127.0.0.1:8181/token/'),
        equals('ws://127.0.0.1:8181/token/ws'),
      );
      expect(
        mock.normalizeToWsUri('https://127.0.0.1:8181/token'),
        equals('wss://127.0.0.1:8181/token/ws'),
      );
      expect(
        mock.normalizeToWsUri('ws://127.0.0.1:8181/token'),
        equals('ws://127.0.0.1:8181/token/ws'),
      );
    });

    test('serializeDualFormat formats as json when preferred', () {
      mock.responseFormat = 'json';
      final res = mock.serializeDualFormat(
        title: 'Title',
        markdownBody: 'Body',
        structuredData: {'key': 'value'},
      );

      expect(res.isError, isNot(isTrue));
      final text = (res.content.first as TextContent).text;
      expect(text, contains('```json'));
      expect(text, contains('"key":"value"'));
    });

    test('serializeDualFormat formats as markdown when preferred', () {
      mock.responseFormat = 'markdown';
      final res = mock.serializeDualFormat(
        title: 'Title',
        markdownBody: 'Body',
        structuredData: {'key': 'value'},
      );

      expect(res.isError, isNot(isTrue));
      final text = (res.content.first as TextContent).text;
      expect(text, startsWith('Title'));
      expect(text, contains('Body'));
    });

    test('limitSchema returns IntegerSchema and defaults', () {
      final schema = mock.limitSchema(defaultValue: 50, max: 100);
      expect(schema, isA<IntegerSchema>());
      expect(schema.description, contains('default: 50'));
      expect(schema.description, contains('max: 100'));
    });

    test('fullSchema returns BooleanSchema with description', () {
      final schema = mock.fullSchema();
      expect(schema, isA<BooleanSchema>());
      expect(schema.description, contains('untruncated output'));
    });

    test('serializeDualFormat compacts and truncates by default', () {
      final bigList = List.generate(50, (i) => 'item_$i');
      final longBody = 'x' * 10000;
      final res = mock.serializeDualFormat(
        title: 'Summary',
        markdownBody: longBody,
        structuredData: {'items': bigList},
        maxTextLength: 1000,
        maxListItems: 10,
      );

      final text = (res.content.first as TextContent).text;
      expect(text, contains('[TRUNCATED'));
      expect(res.structuredContent, isNotNull);
      expect((res.structuredContent!['items']! as List).length, equals(10));
    });

    test(
        'serializeDualFormat respects full: true bypass via req and full parameter',
        () {
      final bigList = List.generate(50, (i) => 'item_$i');
      final longBody = 'x' * 10000;

      // Via full: true
      final resExplicit = mock.serializeDualFormat(
        title: 'Summary',
        markdownBody: longBody,
        structuredData: {'items': bigList},
        full: true,
        maxTextLength: 1000,
        maxListItems: 10,
      );
      final textExplicit = (resExplicit.content.first as TextContent).text;
      expect(textExplicit, isNot(contains('[TRUNCATED')));
      expect(
        (resExplicit.structuredContent!['items']! as List).length,
        equals(50),
      );

      // Via req with full: true
      final req = CallToolRequest(name: 'test', arguments: {'full': true});
      final resReq = mock.serializeDualFormat(
        title: 'Summary',
        markdownBody: longBody,
        structuredData: {'items': bigList},
        req: req,
        maxTextLength: 1000,
        maxListItems: 10,
      );
      final textReq = (resReq.content.first as TextContent).text;
      expect(textReq, isNot(contains('[TRUNCATED')));
      expect((resReq.structuredContent!['items']! as List).length, equals(50));
    });
  });

  group('ConnectionSupport Edge Cases', () {
    late StreamChannelController<String> controller;
    late ConnectionSupportEdgeMock edgeMock;

    setUp(() {
      controller = StreamChannelController<String>();
      edgeMock = ConnectionSupportEdgeMock(controller.local);
      edgeMock.registerConnectionTools();
    });

    test('connect tool with malformed URI returns validation error', () async {
      final result = await edgeMock.callTool(
        CallToolRequest(
          name: McpTool.connection.name,
          arguments: const {
            'action': 'connect',
            'uri': 'ftp://127.0.0.1:8181', // Invalid scheme
            'workspace_root': '/some/path',
          },
        ),
      );

      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Invalid URI scheme'));
    });

    test(
      'connect tool with missing uri and vmServiceUri returns error',
      () async {
        final result = await edgeMock.callTool(
          CallToolRequest(
            name: McpTool.connection.name,
            arguments: const {
              'action': 'connect',
              'workspace_root': '/some/path',
            },
          ),
        );
        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(
          text,
          contains('Required parameter "uri" or "vmServiceUri" is missing.'),
        );
      },
    );

    test(
      'connect_dtd tool with missing uri and vmServiceUri returns error',
      () async {
        final result = await edgeMock.callTool(
          CallToolRequest(
            name: McpTool.connection.name,
            arguments: const {'action': 'connect_dtd'},
          ),
        );
        expect(result.isError, isTrue);
        final text = (result.content.first as TextContent).text;
        expect(
          text,
          contains('Missing required argument "uri" or "vmServiceUri"'),
        );
      },
    );

    test('connect_dtd tool with dummy URI returns connection error', () async {
      final result = await edgeMock.callTool(
        CallToolRequest(
          name: McpTool.connection.name,
          arguments: const {
            'action': 'connect_dtd',
            'uri': 'ws://127.0.0.1:9999',
          },
        ),
      );
      expect(result.isError, isTrue);
      final text = (result.content.first as TextContent).text;
      expect(text, contains('Failed to connect to DTD'));
    });

    test(
      'disconnect tool when not connected is successful and no-op',
      () async {
        edgeMock.vmService = null;

        final result = await edgeMock.callTool(
          CallToolRequest(
            name: McpTool.connection.name,
            arguments: const {'action': 'disconnect'},
          ),
        );

        expect(result.isError, isNot(isTrue));
        final text = (result.content.first as TextContent).text;
        expect(text, contains('Not connected to any VM Service app'));
      },
    );
  });

  group('Active Isolate Routing', () {
    late _IsolateFakeVmService fakeVmService;

    setUp(() {
      fakeVmService = _IsolateFakeVmService();
    });

    tearDown(() async {
      await mock.cleanupStreams();
      await fakeVmService.close();
    });

    test('initial state: isolateId matches mainIsolateId', () {
      mock.isolateId = 'main-isolate';
      expect(mock.activeIsolateId, isNull);
      expect(mock.isolateId, equals('main-isolate'));
    });

    test('setActiveIsolate routes isolateId to selected isolate', () {
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');

      expect(mock.activeIsolateId, equals('isolate-42'));
      expect(mock.isolateId, equals('isolate-42'));
    });

    test('resetActiveIsolate reverts isolateId to mainIsolateId', () {
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');
      mock.resetActiveIsolate();

      expect(mock.activeIsolateId, isNull);
      expect(mock.isolateId, equals('main-isolate'));
    });

    test('kIsolateExit matching activeIsolateId reverts to mainIsolateId',
        () async {
      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');

      fakeVmService.emitIsolateEvent(
        Event(
          kind: EventKind.kIsolateExit,
          isolate: IsolateRef(id: 'isolate-42', name: 'worker'),
        ),
      );
      await pumpEventQueue();

      expect(mock.activeIsolateId, isNull);
      expect(mock.isolateId, equals('main-isolate'));
    });

    test('kIsolateExit for different isolate keeps activeIsolateId', () async {
      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');

      fakeVmService.emitIsolateEvent(
        Event(
          kind: EventKind.kIsolateExit,
          isolate: IsolateRef(id: 'isolate-99', name: 'other'),
        ),
      );
      await pumpEventQueue();

      expect(mock.activeIsolateId, equals('isolate-42'));
      expect(mock.isolateId, equals('isolate-42'));
    });

    test('refreshIsolateId preserves activeIsolateId when still present',
        () async {
      fakeVmService.isolates = [
        IsolateRef(id: 'main-isolate', name: 'main'),
        IsolateRef(id: 'isolate-42', name: 'worker'),
      ];
      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');

      final refreshed = await mock.refreshIsolateId();

      expect(refreshed, isTrue);
      expect(mock.activeIsolateId, equals('isolate-42'));
      expect(mock.isolateId, equals('isolate-42'));
    });

    test('refreshIsolateId clears activeIsolateId when no longer in VM',
        () async {
      fakeVmService.isolates = [
        IsolateRef(id: 'main-isolate', name: 'main'),
      ];
      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');

      final refreshed = await mock.refreshIsolateId();

      expect(refreshed, isTrue);
      expect(mock.activeIsolateId, isNull);
      expect(mock.isolateId, equals('main-isolate'));
    });

    test('cleanupStreams cancels isolate event subscription and resets active',
        () async {
      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');
      expect(fakeVmService.hasIsolateListener, isTrue);

      await mock.cleanupStreams();

      expect(fakeVmService.hasIsolateListener, isFalse);
      expect(mock.activeIsolateId, isNull);
      expect(mock.isolateId, equals('main-isolate'));
    });

    test('setActiveIsolate clears cachedLibraryId only when isolate changes',
        () {
      mock.isolateId = 'main-isolate';
      mock.cachedLibraryId = 'lib-main';
      mock.cachedPackageName = 'main_app';

      mock.setActiveIsolate('isolate-42');
      expect(mock.cachedLibraryId, isNull);
      expect(mock.cachedPackageName, isNull);

      mock.cachedLibraryId = 'lib-worker';
      mock.cachedPackageName = 'worker_pkg';
      mock.setActiveIsolate('isolate-42');
      expect(mock.cachedLibraryId, equals('lib-worker'));
      expect(mock.cachedPackageName, equals('worker_pkg'));
    });

    test(
        'resetActiveIsolate and set isolateId clear cachedLibraryId and cachedPackageName',
        () {
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');
      mock.cachedLibraryId = 'lib-worker';
      mock.cachedPackageName = 'worker_pkg';

      mock.resetActiveIsolate();
      expect(mock.cachedLibraryId, isNull);
      expect(mock.cachedPackageName, isNull);

      mock.cachedLibraryId = 'lib-main';
      mock.cachedPackageName = 'main_app';
      mock.isolateId = 'main-isolate-2';
      expect(mock.cachedLibraryId, isNull);
      expect(mock.cachedPackageName, isNull);
    });

    test(
        'kIsolateExit matching mainIsolateId clears isolateId when VM has no isolates',
        () async {
      fakeVmService.isolates = [];
      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.cachedLibraryId = 'lib-main';
      mock.cachedPackageName = 'main_app';

      fakeVmService.emitIsolateEvent(
        Event(
          kind: EventKind.kIsolateExit,
          isolate: IsolateRef(id: 'main-isolate', name: 'main'),
        ),
      );
      await pumpEventQueue();

      expect(mock.isolateId, isNull);
      expect(mock.cachedLibraryId, isNull);
      expect(mock.cachedPackageName, isNull);
    });

    test(
        'kIsolateExit matching mainIsolateId refreshes to new main isolate when available',
        () async {
      fakeVmService.isolates = [
        IsolateRef(id: 'main-isolate-2', name: 'main'),
      ];
      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.cachedLibraryId = 'lib-main';
      mock.cachedPackageName = 'main_app';

      fakeVmService.emitIsolateEvent(
        Event(
          kind: EventKind.kIsolateExit,
          isolate: IsolateRef(id: 'main-isolate', name: 'main'),
        ),
      );
      await pumpEventQueue();

      expect(mock.isolateId, equals('main-isolate-2'));
      expect(mock.cachedLibraryId, isNull);
      expect(mock.cachedPackageName, isNull);
    });

    test('swapping vmService directly to a non-null instance resets active',
        () async {
      final secondVmService = _IsolateFakeVmService();
      addTearDown(secondVmService.close);

      mock.vmService = fakeVmService;
      mock.isolateId = 'main-isolate';
      mock.setActiveIsolate('isolate-42');
      mock.cachedLibraryId = 'lib-worker';

      mock.vmService = secondVmService;

      expect(mock.activeIsolateId, isNull);
      expect(mock.cachedLibraryId, isNull);
      expect(mock.isolateId, equals('main-isolate'));
    });
  });
}

class _IsolateFakeVmService extends FakeVmService {
  final StreamController<Event> _isolateController =
      StreamController<Event>.broadcast();

  List<IsolateRef> isolates = [
    IsolateRef(id: 'main-isolate', name: 'main'),
  ];

  bool get hasIsolateListener => _isolateController.hasListener;

  @override
  Stream<Event> get onIsolateEvent => _isolateController.stream;

  void emitIsolateEvent(Event event) {
    _isolateController.add(event);
  }

  @override
  Future<VM> getVM() async {
    return VM(
      name: 'FakeVM',
      operatingSystem: 'android',
      isolates: isolates,
    );
  }

  Future<void> close() async {
    await _isolateController.close();
  }
}

base class ConnectionSupportEdgeMock extends MCPServer
    with
        ToolsSupport,
        LoggingSupport,
        RootsTrackingSupport,
        VmConnectionSupport,
        ConsoleLoggingSupport,
        ConnectionSupport {
  ConnectionSupportEdgeMock(super.channel)
      : super.fromStreamChannel(
          implementation: Implementation(name: 'mock', version: '1.0'),
        );

  @override
  void registerConnectedTools() {}

  @override
  void unregisterConnectedTools() {}
}
