# Shared Provider Contract

[简体中文](shared-provider-contract.md) | [English](shared-provider-contract.en.md)

Talis **Subscription** mode can connect to any shared gateway that implements this contract. The gateway does not have to be Magpie, and it does not have to run on the same Mac. Enter a base URL under **AI Service Settings → Subscription → Shared Gateway**, and Talis discovers the gateway's providers, models, and optional quotas and shows quota status in the service list.

The default is `http://127.0.0.1:3425/v1` for an existing local Magpie installation. Use another address for a different Mac, a LAN gateway, or a public deployment.

## Gateway Address

- Enter a complete base URL that can be joined with `/models` and `/quotas`, usually ending in `/v1`.
- `http://127.0.0.1`, `http://localhost`, and `http://[::1]` are allowed for local loopback.
- Every other host must use HTTPS.
- The URL cannot contain a query, fragment, username, or password.
- This version sends no API key, OAuth token, or custom authorization header to the shared gateway. The gateway must allow direct access from Talis; private deployments should restrict access at the network layer.
- Model and quota caches are isolated by normalized gateway URL. Changing the gateway does not carry providers over from the previous address.

## Model Discovery: `GET /models`

This endpoint is required. The response uses the OpenAI-compatible shape with a `data` array. Every row must provide `id` and `owned_by`.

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

Fields:

| Field | Required | Purpose |
|---|---|---|
| `id` | Yes | Model ID. Prefer a direct `<owned_by>/<model>` ID; `group/*` is ignored |
| `owned_by` | Yes | Provider grouping key and model owner |
| `provider_name` | No | Display name; Talis falls back to a readable form of `owned_by` |
| `quota_providers` | No | String or string array that merges multiple quota accounts into this provider; defaults to `[owned_by]` |
| `quota_provider` | No | Single-value compatibility form of `quota_providers` |
| `native_endpoints` | No | Supported request paths. Talis can use Responses when `/v1/responses` is present; otherwise it uses Chat Completions |
| `reasoning_levels` | No | Supported reasoning levels. When `low` is present, Talis sends `reasoning_effort=low` on chat requests |

Talis groups rows by `owned_by` and shows one entry per provider:

- A direct model such as `codex/gpt-6.1-sol` is preferred.
- `auto/<model>` is used only when the provider has no direct model.
- `group/*` is a cross-provider route and is never treated as one provider's model.
- When a provider exposes several models, Talis selects a usable one, usually preferring non-preview and `terra` models. The runtime catalog decides the exact choice.

If the gateway returns an empty catalog, a non-200 response, or cannot be reached, Talis keeps the last successful catalog for that same gateway. With no cache, the default gateway shows the built-in Codex entry; a custom gateway does not fabricate providers and instead shows **No shared services returned**.

## Quotas: `GET /quotas`

Quota support is optional. The response can be a top-level array or an object with a `data` array:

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

Every row must provide `provider`. `name`, `kind`, and `plan` are accepted but do not affect quota evaluation in this version.

Supported quota fields:

| Field | Behavior |
|---|---|
| `balance` | String balance. A numeric value above 0 is available; 0 is exhausted; an unparseable value is unknown |
| `windows[].name` | Window name such as `5 hours`, `7 days`, or `monthly` |
| `windows[].remaining` | Number or numeric string for remaining percentage; above 0 is available, at or below 0 is exhausted |
| `windows[].resetsAt` | ISO 8601 reset time, used for the earliest recovery time when exhausted |
| `windows[].unlimited` | `true` means unlimited |
| `windows[].text` + `windows[].display` | Text-status compatibility; `display` containing `ready` is available and `cooling` is exhausted |
| `windows[].balance` | String balance inside a window, evaluated by the numeric balance rule |
| `error` / `readError` | A non-empty string marks that account as unknown |

Multiple rows for one provider are aggregated as multiple accounts:

- Any available account makes the provider **Available** and shows the available account count.
- If no account is available but at least one is unknown, the provider shows **Quota unknown**.
- If every account is exhausted, the provider shows **Quota exhausted** and the earliest reset time.
- A provider with no quota row shows **Quota not provided**.

The service list orders providers as available → unknown → exhausted. Exhausted services stay visible. The status line for the selected service shows its current model, account count, balance, up to three limit windows, and reset time.

If the standard `/quotas` endpoint returns 404 or the request cannot complete, Talis tries the fallback at `GET /magpie/quotas?kept=1`. This is a Magpie compatibility path, not a required part of the public contract; other non-200 responses or invalid JSON do not trigger the fallback. Magpie's MiniMax dual-quota-key merge also remains as a compatibility rule.

## Refresh and Cache

Talis reads the catalog and quotas when Subscription settings open, when the authentication method changes, or when the gateway is saved. The catalog request has a 2-second timeout; each quota HTTP attempt has a 2-second timeout, with one fallback attempt after a 404. A quota failure does not block model discovery.

Catalog and quota caches are separated by gateway. A failed catalog request reuses only the same gateway's last success; a failed quota request keeps the same gateway's last reading. Talis does not poll in the background.

## Minimum Implementation

A working shared gateway only needs to:

1. Serve `GET /models` with an OpenAI-compatible `data` array containing `id` and `owned_by`.
2. Serve a working inference endpoint for the listed models, such as `/v1/chat/completions` or `/v1/responses`.
3. Optionally serve `GET /quotas` in the structure above.
4. Allow direct access from the device running Talis; non-local deployments must use HTTPS.

An existing Magpie gateway satisfies these conditions and remains one verified implementation. The providers visible on this Mac on 2026-12-10 are Google AI Studio, Codex, Gemini Web, Kimi Work, MiniMax Code, ZCode, GCP AI, DeepSeek, and OpenAI API. Any other gateway's list is determined by its runtime `/models` response.

## Data Boundary

Talis accesses only the gateway URL configured by the user. It does not read, copy, or save product login files, OAuth tokens, or account credentials behind that gateway. Subscription requests carry the input and context needed for the current operation and are forwarded by the gateway to the corresponding provider; the gateway's and provider's policies both apply.
