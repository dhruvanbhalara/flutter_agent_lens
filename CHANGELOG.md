## 1.10.0

### Added
- Added `isolate` MCP tool (`IsolateManagementSupport`) for multi-isolate management with actions `list`, `select`, `pause`, `resume`, and `get_info` (supporting optional `isolate_id`).
- Added active isolate tracking and routing in `VmConnectionSupport` so debugging, evaluation, inspection, and profiling tools target the selected isolate seamlessly.
- Documented multi-isolate workflows in `flutter-agent-lens-connection` skill and `README.md`.

## 1.9.0

### Added
- Added native MCP Prompts (`PromptsSupport`) and Resources (`ResourcesSupport`) exposing 10 procedural agent skills directly over stdio (including prompt arguments `workspace_root`, `uri` on `flutter-agent-lens-connection` and `class_name` on `flutter-agent-lens-memory-leak-audit`):
  - `flutter-agent-lens-connection`
  - `flutter-agent-lens-project-diagnostics`
  - `flutter-agent-lens-widget-inspection`
  - `flutter-agent-lens-profiling-and-jank`
  - `flutter-agent-lens-memory-leak-audit`
  - `flutter-agent-lens-network-observability`
  - `flutter-agent-lens-logs-and-framework-errors`
  - `flutter-agent-lens-debug-flags-and-extensions`
  - `flutter-agent-lens-interactive-debugging`
  - `flutter-agent-lens-visual-verification`
- Packaged 10 Agent Skills specification (`agentskills.io`) bundles under `skills/` validated against `package:skills_lint` and reference validators.
- Added pre-build tool script `tool/generate_skills_catalog.dart` to keep `skills/*/SKILL.md` as the single source of truth.
- Integrated automated skill validation and catalog synchronization checks into CI and Release workflows.

## 1.8.3

### Added
- Added `get_framework_errors` action to `console_logs` tool with ring-buffered structured `Flutter.Error` capture (red-screen failures, error descriptions, originating libraries, and stack traces).
- Added five performance and timeline tracing flags to `debug_flag` (`profilePlatformChannels`, `profileWidgetBuilds`, `profileUserWidgetBuilds`, `profileRenderObjectPaints`, `profileRenderObjectLayouts`).

### Fixed
- Normalized Windows backslash paths and drive letters (`C:\...`) to standard forward-slash file URIs in `resolve_uri`.
- Enforced default 20 frame limit clamped to `[1, 200]` in `get_call_stack` to prevent token blowups during deep recursion.

## 1.8.2

### Added
- Added `resolve_uri` MCP tool for bidirectional translation between `package:...` URIs and absolute local filesystem paths.
- Added `list_extensions` action to `debug_flag` for discovering registered service extensions in running applications.
- Added `call_extension` action to `debug_flag` for invoking arbitrary Flutter and package service extension RPCs.

## 1.8.1

### Fixed
- Improved frame budget accuracy during jank diagnosis by adapting to the target device's display refresh rate.
- Prevented target application memory buildup during network capture sessions.
- Resolved crashes and error noise when target applications disconnect during memory leak audits or widget rebuild tracking.

## 1.8.0

### Added
- New `limit` parameter across tools for controlling response sizes.
- Full data bypass option for returning untruncated responses.
- Console log fetching now returns up to 500 entries.
- Stack frame limits on debug breakpoint traces.

### Fixed
- Improved reliability of memory leak detection.
- Hardened widget tree inspection against edge cases.

## 1.7.5

### Fixed
- Fixed inaccurate duration and response size calculations in `network` traffic reports by accumulating metrics across all completed requests.
- Hardened widget rebuild tracking against malformed or missing extension event payload fields.

### Changed
- Standardized case-insensitive value resolution across enum configuration options (`set_exception_pause_mode`, `network`, `screenshot`, `diagnose_project`).
- Reduced memory overhead during class leak audits and heap retaining path inspections.

## 1.7.4

### Fixed
- Fixed unhandled crashes and null reference errors when the VM service disconnects during active tool execution.
- Fixed a memory leak where background disconnect listeners remained attached after sampling completed.
- Prevented inaccurate GC monitoring state from showing active when disconnected from the VM service.

## 1.7.3

### Fixed
- Fixed VM Service connection hangs during memory leak audits on classes with large instance counts.
- Fixed evaluation crashes when auditing memory leaks on non-State objects.

## 1.7.2

### Added
- Added `filter_zero_deltas` optional boolean property to `memory` tool's `inputSchema` for filtering zero-delta classes during heap allocation diffs.

## 1.7.1

### Fixed
- Resolved gradual target application memory growth during repeated widget tree inspections.
- Ensured background VM service stream listeners clean up properly on client disconnect.
- Fixed tool execution hangs when a target application crashes or disconnects mid-sampling (`console_logs`, `network`, `rebuild_tracking`, `memory`, `profiling`). Interrupted operations now safely return partial collected data with a warning alert.

## 1.7.0

### Added
- Refactored `fetch_console_logs` into `console_logs` composite tool supporting `fetch` and live `watch` stream actions with filter support.
- Added `watch` action to `network` composite tool for streaming live HTTP traffic over a duration window with `slow_threshold_ms` detection.
- Added `include_details` parameter (default: `false`) to `network` tool actions (`watch`, `get_profile`, `stop`) to fetch full HTTP headers, cookies, and payload bodies.
- Added `get_request_details` action to `network` composite tool for detailed inspection of HTTP request/response headers, cookies, timing, and decoded body payloads.
- Added 6 new memory tool actions (`force_gc`, `start_gc_stream`, `stop_gc_stream`, `get_memory_timeline`, `watch_gc_pressure`, `explain_memory_breakdown`) to `memory` composite tool.


