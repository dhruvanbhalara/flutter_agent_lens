import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/flutter_agent_lens.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:path/path.dart' as p;
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

class _RunningMultiIsolateApp {
  _RunningMultiIsolateApp({
    required this.process,
    required this.vmServiceUri,
    required this.tempDir,
    required this.mainFilePath,
    required this.workerEntryFilePath,
    required this.workerBreakpointLine,
  });

  final Process process;
  final String vmServiceUri;
  final Directory tempDir;
  final String mainFilePath;
  final String workerEntryFilePath;
  final int workerBreakpointLine;

  Future<void> dispose() async {
    process.kill(ProcessSignal.sigkill);
    await process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () => -1,
    );
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  }
}

Future<_RunningMultiIsolateApp> _startMultiIsolateApp() async {
  final tempDir = Directory.systemTemp.createTempSync('multi_isolate_rt_');
  final libDir = Directory(p.join(tempDir.path, 'lib'))..createSync();
  final dartToolDir = Directory(p.join(tempDir.path, '.dart_tool'))
    ..createSync();

  File(p.join(tempDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: test_multi_isolate
version: 0.0.1
environment:
  sdk: ">=3.4.0 <4.0.0"
''');

  File(p.join(dartToolDir.path, 'package_config.json')).writeAsStringSync('''
{
  "configVersion": 2,
  "packages": [
    {
      "name": "test_multi_isolate",
      "rootUri": "../",
      "packageUri": "lib/",
      "languageVersion": "3.4"
    }
  ]
}
''');

  final workerEntryFile = File(p.join(libDir.path, 'worker_entry.dart'));
  const workerSource = '''
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:isolate';

String isolateRole = 'worker_beta';
int workerTickCount = 0;
ReceivePort? _keepAlivePort;
Timer? _tickTimer;

int computeWorkerValue(int x) {
  workerTickCount++;
  return x * 10 + workerTickCount;
}

void shutdownWorker() {
  _tickTimer?.cancel();
  _keepAlivePort?.close();
}

void main(List<String> args, SendPort readyPort) {
  _keepAlivePort = ReceivePort();
  registerExtension('ext.test.workerPing', (method, params) async {
    return ServiceExtensionResponse.result(
      jsonEncode({'role': isolateRole, 'ticks': workerTickCount}),
    );
  });
  _tickTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
    computeWorkerValue(1);
  });
  readyPort.send('ready');
}
''';
  workerEntryFile.writeAsStringSync(workerSource);

  final workerLines = workerSource.split('\n');
  final bpLineIndex = workerLines.indexWhere(
    (line) => line.contains('workerTickCount++;'),
  );
  if (bpLineIndex == -1) {
    throw StateError('Failed to locate breakpoint line in worker_entry.dart');
  }
  final workerBreakpointLine = bpLineIndex + 1;

  final mainFile = File(p.join(libDir.path, 'main.dart'));
  mainFile.writeAsStringSync('''
import 'dart:async';
import 'dart:developer';
import 'dart:isolate';

String isolateRole = 'main';
int mainOnlyValue = 42;

void _alphaEntry(SendPort readyPort) {
  final port = ReceivePort();
  port.listen((_) {});
  readyPort.send('ready');
}

Future<void> main() async {
  final keepAlive = ReceivePort();
  keepAlive.listen((_) {});

  registerExtension('ext.flutter.reassemble', (method, params) async {
    return ServiceExtensionResponse.result('{}');
  });

  final alphaReady = ReceivePort();
  await Isolate.spawn(
    _alphaEntry,
    alphaReady.sendPort,
    debugName: 'worker_alpha',
  );
  await alphaReady.first;
  alphaReady.close();

  final betaReady = ReceivePort();
  await Isolate.spawnUri(
    Uri.parse('package:test_multi_isolate/worker_entry.dart'),
    const <String>[],
    betaReady.sendPort,
    debugName: 'worker_beta',
  );
  await betaReady.first;
  betaReady.close();

  print('VM_APP_READY');
}
''');

  final process = await Process.start(
    Platform.resolvedExecutable,
    ['--enable-vm-service=0', mainFile.path],
    workingDirectory: tempDir.path,
  );

  final vmUriCompleter = Completer<String>();
  final readyCompleter = Completer<void>();
  final uriRegex = RegExp(r'listening on (http://\S+)');

  final stdoutSub = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    final match = uriRegex.firstMatch(line);
    if (match != null && !vmUriCompleter.isCompleted) {
      vmUriCompleter.complete(match.group(1)!);
    }
    if (line.contains('VM_APP_READY') && !readyCompleter.isCompleted) {
      readyCompleter.complete();
    }
  });

  final stderrBuffer = StringBuffer();
  final stderrSub = process.stderr
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(stderrBuffer.writeln);

  try {
    final vmServiceUri = await vmUriCompleter.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw TimeoutException(
        'Timed out waiting for VM service URI. stderr: $stderrBuffer',
      ),
    );
    await readyCompleter.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw TimeoutException(
        'Timed out waiting for VM_APP_READY. stderr: $stderrBuffer',
      ),
    );

    unawaited(stdoutSub.cancel());
    unawaited(stderrSub.cancel());

    return _RunningMultiIsolateApp(
      process: process,
      vmServiceUri: vmServiceUri,
      tempDir: tempDir,
      mainFilePath: mainFile.path,
      workerEntryFilePath: workerEntryFile.path,
      workerBreakpointLine: workerBreakpointLine,
    );
  } catch (_) {
    unawaited(stdoutSub.cancel());
    unawaited(stderrSub.cancel());
    process.kill(ProcessSignal.sigkill);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
    rethrow;
  }
}

Future<FlutterAgentLensServer> _createInitializedServer() async {
  final controller = StreamChannelController<String>();
  final server = FlutterAgentLensServer(channel: controller.local);
  await server.initialize(
    InitializeRequest(
      protocolVersion: ProtocolVersion.v2024_11_05,
      capabilities: ClientCapabilities(),
      clientInfo: Implementation(name: 'realtime_test_client', version: '1.0'),
    ),
  );
  return server;
}

String _resultText(CallToolResult result) {
  return result.content.whereType<TextContent>().map((c) => c.text).join('\n');
}

Map<String, dynamic> _structured(CallToolResult result) {
  return result.structuredContent! as Map<String, dynamic>;
}

void main() {
  group('Multi-isolate realtime VM service tests', () {
    late _RunningMultiIsolateApp app;
    late FlutterAgentLensServer server;

    setUp(() async {
      app = await _startMultiIsolateApp();
      server = await _createInitializedServer();

      final connectRes = await server.callTool(
        CallToolRequest(
          name: McpTool.connection.name,
          arguments: {
            'action': 'connect',
            'uri': app.vmServiceUri,
            'workspace_root': app.tempDir.path,
          },
        ),
      );
      expect(
        connectRes.isError,
        isNot(isTrue),
        reason: _resultText(connectRes),
      );
    });

    tearDown(() async {
      await server.callTool(
        CallToolRequest(
          name: McpTool.connection.name,
          arguments: const {'action': 'disconnect'},
        ),
      );
      await app.dispose();
    });

    test(
        'list returns main and worker isolates with active flag in markdown and json',
        () async {
      // Markdown format (default)
      final mdRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      expect(mdRes.isError, isNot(isTrue), reason: _resultText(mdRes));
      final mdText = _resultText(mdRes);
      expect(mdText, contains('main'));
      expect(mdText, contains('worker_alpha'));
      expect(mdText, contains('worker_beta'));
      expect(mdText, contains('| active |'));

      final data = _structured(mdRes);
      final isolates =
          (data['isolates'] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(isolates.length, greaterThanOrEqualTo(3));

      final mainEntry = isolates.firstWhere((i) => i['name'] == 'main');
      final alphaEntry =
          isolates.firstWhere((i) => i['name'] == 'worker_alpha');
      final betaEntry = isolates.firstWhere((i) => i['name'] == 'worker_beta');

      expect(mainEntry['is_active'], isTrue);
      expect(alphaEntry['is_active'], isFalse);
      expect(betaEntry['is_active'], isFalse);
      expect(data['active_isolate_id'], equals(mainEntry['id']));

      // JSON format
      await server.callTool(
        CallToolRequest(
          name: McpTool.setResponseFormat.name,
          arguments: const {'format': 'json'},
        ),
      );
      final jsonRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      expect(jsonRes.isError, isNot(isTrue));
      final rawJsonText = _resultText(jsonRes)
          .replaceFirst(RegExp(r'^```json\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '');
      final decoded = jsonDecode(rawJsonText) as Map<String, dynamic>;
      expect(decoded['count'], equals(isolates.length));
      expect(decoded['active_isolate_id'], equals(mainEntry['id']));
    });

    test(
        'select switches active isolate and rejects invalid or empty isolate_id without mutating state',
        () async {
      final listRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final isolates = (_structured(listRes)['isolates'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final betaId = isolates
          .firstWhere((i) => i['name'] == 'worker_beta')['id'] as String;

      // Empty isolate_id
      final emptyRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'select', 'isolate_id': ''},
        ),
      );
      expect(emptyRes.isError, isTrue);
      expect(server.activeIsolateId, isNull);

      // Invalid/nonexistent isolate_id
      final invalidRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'select',
            'isolate_id': 'isolates/does-not-exist-9999',
          },
        ),
      );
      expect(invalidRes.isError, isTrue);
      expect(_resultText(invalidRes), contains('Isolate not found'));
      expect(server.activeIsolateId, isNull);

      // Valid worker isolate
      final selectRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );
      expect(selectRes.isError, isNot(isTrue), reason: _resultText(selectRes));
      expect(server.activeIsolateId, equals(betaId));
      expect(server.isolateId, equals(betaId));

      // Verify list reflects new active isolate and invalid select does not mutate it
      final invalidAfterRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'select',
            'isolate_id': 'isolates/nonexistent',
          },
        ),
      );
      expect(invalidAfterRes.isError, isTrue);
      expect(server.activeIsolateId, equals(betaId));

      final listAfter = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final afterIsolates =
          (_structured(listAfter)['isolates'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(
        afterIsolates.firstWhere((i) => i['id'] == betaId)['is_active'],
        isTrue,
      );
      expect(
        afterIsolates.firstWhere((i) => i['name'] == 'main')['is_active'],
        isFalse,
      );
    });

    test(
        'get_info inspects main and worker isolates including libraries, extensionRPCs, rootLib, and sentinel/error cases',
        () async {
      final listRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final isolates = (_structured(listRes)['isolates'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final mainId =
          isolates.firstWhere((i) => i['name'] == 'main')['id'] as String;
      final betaId = isolates
          .firstWhere((i) => i['name'] == 'worker_beta')['id'] as String;

      // Default get_info targets active (main) isolate
      final mainInfoRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'get_info', 'full': true},
        ),
      );
      expect(
        mainInfoRes.isError,
        isNot(isTrue),
        reason: _resultText(mainInfoRes),
      );
      final mainData = _structured(mainInfoRes);
      expect(mainData['id'], equals(mainId));
      expect(mainData['name'], equals('main'));
      expect(mainData['is_active'], isTrue);
      expect(mainData['root_lib'], contains('main.dart'));
      expect(
        (mainData['libraries'] as List<dynamic>).cast<String>(),
        anyElement(contains('main.dart')),
      );

      // Explicit get_info on worker_beta
      final betaInfoRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {
            'action': 'get_info',
            'isolate_id': betaId,
            'full': true,
          },
        ),
      );
      expect(
        betaInfoRes.isError,
        isNot(isTrue),
        reason: _resultText(betaInfoRes),
      );
      final betaData = _structured(betaInfoRes);
      expect(betaData['id'], equals(betaId));
      expect(betaData['name'], equals('worker_beta'));
      expect(betaData['is_active'], isFalse);
      expect(betaData['root_lib'], contains('worker_entry.dart'));
      expect(
        (betaData['libraries'] as List<dynamic>).cast<String>(),
        anyElement(contains('worker_entry.dart')),
      );
      expect(
        (betaData['extension_rpcs'] as List<dynamic>).cast<String>(),
        contains('ext.test.workerPing'),
      );

      // Nonexistent isolate ID error/sentinel handling
      final badInfoRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {
            'action': 'get_info',
            'isolate_id': 'isolates/99999999',
          },
        ),
      );
      expect(badInfoRes.isError, isTrue);

      // Empty isolate_id error
      final emptyInfoRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'get_info', 'isolate_id': '   '},
        ),
      );
      expect(emptyInfoRes.isError, isTrue);

      // Selecting worker_beta makes implicit get_info target worker_beta
      await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );
      final implicitBetaInfo = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'get_info'},
        ),
      );
      expect(implicitBetaInfo.isError, isNot(isTrue));
      final implicitData = _structured(implicitBetaInfo);
      expect(implicitData['id'], equals(betaId));
      expect(implicitData['is_active'], isTrue);
    });

    test(
        'pause and resume worker isolate including already-paused and already-running cases',
        () async {
      final listRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final isolates = (_structured(listRes)['isolates'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final alphaId = isolates
          .firstWhere((i) => i['name'] == 'worker_alpha')['id'] as String;

      // Resume while already running -> VM Service returns RPCError (101)
      final resumeRunningRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'resume', 'isolate_id': alphaId},
        ),
      );
      expect(resumeRunningRes.isError, isTrue);
      expect(_resultText(resumeRunningRes), contains('Failed to resume'));

      // Pause worker_alpha
      final pauseRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'pause', 'isolate_id': alphaId},
        ),
      );
      expect(pauseRes.isError, isNot(isTrue), reason: _resultText(pauseRes));
      expect(_structured(pauseRes)['paused'], isTrue);

      // Confirm pauseEvent via get_info
      final pausedInfo = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'get_info', 'isolate_id': alphaId},
        ),
      );
      expect(
        _structured(pausedInfo)['pause_event_kind'],
        equals('PauseInterrupted'),
      );

      // Pausing an already-paused isolate: check real VM behavior cleanly
      final pauseAgainRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'pause', 'isolate_id': alphaId},
        ),
      );
      // Real Dart VM may either succeed idempotently or return RPCError; ensure no unhandled crash.
      expect(pauseAgainRes.content, isNotEmpty);

      // Resume worker_alpha
      final resumeRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'resume', 'isolate_id': alphaId},
        ),
      );
      expect(resumeRes.isError, isNot(isTrue), reason: _resultText(resumeRes));
      expect(_structured(resumeRes)['resumed'], isTrue);

      // Resuming again after resume -> RPCError
      final resumeAgainRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'resume', 'isolate_id': alphaId},
        ),
      );
      expect(resumeAgainRes.isError, isTrue);

      // Implicit pause/resume on selected active worker isolate (no isolate_id)
      await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': alphaId},
        ),
      );
      final implicitPause = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'pause'},
        ),
      );
      expect(implicitPause.isError, isNot(isTrue));
      expect(_structured(implicitPause)['isolate_id'], equals(alphaId));

      final implicitResume = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'resume'},
        ),
      );
      expect(implicitResume.isError, isNot(isTrue));
      expect(_structured(implicitResume)['isolate_id'], equals(alphaId));
    });

    test(
        'active isolate routing works for evaluate_expression (with cachedLibraryId invalidation), breakpoint, and get_call_stack',
        () async {
      final listRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final isolates = (_structured(listRes)['isolates'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final mainId =
          isolates.firstWhere((i) => i['name'] == 'main')['id'] as String;
      final betaId = isolates
          .firstWhere((i) => i['name'] == 'worker_beta')['id'] as String;

      // 1. Evaluate on main isolate -> populates cachedLibraryId for main
      final evalMain = await server.callTool(
        CallToolRequest(
          name: McpTool.evaluateExpression.name,
          arguments: const {'expression': 'isolateRole'},
        ),
      );
      expect(evalMain.isError, isNot(isTrue), reason: _resultText(evalMain));
      expect(_resultText(evalMain), contains('Value: main'));
      expect(server.cachedLibraryId, isNotNull);

      // 2. Switch to worker_beta -> cachedLibraryId must be cleared and re-resolved for worker_beta
      final selectBeta = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );
      expect(selectBeta.isError, isNot(isTrue));
      expect(server.cachedLibraryId, isNull);

      final evalBeta = await server.callTool(
        CallToolRequest(
          name: McpTool.evaluateExpression.name,
          arguments: const {'expression': 'isolateRole'},
        ),
      );
      expect(evalBeta.isError, isNot(isTrue), reason: _resultText(evalBeta));
      expect(_resultText(evalBeta), contains('Value: worker_beta'));
      expect(server.cachedLibraryId, isNotNull);

      // 3. Switch back to main -> evaluates mainOnlyValue
      await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': mainId},
        ),
      );
      final evalMainOnly = await server.callTool(
        CallToolRequest(
          name: McpTool.evaluateExpression.name,
          arguments: const {'expression': 'mainOnlyValue'},
        ),
      );
      expect(evalMainOnly.isError, isNot(isTrue));
      expect(_resultText(evalMainOnly), contains('Value: 42'));

      // 4. Select worker_beta, add breakpoint in worker_entry.dart, wait for hit, inspect call stack, remove breakpoint, resume
      await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );

      final bpAddRes = await server.callTool(
        CallToolRequest(
          name: McpTool.breakpoint.name,
          arguments: {
            'action': 'add',
            'file_path': app.workerEntryFilePath,
            'line': app.workerBreakpointLine,
          },
        ),
      );
      expect(bpAddRes.isError, isNot(isTrue), reason: _resultText(bpAddRes));
      final bpId = _structured(bpAddRes)['id'] as String;

      // Poll get_info until worker_beta hits the breakpoint
      String? pauseKind;
      for (var i = 0; i < 40; i++) {
        final infoRes = await server.callTool(
          CallToolRequest(
            name: McpTool.isolate.name,
            arguments: const {'action': 'get_info'},
          ),
        );
        pauseKind = _structured(infoRes)['pause_event_kind'] as String?;
        if (pauseKind == 'PauseBreakpoint') break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(pauseKind, equals('PauseBreakpoint'));

      final stackRes = await server.callTool(
        CallToolRequest(
          name: McpTool.getCallStack.name,
          arguments: const {'full': true},
        ),
      );
      expect(stackRes.isError, isNot(isTrue), reason: _resultText(stackRes));
      final frames = (_structured(stackRes)['frames'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(frames, isNotEmpty);
      expect(
        frames.any((f) => f['function'] == 'computeWorkerValue'),
        isTrue,
      );

      // Remove breakpoint and resume worker_beta
      final bpRemoveRes = await server.callTool(
        CallToolRequest(
          name: McpTool.breakpoint.name,
          arguments: {'action': 'remove', 'breakpoint_id': bpId},
        ),
      );
      expect(bpRemoveRes.isError, isNot(isTrue));

      final resumeRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'resume'},
        ),
      );
      expect(resumeRes.isError, isNot(isTrue));
    });

    test(
        'selected worker isolate termination emits kIsolateExit and resets active isolate to main',
        () async {
      final listRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final isolates = (_structured(listRes)['isolates'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final mainId =
          isolates.firstWhere((i) => i['name'] == 'main')['id'] as String;
      final betaId = isolates
          .firstWhere((i) => i['name'] == 'worker_beta')['id'] as String;

      // Select worker_beta
      final selectRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );
      expect(selectRes.isError, isNot(isTrue));
      expect(server.activeIsolateId, equals(betaId));

      // Trigger worker_beta exit by evaluating shutdownWorker() in worker_beta
      final shutdownRes = await server.callTool(
        CallToolRequest(
          name: McpTool.evaluateExpression.name,
          arguments: const {'expression': 'shutdownWorker()'},
        ),
      );
      expect(
        shutdownRes.isError,
        isNot(isTrue),
        reason: _resultText(shutdownRes),
      );

      // Wait for kIsolateExit listener to reset activeIsolateId back to null (main)
      for (var i = 0; i < 40; i++) {
        if (server.activeIsolateId == null) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(server.activeIsolateId, isNull);
      expect(server.isolateId, equals(mainId));

      // Subsequent tool calls should seamlessly route to main without crashing
      final evalAfterExit = await server.callTool(
        CallToolRequest(
          name: McpTool.evaluateExpression.name,
          arguments: const {'expression': 'isolateRole'},
        ),
      );
      expect(
        evalAfterExit.isError,
        isNot(isTrue),
        reason: _resultText(evalAfterExit),
      );
      expect(_resultText(evalAfterExit), contains('Value: main'));

      // Explicit operations on the exited worker isolate should return error cleanly
      final exitedInfoRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'get_info', 'isolate_id': betaId},
        ),
      );
      expect(exitedInfoRes.isError, isTrue);

      final exitedPauseRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'pause', 'isolate_id': betaId},
        ),
      );
      expect(exitedPauseRes.isError, isTrue);

      final exitedResumeRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'resume', 'isolate_id': betaId},
        ),
      );
      expect(exitedResumeRes.isError, isTrue);
    });

    test('hot_restart resets activeIsolateId back to main isolate', () async {
      final listRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final isolates = (_structured(listRes)['isolates'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final mainId =
          isolates.firstWhere((i) => i['name'] == 'main')['id'] as String;
      final betaId = isolates
          .firstWhere((i) => i['name'] == 'worker_beta')['id'] as String;

      await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );
      expect(server.activeIsolateId, equals(betaId));

      final restartRes = await server.callTool(
        CallToolRequest(
          name: McpTool.hotRestart.name,
          arguments: const {},
        ),
      );
      expect(restartRes.isError, isNot(isTrue),
          reason: _resultText(restartRes));
      expect(server.activeIsolateId, isNull);
      expect(server.isolateId, equals(mainId));
    });

    test('disconnect and reconnect reset activeIsolateId to null', () async {
      final listRes = await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: const {'action': 'list'},
        ),
      );
      final isolates = (_structured(listRes)['isolates'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final mainId =
          isolates.firstWhere((i) => i['name'] == 'main')['id'] as String;
      final betaId = isolates
          .firstWhere((i) => i['name'] == 'worker_beta')['id'] as String;

      // Select worker_beta
      await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );
      expect(server.activeIsolateId, equals(betaId));

      // Disconnect
      final disconnectRes = await server.callTool(
        CallToolRequest(
          name: McpTool.connection.name,
          arguments: const {'action': 'disconnect'},
        ),
      );
      expect(disconnectRes.isError, isNot(isTrue));
      expect(server.activeIsolateId, isNull);
      expect(server.isolateId, isNull);

      // Reconnect to same VM
      final reconnectRes = await server.callTool(
        CallToolRequest(
          name: McpTool.connection.name,
          arguments: {
            'action': 'connect',
            'uri': app.vmServiceUri,
            'workspace_root': app.tempDir.path,
          },
        ),
      );
      expect(reconnectRes.isError, isNot(isTrue));
      expect(server.activeIsolateId, isNull);
      expect(server.isolateId, equals(mainId));

      // Select worker_beta again, then call connect directly while connected
      await server.callTool(
        CallToolRequest(
          name: McpTool.isolate.name,
          arguments: {'action': 'select', 'isolate_id': betaId},
        ),
      );
      expect(server.activeIsolateId, equals(betaId));

      final swapConnectRes = await server.callTool(
        CallToolRequest(
          name: McpTool.connection.name,
          arguments: {
            'action': 'connect',
            'uri': app.vmServiceUri,
            'workspace_root': app.tempDir.path,
          },
        ),
      );
      expect(swapConnectRes.isError, isNot(isTrue));
      expect(server.activeIsolateId, isNull);
      expect(server.isolateId, equals(mainId));
    });
  });
}
