---
name: flutter-agent-lens-interactive-debugging
description: Manage breakpoints, inspect paused call stack frames, configure exception pause modes, evaluate Dart expressions in running isolates, and trigger hot reload or hot restart. Use when setting breakpoints, inspecting paused stack traces, evaluating runtime expressions, or reloading code.
---

# Interactive Debugging, Breakpoints & Expression Evaluation

> **Prerequisite:** Connect to a running Flutter app first using `discover_apps` or `connection`.

Follow this workflow to control application execution, step through code, and evaluate runtime expressions.

## Tools Covered
- `hot_reload`: Triggers an incremental code hot reload without resetting application state.
- `hot_restart`: Triggers a full application restart, resetting state and re-executing main.
- `breakpoint`: Adds or removes code breakpoints at specific script URIs and line numbers.
- `get_call_stack`: Retrieves active stack frames when an isolate is paused.
- `set_exception_pause_mode`: Controls whether the isolate pauses on exceptions (None, All, Unhandled).
- `evaluate_expression`: Evaluates arbitrary Dart expressions in isolate or frame scope.

## Prescriptive Workflows

### 1. Trigger Hot Code Updates
- Push updated Dart code to the running application:
```json
{
  "name": "hot_reload"
}
```
- When state architecture, static fields, or initializers change, trigger a full restart:
```json
{
  "name": "hot_restart"
}
```

### 2. Configure Exception Pause Behavior
Automatically halt execution when errors occur to inspect local variables:
```json
{
  "name": "set_exception_pause_mode",
  "arguments": {
    "mode": "Unhandled"
  }
}
```
Supported modes: `"None"`, `"All"`, `"Unhandled"` (recommended).

### 3. Set Code Breakpoints
Halt execution at a specific line in a Dart source file:
```json
{
  "name": "breakpoint",
  "arguments": {
    "action": "add",
    "file_path": "/absolute/path/to/my_app/lib/controllers/auth_controller.dart",
    "line": 42
  }
}
```
To remove an active breakpoint:
```json
{
  "name": "breakpoint",
  "arguments": {
    "action": "remove",
    "breakpoint_id": "bp_42"
  }
}
```

### 4. Inspect Call Stack When Paused
When the application hits an exception or breakpoint, inspect active stack frames:
```json
{
  "name": "get_call_stack",
  "arguments": {
    "limit": 20
  }
}
```
*Note*: `limit` defaults to 20 frames (clamped between 1 and 200) to keep context tokens minimal.

### 5. Evaluate Dart Expressions at Runtime
Evaluate arbitrary expressions in the scope of the top frame or isolate:
```json
{
  "name": "evaluate_expression",
  "arguments": {
    "expression": "userSession.currentUser?.email",
    "frame_index": 0
  }
}
```
Allows dynamic state inspection, method invocation, and runtime variable verification.