## 1.6.2


### Added
- Added `get_navigation_stack` MCP tool to inspect active routes, current URL, and nested navigator trees via the Dart VM Service.

## 1.6.1

### Added
- Added `exclude_flutter_widgets` option (default: `true`) to `rebuild_tracking` to filter out built-in framework and dependency widgets.

## 1.6.0

### Changed
- Grouped 41 granular tools into 21 action-based composite tools to reduce context token usage.
- Enabled dynamic tool registration, showing debugging tools only after establishing a connection.
- Replaced individual format parameters with a server-wide response format configuration.

### Added
- Added response limit and list size configurations (`limit` and `topN`) for memory, profiling, and network logs.
- Added tool annotations (`readOnlyHint`, `destructiveHint`, `idempotentHint`) to tool schemas.

## 1.5.5

- Replaced flaky HTTP capture stream listeners with VM Service snapshot diffing, resolving silent failures and returning 0 requests on Android/AOT runtimes.
- Added platform compatibility safety checks and fallback parsing logic for differing VM Service versions.

## 1.5.4

- Resolved memory leaks and background process accumulation when disconnecting from debug sessions.
- Lowered memory consumption during long debugging sessions by adding caps to path-resolution caches.
- Standardized tool arguments and connection schemas for more reliable tool actions (like screenshots, breakpoints, and widget trees).
- Improved port and process scanning reliability on Windows, Mac, and Linux environments.

## 1.5.3

- Filtered out system isolates when connecting to the VM service to avoid selecting non-user code.
- Implemented automatic recovery and retry logic when encountering sentinel or collected isolate ID errors.

## 1.5.2

- Deprecated and removed the redundant `dual` format option across all tools to optimize token usage.

## 1.5.1

- Split the monolithic server file into 12 separate class mixins for better maintainability.
- Consolidated the tool list in the README file.

## 1.5.0

- Subscribed to `onServiceEvent` before calling `streamListen(EventStreams.kService)` in `connection_handlers.dart` to resolve a VM service discovery race condition.
- Routed `handleHotReload` and `handleHotRestart` through DTD service calls if DTD is active, VM service callbacks (`s1.reloadSources` with `isolateId` and `s1.hotRestart`) if available, or isolate-level extensions as a fallback.
- Added dependency on `dtd` package to support direct Dart Tooling Daemon communication.

## 1.4.1

- Refactored and optimized internal MCP tool handlers for widget tracking, memory diffing, and network capturing.
- Parameterized location map parsers (`_parseLocationsMap` and `_parseNewLocationsMap`) to remove local duplicates and share code across rebuild tracking handlers.
- Standardized class allocation diff tables and sorted delta logic into shared helpers in `memory_handlers.dart`.
- Converted local size formatting (`formatSize`) in `network_handlers.dart` and `memory_handlers.dart` to a library-wide unified `_formatBytes` helper on `FlutterAgentLensServer`.
- Consolidated rebuild tracking availability checks under `_isTrackRebuildSupported()`.

## 1.4.0

- Added a `format` parameter (`markdown`, `json`, `dual`) to verbose tools so clients can drop JSON and base64 payloads when they're not needed.
- `get_cpu_profile` now filters out functions with 0 ticks before returning results, cutting payload size by ~99% on typical profiles.
- Added `includeRawNode` to `inspect_widget` and `includeRawResponse` to `get_object_referrers` and `stop_network_capture`. Both default to false, skipping large raw VM payloads unless requested.
- `diff_heap_allocations` now returns only the top 50 classes with allocation changes instead of the full list.
- `stop_tracking_rebuilds` and `get_widget_rebuild_counts` cap rebuild lists to the top N active widgets.
- Added `includeExtensions` to `get_app_info` (defaults to false). Omits the 60+ registered Flutter service extensions, saving ~3-4 KB per call.
- Removed decorative separators (`===`, `---`), markdown headings (`###`, `**bold**`), backtick wrapping, and column-alignment padding (`.padLeft()`, `.padRight()`) from all tool response output paths. Plain text labels replace them throughout.
- Migrated `compare_snapshots` to the `_serializeDualFormat` path, adding `format` parameter support and structured JSON output.
- All tool response sizes reduced by 15-40% with no semantic information removed.

## 1.3.0

- Added stateful tracking tools: `start_tracking_rebuilds` / `stop_tracking_rebuilds`, `start_profiling` / `stop_profiling`, and `start_network_capture` / `stop_network_capture`.
- Added the `get_memory_snapshot` tool to list active class allocations.
- Added connection warnings when a Dart Tooling Daemon (DTD) URI is passed to `connect`.
- Fixed hot reload and hot restart hangs by dynamically checking service namespaces.
- Fixed isolate ID and library cache clearing after a hot restart.

## 1.2.0

- Added `take_screenshot` tool to capture native or Skia device screenshots, with automatic fallback to native captures when Impeller is active.
- Added `hot_restart` tool to trigger application state resets, with improved diagnostic messages when running without a host connection.
- Added `get_widget_tree` tool to recursively retrieve the active widget tree with local project widget filtering.
- Added memory snapshot tools (`save_snapshot`, `compare_snapshots`, `list_snapshots`) to cache and calculate class allocation differences.

## 1.1.0

- Added the `compare_layout_screenshots` tool to capture, verify, and highlight visual differences in layout screens.
- Added parameters to select the capture type (`device` or `skia`) and specify target devices.

## 1.0.0

- Initial version.
