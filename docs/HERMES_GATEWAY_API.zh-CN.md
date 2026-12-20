<!--
SPDX-FileCopyrightText: 2026 pnutowo

SPDX-License-Identifier: AGPL-3.0-or-later
-->

# Hermes 网关接入指南与 API 契约

[English](HERMES_GATEWAY_API.md) | **简体中文**

FluffyChat (Grok Edition) 通过一组精简的 **只读 HTTP / SSE 接口** 与 **Hermes Agent**（或任意兼容的 Matrix Agent 网关）协作。

由于 Hermes 迭代较快、不同用户部署的版本和分支各不相同，FluffyChat 刻意不依赖绑定某版本的源码补丁，而是将所有接口设计为 **按档位渐进启用、彼此解耦**：你可以只实现需要的部分，既可以挂进任意版本的 Hermes，也可以做成独立的只读 Sidecar 伴生服务。

---

## 渐进兼容档位

| 档位 | 所需接口 | 在 FluffyChat 中解锁的功能 |
| :--- | :--- | :--- |
| **Tier 0（零改动）** | 无需任何 HTTP 接口 | 聊天底部斜杠指令快捷栏（`/status`、`/model`、`/tasks`、`/skills`、`/compress`、`/retry`、`/new` —— 纯 Matrix 普通消息） |
| **Tier 1（基础连接）** | `GET /health/detailed` *（或 `GET /health`）* | 网关连通性测试、延迟显示，以及内网/公网多地址自动容灾切换 |
| **Tier 2（历史会话）** | `GET /api/sessions` *（或 `/v1/sessions`）*<br>`GET /api/sessions/{id}/messages` | 按 Matrix 房间/话题匹配会话，以及结构化会话消息浏览器（工具调用/推理过程折叠、角色筛选、站内搜索、日期分隔） |
| **Tier 3（模型选择器）** | `GET /api/model/options` | 按服务商分组的图形化模型选择器（搜索、推荐模型、快速/推理能力标签） |
| **Tier 4（实时状态）** | `GET /api/matrix/status`<br>`GET /api/matrix/status/events` *（可选 SSE）* | Grok 灵动机器人实时状态指示器（运行中/排队中/工具调用/计时）、实时上下文窗口占用与 Token/费用面板 |

> **优雅降级机制**：
> - `/health/detailed` 返回 `404` 时，客户端自动回退请求 `/health`。
> - `/api/sessions` 返回 `404` 时，自动回退请求 `/v1/sessions`。
> - `/api/matrix/status/events`（SSE）返回 `404`/`405`/`501` 时，自动降级为轮询 `GET /api/matrix/status`。
> - `/api/matrix/status` 返回 `404`/`405`/`501` 时，客户端安静标记为不支持，不会持续报错刷屏。

---

## 通用约定

- **Base URL**：在 FluffyChat 的「设置 → 扩展功能 → Hermes Agent」中按 Profile 配置，支持带子路径前缀的地址（例如 `https://gateway.example.com/p/my-agent`），下方所有路径都会自动拼接到该前缀后。
- **鉴权方式**：可选 Bearer Token 请求头：
  ```http
  Authorization: Bearer <api-key>
  ```
  校验不通过时返回 `401` 或 `403`。
- **响应格式**：JSON 接口返回 `application/json; charset=utf-8`；SSE 接口返回 `text/event-stream; charset=utf-8`。
- **Web 端 CORS** *（仅当 FluffyChat Web 与网关不同源时需要）*：
  ```http
  Access-Control-Allow-Origin: <你的 FluffyChat Web 源地址>
  Access-Control-Allow-Methods: GET, OPTIONS
  Access-Control-Allow-Headers: Authorization, Accept, Cache-Control, Last-Event-ID
  ```
  如果 SSE 经过 Nginx 等反向代理，请关闭响应缓冲（`X-Accel-Buffering: no`、`Cache-Control: no-cache`）。

---

## 接口详细定义

### 1. 健康检查 —— `GET /health/detailed` *（回退：`GET /health`）*

用于连接测试以及内网/公网端点自动故障切换。

**响应（`200 OK`）**

```json
{
  "status": "ok",
  "version": "0.9.0",
  "active_runs": 1,
  "active_sessions": 4
}
```

