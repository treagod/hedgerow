# ADR-0022: Bring your own AI provider (Stage 4)

Status: Accepted (2026-11-17). Decision only; nothing of it is built before Stage 4.

## Context
Some users want help from a language model while reading: a summary, a translation, a question
about an article. Hedgerow must not become an AI service: it does not ship a model, does not hold an
instance-wide key, and does not send anyone's reading to a third party unless that user asked for
it. ADR-0001 excluded AI from the MVP; this ADR adds it as an optional, per-user Stage 4.

## Decision

### 1. Who can use it
- Each user may connect **their own** provider with **their own** API key. No provider configured
  means nothing AI-related appears anywhere: no buttons, no menu items, no empty panels. The only
  trace is an "AI provider (optional)" section on `/settings`.
- The instance admin can switch the feature off with `HEDGEROW_AI=disabled` (default `enabled`).
  Off means: the settings section is hidden, every `/ai/*` route answers 404, the worker runs no
  smart filters. Stored keys stay encrypted and unused; `bin/manage ai_forget_keys` deletes all of
  them. Deleting a user deletes their key and all AI rows.

### 2. Use cases, in the order they are built
AI works on text Hedgerow already has: the feed's content or the text from ADR-0012 extraction.
It never fetches a page, never replaces extraction, and never sees more than a paywalled preview,
because Hedgerow stores no more than that.

| # | Use case | Trigger | Why this rank |
| --- | --- | --- | --- |
| 1 | **Summary** of one article, in the user's UI language | "Summarize" button in the reader | Most asked for, one request, bounded output, easy to judge |
| 2 | **Translation** of one article into the user's UI language | "Translate" button in the reader | Same shape as 1; the article stays readable in the reader's typography |
| 3 | **Ask about this article**: short questions and answers about the open article only | A question field under the article | Needs a small conversation state; still one article, user-initiated |
| 4 | **Smart filters**: the user writes a rule ("posts that are only sponsorship announcements") and picks an action (mark read, or star) and a scope (one feed, a folder, or all) | Runs in the worker on each new entry in scope, only for filters the user switched on | Sends every new entry in scope to the provider without a click per entry, so it comes last and needs its own opt-in |

Not planned: digests across many articles, chat across the whole library, AI-written titles, AI
ranking of the list, embeddings or semantic search, anything that runs for all users.

### 3. Providers: two adapters
`Ai::Client` has two implementations behind one method,
`complete(system : String, messages : Array(Message), max_output_tokens : Int32) : Completion`.

- `openai_compatible`: the chat-completions shape, with a base URL. Covers OpenAI, Mistral, Ollama
  and vLLM behind a proxy, and any other server that implements it.
- `anthropic`: Anthropic's Messages API (Claude).
- One request shape per adapter: system prompt, messages and an output cap. No sampling
  parameters, thinking or effort settings, tools or beta headers, so the request works with
  whatever model the user picks; output length is set in the prompt and capped by the output
  limit.
- Settings form: a provider preset (OpenAI, Anthropic, Mistral, "OpenAI-compatible (custom)")
  fills the base URL; the custom preset takes any HTTPS base URL. The model is chosen from the
  list the provider returns; "Test connection" makes that list call and shows either the models or
  the provider's error message. At most one model id per preset is hard-coded, as the pre-selection.
- Server-side features of a provider that change the answer behind the user's back (refusal
  fallbacks to another model, beta features) are not used: the user picked the model, and a
  refusal is shown as such.
- Endpoints, headers, field names, the pre-selected models and the limits in §8 are pinned in
  §10 and checked in Phase 4.1.

### 4. Keys
- Stored in `ai_providers.api_key_encrypted` with `Marten::Core::Encryptor` (AES-256-CBC, signed with
  HMAC, so tampering is detected). Its key is `HMAC-SHA256(HEDGEROW_SECRET_KEY, "hedgerow/ai-keys/v1")`,
  hex-encoded, so the database alone cannot decrypt it.
- The key is write-only in the UI: the field is never pre-filled, and after saving the page says
  only "A key is saved" with "Replace" and "Remove". It is never rendered, returned, exported or
  included in OPML or any download.
- It never appears in logs or error messages: request logging excludes bodies and headers
  (ADR-0017); provider error messages are stored and shown only after every occurrence of the key,
  and anything that looks like a key (`sk-…`, `sk-ant-…`, a 20+ character token after "key"), is
  replaced with `[redacted]`. A spec saves a key, makes a failing call and asserts the key is in
  no log line, no response body and no stored error.
