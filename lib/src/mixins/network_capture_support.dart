import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dart_mcp/server.dart';
import 'package:flutter_agent_lens/src/enums/mcp_tool.dart';
import 'package:flutter_agent_lens/src/enums/network_sort_by.dart';
import 'package:flutter_agent_lens/src/extensions/call_tool_request_x.dart';
import 'package:flutter_agent_lens/src/mixins/vm_connection_support.dart';
import 'package:flutter_agent_lens/src/utils/safe_sampling_window.dart';
import 'package:flutter_agent_lens/src/utils/string_utils.dart';

/// Support mixin providing tools for capturing and analyzing HTTP traffic details.
base mixin NetworkCaptureSupport
    on MCPServer, ToolsSupport, VmConnectionSupport {
  /// Whether the network capture session is statefully active.
  bool isCapturingNetwork = false;

  /// Timestamp in milliseconds when the network capture session was started.
  int? networkCaptureStartTime;

  /// Set of request IDs that were already present when network capture started.
  final Set<String> _initialRequestIds = {};

  /// Registers network capture tools.
  void registerNetworkTools() {
    registerTool(
      Tool(
        name: McpTool.network.name,
        description:
            'Manage HTTP network capture. '
            'Actions: start (begin capture), stop (end and get report), '
            'get_profile (read HTTP request history), '
            'watch (capture and report HTTP traffic over a duration window), '
            'get_request_details (inspect full headers, cookies, timing, and body for a request).',
        inputSchema: ObjectSchema(
          properties: {
            'action': StringSchema(
              description:
                  'Action to perform: start, stop, get_profile, watch, get_request_details.',
            ),
            'requestId': StringSchema(
              description:
                  'Request ID to inspect for get_request_details action.',
            ),
            'sortBy': StringSchema(
              description: 'Sort by: time, duration, size (for stop action).',
            ),
            'duration_seconds': durationSchema(defaultValue: 5.0),
            'slow_threshold_ms': IntegerSchema(
              description:
                  'Threshold in milliseconds to flag slow requests for watch action (default: 500).',
            ),
            'include_details': BooleanSchema(
              description:
                  'Whether to include full request/response headers, cookies, and bodies for returned requests (default: false).',
            ),
            'includeRawResponse': BooleanSchema(
              description:
                  'Whether to include the raw JSON-RPC response in structured data.',
            ),
            'limit': limitSchema(defaultValue: 30),
            'full': fullSchema(),
          },
          required: ['action'],
        ),
        annotations: ToolAnnotations(
          readOnlyHint: false,
          destructiveHint: false,
        ),
      ),
      _handleNetwork,
    );
  }

  Map<String, dynamic> _sanitizeRequest(Map<dynamic, dynamic> r) {
    final sanitized = Map<String, dynamic>.from(r);
    if (sanitized['request'] is Map) {
      sanitized['request'] = Map<String, dynamic>.from(
        sanitized['request'] as Map,
      );
    }
    if (sanitized['response'] is Map) {
      sanitized['response'] = Map<String, dynamic>.from(
        sanitized['response'] as Map,
      );
    }
    return sanitized;
  }

  Future<List<Map<String, dynamic>>> _getHttpRequests() async {
    final vm = vmService;
    if (vm == null || isolateId == null) return const [];
    try {
      final response = await vm.callServiceExtension(
        'ext.dart.io.getHttpProfile',
        isolateId: isolateId,
      );
      final jsonMap = response.json ?? {};
      final rawResult = jsonMap['result'];
      Map<String, dynamic> result;
      if (rawResult is String) {
        result = jsonDecode(rawResult) as Map<String, dynamic>;
      } else if (rawResult is Map) {
        result = Map<String, dynamic>.from(rawResult);
      } else if (jsonMap.containsKey('requests')) {
        result = jsonMap;
      } else {
        result = {};
      }
      final rawRequests = result['requests'] as List<dynamic>? ?? [];
      final allRequests = <Map<String, dynamic>>[];
      for (final r in rawRequests) {
        if (r is Map) {
          allRequests.add(_sanitizeRequest(r));
        }
      }
      return allRequests;
    } catch (e) {
      stderr.writeln('[mcp:network] Error fetching HTTP requests: $e');
      return const [];
    }
  }

  /// Disposes active stream subscriptions and clears stateful captured requests.
  Future<void> cleanupNetworkCapture() async {
    isCapturingNetwork = false;
    networkCaptureStartTime = null;
    _initialRequestIds.clear();
    if (vmService != null && isolateId != null) {
      try {
        await vmService!.callServiceExtension(
          'ext.dart.io.httpEnableTimelineLogging',
          isolateId: isolateId!,
          args: {'enabled': 'false'},
        );
      } catch (_) {}
    }
  }

  /// Clears the HTTP profile to prevent unbounded memory growth in the target VM.
  Future<void> _clearHttpProfile() async {
    if (vmService != null && isolateId != null) {
      try {
        await vmService!.callServiceExtension(
          'ext.dart.io.clearHttpProfile',
          isolateId: isolateId!,
        );
      } catch (e) {
        stderr.writeln('[mcp:network] Error clearing HTTP profile: $e');
      }
    }
  }

  /// Helper to check if http profiling is supported.
  Future<bool> _checkHttpProfileSupport() async {
    final vm = vmService;
    if (vm == null || isolateId == null) return false;
    try {
      final isolate = await vm.getIsolate(isolateId!);
      final rpcs = isolate.extensionRPCs ?? [];
      return rpcs.contains('ext.dart.io.getHttpProfile');
    } catch (e) {
      stderr.writeln('[mcp:network] Warning checking HTTP profile support: $e');
      return true; // Fallback to true, let the actual call fail if unsupported
    }
  }

  CallToolResult _getUnsupportedError() {
    return CallToolResult(
      content: [
        TextContent(
          text:
              'Network profiling via the Dart VM Service is not supported on this platform/runtime (e.g., Flutter Web/Wasm).\n\n'
              "Web/Wasm applications execute network calls using the browser's native APIs (fetch/XHR). "
              "Please use your browser's Developer Tools (F12 -> Network tab) to inspect API calls.",
        ),
      ],
      isError: true,
    );
  }

  /// Handles the get_network_profile tool request.
  Future<CallToolResult> _handleGetNetworkProfile(CallToolRequest req) async {
    stderr.writeln('[mcp:network_profile] Fetching HTTP profile...');
    if (vmService == null) return notConnected();

    if (!await _checkHttpProfileSupport()) {
      return _getUnsupportedError();
    }

    final limit = req.limitArg(defaultValue: 30);
    var allFetched = await _getHttpRequests();
    // Return only the most recent `limit` requests if limit is present
    if (limit != null && allFetched.length > limit) {
      allFetched = allFetched.sublist(allFetched.length - limit);
    }
    stderr.writeln('[mcp:network_profile] Found ${allFetched.length} requests');
    final formattedRequests = <Map<String, dynamic>>[];
    final md = StringBuffer('Network HTTP Profile History\n\n');

    if (allFetched.isEmpty) {
      md.writeln('No network requests recorded.');
    } else {
      md.writeln(
        '| ID | Method | URI | Status | Duration | Req Size | Res Size | Start Time |',
      );
      md.writeln('| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |');

      for (final reqMap in allFetched) {
        final id = reqMap['id']?.toString() ?? 'N/A';
        final method = reqMap['method']?.toString() ?? 'N/A';
        final uri = reqMap['uri']?.toString() ?? 'N/A';

        final requestData = reqMap['request'] as Map<String, dynamic>?;
        final responseData = reqMap['response'] as Map<String, dynamic>?;

        final statusCode = responseData?['statusCode']?.toString() ?? 'Pending';

        final startTimeUs = reqMap['startTime'] as int?;
        final endTimeUs = reqMap['endTime'] as int?;
        String durationStr = 'Pending';
        if (startTimeUs != null && endTimeUs != null) {
          final durationMs = (endTimeUs - startTimeUs) / 1000.0;
          durationStr = '${durationMs.toStringAsFixed(1)} ms';
        }

        String startTimeStr = 'Unknown';
        if (startTimeUs != null) {
          final dt = DateTime.fromMicrosecondsSinceEpoch(startTimeUs);
          startTimeStr = dt.toIso8601String().split('T').last.substring(0, 12);
        }

        final reqSize = requestData?['contentLength'] ?? 0;
        final resSize = responseData?['contentLength'] ?? 0;
        final displayUri = uri.length > 50 ? '${uri.substring(0, 47)}...' : uri;

        md.writeln(
          '| `$id` | $method | `$displayUri` | `$statusCode` | $durationStr | $reqSize B | $resSize B | $startTimeStr |',
        );

        final reqEntry = <String, dynamic>{
          'id': id,
          'method': method,
          'uri': uri,
          'statusCode': statusCode,
          'duration_ms': startTimeUs != null && endTimeUs != null
              ? (endTimeUs - startTimeUs) / 1000.0
              : null,
          'request_size_bytes': reqSize,
          'response_size_bytes': resSize,
          'start_time': startTimeStr,
        };

        final includeDetails =
            req.arg<bool>('include_details') ??
            req.arg<bool>('includeDetails') ??
            false;
        if (includeDetails && id != 'N/A') {
          final details = await _fetchRequestDetailsMap(id);
          if (details != null) {
            reqEntry['details'] = details;
          }
        }

        formattedRequests.add(reqEntry);
      }
    }

    final includeRawResponse = req.arg<bool>('includeRawResponse') ?? false;
    return serializeDualFormat(
      req: req,
      title: 'Network Diagnostics Report',
      markdownBody: md.toString(),
      structuredData: {
        'total_requests': allFetched.length,
        'requests': formattedRequests,
        if (includeRawResponse) 'raw_response': allFetched,
      },
    );
  }

  /// Handles the start_network_capture tool request.
  Future<CallToolResult> _handleStartNetworkCapture(CallToolRequest req) async {
    if (isCapturingNetwork) {
      return CallToolResult(
        content: [
          TextContent(
            text:
                'Already capturing network traffic. Call the `network` tool with action: `stop` first.',
          ),
        ],
        isError: true,
      );
    }

    if (!await _checkHttpProfileSupport()) {
      return _getUnsupportedError();
    }

    stderr.writeln('[mcp:network_capture] Starting network capture...');
    isCapturingNetwork = true;
    networkCaptureStartTime = DateTime.now().millisecondsSinceEpoch;
    _initialRequestIds.clear();

    // Always clear the profile when starting a fresh capturing session or watch
    await _clearHttpProfile();

    try {
      await vmService!.callServiceExtension(
        'ext.dart.io.httpEnableTimelineLogging',
        isolateId: isolateId!,
        args: {'enabled': 'true'},
      );
    } catch (e) {
      stderr.writeln('[mcp:network] Error enabling HTTP timeline logging: $e');
    }

    // Capture the snapshot of request IDs present at start
    final currentRequests = await _getHttpRequests();
    for (final r in currentRequests) {
      final id = r['id']?.toString();
      if (id != null) {
        _initialRequestIds.add(id);
      }
    }

    return CallToolResult(
      content: [
        TextContent(
          text:
              'Network capture started. Use the app to trigger API calls, then call the `network` tool with action: `stop` to see the results.',
        ),
      ],
    );
  }

  /// Handles the stop_network_capture tool request.
  Future<CallToolResult> _handleStopNetworkCapture(CallToolRequest req) async {
    if (!isCapturingNetwork) {
      return CallToolResult(
        content: [
          TextContent(
            text:
                'Not capturing network traffic. Call the `network` tool with action: `start` first.',
          ),
        ],
        isError: true,
      );
    }

    if (!await _checkHttpProfileSupport()) {
      return _getUnsupportedError();
    }

    final sortByStr = req.arg<String>('sortBy') ?? 'time';
    final sortBy = NetworkSortBy.fromString(sortByStr);

    stderr.writeln('[mcp:network_capture] Stopping network capture...');
    isCapturingNetwork = false;

    final start =
        networkCaptureStartTime ?? DateTime.now().millisecondsSinceEpoch;
    final durationMs = DateTime.now().millisecondsSinceEpoch - start;

    // Fetch the new profile and filter out requests present at start
    final currentRequests = await _getHttpRequests();
    final allRequests = <Map<String, dynamic>>[];
    for (final r in currentRequests) {
      final id = r['id']?.toString();
      if (id != null && !_initialRequestIds.contains(id)) {
        allRequests.add(r);
      }
    }
    _initialRequestIds.clear();

    if (allRequests.isEmpty) {
      return CallToolResult(
        content: [
          TextContent(
            text:
                'Captured for ${(durationMs / 1000.0).toStringAsFixed(1)}s - no HTTP requests detected.\n\n'
                'This can happen if:\n'
                "- The app didn't make any network calls during capture\n"
                '- HTTP timeline logging is not supported in this Flutter version\n\n'
                'Try making the app load data (e.g. pull to refresh, navigate to a new screen).',
          ),
        ],
      );
    }

    // Sort requests
    if (sortBy == NetworkSortBy.duration) {
      allRequests.sort((a, b) {
        final startA = a['startTime'] as int?;
        final endA = a['endTime'] as int?;
        final startB = b['startTime'] as int?;
        final endB = b['endTime'] as int?;
        final durA = (startA != null && endA != null) ? (endA - startA) : 0;
        final durB = (startB != null && endB != null) ? (endB - startB) : 0;
        return durB.compareTo(durA);
      });
    } else if (sortBy == NetworkSortBy.size) {
      allRequests.sort((a, b) {
        final resSizeA =
            (a['response'] as Map<String, dynamic>?)?['contentLength']
                as int? ??
            0;
        final resSizeB =
            (b['response'] as Map<String, dynamic>?)?['contentLength']
                as int? ??
            0;
        return resSizeB.compareTo(resSizeA);
      });
    } else {
      allRequests.sort((a, b) {
        final startA = a['startTime'] as int? ?? 0;
        final startB = b['startTime'] as int? ?? 0;
        return startA.compareTo(startB);
      });
    }

    final summary = _NetworkTrafficSummary(allRequests);

    final output = [
      'NETWORK TRAFFIC REPORT',
      '',
      'SUMMARY',
      'Captured for ${(durationMs / 1000.0).toStringAsFixed(1)}s',
      'Total requests: ${allRequests.length}',
      'Completed: ${summary.completedRequests.length} | Failed: ${summary.failedRequests.length} | Pending: ${summary.pendingRequests.length}',
      'Total response size: ${formatBytes(summary.totalSize)}',
      'Average response time: ${_NetworkTrafficSummary.formatDuration(summary.avgDuration)}',
      'Slowest request: ${_NetworkTrafficSummary.formatDuration(summary.maxDuration)}',
      '',
      'REQUESTS',
    ];

    final formattedRequests = <Map<String, dynamic>>[];

    for (final reqMap in allRequests) {
      final id = reqMap['id']?.toString() ?? 'N/A';
      final method = reqMap['method']?.toString() ?? 'GET';
      final uri = reqMap['uri']?.toString() ?? 'unknown';
      final requestData = reqMap['request'] as Map<String, dynamic>?;
      final responseData = reqMap['response'] as Map<String, dynamic>?;

      final startUs = reqMap['startTime'] as int?;
      final endUs = reqMap['endTime'] as int?;
      final durationVal = (startUs != null && endUs != null)
          ? (endUs - startUs) / 1000.0
          : null;
      final durationStr = durationVal != null
          ? _NetworkTrafficSummary.formatDuration(durationVal)
          : 'pending...';

      final statusSymbol = switch (reqMap) {
        {'error': final err} when err != null => '[ERROR] $err',
        {'response': {'statusCode': final int code}} => switch (code) {
          >= 400 => '[ERROR] $code',
          >= 300 => '[WARN]  $code',
          _ => '[OK]    $code',
        },
        _ => '[PENDING]',
      };

      final reqSize = (requestData?['contentLength'] as int?) ?? 0;
      final resSize = (responseData?['contentLength'] as int?) ?? 0;
      final displayUri = uri.length > 50 ? '${uri.substring(0, 47)}...' : uri;

      output.add(
        '$statusSymbol $method $durationStr | ${formatBytes(resSize)} | $displayUri',
      );

      final reqEntry = <String, dynamic>{
        'id': id,
        'method': method,
        'uri': uri,
        'statusCode': responseData?['statusCode'] ?? 'Pending',
        'duration_ms': durationVal,
        'request_size_bytes': reqSize,
        'response_size_bytes': resSize,
      };

      final includeDetails =
          req.arg<bool>('include_details') ??
          req.arg<bool>('includeDetails') ??
          false;
      if (includeDetails && id != 'N/A') {
        final details = await _fetchRequestDetailsMap(id);
        if (details != null) {
          reqEntry['details'] = details;
        }
      }

      formattedRequests.add(reqEntry);
    }

    final slowRequests = summary.completedRequests.where((r) {
      final startUs = r['startTime'] as int? ?? 0;
      final endUs = r['endTime'] as int? ?? 0;
      return (endUs - startUs) > 2000000;
    }).toList();

    final largeResponses = summary.completedRequests.where((r) {
      final responseData = r['response'] as Map<String, dynamic>?;
      final len = responseData?['contentLength'] as int? ?? 0;
      return len > 500000;
    }).toList();

    if (slowRequests.isNotEmpty ||
        largeResponses.isNotEmpty ||
        summary.failedRequests.isNotEmpty) {
      output.add('');
      output.add('CONCERNS');
      for (final r in slowRequests.take(3)) {
        final startUs = r['startTime'] as int? ?? 0;
        final endUs = r['endTime'] as int? ?? 0;
        final dur = (endUs - startUs) / 1000.0;
        output.add(
          '- SLOW: ${r['method']} ${r['uri']} took ${_NetworkTrafficSummary.formatDuration(dur)}',
        );
      }
      for (final r in largeResponses.take(3)) {
        final responseData = r['response'] as Map<String, dynamic>?;
        final len = responseData?['contentLength'] as int? ?? 0;
        output.add(
          '- LARGE: ${r['method']} ${r['uri']} returned ${formatBytes(len)}',
        );
      }
      for (final r in summary.failedRequests.take(3)) {
        final error = r['error']?.toString();
        final responseData = r['response'] as Map<String, dynamic>?;
        final statusCode = responseData?['statusCode']?.toString();
        output.add(
          '- ERROR: ${r['method']} ${r['uri']} - ${error ?? "Status Code $statusCode"}',
        );
      }
    }

    final includeRawResponse = req.arg<bool>('includeRawResponse') ?? false;
    return serializeDualFormat(
      req: req,
      title: 'Network Traffic Report',
      markdownBody: output.join('\n'),
      structuredData: {
        'duration_ms': durationMs,
        'total_requests': allRequests.length,
        'requests': formattedRequests,
        if (includeRawResponse) 'raw_response': allRequests,
      },
    );
  }

  /// Fetches detailed request and response headers, cookies, and bodies for a request ID.
  Future<Map<String, dynamic>?> _fetchRequestDetailsMap(
    String requestId,
  ) async {
    final vm = vmService;
    final isoId = isolateId;
    if (vm == null || isoId == null) return null;
    try {
      final response = await vm.callServiceExtension(
        'ext.dart.io.getHttpProfileRequest',
        isolateId: isoId,
        args: {'id': requestId},
      );
      final jsonMap = response.json ?? {};
      final rawResult = jsonMap['result'];
      Map<String, dynamic>? targetRequest;
      if (rawResult is Map) {
        targetRequest = _sanitizeRequest(rawResult);
      } else if (jsonMap.containsKey('request')) {
        targetRequest = _sanitizeRequest(jsonMap);
      }
      if (targetRequest == null) return null;

      final rawReq = targetRequest['request'];
      final reqData = rawReq is Map ? Map<String, dynamic>.from(rawReq) : null;
      final rawRes = targetRequest['response'];
      final resData = rawRes is Map ? Map<String, dynamic>.from(rawRes) : null;

      return {
        'request_headers': reqData?['headers'] ?? <String, dynamic>{},
        'request_cookies': reqData?['cookies'] ?? <dynamic>[],
        'request_body': reqData?['body'],
        'response_headers': resData?['headers'] ?? <String, dynamic>{},
        'response_cookies': resData?['cookies'] ?? <dynamic>[],
        'response_body': resData?['body'],
      };
    } catch (_) {
      return null;
    }
  }

  /// Handles the get_request_details tool request.
  Future<CallToolResult> _handleGetHttpRequestDetails(
    CallToolRequest req,
  ) async {
    final requestId =
        req.arg<String>('requestId') ?? req.arg<String>('request_id');

    if (vmService == null) return notConnected();

    if (!await _checkHttpProfileSupport()) {
      return _getUnsupportedError();
    }

    Map<String, dynamic>? targetRequest;
    final vm = vmService!;
    final isoId = isolateId!;

    // If requestId is specified, try fetching that specific request via ext.dart.io.getHttpProfileRequest
    if (requestId != null && requestId.isNotEmpty && requestId != 'latest') {
      stderr.writeln(
        '[mcp:network_details] Fetching request details for ID $requestId...',
      );
      try {
        final response = await vm.callServiceExtension(
          'ext.dart.io.getHttpProfileRequest',
          isolateId: isoId,
          args: {'id': requestId},
        );
        final jsonMap = response.json ?? {};
        final rawResult = jsonMap['result'];
        if (rawResult is Map) {
          targetRequest = _sanitizeRequest(rawResult);
        } else if (jsonMap.containsKey('request')) {
          targetRequest = _sanitizeRequest(jsonMap);
        }
      } catch (_) {}
    }

    // Fallback: search getHttpProfile list (or pick the latest request if requestId is missing/latest)
    if (targetRequest == null) {
      final allRequests = await _getHttpRequests();
      if (allRequests.isNotEmpty) {
        if (requestId == null || requestId.isEmpty || requestId == 'latest') {
          stderr.writeln(
            '[mcp:network_details] Auto-selecting most recent HTTP request...',
          );
          targetRequest = allRequests.last;
        } else {
          for (final r in allRequests) {
            if (r['id']?.toString() == requestId) {
              targetRequest = r;
              break;
            }
          }
        }
      }
    }

    if (targetRequest == null) {
      final msg =
          (requestId == null || requestId.isEmpty || requestId == 'latest')
          ? 'No HTTP requests recorded in VM profile history.'
          : 'Request with ID `$requestId` was not found.';
      return CallToolResult(content: [TextContent(text: msg)], isError: true);
    }

    final id = targetRequest['id']?.toString() ?? requestId;
    final method = targetRequest['method']?.toString() ?? 'N/A';
    final uri = targetRequest['uri']?.toString() ?? 'N/A';

    final rawReq = targetRequest['request'];
    final reqData = rawReq is Map ? Map<String, dynamic>.from(rawReq) : null;
    final rawRes = targetRequest['response'];
    final resData = rawRes is Map ? Map<String, dynamic>.from(rawRes) : null;

    final statusCode = resData?['statusCode']?.toString() ?? 'Pending';
    final reasonPhrase = resData?['reasonPhrase']?.toString() ?? '';
    final statusStr = reasonPhrase.isNotEmpty
        ? '$statusCode $reasonPhrase'
        : statusCode;

    final startUs = targetRequest['startTime'] as int?;
    final endUs = targetRequest['endTime'] as int?;
    String durationStr = 'Pending';
    double? durationMs;
    if (startUs != null && endUs != null) {
      durationMs = (endUs - startUs) / 1000.0;
      durationStr = '${durationMs.toStringAsFixed(1)} ms';
    }

    String startTimeStr = 'Unknown';
    if (startUs != null) {
      final dt = DateTime.fromMicrosecondsSinceEpoch(startUs);
      startTimeStr = dt.toIso8601String();
    }

    final rawReqHeaders = reqData?['headers'];
    final reqHeaders = rawReqHeaders is Map
        ? Map<String, dynamic>.from(rawReqHeaders)
        : <String, dynamic>{};
    final rawResHeaders = resData?['headers'];
    final resHeaders = rawResHeaders is Map
        ? Map<String, dynamic>.from(rawResHeaders)
        : <String, dynamic>{};
    final reqCookies = reqData?['cookies'] as List<dynamic>? ?? [];
    final resCookies = resData?['cookies'] as List<dynamic>? ?? [];

    final reqBodyRaw = reqData?['body'];
    final resBodyRaw = resData?['body'];

    String formatBody(dynamic raw) {
      if (raw == null) return 'N/A';
      if (raw is String) {
        try {
          final parsed = jsonDecode(raw);
          return const JsonEncoder.withIndent('  ').convert(parsed);
        } catch (_) {
          return raw;
        }
      }
      if (raw is Map || raw is List) {
        return const JsonEncoder.withIndent('  ').convert(raw);
      }
      return raw.toString();
    }

    final md = StringBuffer();
    md.writeln('HTTP Request Details $id');
    md.writeln('Method: $method');
    md.writeln('URI: $uri');
    md.writeln('Status: $statusStr');
    md.writeln('Duration: $durationStr');
    md.writeln('Start Time: $startTimeStr');

    final error = targetRequest['error']?.toString();
    if (error != null && error.isNotEmpty) {
      md.writeln('Error: $error');
    }

    if (reqHeaders.isNotEmpty) {
      md.writeln('Request Headers:');
      reqHeaders.forEach((k, v) => md.writeln('$k: $v'));
    }

    if (reqCookies.isNotEmpty) {
      md.writeln('Request Cookies:');
      for (final c in reqCookies) {
        md.writeln(c.toString());
      }
    }

    final isFull = req.isFull;
    final maxBodyLength = req.maxBodyLengthArg() ?? 5000;

    final formattedReqBody = truncateString(
      formatBody(reqBodyRaw),
      maxLength: maxBodyLength,
      full: isFull,
    );
    if (formattedReqBody != 'N/A' && formattedReqBody.isNotEmpty) {
      md.writeln('Request Body:');
      md.writeln(formattedReqBody);
    }

    if (resHeaders.isNotEmpty) {
      md.writeln('Response Headers:');
      resHeaders.forEach((k, v) => md.writeln('$k: $v'));
    }

    if (resCookies.isNotEmpty) {
      md.writeln('Response Cookies:');
      for (final c in resCookies) {
        md.writeln(c.toString());
      }
    }

    final formattedResBody = truncateString(
      formatBody(resBodyRaw),
      maxLength: maxBodyLength,
      full: isFull,
    );
    if (formattedResBody != 'N/A' && formattedResBody.isNotEmpty) {
      md.writeln('Response Body:');
      md.writeln(formattedResBody);
    }

    return serializeDualFormat(
      req: req,
      maxTextLength: isFull ? 50000 : (maxBodyLength * 2) + 2000,
      title: 'HTTP Request Details $id',
      markdownBody: md.toString(),
      structuredData: {
        'id': id,
        'method': method,
        'uri': uri,
        'statusCode': statusCode,
        'reasonPhrase': reasonPhrase,
        'duration_ms': durationMs,
        'startTime': startTimeStr,
        'error': error,
        'request': {
          'headers': reqHeaders,
          'cookies': reqCookies,
          'body': reqBodyRaw is String
              ? truncateString(
                  reqBodyRaw,
                  maxLength: maxBodyLength,
                  full: isFull,
                )
              : reqBodyRaw,
        },
        'response': {
          'headers': resHeaders,
          'cookies': resCookies,
          'body': resBodyRaw is String
              ? truncateString(
                  resBodyRaw,
                  maxLength: maxBodyLength,
                  full: isFull,
                )
              : resBodyRaw,
        },
      },
    );
  }

  /// Handles watching live network traffic over a specified duration window.
  Future<CallToolResult> _handleWatchNetwork(CallToolRequest req) async {
    if (vmService == null) return notConnected();

    if (!await _checkHttpProfileSupport()) {
      return _getUnsupportedError();
    }

    if (isCapturingNetwork) {
      return CallToolResult(
        content: [
          TextContent(
            text:
                'Already statefully capturing network traffic. Call network action `stop` first.',
          ),
        ],
        isError: true,
      );
    }

    final rawDuration = req.arg<num>('duration_seconds') ?? 5;
    final duration = rawDuration.toInt().clamp(1, 30);
    final slowThresholdMs = (req.arg<num>('slow_threshold_ms'))?.toInt() ?? 500;

    stderr.writeln(
      '[mcp:watch_network] Watching network traffic for ${duration}s (slow threshold: ${slowThresholdMs}ms)...',
    );

    // Watch captures a specific time window, always start clean
    await _clearHttpProfile();

    // Capture initial requests snapshot
    final initialRequests = await _getHttpRequests();
    final initialIds = <String>{
      for (final r in initialRequests)
        if (r['id'] != null) r['id'].toString(),
    };

    try {
      await vmService!.callServiceExtension(
        'ext.dart.io.httpEnableTimelineLogging',
        isolateId: isolateId!,
        args: {'enabled': 'true'},
      );
    } catch (e) {
      stderr.writeln(
        '[mcp:watch_network] Error enabling HTTP timeline logging: $e',
      );
    }

    final samplingResult = await safeSamplingWindow(
      vmService: vmService,
      duration: Duration(seconds: duration),
    );

    final currentRequests = await _getHttpRequests();
    final newRequests = <Map<String, dynamic>>[];
    for (final r in currentRequests) {
      final id = r['id']?.toString();
      if (id != null && !initialIds.contains(id)) {
        newRequests.add(r);
      }
    }

    try {
      await vmService!.callServiceExtension(
        'ext.dart.io.httpEnableTimelineLogging',
        isolateId: isolateId!,
        args: {'enabled': 'false'},
      );
    } catch (_) {}

    final summary = _NetworkTrafficSummary(newRequests);

    final slowRequests = summary.completedRequests.where((r) {
      final startUs = r['startTime'] as int? ?? 0;
      final endUs = r['endTime'] as int? ?? 0;
      final durMs = (endUs - startUs) / 1000.0;
      return durMs > slowThresholdMs;
    }).toList();

    final formattedRequests = <Map<String, dynamic>>[];
    final warningBuffer = StringBuffer();
    writeSamplingWarningIfInterrupted(
      samplingResult,
      warningBuffer,
      requestedSeconds: duration,
      dataName: 'network requests',
    );

    final output = <String>[
      if (warningBuffer.isNotEmpty) warningBuffer.toString().trimRight(),
      'LIVE NETWORK WATCH REPORT ($duration s window)',
      '',
      'SUMMARY',
      'Captured for ${duration}s',
      'Total requests: ${newRequests.length}',
      'Completed: ${summary.completedRequests.length} | Failed: ${summary.failedRequests.length} | Pending: ${summary.pendingRequests.length}',
      'Total response size: ${formatBytes(summary.totalSize)}',
      'Average response time: ${_NetworkTrafficSummary.formatDuration(summary.avgDuration)}',
      'Slowest request: ${_NetworkTrafficSummary.formatDuration(summary.maxDuration)}',
      'Requests exceeding threshold (${slowThresholdMs}ms): ${slowRequests.length}',
      '',
      'REQUESTS',
    ];

    if (newRequests.isEmpty) {
      output.add('No network requests detected during the $duration s window.');
    } else {
      for (final reqMap in newRequests) {
        final id = reqMap['id']?.toString() ?? 'N/A';
        final method = reqMap['method']?.toString() ?? 'GET';
        final uri = reqMap['uri']?.toString() ?? 'unknown';
        final requestData = reqMap['request'] as Map<String, dynamic>?;
        final responseData = reqMap['response'] as Map<String, dynamic>?;

        final startUs = reqMap['startTime'] as int?;
        final endUs = reqMap['endTime'] as int?;
        final durationVal = (startUs != null && endUs != null)
            ? (endUs - startUs) / 1000.0
            : null;
        final durationStr = durationVal != null
            ? _NetworkTrafficSummary.formatDuration(durationVal)
            : 'pending...';

        final isSlow = durationVal != null && durationVal > slowThresholdMs;
        final statusSymbol = switch (reqMap) {
          {'error': final err} when err != null => '[ERROR] $err',
          {'response': {'statusCode': final int code}} => switch (code) {
            >= 400 => '[ERROR] $code',
            >= 300 => '[WARN]  $code',
            _ => isSlow ? '[SLOW]  $code' : '[OK]    $code',
          },
          _ => '[PENDING]',
        };

        final reqSize = (requestData?['contentLength'] as int?) ?? 0;
        final resSize = (responseData?['contentLength'] as int?) ?? 0;
        final displayUri = uri.length > 50 ? '${uri.substring(0, 47)}...' : uri;

        output.add(
          '$statusSymbol $method $durationStr | ${formatBytes(resSize)} | $displayUri',
        );

        final reqEntry = <String, dynamic>{
          'id': id,
          'method': method,
          'uri': uri,
          'statusCode': responseData?['statusCode'] ?? 'Pending',
          'duration_ms': durationVal,
          'is_slow': isSlow,
          'request_size_bytes': reqSize,
          'response_size_bytes': resSize,
        };

        formattedRequests.add(reqEntry);
      }

      final includeDetails =
          req.arg<bool>('include_details') ??
          req.arg<bool>('includeDetails') ??
          false;
      if (includeDetails) {
        final detailFutures = formattedRequests.map((entry) async {
          final id = entry['id']?.toString();
          if (id != null && id != 'N/A') {
            final details = await _fetchRequestDetailsMap(id);
            if (details != null) {
              entry['details'] = details;
            }
          }
        });
        await Future.wait(detailFutures);
      }
    }

    if (slowRequests.isNotEmpty || summary.failedRequests.isNotEmpty) {
      output.add('');
      output.add('CONCERNS');
      for (final r in slowRequests) {
        final startUs = r['startTime'] as int? ?? 0;
        final endUs = r['endTime'] as int? ?? 0;
        final dur = (endUs - startUs) / 1000.0;
        output.add(
          '- SLOW: ${r['method']} ${r['uri']} took ${_NetworkTrafficSummary.formatDuration(dur)} (exceeded threshold of ${slowThresholdMs}ms)',
        );
      }
      for (final r in summary.failedRequests) {
        final error = r['error']?.toString();
        final responseData = r['response'] as Map<String, dynamic>?;
        final statusCode = responseData?['statusCode']?.toString();
        output.add(
          '- ERROR: ${r['method']} ${r['uri']} - ${error ?? "Status Code $statusCode"}',
        );
      }
    }

    final includeRawResponse = req.arg<bool>('includeRawResponse') ?? false;
    return serializeDualFormat(
      req: req,
      title: 'Live Network Watch Report',
      markdownBody: output.join('\n'),
      structuredData: {
        'duration_seconds': duration,
        'slow_threshold_ms': slowThresholdMs,
        'total_requests': newRequests.length,
        'slow_requests_count': slowRequests.length,
        'requests': formattedRequests,
        if (includeRawResponse) 'raw_response': newRequests,
      },
    );
  }

  /// Handles the network composite tool request.
  Future<CallToolResult> _handleNetwork(CallToolRequest req) {
    final action = req.requireArg<String>('action');
    return switch (action) {
      'start' => _handleStartNetworkCapture(req),
      'stop' => _handleStopNetworkCapture(req),
      'get_profile' => _handleGetNetworkProfile(req),
      'watch' => _handleWatchNetwork(req),
      'get_request_details' => _handleGetHttpRequestDetails(req),
      _ => Future.syncValue(
        CallToolResult(
          content: [TextContent(text: 'Unknown network action: $action')],
          isError: true,
        ),
      ),
    };
  }
}