- `status`：`"ok"` 或 `"healthy"` 视为健康。
- `active_runs` *（可选，整数）*：同时兼容 `api_server.active_runs`、`active_agents`、`running_agents`、`active_tasks`。
- `active_sessions` *（可选，整数）*：同时兼容 `session_count`。
- `version` *（可选，字符串）*。

---

### 2. 模型目录 —— `GET /api/model/options`

用于加载按服务商分组的模型选择器。

**查询参数**

| 参数 | 类型 | 说明 |
| :--- | :--- | :--- |
| `include_unconfigured` | `true` \| `false` | 客户端默认传 `false`，仅拉取已配置可用的服务商 |
| `refresh` | `true` *（可选）* | 用户手动点击刷新时携带 |

**响应（`200 OK`）**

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

- `providers[].slug`：**规范的服务商标识**，客户端发送 `/model <modelId> --provider <slug>` 时会原样使用；需非空且唯一。
- `providers[].models`：该服务商下的模型 ID 列表（非空才会展示）。
- `capabilities`、`featured_models`、`total_models`、`source`、`is_current`、`is_user_defined`、`authenticated` 均为可选字段。

---

### 3. 会话列表 —— `GET /api/sessions` *（回退：`GET /v1/sessions`）*

用于定位当前 Matrix 房间/话题对应的 Hermes 会话。

**查询参数**

- `source=matrix` *（客户端会先带 `source=matrix` 查询，未命中时再不带过滤重试）*
- `limit=50`
- `order=recent`
- `offset=<int>` *（分页偏移，最多翻 3 页）*

**响应（`200 OK`）**

顶层可直接返回数组，或包含 `sessions` / `data` / `items` 数组的对象，并可附带 `has_more` 或 `total`：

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

**房间匹配规则**（满足其一即可匹配）：
1. `session_key` 符合 `agent:<profile>:matrix:<dm|group>:<roomId>`（话题下可追加 `:<threadId>`，群聊按用户分 lane 时可追加 `:<userId>`）；**或**
2. `origin`（也兼容 `origin_json` 或 `metadata.origin`）中包含 `platform`/`source: "matrix"`、`room_id`（或 `chat_id`/`channel_id`）、一致的 `thread_id`（话题内），且为 `chat_type: "dm"` 或匹配当前 `user_id`。

可选详情回退：`GET /api/sessions/{session_id}` *（或 `/v1/sessions/{session_id}`）* 可返回更完整的单条会话详情（直接对象或 `{ "session": { ... } }`）。

---

### 4. 会话消息记录 —— `GET /api/sessions/{session_id}/messages`

用于会话消息浏览器的历史展示。

**查询参数**：`limit=50`、`offset=0`、`order=latest`

**响应（`200 OK`）**

包含 `data` 或 `messages` 数组的对象：

```json
{
  "messages": [
    {
      "role": "user",
      "content": "检查一下测试网关延迟。",
      "timestamp": "2026-12-20T10:14:12Z"
    },
    {
      "role": "assistant",
      "reasoning": "需要依次探测主地址和备用地址的健康检查接口。",
      "content": "正在探测测试网关端点。",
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

- 支持的 `role`：`"user"`、`"assistant"`、`"tool"`、`"system"`。
- `content` 可以是纯字符串，也可以是 OpenAI / Anthropic 风格的内容块数组（`[{"type":"text","text":"..."}, {"type":"thinking","thinking":"..."}]`）。
- `reasoning` *（可选）* 同时兼容 `reasoning_content` 或 `content` 中的 `thinking` 块。
- `tool_calls` *（可选）* 兼容 OpenAI 风格 `{ "function": { "name", "arguments" } }` 与扁平格式 `{ "name", "arguments" }`。

---

### 5. Matrix 实时状态快照 —— `GET /api/matrix/status`

返回指定 Matrix 房间/话题 lane 当前的运行状态、模型路由、上下文窗口占用与 Token/费用统计。

**查询参数**

| 参数 | 是否必需 | 说明 |
| :--- | :--- | :--- |
| `room_id` | 是 | Matrix 房间 ID（如 `!abc:example.org`） |
| `thread_id` | 否 | 话题根事件 ID（仅在话题内携带） |
| `user_id` | 条件携带 | 首次请求不带；若网关返回 HTTP `409 Conflict`（例如群聊按用户隔离会话），客户端会自动补上 `user_id` 重试 |

**响应（`200 OK`）**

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

关键枚举说明：
- `binding.status`：`"bound"` 或 `"unbound"`。
- `runtime.state`：`"idle"`、`"queued"`、`"running"` 或 `"unknown"`。
- `runtime.phase` *（可选）*：如 `"thinking"`、`"tool_execution"`、`"streaming"`、`"compressing"`。
- `context.measurement`：`"provider_usage"`（精确值）、`"estimated"`（前端带 `~` 前缀展示）或 `"unknown"`（未知时隐藏，不会误显示为 `0%`）。
- `cost.status`：`"actual"`、`"estimated"` 或 `"unknown"`（未知时不会误显示为 `$0.00`）。

---

### 6. Matrix 实时状态事件流 —— `GET /api/matrix/status/events` *（可选 SSE）*

按与 `GET /api/matrix/status` 相同的 lane 参数推送实时状态变更。

**查询参数与请求头**
- 与 `/api/matrix/status` 相同（`room_id`、可选 `thread_id`、可选 `user_id`），额外支持 `after=<cursor>`。
- 断线重连时还会发送 `Last-Event-ID: <cursor>` 请求头。

**SSE 事件格式**

```text
event: status.snapshot
id: 42
data: {"schema_version":1,"gateway_epoch":"boot_1766220000","revision":42,...}