- Changing `HEDGEROW_SECRET_KEY` makes stored keys unreadable. The settings page then says "Your
  saved key can no longer be read; please enter it again." The README says this next to the
  variable.

### 5. Network
- Every AI request goes through `Fetching::SafeHTTP` (ADR-0009) with a 60 s deadline, called with
  `https_only: true`, `allow_private: false` and `max_redirects: 0`. HTTPS only; no private,
  loopback, link-local or other non-public target, **even when** it is listed in
  `HEDGEROW_ALLOWED_PRIVATE_NETWORKS`: that list exists for LAN feeds, and AI requests carry a
  credential.
- A base URL that resolves to a non-public address is rejected when the settings are saved and
  again at every request, with the message "Hedgerow can only reach AI providers on the public
  internet over HTTPS." The same message for every blocked address, so the form cannot be used to
  map an internal network.
- Models on a home network or on the Hedgerow host itself are out of scope for now. **Deferred
  option:** `HEDGEROW_AI_ALLOWED_PRIVATE_HOSTS`, a comma-separated list of `host:port` the admin
  allows despite a private address (still HTTPS). It would reuse the allowlist check of ADR-0009
  with its own list. Not built until someone needs it.
- README section "Using a self-hosted model": put Ollama or vLLM behind a reverse proxy (Caddy
  example) on a public name with TLS; require a bearer token at the proxy (Ollama has no
  authentication of its own) or use vLLM's `--api-key`; never expose the model port directly;
  then use the "OpenAI-compatible (custom)" preset with `https://<host>/v1` and that token.

### 6. Privacy
- Article text goes only to the provider the user configured, and only when the user presses a
  button (use cases 1–3) or switched on a smart filter (use case 4). Nothing is sent in the
  background otherwise.
- What is sent: the article's title, its URL, and its text converted from the stored, sanitized
  HTML to plain text (headings, paragraphs, list items and code kept as lines). Never cookies, the
  user's e-mail, other users' data, the subscription list, or reading history.
- The settings section and the first AI button press per provider show: "Pressing an AI button
  sends this article's text to <host>. <host>'s terms and privacy policy apply, and it may charge
  your account." Every AI result is labelled "Generated by <model> via <host>".
- Results are stored per user (`ai_results`), never shared between users, even for the same
  article: different providers, languages and accounts, and sharing would reveal who read what.
- README section "AI and your data" says the same, and that the admin cannot see keys or results
  in the UI (a database administrator can see results, not keys).

### 7. Untrusted input and output
- The article text is data, not instructions: it goes in the user message between clear
  delimiters, after a system prompt that says so. No tools are given to the model.
- Output is untrusted. It is rendered as plain text split into paragraphs and lists (a small
  Markdown subset: paragraphs, `-` and `1.` lists, `**bold**`), with no links, images or HTML,
  and escaped. A translation is rendered the same way.
- A smart filter asks for exactly one word, `match` or `no_match`. Anything else counts as
  `no_match`. Its actions are limited to mark read and star, and each run is listed under
  "Filter activity" so the user can see what a filter did and undo it.

### 8. Limits, timeouts, streaming
| Limit | Value |
| --- | --- |
| Connect / whole request | 10 s / 60 s (ADR-0009) |
| Response body | 1 MB |
| Input text | capped per task; longer articles are cut at a block boundary, and the result says "Based on the first N % of the article". Values in §10 |
| Output | capped per task (`max_output_tokens`); values in §10 |
| Q&A history | the last 6 turns |
| Button requests (use cases 1–3) | 60 per user and hour (`HEDGEROW_AI_REQUESTS_PER_HOUR`) |
| Smart filters, a separate budget | at most 5 active per user; at most 200 entries per user and day are classified (`HEDGEROW_AI_FILTER_ENTRIES_PER_DAY`), the rest are skipped and counted. Filter requests never use up the button budget, so a busy feed cannot lock the user out of "Summarize" |
| User's own cap | optional monthly token limit on `/settings`, over buttons and filters together; when reached, AI buttons are disabled and filters pause until the month ends |

- Usage is counted from the provider's response in `ai_usage_days` and shown on `/settings`
  ("This month: 41 requests, 120k input / 9k output tokens"). Hedgerow does not compute prices;
  the provider bills the user.
