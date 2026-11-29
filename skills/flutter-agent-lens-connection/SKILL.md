---
name: flutter-agent-lens-connection
description: Discover running Flutter apps, establish Dart VM Service or Dart Tooling Daemon (DTD) connections, inspect VM metadata, manage VM isolates, and retrieve active IDE cursor positions. Use when connecting to a running Flutter app, switching isolates, discovering VM Service URIs, or checking IDE cursor context.
---

# Connection & App Discovery

Follow this workflow to locate active Flutter apps, establish debugging sessions, and target specific Dart VM isolates.

## Tools Covered
- `discover_apps`: Scans local ports to discover active Flutter apps running in debug or profile mode.
- `connection`: Connects to or disconnects from Dart VM Service or DTD endpoints.
- `get_app_info`: Fetches VM version, architecture, uptime, isolates, and registered service extensions.
- `get_active_location`: Fetches active editor file path and cursor line from DTD.
- `isolate`: Lists VM isolates, switches the active target isolate (`select`), pauses or resumes isolates (`pause`, `resume`), and inspects isolate metadata (`get_info`).

## Prescriptive Workflows

### 1. Discover Running Apps
Always run discovery first when connection endpoints are unknown:
```json
{
  "name": "discover_apps"
}
```
If multiple applications are running, review the returned list of VM Service URIs and project names.

### 2. Connect to VM Service
Connect to the running isolate using the discovered URI and local project root:
```json
{
  "name": "connection",
  "arguments": {
    "action": "connect",
    "uri": "ws://127.0.0.1:8181/auth_token/ws",
    "workspace_root": "/absolute/path/to/my_flutter_app"
  }
}
```
*Note*: Supplying `workspace_root` ensures that package URIs map correctly to local disk paths during layout and widget inspection.

### 3. Connect via Dart Tooling Daemon (DTD)
When running within IDEs with DTD enabled, connect to the daemon:
```json
{
  "name": "connection",
  "arguments": {
    "action": "connect_dtd",
    "uri": "ws://127.0.0.1:8282/dtd_token"
  }
}
```

### 4. Inspect App & VM Environment
Retrieve isolate IDs and registered extension RPCs:
```json
{
  "name": "get_app_info",
  "arguments": {
    "includeExtensions": true
  }
}
```

### 5. Inspect IDE Cursor Position
When connected via DTD, retrieve the current active editor position:
```json
{
  "name": "get_active_location"
}
```

### 6. Manage VM Isolates
When debugging multi-isolate apps (such as background worker isolates), use the `isolate` tool to list, select, inspect, pause, or resume isolates:

1. **List all VM isolates** and check which isolate is currently active:
```json
{
  "name": "isolate",
  "arguments": {
    "action": "list"
  }
}
```

2. **Switch the active target isolate** so subsequent debugging, evaluation, and inspection calls target it:
```json
{
  "name": "isolate",
  "arguments": {
    "action": "select",
    "isolate_id": "isolates/123456"
  }
}
```

3. **Inspect isolate metadata, libraries, and extension RPCs** (`isolate_id` is optional and defaults to the active isolate):
```json
{
  "name": "isolate",
  "arguments": {
    "action": "get_info",
    "isolate_id": "isolates/123456"
  }
}
```

4. **Pause or resume an isolate** (`isolate_id` is optional and defaults to the active isolate):
```json
{
  "name": "isolate",
  "arguments": {
    "action": "pause",
    "isolate_id": "isolates/123456"
  }
}
```
```json
{
  "name": "isolate",
  "arguments": {
    "action": "resume",
    "isolate_id": "isolates/123456"
  }
}
```

### 7. Disconnect Session
Clean up streams and close connections when debugging ends:
```json
{
  "name": "connection",
  "arguments": {
    "action": "disconnect"
  }
}
```
