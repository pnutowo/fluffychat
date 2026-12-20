<!--
SPDX-FileCopyrightText: 2026 pnutowo

SPDX-License-Identifier: AGPL-3.0-or-later
-->

# Hermes Gateway Integration Guide & API Contract

**English** | [简体中文](HERMES_GATEWAY_API.zh-CN.md)

FluffyChat (Grok Edition) integrates with **Hermes Agent** (or any compatible Matrix agent gateway) through a small set of **read-only HTTP/SSE endpoints**.

Because Hermes evolves rapidly across versions and forks, FluffyChat intentionally avoids tight source-level patches. Instead, all endpoints are **progressive and independently optional**: implement only the tiers you need, in any Hermes version or even as a standalone read-only sidecar.

---

## Progressive Compatibility Tiers

| Tier | Endpoints Required | Features Unlocked in FluffyChat |
| :--- | :--- | :--- |
| **Tier 0 (Zero Changes)** | None | Quick slash-command bar in chat (`/status`, `/model`, `/tasks`, `/skills`, `/compress`, `/retry`, `/new`) — sent as standard Matrix messages |
| **Tier 1 (Connection)** | `GET /health/detailed` *(or `GET /health`)* | Gateway connectivity check, latency display, and automatic LAN/remote profile failover |
| **Tier 2 (Session History)** | `GET /api/sessions` *(or `/v1/sessions`)*<br>`GET /api/sessions/{id}/messages` | Session lookup per Matrix room & structured session message viewer (collapsible tool calls, reasoning, role filters, search, date dividers) |
| **Tier 3 (Model Picker)** | `GET /api/model/options` | Grouped provider/model picker with search, featured models, and fast/reasoning badges |
| **Tier 4 (Realtime Status)** | `GET /api/matrix/status`<br>`GET /api/matrix/status/events` *(optional SSE)* | Live Grok bot indicator (running/queued/tool calls/elapsed timer), live context-window usage, and token/cost sheet |

> **Graceful Degradation**:
> - If `/health/detailed` returns `404`, FluffyChat automatically falls back to `/health`.
> - If `/api/sessions` returns `404`, FluffyChat falls back to `/v1/sessions`.
> - If `/api/matrix/status/events` (SSE) returns `404`/`405`/`501`, FluffyChat automatically falls back to polling `GET /api/matrix/status`.
> - If `/api/matrix/status` returns `404`/`405`/`501`, live status is marked unsupported cleanly without error spam.

---

## Common Conventions

- **Base URL**: Configured per profile in FluffyChat (*Settings → Extensions → Hermes Agent*). Subpath prefixes are supported (e.g. `https://gateway.example.com/p/my-agent`); all endpoint paths below are appended to the configured base URL.
- **Authentication**: Optional Bearer token via header:
  ```http
  Authorization: Bearer <api-key>
  ```
  Return `401` or `403` when rejected.
- **Content-Type**: JSON endpoints return `application/json; charset=utf-8`. The SSE endpoint returns `text/event-stream; charset=utf-8`.
- **Web CORS** *(required only if using FluffyChat Web from a different origin)*:
  ```http
  Access-Control-Allow-Origin: <your-fluffychat-web-origin>
  Access-Control-Allow-Methods: GET, OPTIONS
  Access-Control-Allow-Headers: Authorization, Accept, Cache-Control, Last-Event-ID
  ```
  If serving SSE behind nginx or a reverse proxy, disable response buffering (`X-Accel-Buffering: no`, `Cache-Control: no-cache`).

---

## Endpoint Reference

### 1. Health Check — `GET /health/detailed` *(fallback: `GET /health`)*

Used by the connection test and LAN/remote endpoint failover.

**Response (`200 OK`)**

```json
{
  "status": "ok",
  "version": "0.9.0",
  "active_runs": 1,
  "active_sessions": 4
}
```