class _NetworkTrafficSummary {
  _NetworkTrafficSummary(this.requests) {
    for (final r in requests) {
      final responseData = r['response'] as Map<String, dynamic>?;
      final error = r['error']?.toString();
      final statusCode = responseData?['statusCode'] as int?;
      final isCompleted = responseData != null || r['endTime'] != null;
      final isFailed =
          error != null || (statusCode != null && statusCode >= 400);

      if (isFailed) {
        failedRequests.add(r);
      } else if (isCompleted) {
        completedRequests.add(r);
      } else {
        pendingRequests.add(r);
      }

      totalSize += (responseData?['contentLength'] as int?) ?? 0;
      final startUs = r['startTime'] as int? ?? 0;
      final endUs = r['endTime'] as int? ?? 0;
      if (startUs > 0 && endUs > 0) {
        durations.add((endUs - startUs) / 1000.0);
      }
    }

    avgDuration = durations.isNotEmpty
        ? durations.reduce((a, b) => a + b) / durations.length
        : 0.0;
    maxDuration = durations.isNotEmpty
        ? durations.reduce((a, b) => a > b ? a : b)
        : 0.0;
  }

  final List<Map<String, dynamic>> requests;
  final List<Map<String, dynamic>> completedRequests = [];
  final List<Map<String, dynamic>> failedRequests = [];
  final List<Map<String, dynamic>> pendingRequests = [];
  final List<double> durations = [];
  int totalSize = 0;
  double avgDuration = 0.0;
  double maxDuration = 0.0;

  static String formatDuration(double ms) {
    if (ms < 1.0) return '<1ms';
    if (ms < 1000.0) return '${ms.round()}ms';
    return '${(ms / 1000.0).toStringAsFixed(2)}s';
  }
}
