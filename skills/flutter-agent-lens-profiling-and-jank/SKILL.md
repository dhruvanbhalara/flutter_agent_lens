---
name: flutter-agent-lens-profiling-and-jank
description: Diagnose Flutter UI frame render jank, detect raster and UI thread spikes exceeding the device frame budget, and identify CPU execution hotspots. Use when investigating UI stutter, dropped frames, or slow Dart execution.
---

# Frame Render Jank & CPU Profiling

> **Prerequisite:** Connect to a running Flutter app first using `discover_apps` or `connection`.

Follow this workflow to diagnose UI stutter and trace CPU execution bottlenecks.

## Tools Covered
- `profiling`: Diagnoses frame render spikes, manages CPU sampling profiler sessions, and queries top execution hotspots.

## Prescriptive Workflows

### 1. Diagnose UI & Raster Thread Jank
Retrieve frame rendering metrics and identify dropped frames exceeding the budget:
```json
{
  "name": "profiling",
  "arguments": {
    "action": "diagnose_jank",
    "limit": 15
  }
}
```
Examine the returned report for:
- Frame build duration (UI thread execution time).
- Frame raster duration (GPU rasterization time).
- Warmup vs recurring jank indicators.

### 2. Capture CPU Profiler Samples
Isolate expensive Dart logic during heavy operations:
1. Start CPU sampling session:
```json
{
  "name": "profiling",
  "arguments": {
    "action": "start"
  }
}
```
2. Trigger the performance-critical workflow in the application.
3. Stop the CPU profiler:
```json
{
  "name": "profiling",
  "arguments": {
    "action": "stop"
  }
}
```
4. Query the top CPU hotspots and caller traces:
```json
{
  "name": "profiling",
  "arguments": {
    "action": "get_cpu",
    "limit": 15
  }
}
```
Focus on methods with high exclusive execution time percentages.
