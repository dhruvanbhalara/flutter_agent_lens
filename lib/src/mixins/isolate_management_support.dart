import 'dart:async';
import 'dart:io';

import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/extensions/call_tool_request_x.dart';
import 'package:flutter_agent_lens/src/mixins/vm_connection_support.dart';
import 'package:vm_service/vm_service.dart';

/// Support mixin providing multi-isolate discovery, selection, lifecycle
/// control (pause/resume), and metadata inspection.
base mixin IsolateManagementSupport
    on MCPServer, ToolsSupport, VmConnectionSupport {
  /// Registers the `isolate` management tool on the MCP server.
  void registerIsolateTools() {
    registerTool(
      Tool(
        name: McpTool.isolate.name,
        description: 'Manage Dart VM isolates. '
            'Actions: list (list all isolates and highlight active), '
            'select (switch active target isolate by isolate_id), '
            'pause (pause target or active isolate), '
            'resume (resume target or active isolate), '
            'get_info (inspect isolate metadata, libraries, and extension RPCs).',
        inputSchema: ObjectSchema(
          properties: {
            'action': StringSchema(
              description:
                  'Action to perform: list, select, pause, resume, get_info.',
            ),
            'isolate_id': StringSchema(
              description:
                  'Target isolate ID (required for select; optional for pause, resume, get_info — defaults to the active isolate).',
            ),
            'full': fullSchema(),
          },
          required: ['action'],
        ),
        annotations: ToolAnnotations(
          readOnlyHint: false,
          destructiveHint: false,
          idempotentHint: false,
        ),
      ),
      _handleIsolate,
    );
  }

  /// Dispatches `isolate` tool requests to the corresponding action handler.
  Future<CallToolResult> _handleIsolate(CallToolRequest req) {
    final service = vmService;
    if (service == null) return Future.value(notConnected());

    final action = req.strArg('action');
    if (action == null || action.isEmpty) {
      return Future.value(_errorResult('Missing required parameter: action.'));
    }

    return switch (action) {
      'list' => _handleListIsolates(req, service),
      'select' => _handleSelectIsolate(req, service),
      'pause' => _handlePauseIsolate(req, service),
      'resume' => _handleResumeIsolate(req, service),
      'get_info' => _handleGetIsolateInfo(req, service),
      _ => Future.value(_errorResult('Unknown isolate action: $action')),
    };
  }

  Future<CallToolResult> _handleListIsolates(
    CallToolRequest req,
    VmService service,
  ) async {
    try {
      final vm = await service.getVM();
      final isolates = vm.isolates ?? const <IsolateRef>[];
      final currentActiveId = isolateId;

      final md = StringBuffer();
      if (isolates.isEmpty) {
        md.writeln('No isolates found on the connected VM.');
      } else {
        md.writeln('| ID | Name | Number | System | Active |');
        md.writeln('| :--- | :--- | :--- | :--- | :--- |');
        for (final ref in isolates) {
          final id = ref.id ?? 'unknown';
          final name = ref.name ?? 'unnamed';
          final number = ref.number ?? '-';
          final isSystem = ref.isSystemIsolate ?? false;
          final isActive = ref.id != null && ref.id == currentActiveId;
          md.writeln(
            '| `$id` | `$name` | $number | $isSystem | ${isActive ? 'active' : ''} |',
          );
        }
      }

      final structuredIsolates = isolates
          .map(
            (ref) => <String, dynamic>{
              'id': ref.id,
              'name': ref.name ?? 'unnamed',
              'number': ref.number,
              'is_system_isolate': ref.isSystemIsolate ?? false,
              'is_active': ref.id != null && ref.id == currentActiveId,
            },
          )
          .toList();

      return serializeDualFormat(
        req: req,
        title: 'VM Isolates',
        markdownBody: md.toString().trim(),
        structuredData: {
          'active_isolate_id': currentActiveId,
          'count': structuredIsolates.length,
          'isolates': structuredIsolates,
        },
      );
    } on RPCError catch (e) {
      stderr.writeln('[mcp:isolate] RPCError listing isolates: $e');
      return _errorResult('Failed to list isolates: ${e.message}');
    }
  }

  Future<CallToolResult> _handleSelectIsolate(
    CallToolRequest req,
    VmService service,
  ) async {
    final targetId = req.strArg('isolate_id');
    if (targetId == null || targetId.isEmpty) {
      return _errorResult(
        'Missing required parameter: isolate_id for select action.',
      );
    }

    try {
      final vm = await service.getVM();
      final isolates = vm.isolates ?? const <IsolateRef>[];
      final match = isolates.where((i) => i.id == targetId).firstOrNull;
      if (match == null) {
        return _errorResult('Isolate not found: $targetId');
      }

      setActiveIsolate(targetId);
      final name = match.name ?? 'unnamed';
      stderr
          .writeln('[mcp:isolate] Selected active isolate: $targetId ($name)');

      return serializeDualFormat(
        req: req,
        title: 'Isolate Selected',
        markdownBody: 'Active isolate switched to `$targetId` (`$name`).',
        structuredData: {
          'active_isolate_id': targetId,
          'name': name,
        },
      );
    } on RPCError catch (e) {
      stderr.writeln('[mcp:isolate] RPCError selecting isolate $targetId: $e');
      return _errorResult('Failed to select isolate $targetId: ${e.message}');
    }
  }

  Future<CallToolResult> _handlePauseIsolate(
    CallToolRequest req,
    VmService service,
  ) {
    return _executeIsolateStateChange(
      req: req,
      operation: service.pause,
      verbPast: 'Paused',
      verbPresent: 'pausing',
      verbInfinitive: 'pause',
      title: 'Isolate Paused',
      stateKey: 'paused',
    );
  }

  Future<CallToolResult> _handleResumeIsolate(
    CallToolRequest req,
    VmService service,
  ) {
    return _executeIsolateStateChange(
      req: req,
      operation: service.resume,
      verbPast: 'Resumed',
      verbPresent: 'resuming',
      verbInfinitive: 'resume',
      title: 'Isolate Resumed',
      stateKey: 'resumed',
    );
  }

  Future<CallToolResult> _executeIsolateStateChange({
    required CallToolRequest req,
    required Future<Success> Function(String isolateId) operation,
    required String verbPast,
    required String verbPresent,
    required String verbInfinitive,
    required String title,
    required String stateKey,
  }) async {
    final resolved = _resolveTargetIsolateId(req);
    if (resolved.error != null) return resolved.error!;
    final targetId = resolved.isolateId!;

    try {
      await operation(targetId);
      stderr.writeln('[mcp:isolate] $verbPast isolate: $targetId');

      return serializeDualFormat(
        req: req,
        title: title,
        markdownBody: '$verbPast isolate `$targetId`.',
        structuredData: {
          'isolate_id': targetId,
          stateKey: true,
        },
      );
    } on SentinelException catch (e) {
      stderr.writeln(
        '[mcp:isolate] Sentinel $verbPresent isolate $targetId: $e',
      );
      return _errorResult('Isolate $targetId is no longer available: $e');
    } on RPCError catch (e) {
      stderr.writeln(
        '[mcp:isolate] RPCError $verbPresent isolate $targetId: $e',
      );
      return _errorResult(
        'Failed to $verbInfinitive isolate $targetId: ${e.message}',
      );
    }
  }

  Future<CallToolResult> _handleGetIsolateInfo(
    CallToolRequest req,
    VmService service,
  ) async {
    final resolved = _resolveTargetIsolateId(req);
    if (resolved.error != null) return resolved.error!;
    final targetId = resolved.isolateId!;

    try {
      final isolate = await service.getIsolate(targetId);
      final resolvedId = isolate.id ?? targetId;
      final name = isolate.name ?? 'unnamed';
      final number = isolate.number;
      final isSystem = isolate.isSystemIsolate ?? false;
      final isActive = resolvedId == isolateId;
      final runnable = isolate.runnable ?? false;
      final pauseEventKind = isolate.pauseEvent?.kind;
      final rootLibUri = isolate.rootLib?.uri;
      final libraries = (isolate.libraries ?? const <LibraryRef>[])
          .map((lib) => lib.uri ?? lib.id ?? 'unknown')
          .toList();
      final extensionRpcs = isolate.extensionRPCs ?? const <String>[];

      final md = StringBuffer()
        ..writeln('- **ID:** `$resolvedId`')
        ..writeln('- **Name:** `$name`')
        ..writeln('- **Number:** ${number ?? '-'}')
        ..writeln('- **Active:** $isActive')
        ..writeln('- **System Isolate:** $isSystem')
        ..writeln('- **Runnable:** $runnable')
        ..writeln('- **Pause Event:** ${pauseEventKind ?? 'unknown'}')
        ..writeln('- **Root Library:** `${rootLibUri ?? 'none'}`')
        ..writeln('- **Extension RPCs (${extensionRpcs.length}):**');

      if (extensionRpcs.isEmpty) {
        md.writeln('  - *(none)*');
      } else {
        for (final rpc in extensionRpcs) {
          md.writeln('  - `$rpc`');
        }
      }

      md.writeln('- **Libraries (${libraries.length}):**');
      if (libraries.isEmpty) {
        md.writeln('  - *(none)*');
      } else {
        for (final lib in libraries) {
          md.writeln('  - `$lib`');
        }
      }

      return serializeDualFormat(
        req: req,
        title: 'Isolate Info: $name',
        markdownBody: md.toString().trim(),
        structuredData: {
          'id': resolvedId,
          'name': name,
          'number': number,
          'is_system_isolate': isSystem,
          'is_active': isActive,
          'runnable': runnable,
          'pause_event_kind': pauseEventKind,
          'root_lib': rootLibUri,
          'extension_rpcs': extensionRpcs,
          'libraries': libraries,
        },
      );
    } on SentinelException catch (e) {
      stderr.writeln(
        '[mcp:isolate] Sentinel getting info for isolate $targetId: $e',
      );
      return _errorResult('Isolate $targetId is no longer available: $e');
    } on RPCError catch (e) {
      stderr.writeln(
        '[mcp:isolate] RPCError getting info for isolate $targetId: $e',
      );
      return _errorResult(
        'Failed to get info for isolate $targetId: ${e.message}',
      );
    }
  }

  ({String? isolateId, CallToolResult? error}) _resolveTargetIsolateId(
    CallToolRequest req,
  ) {
    final explicitId = req.strArg('isolate_id');
    if (explicitId != null && explicitId.trim().isEmpty) {
      return (
        isolateId: null,
        error: _errorResult('Parameter isolate_id must not be empty.'),
      );
    }
    final targetId = explicitId ?? isolateId;
    if (targetId == null || targetId.isEmpty) {
      return (isolateId: null, error: notConnected());
    }
    return (isolateId: targetId, error: null);
  }

  CallToolResult _errorResult(String message) {
    return CallToolResult(
      content: [TextContent(text: message)],
      isError: true,
    );
  }
}
