# AI Service Settings

[简体中文](ai-services.md) | [English](ai-services.en.md)

Open **AI Service Settings** from the gear button in the main window, the app menu, or `Command + ,`.

1. Choose **API Key** or **Subscription** as the authentication method.
2. In API Key mode, select a provider and region. Subscription mode lists every service exposed by the shared gateway; use **Shared Gateway** to switch to another compatible gateway. New source installations default to DeepSeek.
3. Choose **Get API Key**, create or view a key in the provider console, enter it in Talis, and save. An existing key is never displayed. Saving with the field blank keeps it.
4. Return to the editor and use **Refine**, **Rewrite**, **Grill-me**, or generate a template.

For a business-specific URL or compatible service, choose **Custom Endpoint** as the region and enter the complete HTTPS base URL from the provider console. The endpoint receives the provider key and the content needed for the request. Do not enter a specific model name when the service is handled by Talis.

Subscription mode does not require an API key. The default gateway is `http://127.0.0.1:3425/v1`; use **Shared Gateway** to enter another compatible address. Local loopback may use HTTP; every other host must use HTTPS. Talis reads the services exposed by `GET /models`, groups them by `owned_by`, and prefers a direct model from that provider. It uses a vendor-level `auto/<model>` only when no direct model exists and never treats a cross-provider `group/*` route as a single service. Talis also reads an optional `GET /quotas` and shows subscription windows, top-up balance, available accounts, and reset time in Settings. When the standard endpoint returns 404, Talis accepts Magpie's `/magpie/quotas?kept=1`. Services with allowance are listed first; exhausted services remain visible with the reason. It does not read, copy, or save product login files or OAuth tokens. If the gateway cannot be reached, Talis keeps the last successful catalog for the same gateway; a custom gateway with no cache does not fabricate providers. If the quota endpoint is unavailable, the last reading is kept and the service directory still loads. See the [Shared Provider Contract](shared-provider-contract.en.md) for the complete interface.

## Supported Services

API Key mode: DeepSeek, Kimi, MiniMax, OpenAI API, Anthropic, Google, xAI, Tencent Hunyuan, Baidu ERNIE, Alibaba Qwen, ByteDance Doubao, and Zhipu GLM.

Subscription mode dynamically lists providers exposed by the connected shared gateway. Magpie on this Mac was verified on 2026-12-10 with Google AI Studio, Codex, Gemini Web, Kimi Work, MiniMax Code, ZCode, GCP AI, DeepSeek, and OpenAI API. Other gateways are determined by their runtime catalog. All supported models use the same read-only preview for Rewrite and Refine, whether connected by API key or through subscription sharing. Text appears as it arrives. If the service sends one complete response, the editor shows it in full. Grill-me shows questions or a final prompt once the response has been validated. The exact list and subscription rights remain controlled by the gateway and service accounts.

Quotas and subscription rights remain controlled by each provider.

## Model Updates

Talis prefers official rolling model aliases. Providers without one may be refreshed from a provider model list or public catalog when AI is used, at most once every 24 hours. Selection is limited to current standard text models in the configured efficiency or regular family and avoids preview, experimental, and high-cost accelerated tiers.

If catalog discovery fails, Talis keeps the existing choice. If a model is explicitly retired, Talis may refresh once and choose a replacement from the same provider. Subscription recovery uses the provider's direct models first, then a vendor-level auto model only when no direct model exists; it never falls back to a cross-provider `group/*` route. Auth, quota, rate-limit, and network errors are shown directly and do not trigger a silent provider or paid-key switch. A Codex failure cannot fall back to OpenAI API through an auto or group route.

Provider API changes, model naming changes, or family repositioning can still require an app update.

## Updates and Key Retention

Updating the app preserves templates, settings, and API keys stored in macOS Keychain. Switching providers clears an unsaved new-key field. Each provider has a separate key.

Opening Settings or switching providers only checks whether a Keychain item exists; it does not read the secret merely to display status. Using, saving, or migrating a key can still cause macOS to request access. To replace a key, enter a new value and save. **Remove API Key** affects only the currently selected provider after confirmation.
