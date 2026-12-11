# 共享 Provider 契约

[简体中文](shared-provider-contract.md) | [English](shared-provider-contract.en.md)

Talis 的“订阅共享”可以接入任何实现本契约的共享网关。用户不必运行 Magpie，也不限定本机：在“AI 服务设置 → 订阅共享 → 共享网关”填写基础地址后，Talis 会自动读取该网关的 provider、模型和可选额度，并在服务列表中显示额度状态。

默认地址是 `http://127.0.0.1:3425/v1`，供已配置 Magpie 的本机直接使用。另一台电脑、局域网或公网网关填写自己的地址即可。

## 网关地址

- 填写可以与 `/models`、`/quotas` 拼接的完整基础地址，通常以 `/v1` 结尾。
- `http://127.0.0.1`、`http://localhost`、`http://[::1]` 可用于本机回环。
- 其他主机必须使用 HTTPS。
- 地址不能包含 query、fragment，也不能在 URL 中写用户名或密码。
- 当前版本不向共享网关发送 API Key、OAuth token 或自定义鉴权头。网关需要允许 Talis 直接访问；私有部署应在网络层限制来源。
- 模型目录和额度缓存按规范化后的网关地址隔离。更换网关后，不会继续显示旧网关的 provider。

## 发现模型：`GET /models`

这是必需接口。响应使用 OpenAI 兼容结构，至少包含 `data` 数组；每行必须提供 `id` 和 `owned_by`。

```json
{
  "data": [
    {
      "id": "codex/gpt-6.1-sol",
      "owned_by": "codex",
      "provider_name": "Codex",
      "native_endpoints": ["/v1/responses"],
      "reasoning_levels": ["low"],
      "quota_providers": ["codex"]
    },
    {
      "id": "deepseek/deepseek-chat",
      "owned_by": "deepseek",
      "provider_name": "DeepSeek",
      "native_endpoints": ["/v1/chat/completions"]
    }
  ]
}
```

字段说明：

| 字段 | 必需 | 作用 |
|---|---|---|
| `id` | 是 | 模型 ID。provider 的直连模型建议写成 `<owned_by>/<model>`；`group/*` 会被忽略 |
| `owned_by` | 是 | provider 分组键，也是模型请求中的 owner |
| `provider_name` | 否 | provider 显示名；缺省时 Talis 使用 `owned_by` 的可读形式 |
| `quota_providers` | 否 | 字符串或字符串数组；把多个额度账户合并到当前 provider，缺省使用 `[owned_by]` |
| `quota_provider` | 否 | `quota_providers` 的单值兼容写法 |
| `native_endpoints` | 否 | 网关支持的请求路径。包含 `/v1/responses` 时 Talis 可使用 Responses 协议；否则使用 Chat Completions |
| `reasoning_levels` | 否 | 支持的推理档位。包含 `low` 时，Talis 会在聊天请求中发送 `reasoning_effort=low` |

Talis 按 `owned_by` 分组，每个 provider 只显示一个入口：

- 优先选择该 provider 的直连模型，例如 `codex/gpt-6.1-sol`。
- 只有没有任何直连模型时，才使用 `auto/<model>`。
- `group/*` 是跨 provider 路由，不会被当成某一家 provider 的模型。
- 同一 provider 有多个模型时，Talis 自动选择一个可用模型，通常优先非 preview 及 `terra` 系列；运行时以目录内容为准。

网关返回空目录、非 200 或无法连接时，Talis 保留同一网关上次成功的目录。默认网关没有任何缓存时显示内置 Codex 入口；自定义网关不伪造 provider，而会显示“共享网关未返回服务”。

## 读取额度：`GET /quotas`

额度接口是可选的。响应可以是顶层数组，也可以是带 `data` 数组的对象：

```json
{
  "data": [
    {
      "provider": "codex",
      "name": "Codex",
      "windows": [
        {
          "name": "7 days",
          "remaining": 74,
          "resetsAt": "2026-12-17T00:00:00Z"
        }
      ]
    },
    {
      "provider": "openai",
      "balance": "$12.40 USD"
    }
  ]
}
```

每行必须提供 `provider`。`name`、`kind`、`plan` 可以附带，当前版本不参与额度判断。

支持的额度字段：

| 字段 | 作用 |
|---|---|
| `balance` | 字符串余额。可解析数值大于 0 时为可用，等于 0 时为用尽；无法解析时为未知 |
| `windows[].name` | 窗口名称，例如 `5 hours`、`7 days`、`monthly` |
| `windows[].remaining` | 数字或数字字符串，表示剩余百分比；大于 0 为可用，小于等于 0 为用尽 |
| `windows[].resetsAt` | ISO 8601 重置时间；用尽时用于显示最早恢复时间 |
| `windows[].unlimited` | `true` 表示不限量 |
| `windows[].text` + `windows[].display` | 文本状态兼容；`display` 包含 `ready` 表示可用，包含 `cooling` 表示冷却 |
| `windows[].balance` | 窗口内的字符串余额，按数字余额规则判断 |
| `error` / `readError` | 非空字符串表示该账户状态未知 |

同一 provider 出现多行时按多个账户聚合：

- 任一账户可用，provider 即为“可用”，并显示可用账户数。
- 没有可用账户但存在未知账户时，显示“额度未知”。
- 所有账户都用尽时显示“额度用尽”，重置时间取最早值。
- 完全没有额度记录时显示“额度未提供”。

服务列表按“可用 → 额度未知 → 额度用尽”排序。额度用尽的服务不会隐藏。选中服务后，状态行显示当前模型、账户数、余额、最多三个限制窗口及重置时间。

标准 `/quotas` 返回 404 或请求无法完成时，Talis 会尝试回退到 `GET /magpie/quotas?kept=1`。这是 Magpie 兼容路径，不是公开契约的必需部分；其他非 200 响应或无效 JSON 不会触发回退。Magpie 的 MiniMax 双额度键合并继续保留为兼容规则。

## 刷新与缓存

Talis 在打开订阅共享设置、切换认证方式或保存网关后读取目录和额度。目录请求上限 2 秒；额度请求的每次 HTTP 尝试上限 2 秒，404 后回退再尝试一次。额度失败不阻塞模型目录。

目录和额度分别按网关缓存。目录失败时只复用同一网关上次成功的结果；额度失败时保留同一网关上次读数。Talis 不进行后台定时轮询。

## 最小实现清单

一个可用的共享网关只需：

1. 提供 `GET /models`，返回包含 `id` 与 `owned_by` 的 OpenAI 兼容 `data` 数组。
2. 对目录中的模型提供可用的推理端点，例如 `/v1/chat/completions` 或 `/v1/responses`。
3. 可选提供 `GET /quotas`，按上述结构返回额度。
4. 让 Talis 所在设备能够直接访问；非本机部署使用 HTTPS。

已有的 Magpie 网关满足这些条件，因此仍是经过验证的实现之一。当前本机可见的 provider 为 Google AI Studio、Codex、Gemini Web、Kimi Work、MiniMax Code、ZCode、GCP AI、DeepSeek 和 OpenAI API；其他网关的列表以运行时 `/models` 返回为准。

## 数据边界

Talis 只访问用户配置的网关 URL。它不读取、复制或保存网关背后的产品登录文件、OAuth token 或账户凭据。订阅请求会携带完成当前操作所需的输入和上下文，由网关转发给对应 provider；相关数据同时受网关和 provider 各自政策约束。