- `status`: `"ok"` or `"healthy"` indicates healthy.
- `active_runs` *(optional, int)*: also accepts `api_server.active_runs`, `active_agents`, `running_agents`, or `active_tasks`.
- `active_sessions` *(optional, int)*: also accepts `session_count`.
- `version` *(optional, string)*.

---

### 2. Model Catalog — `GET /api/model/options`

Populates the grouped provider/model picker.

**Query Parameters**

| Parameter | Type | Description |
| :--- | :--- | :--- |
| `include_unconfigured` | `true` \| `false` | FluffyChat sends `false` so only ready providers are listed |
| `refresh` | `true` *(optional)* | Present when the user taps manual refresh |

**Response (`200 OK`)**

```json
{
  "model": "claude-sonnet-4-6",
  "provider": "anthropic",
  "providers": [
    {
      "slug": "anthropic",
      "name": "Anthropic",
      "is_current": true,
      "is_user_defined": false,
      "authenticated": true,
      "source": "builtin",
      "models": ["claude-sonnet-4-6", "claude-opus-4-6"],
      "total_models": 2,
      "featured_models": ["claude-sonnet-4-6"],
      "capabilities": {
        "claude-sonnet-4-6": { "fast": true, "reasoning": true },
        "claude-opus-4-6": { "fast": false, "reasoning": true }
      }
    }
  ]
}
```

- `providers[].slug`: **Canonical provider slug** used when issuing `/model <modelId> --provider <slug>`. Must be non-empty and unique.
- `providers[].models`: Non-empty list of model IDs belonging to that provider.
- `capabilities`, `featured_models`, `total_models`, `source`, `is_current`, `is_user_defined`, `authenticated` are all optional.

---

### 3. Sessions List — `GET /api/sessions` *(fallback: `GET /v1/sessions`)*

Locates the Hermes session bound to a Matrix room/thread.

**Query Parameters**

- `source=matrix` *(FluffyChat tries with `source=matrix` first, then without)*
- `limit=50`
- `order=recent`
- `offset=<int>` *(for pagination, up to 3 pages)*

**Response (`200 OK`)**

Supports a JSON array or an object with `sessions`, `data`, or `items`, plus optional `has_more` / `total`:

```json
{
  "sessions": [
    {
      "session_id": "sess_abc123",
      "session_key": "agent:default:matrix:dm:!roomid:example.org",
      "platform": "matrix",
      "model": "claude-sonnet-4-6",
      "provider": "anthropic",
      "input_tokens": 12400,
      "output_tokens": 1850,
      "cache_read_tokens": 9600,
      "context_tokens": 14250,
      "context_limit": 200000,
      "window_usage_percent": 7.1,
      "updated_at": "2026-12-20T10:15:00Z",
      "origin": {
        "platform": "matrix",
        "chat_type": "dm",
        "room_id": "!roomid:example.org",
        "thread_id": null,
        "user_id": "@alice:example.org"
      }
    }
  ],
  "has_more": false
}
```

**Room Matching Rules**:
FluffyChat matches a session to the active Matrix room if either:
1. `session_key` follows `agent:<profile>:matrix:<dm|group>:<roomId>` (with optional `:<threadId>` and, for `group`, optional `:<userId>`), **or**
2. `origin` (or `origin_json` / `metadata.origin`) contains `platform`/`source: "matrix"`, `room_id` (or `chat_id`/`channel_id`), matching `thread_id` (when in a thread), and either `chat_type: "dm"` or a matching `user_id`.

Optional detail fallback: `GET /api/sessions/{session_id}` *(or `/v1/sessions/{session_id}`)* may return a fuller session object (or `{ "session": { ... } }`).

---

### 4. Session Messages — `GET /api/sessions/{session_id}/messages`

Loads structured history for the session message viewer.

**Query Parameters**: `limit=50`, `offset=0`, `order=latest`

**Response (`200 OK`)**

Object containing `data` or `messages`:

