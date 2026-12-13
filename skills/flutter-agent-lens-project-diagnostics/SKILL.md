---
name: flutter-agent-lens-project-diagnostics
description: Run local Flutter project build bundle size analysis, validate platform deep links, translate package URIs to disk file paths, and configure output format. Use when analyzing APK/IPA/web bundle sizes, auditing App/Universal Links, or resolving package URIs.
---

# Project Diagnostics & URI Resolution

> **Prerequisite:** `diagnose_project` and `set_response_format` work without a VM connection; `resolve_uri` requires an active connection via `discover_apps` or `connection`.

Follow this workflow to analyze project build assets, test deep link configurations, and map package URIs.

## Tools Covered
- `diagnose_project`: Runs local build size breakdown or platform deep links verification.
- `resolve_uri`: Translates `package:...` URIs to absolute filesystem paths and vice versa.
- `set_response_format`: Toggles output format between markdown and json across all tools.

## Prescriptive Workflows

### 1. Analyze Compiled Bundle Size
Inspect heavy dependencies, packages, and asset files without running the app:
```json
{
  "name": "diagnose_project",
  "arguments": {
    "action": "bundle_size",
    "build_target": "apk",
    "limit": 25
  }
}
```

### 2. Validate Platform Deep Links
Audit Android App Links (assetlinks.json) or iOS Universal Links (apple-app-site-association):
```json
{
  "name": "diagnose_project",
  "arguments": {
    "action": "deep_links",
    "platform": "android",
    "limit": 20
  }
}
```
*Note*: `platform` is required and must be either `android` or `ios`. `diagnose_project` uses the `workspace_root` configured via `connection` or MCP roots.

### 3. Translate Package URIs to Local Files
Convert a Dart `package:...` reference into an absolute local disk path:
```json
{
  "name": "resolve_uri",
  "arguments": {
    "uris": [
      "package:my_app/screens/home_screen.dart"
    ],
    "direction": "to_local"
  }
}
```

### 4. Reverse Lookup: File Path to Package URI
Translate an absolute disk path back into a package URI:
```json
{
  "name": "resolve_uri",
  "arguments": {
    "uris": [
      "/absolute/path/to/my_flutter_app/lib/screens/home_screen.dart"
    ],
    "direction": "to_package"
  }
}
```

### 5. Set Global Response Serialization Format
Configure whether tool outputs return formatted Markdown or raw structured JSON:
```json
{
  "name": "set_response_format",
  "arguments": {
    "format": "json"
  }
}
```
Supported values: `"markdown"` (default, optimized for agent readability) or `"json"`.
