---
name: flutter-agent-lens-network-observability
description: Capture live Flutter HTTP network traffic, record requests and responses, stream calls in real-time, inspect headers, and examine payload bodies. Use when debugging API calls, slow network requests, HTTP status codes, or response payloads.
---

# HTTP Network Traffic Observability

> **Prerequisite:** Connect to a running Flutter app first using `discover_apps` or `connection`.

Follow this workflow to record, profile, and inspect network requests made by running Flutter applications.

## Tools Covered
- `network`: Captures HTTP calls across all isolates, streams live requests, flags slow network latency, and inspects request/response headers and bodies.

## Prescriptive Workflows

### 1. Record Network Requests
Begin recording network requests across the application:
```json
{
  "name": "network",
  "arguments": {
    "action": "start"
  }
}
```
*Note*: Background recording continues across all isolate network calls until stopped.

### 2. Inspect Captured Network Profile
Retrieve an overview of recorded HTTP requests:
```json
{
  "name": "network",
  "arguments": {
    "action": "get_profile",
    "limit": 30
  }
}
```
Output displays method (GET, POST), URL, status code, latency duration in milliseconds, and content lengths.

### 3. Stream Live Network Traffic
Watch network requests in real-time for a fixed sampling duration:
```json
{
  "name": "network",
  "arguments": {
    "action": "watch",
    "duration_seconds": 5.0,
    "slow_threshold_ms": 500
  }
}
```
Requests taking longer than `slow_threshold_ms` are highlighted with latency warnings.

### 4. Inspect Request & Response Details
Retrieve full request headers, response headers, cookies, and decoded JSON bodies:
```json
{
  "name": "network",
  "arguments": {
    "action": "get_request_details",
    "requestId": "http_req_101",
    "includeRawResponse": false
  }
}
```
*Note*: Pass `"full": true` only when full untruncated request/response bodies are strictly necessary.

### 5. Stop Network Recording
End the capture session and free internal buffers:
```json
{
  "name": "network",
  "arguments": {
    "action": "stop"
  }
}
```
