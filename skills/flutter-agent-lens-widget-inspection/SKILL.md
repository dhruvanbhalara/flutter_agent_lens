---
name: flutter-agent-lens-widget-inspection
description: Inspect Flutter widget trees, examine layout constraints and render objects, track rebuild frequencies, inspect Router route stacks, and trigger scroll gestures. Use when debugging widget layout, excessive rebuilds, navigation routes, or scrolling.
---

# Widget Inspection, Rebuild Tracking & Navigation

> **Prerequisite:** Connect to a running Flutter app first using `discover_apps` or `connection`.

Follow this workflow to inspect Flutter widget hierarchies, identify excessive build calls, and navigate routes.

## Tools Covered
- `widget`: Traverses widget trees, inspects render objects, and toggles on-device selection.
- `rebuild_tracking`: Starts, stops, and queries widget rebuild frequency metrics.
- `get_navigation_stack`: Retrieves active Navigator routes, GoRouter/Beamer state, and URL depth.
- `trigger_scroll_gesture`: Simulates programmatic viewport scroll gestures.

## Prescriptive Workflows

### 1. Inspect Widget Hierarchy
Fetch the active widget tree with bounded depth:
```json
{
  "name": "widget",
  "arguments": {
    "action": "get_tree",
    "projectOnly": true,
    "maxDepth": 8
  }
}
```
*Note*: `projectOnly: true` excludes internal framework widgets to conserve tokens. Set `includeRawNode: true` only if full raw JSON layout properties are needed.

### 2. Inspect Specific Widget Details
Query properties, constraints, and size of a specific widget by ID:
```json
{
  "name": "widget",
  "arguments": {
    "action": "inspect",
    "widgetId": "inspector_node_123"
  }
}
```

### 3. Toggle On-Device Inspector Overlay
Enable or disable widget selection mode on the physical device or emulator screen:
```json
{
  "name": "widget",
  "arguments": {
    "action": "toggle_selection",
    "enabled": true
  }
}
```

### 4. Track Widget Rebuild Frequencies
Detect rebuild cycles that trigger unnecessary UI re-rendering:
1. Start rebuild tracking before user action:
```json
{
  "name": "rebuild_tracking",
  "arguments": {
    "action": "start"
  }
}
```
2. Perform user action (or execute `trigger_scroll_gesture`).
3. Stop tracking and inspect top rebuilding widgets:
```json
{
  "name": "rebuild_tracking",
  "arguments": {
    "action": "stop",
    "exclude_flutter_widgets": true,
    "topN": 20
  }
}
```
Widgets rebuilding on every single frame indicate missing `const` constructors or suboptimal state listeners.

### 5. Inspect Navigation and Routing Hierarchy
Inspect active Flutter Router or Navigator routes and current URL path:
```json
{
  "name": "get_navigation_stack"
}
```

### 6. Scroll Viewport Gestures
Drive scrollable viewports programmatically:
```json
{
  "name": "trigger_scroll_gesture",
  "arguments": {
    "scroll_controller_expression": "PrimaryScrollController.of(primaryFocus!.context!)",
    "offset": 500.0
  }
}
```