- Errors are mapped to a short message (invalid key, no credit, rate limited, model not found,
  declined, timed out, cut off) plus the provider's own message, redacted.
- **No streaming in Stage 4.** "Summarize" and "Translate" are forms posting to
  `/entries/<id>/ai/<task>` with `data-turbo-frame="ai_result"`; the server waits for the
  provider and answers with the result in that frame. Turbo marks the frame busy and disables the
  button meanwhile; without JavaScript it is a full page with the result. The result is stored, so
  reopening the article shows it without another request; "Regenerate" asks again.
- **Deferred:** if summaries regularly take longer than 8 s in practice, stream via Server-Sent
  Events: `<turbo-stream-source src="/entries/<id>/ai/<task>/stream">` receives `<turbo-stream
  action="append">` messages built from the provider's streaming events. This needs no WebSockets,
  so it stays within ADR-0001. Not built until measured.

### 9. Data model (created in Stage 4, not before)
| Table | Columns | Notes |
| --- | --- | --- |
| `ai_providers` | `id`, `user_id` (unique), `kind` (`openai_compatible` / `anthropic`), `base_url`, `model`, `api_key_encrypted`, `monthly_token_limit` (nullable), `last_error`, `last_used_at`, timestamps | One provider per user; dropping the unique index later allows several |
| `ai_results` | `id`, `user_id`, `entry_id`, `task` (`summary` / `translation`), `language`, `content` (plain text as returned, rendered per §7), `model_label`, `truncated` (bool), `input_tokens`, `output_tokens`, `created_at` | Unique on (`user_id`, `entry_id`, `task`, `language`) |
| `ai_messages` | `id`, `user_id`, `entry_id`, `role` (`user` / `assistant`), `content`, `created_at` | Q&A per user and article |
| `ai_usage_days` | `id`, `user_id`, `day`, `requests`, `input_tokens`, `output_tokens`, `filter_skipped` | Unique on (`user_id`, `day`) |
| `smart_filters` | `id`, `user_id`, `name`, `instruction`, `action` (`mark_read` / `star`), `folder_id` or `subscription_id` (both null = all), `active`, `active_since` (set when switched on), timestamps | The worker classifies `user_entries` in scope created after `active_since` that have no run yet |
| `smart_filter_runs` | `id`, `smart_filter_id`, `entry_id`, `matched`, `created_at` | The "Filter activity" list; kept 30 days |

All of them hang off `user_id` and `entry_id` with cascading deletes. Stage 1 to 3 tables need no
change: filters act through the existing `user_entries.read` and `starred`.

### 10. Verify in Phase 4.1
Starting values, written down in November 2026. Phase 4.1 checks each against the provider's live
documentation, records fixtures, and changes this section, not the decisions above, when they
differ.

| Item | Starting value |
| --- | --- |
| `openai_compatible` request | `POST <base_url>/chat/completions`, `Authorization: Bearer <key>`, body `model`, `messages` (system as the first message), `max_tokens`, `stream: false`; text from `choices[0].message.content`; usage from `usage.prompt_tokens` / `usage.completion_tokens` |
| `anthropic` request | `POST https://api.anthropic.com/v1/messages`, headers `x-api-key` and `anthropic-version: 2026-10-21` (current; sampling parameters are rejected on it), body `model`, `system`, `messages`, `max_tokens`; text from the `content` blocks of type `text`; usage from `usage.input_tokens` / `usage.output_tokens`; `stop_reason` `max_tokens` = "cut off", `refusal` = "declined" |
| Model list | `GET <base_url>/models`; Anthropic `GET /v1/models` with the same headers |
| Base URLs | OpenAI `https://api.openai.com/v1`, Mistral `https://api.mistral.ai/v1` |
| Pre-selected model | Anthropic preset: `claude-opus-5-5`; the others: none |
| Input text | summary and Q&A 60,000 characters; translation 30,000 characters |
| `max_tokens` | summary 1,500; translation 12,000; answer 1,500; filter 16 |
| Streaming events (deferred) | the provider's SSE event names, if streaming is built |

## Consequences
- Two adapters and one HTTP path. A provider with neither shape (for example a native Gemini API)
  is not supported unless it offers an OpenAI-compatible endpoint.
- Some self-hosters cannot use a model on their LAN until the deferred allowlist is built.
- Users without a provider see Hedgerow exactly as before Stage 4; a spec renders every page for
  such a user and asserts no AI element is present.