```json
{
  "messages": [
    {
      "role": "user",
      "content": "Check the staging gateway latency.",
      "timestamp": "2026-12-20T10:14:12Z"
    },
    {
      "role": "assistant",
      "reasoning": "I should probe both primary and fallback URLs.",
      "content": "Probing the staging endpoints now.",
      "tool_calls": [
        {
          "id": "call_1",
          "function": {
            "name": "http_probe",
            "arguments": "{\"url\":\"https://staging.example.org/health\"}"
          }
        }
      ],
      "timestamp": "2026-12-20T10:14:14Z"
    },
    {
      "role": "tool",
      "name": "http_probe",
      "content": "{\"status\":200,\"latency_ms\":38}",
      "timestamp": "2026-12-20T10:14:15Z"
    }
  ]
}
```

- Supported `role` values: `"user"`, `"assistant"`, `"tool"`, `"system"`.
- `content` may be a plain string or an OpenAI/Anthropic-style content block array (`[{"type":"text","text":"..."}, {"type":"thinking","thinking":"..."}]`).
- `reasoning` *(optional)* also accepts `reasoning_content` or thinking blocks inside `content`.
- `tool_calls` *(optional)* supports OpenAI-style `{ "function": { "name", "arguments" } }` or flat `{ "name", "arguments" }`.

---

### 5. Live Matrix Status Snapshot — `GET /api/matrix/status`

Returns the current runtime, model, context window, and token usage snapshot for a specific Matrix room/thread lane.

**Query Parameters**

| Parameter | Required | Description |
| :--- | :--- | :--- |
| `room_id` | Yes | Matrix room ID (e.g. `!abc:example.org`) |
| `thread_id` | No | Matrix thread root event ID when inside a thread |
| `user_id` | Conditional | Omitted initially; if the gateway returns HTTP `409 Conflict` (e.g. per-user group lanes), FluffyChat automatically retries with `user_id` |

**Response (`200 OK`)**

```json
{
  "schema_version": 1,
  "gateway_epoch": "boot_1766220000",
  "revision": 42,
  "cursor": "42",
  "server_time": "2026-12-20T10:15:02Z",
  "scope": {
    "room_id": "!abc:example.org",
    "thread_id": null,
    "user_id": "@alice:example.org"
  },
  "binding": {
    "status": "bound",
    "session_id": "sess_abc123",
    "lineage_root_id": "sess_abc123",
    "segment_id": "seg_1",
    "lane_id": "lane_dm",
    "generation": 1
  },
  "model": {
    "selected": {
      "model": "claude-sonnet-4-6",
      "provider": "anthropic",
      "source": "session",
      "applies_to": "next_run",
      "fallback": false
    },
    "executing": {
      "model": "claude-sonnet-4-6",
      "provider": "anthropic"
    }
  },
  "context": {
    "context_tokens": 18420,
    "context_limit": 200000,
    "window_usage_percent": 9.2,
    "measurement": "provider_usage",
    "compression": { "count": 0, "state": "idle" },
    "as_of": "2026-12-20T10:15:01Z"
  },
  "usage": {
    "session": {
      "input_tokens": 18420,
      "output_tokens": 2150,
      "cache_read_tokens": 14000,
      "cache_write_tokens": 1200,
      "reasoning_tokens": 640,
      "prompt_tokens": 18420,
      "total_tokens": 20570,
      "api_calls": 4,
      "cost": {
        "currency": "USD",
        "actual": 0.0312,
        "estimated": null,
        "status": "actual",
        "source": "provider"
      }
    },
    "run": null,
    "pending_request": { "request_id": null }
  },
  "runtime": {
    "state": "running",
    "phase": "tool_execution",
    "active_tools": [
      { "tool_call_id": "call_1", "name": "http_probe" }
    ],
    "run_id": "run_99",
    "execution_generation": 1,
    "queue_depth": 0,
    "elapsed_ms": 1850,
    "phase_elapsed_ms": 420,
    "started_at": "2026-12-20T10:15:00Z",
    "finished_at": null,
    "last_outcome": null
  },
  "freshness": {
    "source": "live",
    "stale": false
  }
}
```

