---
name: flutter-agent-lens-visual-verification
description: Capture Flutter application screen captures, record visual baseline reference images, and execute pixel diff comparisons for visual regression testing. Use when inspecting rendered UI or verifying visual changes against a baseline.
---

# Visual Screen Capture & Regression Testing

> **Prerequisite:** Connect to a running Flutter app first using `discover_apps` or `connection`.

Follow this workflow to verify UI rendering state and run pixel regression comparisons.

## Tools Covered
- `screenshot`: Takes standalone screen captures, records reference baseline images, and runs visual comparison diffs.

## Prescriptive Workflows

### 1. Capture Standalone Application Screenshot
Capture the current screen rendering as a PNG image:
```json
{
  "name": "screenshot",
  "arguments": {
    "action": "take"
  }
}
```
Returns a base64-encoded PNG image of the running Flutter application viewport.

### 2. Record Visual Reference Baseline
Save a reference baseline screenshot for visual regression testing before applying UI changes:
```json
{
  "name": "screenshot",
  "arguments": {
    "action": "capture_baseline",
    "baseline_name": "profile_screen"
  }
}
```
Saves the reference image in the project baseline store under the provided `baseline_name`.

### 3. Run Visual Regression Comparison
After modifying UI code, run a comparison against the previously saved baseline:
```json
{
  "name": "screenshot",
  "arguments": {
    "action": "compare",
    "baseline_name": "profile_screen"
  }
}
```
Returns:
- Match boolean indicator (`true` if visually identical).
- Pixel difference count and mismatch percentage.
- Highlighted visual diff image if pixels deviate from baseline.
