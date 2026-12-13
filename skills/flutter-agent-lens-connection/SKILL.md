---
name: flutter-agent-lens-connection
description: Discover running Flutter apps, establish Dart VM Service or Dart Tooling Daemon (DTD) connections, inspect VM metadata, and retrieve active IDE cursor positions. Use when connecting to a running Flutter app, discovering VM Service URIs, or checking IDE cursor context.
metadata:
  arguments:
    - name: workspace_root
      description: Absolute path to the Flutter project root directory on disk.
      required: false
    - name: uri
      description: Optional Dart VM Service WebSocket URI to connect to directly.
      required: false
---

# Connection & App Discovery

Follow this workflow to locate active Flutter apps and establish debugging sessions.

## Tools Covered
- `discover_apps`: Scans local ports to discover active Flutter apps running in debug or profile mode.
- `connection`: Connects to or disconnects from Dart VM Service or DTD endpoints.
- `get_app_info`: Fetches VM version, architecture, uptime, isolates, and registered service extensions.
- `get_active_location`: Fetches active editor file path and cursor line from DTD.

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

### 6. Disconnect Session
Clean up streams and close connections when debugging ends:
```json
{
  "name": "connection",
  "arguments": {
    "action": "disconnect"
  }
}
```