Key enum values:
- `binding.status`: `"bound"` or `"unbound"`.
- `runtime.state`: `"idle"`, `"queued"`, `"running"`, or `"unknown"`.
- `runtime.phase` *(optional)*: e.g. `"thinking"`, `"tool_execution"`, `"streaming"`, `"compressing"`.
- `context.measurement`: `"provider_usage"` (exact), `"estimated"` (displayed with `~`), or `"unknown"` (hidden rather than shown as `0%`).
- `cost.status`: `"actual"`, `"estimated"`, or `"unknown"` (never displays `$0.00` when unknown).

---

### 6. Live Matrix Status Stream — `GET /api/matrix/status/events` *(Optional SSE)*

Streams real-time status updates for the same lane parameters as `GET /api/matrix/status`.

**Query Parameters & Headers**
- Same query parameters as `/api/matrix/status` (`room_id`, optional `thread_id`, optional `user_id`), plus optional `after=<cursor>`.
- Also sends `Last-Event-ID: <cursor>` on reconnect.

**SSE Events**

```text
event: status.snapshot
id: 42
data: {"schema_version":1,"gateway_epoch":"boot_1766220000","revision":42,...}

event: status.updated
id: 43
data: {"snapshot":{"schema_version":1,"gateway_epoch":"boot_1766220000","revision":43,...}}

: heartbeat
```

- `status.snapshot`: Full baseline snapshot (data can be the snapshot object directly or `{"snapshot": {...}}`).
- `status.updated`: Incremental state push (same snapshot payload).
- `status.resync_required`: Tells FluffyChat to clear its cursor and accept the next snapshot as a fresh baseline.
- **Heartbeat**: Send an SSE comment (e.g. `: heartbeat\n\n`) every 15–20 seconds so FluffyChat's 35-second liveness watchdog stays reset.

---

## Recommended Integration Strategy Across Hermes Versions

To keep upgrades pain-free across different Hermes versions:

1. **Isolate new routes in a single module** (e.g. `fluffychat_bridge.py` / `fluffychat_bridge.ts`) instead of scattering edits across core Hermes files.
2. **Keep core hooks minimal** — only 2 integration points in Hermes itself:
   - Mount the bridge router onto your existing HTTP server (1 line).
   - Emit runtime state changes (`queued` / `running` / `active_tools` / `idle`) from your Matrix message handler (only needed for Tier 4).
3. **Or run a zero-patch sidecar** if you only want Tiers 1–3: a tiny standalone FastAPI/Node server can read your Hermes SQLite session DB and model config directly with zero modifications to Hermes.

---

## Cross-Version AI Integration Prompt

If you maintain your own Hermes installation (any version) and use an AI coding assistant (Claude Code, Codex, Cursor, etc.), copy this prompt into your Hermes repository alongside this file:

```text
Please add FluffyChat (Grok Edition) gateway compatibility to this Hermes repository,
following the API contract in HERMES_GATEWAY_API.md.

Requirements:
1. First inspect this repository's current web framework, authentication middleware,
   session storage schema, model/provider config loader, and Matrix adapter.
2. Put all new HTTP/SSE route handlers into a single self-contained module
   (e.g., `fluffychat_bridge.py` or equivalent) to minimize merge conflicts on future
   Hermes upgrades.
3. Implement all applicable tiers for this Hermes version:
   - GET /health/detailed (or ensure /health returns status/version/active_runs)
   - GET /api/model/options (grouped by canonical provider slug)
   - GET /api/sessions and GET /api/sessions/{id}/messages (with Matrix room routing)
   - GET /api/matrix/status and GET /api/matrix/status/events (SSE with 15s heartbeat)
4. Reuse this project's existing Bearer token auth and add configurable CORS headers
   for FluffyChat Web.
5. Add unit/integration tests covering each added endpoint, run them, and show example
   curl commands to verify the running gateway.
```
