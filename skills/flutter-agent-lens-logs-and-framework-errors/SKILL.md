---
name: flutter-agent-lens-logs-and-framework-errors
description: Capture structured Flutter framework red-screen errors, inspect error diagnostics and stack traces, read console buffers, and stream live stdout/stderr. Use when debugging Flutter layout/assertion errors, red screens, or runtime console output.
---

# Logs & Framework Error Diagnostics

> **Prerequisite:** Connect to a running Flutter app first using `discover_apps` or `connection`.

Follow this workflow to inspect Flutter framework exceptions, red-screen crashes, and live console streams.

## Tools Covered
- `console_logs`: Retrieves structured `Flutter.Error` occurrences, reads buffered console output, and streams live stdout/stderr/developer log entries.

## Prescriptive Workflows

### 1. Capture Structured Flutter Framework Errors
Retrieve unhandled Flutter exceptions (e.g. RenderFlex overflow, layout contract violations, assertions):
```json
{
  "name": "console_logs",
  "arguments": {
    "action": "get_framework_errors",
    "limit": 20
  }
}
```
The returned output contains:
- Primary exception message and error description.
- Originating library (e.g. `package:flutter/src/rendering/flex.dart`).
- Full Dart stack trace pointing directly to the offending user widget.

### 2. Fetch Buffered Console Logs
Read recent stdout, stderr, and `dart:developer` logs buffered since startup:
```json
{
  "name": "console_logs",
  "arguments": {
    "action": "fetch",
    "limit": 50
  }
}
```

### 3. Stream Live Console Logs with Substring Filtering
Sample live console logs over a duration window while filtering by topic:
```json
{
  "name": "console_logs",
  "arguments": {
    "action": "watch",
    "duration_seconds": 5.0,
    "filter": "AuthService"
  }
}
```
*Note*: `filter` performs case-insensitive substring matching on incoming log text lines.
