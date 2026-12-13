---
name: flutter-agent-lens-debug-flags-and-extensions
description: Toggle Flutter runtime rendering flags like debugPaintSizeEnabled, filter package widgets, discover registered service extensions, and invoke arbitrary extension RPCs. Use when toggling visual layout overlays, timeline profiling flags, or calling ext.flutter.* service extensions.
---

# Debug Flags & Service Extensions

> **Prerequisite:** Connect to a running Flutter app first using `discover_apps` or `connection`.

Follow this workflow to toggle visual rendering flags, filter third-party package widgets, and interact with service extensions.

## Tools Covered
- `debug_flag`: Toggles visual debug modes, controls package widget visibility in inspector views, lists registered `ext.flutter.*` extensions, and calls arbitrary extension RPCs.

## Prescriptive Workflows

### 1. Toggle Visual Debug Modes
Enable or disable visual debugging overlays directly on the running application:
```json
{
  "name": "debug_flag",
  "arguments": {
    "action": "toggle",
    "flag_name": "debugPaintSizeEnabled",
    "value": "true"
  }
}
```
Available flags:
- `debugPaintSizeEnabled`: Shows render boxes, baselines, and layout boundaries.
- `debugPaintBaselinesEnabled`: Displays text widget baselines.
- `repaintRainbow`: Flashes widget layers when repainting occurs.
- `invertOversizedImages`: Highlights images decoded larger than their display size.
- `timeDilation`: Adjusts animation speed (pass `"value": "2.0"` for slow motion).
- `profilePlatformChannels`: Traces platform channel message passing events.
- `profileWidgetBuilds`: Profiles widget build execution on the timeline.
- `profileUserWidgetBuilds`: Profiles user application widget build executions.
- `profileRenderObjectPaints`: Profiles render object paint durations.
- `profileRenderObjectLayouts`: Profiles render object layout calculation durations.

### 2. Filter Package Widgets in Inspector
Toggle whether widgets from external packages (dependencies) appear in inspector trees:
```json
{
  "name": "debug_flag",
  "arguments": {
    "action": "toggle_package_widgets",
    "enabled": false
  }
}
```

### 3. Discover Registered Service Extensions
Query the Dart VM Service for all active extension RPCs available in the application:
```json
{
  "name": "debug_flag",
  "arguments": {
    "action": "list_extensions"
  }
}
```
Lists registered endpoints like `ext.flutter.inspector.show`, `ext.flutter.brightness`, or custom package extensions.

### 4. Invoke Custom Service Extension RPC
Execute an arbitrary extension RPC registered by Flutter or third-party packages:
```json
{
  "name": "debug_flag",
  "arguments": {
    "action": "call_extension",
    "extension_name": "ext.flutter.brightness",
    "params": {
      "value": "dark"
    }
  }
}
```