event: status.updated
id: 43
data: {"snapshot":{"schema_version":1,"gateway_epoch":"boot_1766220000","revision":43,...}}

: heartbeat
```

- `status.snapshot`：全量基线快照（`data` 可直接为快照对象，或 `{"snapshot": {...}}`）。
- `status.updated`：增量状态推送（同上结构）。
- `status.resync_required`：通知客户端清空游标，以下一条快照作为全新基线。
- **心跳保活**：建议每 15–20 秒发送一条 SSE 注释（例如 `: heartbeat\n\n`），以重置客户端 35 秒的存活看门狗。

---

## 跨版本集成建议

为了在升级 Hermes 时尽量避免合并冲突，建议：

1. **所有新增路由收敛到单个独立模块**（例如 `fluffychat_bridge.py` / `fluffychat_bridge.ts`），不要把适配代码散落到 Hermes 核心文件里。
2. **主程序只留 2 个极简挂载点**：
   - 在现有 HTTP 服务启动处注册该 router（1 行）；
   - 在 Matrix 消息处理器中上报运行态变化（`queued` / `running` / `active_tools` / `idle`，仅 Tier 4 需要）。
3. **零改动 Sidecar 方案**：如果只需要 Tier 1–3（健康检查 + 历史会话 + 模型选择器），可以用一个极简独立服务直接只读 Hermes 的 SQLite 会话数据库与模型配置，完全不改 Hermes 源码。

---

## 跨版本 AI 自动移植 Prompt

如果你在维护自己的 Hermes（任意版本）并使用 AI 编程助手（Claude Code、Codex、Cursor 等），可以把本文件放进你的 Hermes 仓库并直接复制下面这段 Prompt：

```text
请参照 HERMES_GATEWAY_API.zh-CN.md 中的接口契约，为当前 Hermes 仓库补充 FluffyChat (Grok Edition) 网关兼容支持。

要求：
1. 先检查当前仓库的 Web 框架、鉴权中间件、会话存储结构（如 SQLite 表结构）、模型/服务商配置加载方式以及 Matrix 适配器。
2. 将所有新增 HTTP/SSE 路由集中放在单个独立模块中（例如 `fluffychat_bridge.py` 或对应语言模块），尽量减少对现有核心文件的侵入，方便未来升级 Hermes。
3. 结合当前版本实际情况，依次实现各档位接口：
   - GET /health/detailed（或确保 /health 返回 status/version/active_runs）
   - GET /api/model/options（按规范 provider slug 分组返回模型列表）
   - GET /api/sessions 与 GET /api/sessions/{id}/messages（支持 Matrix 房间匹配）
   - GET /api/matrix/status 与 GET /api/matrix/status/events（SSE，带 15 秒心跳保活）
4. 复用项目现有的 Bearer Token 鉴权，并支持可配置的 CORS 头以兼容 FluffyChat Web 端。
5. 为新增接口补齐单元/集成测试并运行通过，最后给出用于验收的 curl 示例命令。
```
