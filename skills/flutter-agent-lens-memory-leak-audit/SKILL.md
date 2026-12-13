---
name: flutter-agent-lens-memory-leak-audit
description: Audit Flutter memory leaks, compare allocation differences across screens, trace retaining paths holding dead objects, and monitor GC pressure. Use when investigating memory growth, retained controllers/states, or frequent garbage collection.
metadata:
  arguments:
    - name: class_name
      description: Optional Dart class name (e.g., MyController or _MyPageState) to audit for retained instances.
      required: false
---

# Memory Leak Auditing & Heap Allocation Diffing

Follow this workflow to locate retaining references causing memory leaks in Flutter applications.

## Tools Covered
- `memory`: Audits memory leaks, diffs allocations across navigation cycles, traces object retainers, captures heap snapshots, and monitors garbage collection streams.

## Prescriptive Workflows

### 1. Diff Allocations Across Navigation
Verify whether destroyed screens and controllers are properly collected:
1. Capture an initial baseline before opening the screen:
```json
{
  "name": "memory",
  "arguments": {
    "action": "diff_allocations",
    "forceGC": true
  }
}
```
2. Navigate into the target screen, interact with UI, and navigate back to the previous screen.
3. Query the allocation diff with forced GC:
```json
{
  "name": "memory",
  "arguments": {
    "action": "diff_allocations",
    "forceGC": true,
    "topN": 20
  }
}
```
Examine classes with positive instance deltas (e.g. `+1` on State or Controller classes).

### 2. Audit Memory Retention Paths
When a class fails to be collected, trace the chain of objects keeping it alive in the heap:
```json
{
  "name": "memory",
  "arguments": {
    "action": "audit_leak",
    "class_name": "UserDashboardController",
    "limit": 50
  }
}
```
Inspect the returned root retainer:
- Static fields or global singletons.
- Undisposed `StreamSubscription` or `ChangeNotifier` listeners.
- Closures capturing BuildContext or parent widget instances.

### 3. Inspect Inbound Object Referrers
Find immediate references pointing to instances of a class:
```json
{
  "name": "memory",
  "arguments": {
    "action": "get_referrers",
    "object_id": "objects/12345",
    "limit": 30
  }
}
```

### 4. Capture & Compare Heap Snapshots
Persist and compare complete heap snapshots:
- Snapshot current heap: `{"action": "get_snapshot", "topN": 20, "forceGC": true}`
- Save named snapshot: `{"action": "save", "name": "baseline_nav"}`
- List saved snapshots: `{"action": "list"}`
- Compare two snapshots: `{"action": "compare", "before": "baseline_nav", "after": "post_nav", "topN": 15}`

### 5. Monitor Garbage Collection & Memory Timeline
Detect excessive GC cycles degrading UI frame rates, trigger manual GC, or inspect memory breakdown:
```json
{
  "name": "memory",
  "arguments": {
    "action": "watch_gc_pressure",
    "duration_seconds": 10.0,
    "limit": 50
  }
}
```
- Stream GC events continuously: `start_gc_stream` and `stop_gc_stream`
- Force GC and report freed bytes: `{"action": "force_gc"}`
- Record RSS, heap, and GC timeline over a window:
```json
{
  "name": "memory",
  "arguments": {
    "action": "get_memory_timeline",
    "duration_seconds": 10.0
  }
}
```
- Get a plain-English RSS/heap/external/raster overview: `{"action": "explain_memory_breakdown"}`
