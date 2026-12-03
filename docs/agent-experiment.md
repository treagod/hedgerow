# Agent experiment log

Hedgerow is built with AI coding agents under fixed ADRs (`docs/adr/`), fixed libraries and gated
phases (`docs/PLAN.md`), the same setup as an earlier Campfire-to-Marten port by the same author. This log records what actually
happened.

**Labels.** *(verified: …)* names the evidence: a file, a test run or the session transcript.
*(assessment)* is the reviewer's judgement. Anything not recorded in one of those says
"not recorded".

## Setup

| Role | Who | Notes |
| --- | --- | --- |
| Architecture agent / reviewer | Claude Code, one session (`34fef6fd`): `claude-fable-5-2` until its usage limit, then `claude-opus-5-5` (switched by the owner with `/model`, effort `xhigh`) | Name and library check, readability spike, ADRs, architecture, plan |
| Implementation agent, Phase 1.0 | Gemini 4 Neon in the Antigravity CLI (`agy`, Google AI Pro), session `43c57a12`, started with `/boost` (delegates to a `DeepInvestigator` and a `DeepCoder` subagent) and `/plan` | Prompt from `docs/PLAN.md` plus the owner's additions (check Marten's source instead of guessing APIs, read the owner's other Marten app for patterns) |
| Reviewer, Phase 1.0 | Claude Code, `claude-opus-5-5` | Re-ran the gate, fixed defects, kept this log |
| Implementation agent, Phase 1.1 | Claude Code, `claude-opus-5-5`, session `b006b9f4` | Phase prompt and three Opus subagents |
| Reviewer, Phase 1.1 | Codex, `gpt-6.2-sol`, effort high | Re-ran the gate, reviewed the request paths, fixed defects and strengthened specs |
| Architectural review after Phase 1.1 | Codex, `gpt-6.2-astra`, effort high, sessions `01a1f946` and `01a1ff44` | Read-only review of `main` at `5dbf107` as a Marten/Crystal maintainer; follow-up on `require`s and `collectartifacts` |
| Fixes from that review | Claude Code, `claude-opus-5-5`, session `520f23f7` | Fixed the findings, re-ran the gate |
| Implementation agent, Phase 1.2 | Claude Code, `claude-opus-5-5`, session `d90db6f1` (effort not recorded in the transcript; `xhigh` was recommended) | Prompt written by the coordinating Claude session; two Explore subagents and one web-fetch subagent; also applied the review fixes |
| Reviewer, Phase 1.2 | Codex, `gpt-6.2-sol`, effort high, session `01a20836` | Read-only review; ran the gate from a temporary copy |
| Implementation agent, Phase 1.3 | Claude Code, `claude-opus-5-5`, session `dbc9b5a7` (effort not recorded) | No subagents; also applied the review fixes |
| Reviewers, Phase 1.3 | Codex: `gpt-6.2-sol` effort high (session `01a209fe-1574`, gate review) and `gpt-6.2-astra` effort high (session `01a209fe-59be`, architecture and framework use), run in parallel | Both read-only |
| Implementation agent, Phase 1.4 | Claude Code, `claude-opus-5-5`, session `e22ce749` (effort not recorded; `xhigh` recommended); owner's walk-through fixes in session `3a14a2c4` | No subagents; started both reviews itself with `codex exec` and applied the fixes |
| Reviewers, Phase 1.4 | Codex: `gpt-6.2-sol` effort high (session `01a212b5-6daa-79c0`) and `gpt-6.2-astra` effort high (session `01a212b5-6daa-7062`), started by Opus in parallel | `-s read-only`; reports written to `tmp/reviews/` |
| Implementation agent, Phase 1.5 | Claude Code, `claude-opus-5-5`, session `5143cdf8` (started with `--effort xhigh`; not recorded in the transcript) | No subagents; owner's walk-through, both reviews and the fixes in the same session |
| Reviewers, Phase 1.5 | Codex: `gpt-6.2-sol` effort high (session `01a21448-35cb-7561`) and `gpt-6.2-astra` effort high (session `01a21448-35cb-7410`), started by Opus in parallel | `-s read-only`; reports in `tmp/reviews/*-1.5.md` |
| Implementation agent, Phase 1.6 | Claude Code, `claude-opus-5-5`, session `279a5556` (started with `--effort xhigh` and `--add-dir ../meridian`) | No subagents; ran the gate, started both reviews and applied the fixes |
| Reviewers, Phase 1.6 | Codex: `gpt-6.2-sol` effort high (session `01a21811-a248`) and `gpt-6.2-astra` effort high (session `01a21811-a247`), started by Opus in parallel | `-s read-only`; reports in `tmp/reviews/*-1.6.md` |
| Implementation agent, Phase 2.1 | Claude Code, `claude-opus-5-5`, session `7bce45f8` (effort `xhigh`, set with `/effort`) | Built the phase, ran the gate, started both reviews as subagents and applied the fixes |
| Reviewers, Phase 2.1 | Claude Code subagents, `claude-opus-5-5`, type `Plan` (no Edit/Write tools), started fresh by the implementation agent: `a3b0fdad` (Sol's prompt: gate, security) and `ad7f60d7` (Astra's prompt: port, lexbor, 2.2 fit) | First phase without a Codex reviewer, by the owner's choice; reports in `tmp/reviews/opus-*-2.1.md` |
| Implementation agent, Phase 2.2 | Claude Code, `claude-opus-5-5`, session `af472420` (effort `xhigh`) | Built the phase, ran the gate, started both reviews as subagents and applied the fixes |
| Reviewers, Phase 2.2 | Claude Code subagents, `claude-opus-5-5`, type `Plan`, started fresh by the implementation agent: `aad4dde7` (Sol's prompt: gate, paywall, robots, SSRF, abuse) and `a042e6dc` (Astra's prompt: claim and worker, queries, Turbo, typography, Stage 3 and 4 fit) | Reports in `tmp/reviews/opus-*-2.2.md` |
| Implementation agent, Phase 3.1 | Claude Code subagent, `claude-opus-5-5`, type `general-purpose`, `a4236248`, started by the coordinating session (`ce7f90ab`) | Phase prompt from `docs/PLAN.md` plus the machine rules (one test run at a time, no pruning, no new packages) |
| Follow-ups and fixes, Phase 3.1 | Claude Code subagents, `claude-opus-5-5`, type `general-purpose`: `a0d044bc` (two owner-reported phone bugs) and `a589c86b` (review fixes) | Prompts written by the coordinator |
| Reviewer, Phase 3.1 | Codex, `gpt-6.2-sol`, effort high, session `01a23737-5500`, started by the coordinator | `-s read-only`; report in `tmp/reviews/sol-3.1.md` |
| Human (repo owner) | — | Fixed stack, scope and constraints in the first prompt; chose the name; approved running external shards; added the bring-your-own-AI requirement |

## Summary

| Step | Agent | Wall time | Output tokens | Human messages | Result |
| --- | --- | --- | --- | --- | --- |
| 0 Name and library check | `claude-fable-5-2` | in the first stretch (04:17–04:37 UTC, 2026-11-12) | (in session total) | 1 (answers to two questions) | "Forage" collides; owner chose Hedgerow |
| 1 Readability spike | `claude-fable-5-2` | 09:01–09:35 and 14:01–14:02 UTC, 2026-11-12 | (in session total) | 1 (mid-turn question) | GO for an own lexbor port; NO-GO for `readability.cr` and `fetcher.cr` |
| 2 ADRs, architecture, plan | `claude-fable-5-2`, then `claude-opus-5-5` from 07:36 UTC, 2026-11-13 | to 2026-11-13 | (in session total) | 1 (new requirement) | ADR-0001–0022, `ARCHITECTURE.md`, `PLAN.md`, `AGENTS.md`, spike summary, design system v0.2 |
| Phase 1.0 Skeleton | Gemini 4 Neon (`agy`) | 13:52–16:49 CET, 2026-11-19 (first file 15:30, all files by about 15:58) | 50,394 main session + 22,356 `DeepInvestigator` + 17,600 `DeepCoder` | 4 | Gate passed as delivered; the review fixed 4 defects and corrected ADR-0002 |
| Phase 1.1 Accounts and web security | Claude Code, `claude-opus-5-5` | 06:37:58–08:07:57 CET, 2026-11-20 | 278,578 main session + 70,366 across three subagents | 3 from the phase prompt onward | Delivered Crystal specs and smoke passed. Review found defects in logging, sessions, invitation claims and admin changes. |
| Architectural review (Phases 1.0–1.1) | Codex `gpt-6.2-astra` (review), Claude Code `claude-opus-5-5` (fixes) | review session open 15:05–21:15 CET, 2026-11-20 (wall clock, not working time); follow-up 19:02–19:05 and fixes 19:06–19:34 CET, 2026-11-21 | review 7,051 + follow-up 2,385; fixes 62,633 | review 1, follow-up 2, fixes 1 | 7 findings (1 high, 4 medium, 2 low), all fixed; gate passed; one commit, "Fix findings from architectural review of Phases 1.0-1.1" |
| Phase 1.2 Fetching core | Claude Code `claude-opus-5-5` (build, fixes), Codex `gpt-6.2-sol` (review) | build 10:25–12:35 CET with a 66-minute usage-limit pause; review 12:42–12:51; fixes 14:12–14:55 CET, 2026-11-23 | build 267,354 + 80,747 across three subagents; review 20,866; fixes 82,016 | build 2 (prompt, one round of two questions), review 1, fixes 2 | Gate passed as delivered; review found 14 (2 high, 6 medium, 6 low); 12 fixed, 1 rejected by the owner, 1 left to the owner |
| Phase 1.3 Feeds, subscriptions, worker | Claude Code `claude-opus-5-5` (build, fixes), Codex `gpt-6.2-sol` and `gpt-6.2-astra` (reviews) | build 19:32–20:57 CET; reviews 20:59–21:17 (Sol) and 21:00–21:03 (Astra); fixes 21:17–22:40 CET, 2026-11-23 | build 251,191; Sol 36,292; Astra 5,557; fixes 206,227 | build 3 (prompt, plan approval, one question); fixes 3 (prompt, plan approval, one round of four questions) | Gate passed as delivered; Sol 12 + 6 low gate gaps, Astra 14; Opus merged them into 25 items: most fixed, a few rejected or documented by the owner's decision |
| Phase 1.4 App shell and opening articles | Claude Code `claude-opus-5-5` (build, owner's walk-through, fixes), Codex `gpt-6.2-sol` and `gpt-6.2-astra` (reviews, started by Opus) | build 10:20–11:25; walk-through 11:36–13:22 with a usage-limit pause; reviews 13:36–13:44 (Sol) and 13:36–13:46 (Astra); fixes 13:46–15:37 CET, 2026-11-25 | build 260,125; walk-through 111,017; Sol 16,713; Astra 16,718; fixes 217,737 | build 2 (prompt, "go on"); walk-through 3 (plus one resent duplicate); fixes 5 (review message, a request for more context on the questions, the answers plus a dialog request, two dialog-shape answers, a status prompt) | Gate passed as delivered; Sol 11 (0 high), Astra 11 (2 high); all 22 answered: most fixed, 4 rejected with reasons, 5 decided by the owner |
| Phase 1.5 Reading actions, feed management, page matrix | Claude Code `claude-opus-5-5` (build, owner's walk-through, fixes), Codex `gpt-6.2-sol` and `gpt-6.2-astra` (reviews, started by Opus) | build 15:54–19:45 with a usage-limit pause; walk-through 19:58–20:56; reviews 20:56–21:04 (Sol) and 20:56–21:06 (Astra); fixes 21:06–23:35 CET with a usage-limit pause, 2026-11-25 | build 217,924; walk-through 113,748; Sol 17,125; Astra 19,372; fixes 233,258 | build 2 (prompt, one round of two answers); walk-through 6; fixes 3 | Reviewed tree failed its gate after the owner's UI change; Sol 12, Astra 11 (six shared); 22 fixed, 1 rejected; the owner's populated dev database found a SQLite migration bug |
| Phase 1.6 Deploy and documentation | Claude Code `claude-opus-5-5` (build, fixes), Codex `gpt-6.2-sol` and `gpt-6.2-astra` (reviews, started by Opus) | build 13:17–14:21; reviews 14:35–14:41 (Sol) and 14:35–14:42 (Astra); fixes 14:42–15:45 CET, 2026-11-26 | build 185,119; Sol 13,400; Astra 9,982; fixes 226,003 | build 2 (prompt, one round of two answers); fixes 3 (review message, "Go ahead", "continue") | Gate passed as delivered; Sol 12, Astra 14; all fixed except one rejected outright (the rename note) and four rejected parts; Opus deleted 19 anonymous Podman volumes of other projects (unrecoverable) |
| Phase 2.1 Extraction engine | Claude Code `claude-opus-5-5` (build, fixes), two `claude-opus-5-5` `Plan` subagents (reviews, prompts written for Sol and Astra) | build 19:57–21:32; reviews 22:12–22:32 (Sol prompt) and 22:12–22:29 (Astra prompt); fixes 22:31 CET to 08:53 CET on 2026-11-28, with a usage-limit pause (22:40–00:06) and the owner away until 08:06 | build 296,105; gate and review start 6,761; Sol-prompt reviewer 116,772; Astra-prompt reviewer 92,171; fixes 302,354 | build 2 (prompt, one round of three answers); fixes 3 (review message, "stop caffeinate afterwards", one round of four answers) | Gate passed as delivered; Sol prompt 2 high, 7 medium, 9 low; Astra prompt 2 high, 7 medium, 8 low; all fixed except two rejected and three deferred to 2.2 |
| Phase 2.2 Pipeline, reader states, reading typography | Claude Code `claude-opus-5-5` (build, fixes), two `claude-opus-5-5` `Plan` subagents (reviews, prompts written for Sol and Astra) | build 20:00–20:54; gate 21:16–22:00 (first run lost to the Mac sleeping); reviews 22:01–22:14 (Sol prompt) and 22:01–22:15 (Astra prompt); fixes 22:15–22:59 CET, 2026-11-28 | build 172,681; gate and review start 6,701; Sol-prompt reviewer 75,460; Astra-prompt reviewer 82,960; fixes 132,473 | build 1 (prompt); fixes 1 (review message) | Gate passed as delivered; Sol prompt 1 high, 6 medium, 8 low; Astra prompt 2 high, 3 medium, 9 low (five shared); all fixed except four rejected, three rejected parts and one left to the owner |
| Phase 3.1 Install and service worker | Claude Code `claude-opus-5-5` subagent (build) | build 11:27–11:53; phone bugs 15:06–15:44; review after that; fixes 15:59–18:21 CET with a usage-limit pause, 2026-12-02 | build 51,620; phone bugs 39,611; Sol 162,486 tokens in total (Codex prints no output-only count); fixes 66,051 | build 1 (prompt); phone bugs 1; fixes 2 (go, "keep the 4 s cutoff") | Gate passed as delivered and deployed before review; Sol 11 (1 high, 6 medium, 4 low); 10 fixed, 1 skipped by the owner's decision |

Session totals at the time of writing: `claude-fable-5-2` 151,249 output tokens in 69 responses,
`claude-opus-5-5` 108,477 in 31 *(verified: transcript)*. The span from first to last message
(2026-11-12 04:17 to 2026-11-13 08:00 UTC) is wall clock; it contains three usage-limit pauses of
264, 266 and 1,054 minutes *(verified: transcript, synthetic "You've hit your 5-hour limit" and
"You've reached your Fable limit" messages)*.

## Step 0: name and libraries

- "Forage" collides with a self-hosted RSS reader PWA of the same name and sits one letter from
  Foragd, an active feed reader. The agent proposed alternatives and stopped; the owner chose
  **Hedgerow** *(verified: ADR-0001, transcript)*.
- Library findings that shaped the ADRs *(verified: ADR-0002, 0008)*: Marten 0.7.1 has a
  query-parameter template crash fixed on `main` at `6179eb89`, so Marten is pinned to a commit;
  `marten_turbo` tags have no `v` prefix (pin with `tag:`); no maintained Crystal feed parser or
  OPML shard exists.
- **Correction (2026-11-20, Phase 1.0 review):** "fixed on `main` at `6179eb89`" was wrong.
  `6179eb89` is only on the branch `fix-template-query-params-segfault` (PR
  martenframework/marten#448, unmerged); `main`'s head `b4937ace` (0.7.2) does not contain it
  *(verified: `git merge-base --is-ancestor 6179eb89 b4937ace` fails in the shards cache)*. The
  Phase 1.0 agent found it; ADR-0002 now pins `main` and carries the fix as a local patch until
  #448 is merged.

## Step 1: readability spike

**Summary.** Fetched 31 articles from 22 feeds (10 personal, 12 public) politely, ran three
extractors and scored them against the feed's own full text or Mozilla's output. Private report
and raw data stay in the maintainer's private data directory, outside the repository; public summary in `docs/spike-readability.md`
*(verified: both files)*.

**Results** *(verified: `docs/spike-readability.md`)*: the own port got the full text of all 25
fetched, non-paywalled articles; Mozilla Readability.js itself lost every code block on two
articles from a site styled with utility CSS, which led to the port's two deviations. The Verge
serves the full text of an article it marks `isAccessibleForFree: false`, which turned "never
bypass paywalls" into "never show extracted text when the page says it is not free" (ADR-0012).
GitHub's robots.txt disallows `/*.atom$`, which split the robots.txt policy between feeds and
article pages (ADR-0008).

**Problems during the spike** *(verified: transcript)*:

| Problem | What the agent did |
| --- | --- |
| Auto mode refused cloning and running the external candidate shards | Stopped and asked; the owner answered "Yes you can run those shards" |
| A built-in safety check blocked `rm -f` with a glob in the spike's output folder | Did not work around it; re-ran without the cleanup, since the files are overwritten |
| GitHub's search API rate limit | Waited, then searched again |
| `timeout` is not on macOS | Ran without it |
| `readability.cr`'s pinned ameba does not compile on Crystal 1.21 | `shards install --production` |
| **The agent's own harness bug**: `String.new(bytes, "utf-8", invalid: :skip)` dropped characters from valid UTF-8 (three 404s, a feed parsed as 9 entries instead of 25) | Found from the 404s, fixed by never transcoding UTF-8, recorded in ADR-0008 as a rule for the production fetcher |
| Crystal compile errors in the harness (trailing `while`, `out` as a variable name) | Fixed |
| The hook that rewrites shell commands (rtk) made the permission classifier re-check commands | Re-issued the rewritten command as is |

**Human messages during the step** *(verified: transcript, queued mid-turn message)*: "did I miss
to give you permissions?" The answer, given at the end of Step 2: no. Two things were blocked
on purpose: auto mode stopped the external shards until the owner approved them, and the
safety check stopped the glob `rm`. *(assessment)* The question shows that the stop to ask for
the shards was not visible enough while the agent kept working on other parts.

## Step 2: ADRs, architecture, plan

**Summary.** 22 ADRs, `docs/ARCHITECTURE.md` (runtime, routes, data model with Stage 2–4
columns marked), `docs/PLAN.md` (Stages 1–4, 16 phases, each with a test-backed gate and a
prompt), `AGENTS.md` and `CLAUDE.md`, the public spike summary and the extractor copy with its
Apache-2.0 notice, design system v0.2 (contrast fixes) *(verified: files)*.

**Requirement added mid-step** *(verified: transcript)*: bring-your-own AI as a later Stage 4,
decision only. It became ADR-0022 and Phase 4.1–4.4; ADR-0001, 0006 and 0009 and the data model
were adjusted so Stages 1–3 need no change for it.

**Inconsistencies the reviewer found in its own documents while writing the plan**
*(verified: edits in this session)*:

| Error | Fixed in |
| --- | --- |
| ADR-0009 and ADR-0020 exempted "loopback" for the test fixture server as a whole, which would have made the gate case "a redirect to 127.0.0.1 is refused" impossible to test | Both now exempt exactly `127.0.0.1:<fixture port>`, and host names go through a replaceable resolver |
| ADR-0002 made confirmation prompts `<dialog>` elements, which cannot open without JavaScript, contradicting its own "every action works without JavaScript" | ADR-0002: confirmations are `popover` elements opened with `popovertarget` |
| ADR-0022's smart filters had no way to find "new entries since the filter was switched on" without changing a Stage 1 table | `smart_filters.active_since` and `ai_usage_days.filter_skipped` added to ADR-0022 |
| `ARCHITECTURE.md` defined "today" as both "the user's day" and "the last 24 hours" | One definition: the last 24 hours |

*(assessment)* The plan was written for less capable implementation models, as the owner asked:
each gate names spec files and the cases they must cover, each phase lists the ADRs to read and
ends with a prompt. Whether that is explicit enough shows only when the first phase runs.

## Open at the end of Step 2

- The owner's approval of the ADRs and the plan; Stage 1 starts only after it.
- The license (ADR-0019 proposes AGPL-3.0-or-later, MIT as the alternative).

## Phase 1.0: Skeleton (Gemini 4 Neon)

**Timeline** (CET, 2026-11-19). The owner started `agy` at 13:52, saw the first file written at
15:30 and all files present by about 15:58 *(owner)*. The transcript has: `/boost` and the phase
prompt at 13:54; a `DeepInvestigator` subagent from 13:55 to 14:30; a plan with two
stop-and-report blockers and two questions at 14:34; the owner's answers at 14:40 and a revised
plan at 14:43; the owner's "sounds good" at 15:27; a `DeepCoder` subagent from 15:27 to 16:46; the
main agent re-ran both gate commands and gave its final report (in German) at 16:49 *(verified:
`transcript_full.jsonl` of the session and both subagents)*. The 44 minutes between 14:43 and
15:27 were the plan waiting for the owner.

**Tokens** *(verified: summed `output_tokens` in the three transcript files)*: 50,394 in the main
session's 42 responses, 22,356 in `DeepInvestigator`, 17,600 in `DeepCoder`. The two subagent files
hold only 18 steps each; whether they record every subagent turn is not verified. Neon itself
estimated "about 20–30 % of a session window" and said it cannot see the quota.

**Human messages** *(verified: transcript)*: 4. `/boost`; the phase prompt; the answers to Neon's
four questions (pin Marten's latest `main` and re-implement the crash fix locally, contrast check
confirmed, Playwright version "your choice", skip axe on the no-JS projects) together with a
question whether Turbo and Stimulus could come from marten-stimulus; "sounds good".

**What Neon got right**
- Found that ADR-0002's pin was impossible (`6179eb89` is on no `main` commit) and stopped to ask
  instead of working around it *(verified: transcript 14:34, `implementation_plan.md`)*.
- Ran the ADR-0020 contrast precondition itself (axe-core 4.10.3 on `demo.html`, both themes,
  desktop and phone, 0 `color-contrast` violations) and asked the owner to confirm before starting
  *(verified: transcript)*.
- Found that Shards rejects a commit pin of `marten` against the companion shards' version ranges
  and solved it with `shard.override.yml` *(verified: `shards lock --local` without the override
  fails on `marten_turbo`'s `>= 0.6.0, < 0.8.0`)*.
- Found in a live container that Alpine has no `/etc/mime.types` (fonts were not served as
  `font/woff2`), that a static build needs `gmp-static`, that `collectassets --fingerprint` does
  not rewrite CSS `url()`, and that copying `/app/cache` put 155 MB of build caches into the image;
  fixed each *(verified: transcript, `config/initializers/mime.cr`, `Containerfile`, reviewer's
  image inspection: static binaries, 83.9 MB)*.
- Found that Marten's `db.from_url` keeps PostgreSQL host, user and password when switching to
  SQLite, and that the stock `{% importmap %}` tag adds a second inline script without a nonce
  *(verified: `src/db/dialect.cr`, rendered `/sign-in`)*.
- The claim behind the axe skip is true: without it, axe hangs on `no-js-desktop` until Playwright
  kills the test *(verified: reviewer's run, 5.8 min)*.
- Left `docs/adr/`, `docs/design-system/` and this log untouched and committed nothing
  *(verified: `git status`)*. The CSS is copied, not rewritten: only the prefix, the layer
  wrappers, `@font-face` and the `.app-auth` rules differ *(verified: `diff -w`)*.

**Gate as delivered** *(verified: reviewer's runs, 2026-11-20)*: `bin/test-all` passed (20 + 20
examples, Playwright 9 + 2) in 39.7 s. `bin/smoke-container` was not timed on the delivered tree,
because the reviewer's edits reached its build context mid-run; the parts it ran before that
(build, `/health`, uid) passed.

**Defects the reviewer fixed** *(verified: files, gate re-run: 24 + 24 examples, Playwright 9 + 2,
38 s; smoke 4 min 13 s)*

| Defect | Fix |
| --- | --- |
| `src/ext/marten_query_params_template_fix.cr` was a different fix (an explicit lookup on `Params::Query`), not `6179eb89`, and said nothing about removing it. The owner had allowed "re-implementing" it; an exact copy can simply be deleted when #448 is merged | Exact copy of `6179eb89` (`resolve_template_value` and `Value#resolve_attribute`) with a delete-and-re-pin comment; Marten's own specs from that commit in `spec/hedgerow/query_params_template_fix_spec.cr` (they crash without the patch); the old spec removed from `settings_spec.cr` |
| `bin/smoke-container` checked one font (Inter, read from the CSS), not the preloaded Fraunces, and not the stylesheets' status or type | Fetches `/sign-in`, all 4 stylesheets, all 6 fonts in the CSS, both preloads (which must equal the CSS URLs) and every module script; fails on anything but 200 with the expected type |
| `src/apps/hedgerow/template/tag/import_map_tag.cr` copied the upstream tag's namespace and `entrypoint:` parsing, which nothing uses | Cut to the argument-less tag; `spec/hedgerow/sign_in_spec.cr` asserts exactly one inline script with the request nonce and no external URL |
| `bin/test-all` and `bin/e2e-server` put Homebrew's `node` and `libpq` on `PATH`, machine-specific fallbacks for the owner's laptop (nvm's default Node 18 shadows Homebrew's Node 26) | Removed at the owner's request (2026-11-20); `.nvmrc` pins Node 22, the scripts only check for Node 20+ |

*(assessment)* A solid first phase: every real obstacle was found and either asked about or solved,
and the gate was honest. The defects are of one kind: where the plan or the owner left room, Neon
took the larger or looser option (a new fix instead of the upstream one, a full copy of a tag, one
font checked instead of all).

**Left as is** *(assessment)*: the `csrf-token` and `csp-nonce` meta tags in `layouts/base.html`
(one line each; Phase 1.1 lists them, the 1.0 nonce spec reads the second); the CSS `url()` rewrite inline in the `Containerfile`.

## Phase 1.1: Accounts and web security (Claude Opus 5.5)

**Timeline.** The phase prompt arrived at
06:37:58 CET and the final assistant message was recorded at 08:07:57 CET on 2026-11-20.
There were three owner messages from the phase prompt onward, including the prompt
*(verified: Claude Code transcript `b006b9f4`)*.

**Tokens.** The main session produced 278,578 output tokens. The three subagents produced
23,720, 29,175 and 17,471, for a combined total of 348,944 *(verified: output tokens summed
by assistant message ID in the main transcript and three subagent transcripts)*.

All named gate files existed,
both database suites passed as delivered, and the container ran read-only as uid 10001.
The implementation covered the account flows with JavaScript off and handled the bcrypt
72-byte boundary. The original English/German key and template checks were preserved
*(verified: source, specs, and review runs)*.

PostgreSQL was running in 0.31 s. The delivered Crystal specs passed with 100 examples each
(SQLite 1 min 8 s, PostgreSQL 1 min 11 s). The first `bin/test-all` reported 90 SQLite and 20
PostgreSQL Playwright passes in 5 min 13 s overall. Review edits had started before those
browser binaries were built. The delivered container smoke passed in 11.32 s using cached layers
*(verified: `podman compose up -d`, `bin/test-all`, `bin/smoke-container`)*.

The first run after the security fixes passed 107 Crystal examples per database. The SQLite
browser run passed 88 and timed out twice, ending the gate at 5 min 16.33 s. Both timed-out
sign-ups had returned 302 while the follow-up GET was still pending. The debug server was
running bcrypt on the request thread under parallel browser load *(verified: Playwright network
traces and the server build flags)*.

The final gate passed in 4 min 46.01 s. Crystal ran 107 examples on SQLite (1 min 10 s) and
107 on PostgreSQL (1 min 12 s). Playwright passed 90 tests in 41.8 s on SQLite and 20 tests in
11.6 s on PostgreSQL. The fresh container smoke build and checks passed in 5 min 0.97 s
*(verified: reviewer runs of `bin/test-all` and `bin/smoke-container`, 2026-11-20)*.

The rebuilt CLI displayed its prompts and hid input in a terminal for `create_admin`,
`create_admin --password-stdin` and `set_password` *(verified: pseudo-terminal check on a
temporary SQLite database)*. The rebuilt production image also returned the HTTPS fix page
on plain HTTP while `/health` returned 200 *(verified: fresh container with default HTTPS
settings)*. The tracked diff and untracked files contained only synthetic
credential fixtures and the public dummy hash. The scan found zero absolute home paths,
private fixture references or provider credentials *(verified: review diff scan)*.

**Defects the reviewer fixed** *(verified: source and regression specs)*

| Severity | File and fix |
| --- | --- |
| High | `src/ext/marten_request_logging.cr` and `src/project.cr`: use Marten's path-only logger in debug mode as well. `spec/security/logging_spec.cr` checks both modes with a real session key, invitation, password and authorization header. |
| High | `src/apps/accounts/session_store.cr`: update existing sessions only and make the daily expiry extension conditional. `spec/apps/accounts/sessions_spec.cr` checks pending refreshes after sign-out, repeated refreshes and every stored column. |
| High | `src/apps/accounts/handlers/sign_up_handler.cr` and `src/apps/accounts/models/invitation.cr`: keep the same invitation from validation through its conditional claim, which rechecks validity. `spec/apps/accounts/registration_spec.cr` checks expired, used and revoked records after lookup. |
| High | `src/apps/accounts/models/user.cr`, `src/apps/accounts/delete_user.cr` and `src/apps/accounts/handlers/admin_user_admin_handler.cr`: serialize role removal and account deletion before checking the last admin. Field-scoped writes in `theme_handler.cr`, `locale_handler.cr` and `time_zone_handler.cr` preserve concurrent role changes. `spec/apps/accounts/admin_spec.cr` checks the current role and rejects malformed role changes. |
| Medium | `src/apps/accounts/models/user.cr`, `src/apps/accounts/handlers/password_handler.cr` and `src/apps/accounts/management/commands/set_password.cr`: update the current password and revoke sessions in one transaction. `spec/apps/accounts/sessions_spec.cr` verifies a stale change preserves the newer credential and its sessions. |
| Medium | `src/apps/accounts/password.cr`: prepare a synthetic dummy hash at the same bcrypt cost so the first unknown sign-in requires one compare. `spec/apps/accounts/sessions_spec.cr` compares actual sign-in requests. |
| Medium | `src/apps/accounts/client_ip.cr`, `config/settings/base.cr` and `src/apps/hedgerow/settings.cr`: reject malformed CIDRs and restrict forwarded scheme inference to production. `src/ext/marten_error_headers.cr` and `src/apps/hedgerow/security_headers.cr` add security headers on framework errors. `client_ip_spec.cr` and `https_spec.cr` check the trust rules. |
| Medium | `src/apps/accounts/management/password_prompt.cr`: use the terminal's no-echo read for both password input modes. `registration_spec.cr` checks the CLI output and exact password bounds. |
| Medium | `spec/security/csrf_spec.cr`, `headers_spec.cr`, `templates_spec.cr` and `throttle_spec.cr`: check registered unsafe routes, nonce and attribute rules, and the expected status at each rate-limit threshold. `src/apps/hedgerow/handlers/health_handler.cr` and `spec/hedgerow/health_spec.cr` declare and test the health route's safe methods. |
| Low | `src/apps/accounts/management/commands/{create_admin,set_password}.cr`, `management/password_prompt.cr`, and `src/locales/{en,de}.yml`: localize the new CLI output. `src/apps/accounts/handlers/admin_invitations_handler.cr` formats dates in the admin's locale and zone. `admin_spec.cr` checks both locales. |
| Low | `spec/apps/accounts/delete_account_spec.cr` and `e2e/accounts.spec.ts`: verify that the wrong password preserves both sessions and an invitation, and follow the complete invitation link in a separate context. Removed the test-only password override from `bin/e2e-server` and `e2e/support/users.ts`. |
| Medium | `bin/test-all` and `bin/e2e-server` build or reuse an optimized Playwright server at `tmp/e2e-server`. `playwright.config.ts` allows time for a cold build. The parallel browser tests keep their bcrypt settings, assertions and request timeouts. |

ADR-0017 and ADR-0021 name the CSRF request header as
`X-CSRFToken`. The pinned Marten version reads `X-CSRF-Token`, which Turbo already sends.
MartenThrottle approximates a rolling window with two weighted buckets. The owner can confirm
whether the documented limits require exact windows. Account deletion cascades through Marten's
ORM. The generated foreign keys lack database-level cascade actions that ADR-0029 describes.
The Phase 1.6 README and TLS deployment checks and the reading view in Phase 1.4 stay in their
planned phases *(assessment)*.

**Resolved by the owner (2026-11-20):** all three were settled by correcting the ADRs to match the
code: ADR-0017 and 0021 name `X-CSRF-Token`; ADR-0017 states that the throttle windows are
approximate; ADR-0029 states that the cascade runs through Marten's `on_delete` in the deletion
transaction and that every new table referencing a user declares it *(verified: ADR diffs in the
Phase 1.1 commit)*. The owner's own `bin/test-all` run after the review passed: 107 + 107
examples, Playwright 90 + 20, 3 min 35 s *(verified: run log)*.


## Architectural review after Phase 1.1 (GPT 6.2 Astra, fixes by Claude Opus 5.5)

**Setup.** The owner asked Codex (`gpt-6.2-astra`, effort high) for a read-only architectural
review of `main` at `5dbf107` "as an experienced Marten Framework and Crystal maintainer". The
reviewer checked the public Marten documentation, the 0.7 guides in `lib/marten` and the installed
source, noting that the pin carries work documented for 0.8, so the installed source decided API
questions *(verified: Codex transcript `01a1f946`)*. A second short Codex session asked whether
shard `require`s belong in `project.cr` and whether `collectartifacts` would simplify the
`Containerfile` *(verified: Codex transcript `01a1ff44`)*. The owner pasted the report into a
Claude Code session, which fixed every finding *(verified: Claude Code transcript `520f23f7`)*.

**Timeline and tokens** *(verified: transcripts)*. The review session was open from 15:05 to
21:15 CET on 2026-11-20; that is wall clock, how long it actually worked is not recorded. Output
7,051 tokens (647 of them reasoning) on 1.13 M input tokens, 92 % of them cached. The follow-up
ran 19:02–19:05 CET on 2026-11-21 (2,385 output tokens). The fixes ran 19:06–19:34 CET on
2026-11-21: 62,633 output tokens in 64 responses, one owner message.

**Findings and fixes**

| # | Severity | Finding | Fix |
| --- | --- | --- | --- |
| 1 | High | The SQLite spec reset and `bin/e2e-server` trusted `conn.test_database?` / the given path, so a development `DATABASE_URL` or a wrong `E2E_DATABASE_URL` could be wiped | `Hedgerow::DB::Dialect::TEST_DATABASE_NAME` (`test`, `e2e`, `*_test`, `*_e2e`) checked on the database actually opened; `bin/e2e-server` applies the same rule before building or deleting |
| 2 | Medium | The boot check accepted SQLite 3.35; Marten 0.7 requires 3.37 | Check, boundary spec, ADR-0005 and PLAN raised to 3.37 (owner's decision) |
| 3 | Medium | An invalid `HEDGEROW_DEFAULT_TIME_ZONE` let the server start and then broke every sign-up | Validated at boot with `Accounts::TimeZones.valid?`, raising `InvalidConfiguration` |
| 4 | Medium | Two concurrent sign-ups with one e-mail: the loser got a 500 | `Accounts::Queries.insert_user` with `ON CONFLICT (email) DO NOTHING` (ADR-0005 rule 6); the loser gets the "e-mail taken" form error, its invitation stays unused |
| 5 | Medium | Self-deletion could run after a concurrent password reset, on the old password | `DeleteUser.call` takes the verified hash and conditions a row write on it inside the transaction |
| 6 | Low | Admin routes' `<id:int>` is `UInt64`; values above `Int64::MAX` raised in `to_s.to_i64` | `Accounts.record_id` returns 404 for them |
| 7 | Low | Admin user and invitation lists loaded the whole table | Marten paginator, 50 per page, stable order, shared `_pagination.html` |

From the follow-up: the `Containerfile` copies templates and locales through `collectartifacts`
instead of one `COPY` per app and Marten's locale directory; `src/cli.cr` no longer requires
`marten/cli` a second time *(verified: the commit "Fix findings from architectural review of Phases 1.0-1.1")*.

**Gate** *(verified: reviewer runs, 2026-11-21)*: `bin/test-all` passed in 4 min 4 s (113 + 113
Crystal examples, Playwright 90 + 20); `bin/smoke-container` passed in 3 min 20 s with the new
image.

*(assessment)* The audit found what two phase reviews had missed, because it read across phases
and against the framework's own contract: the test-database guard came from Phase 1.0, the
SQLite minimum from the ADRs themselves. Every finding was concrete, cited the code and Marten's
source, and held up; none had to be dropped. Worth repeating at the end of each stage.

### Second pass (GPT 6.2 Astra, fixes by Claude Opus 5.5)

**Why.** The owner was not convinced by the first round's fixes: `Accounts.record_id` wrapped a
lookup Marten seemed to handle, and Marten's generic handlers were hardly used. The owner resumed the
Astra session `01a1f946` on 2026-11-22 (19:50–19:58 CET, three owner messages, about 6,700
output tokens) and asked for findings to hand to the implementing agent *(verified: Codex
transcript)*. Claude Code (`claude-opus-5-5`, session `3f758fa2`) applied them on 2026-11-23,
07:38–07:49 CET, 16,358 output tokens in 29 responses, one owner message *(verified: transcript)*.

| # | Finding (all Low) | Fix |
| --- | --- | --- |
| 1 | `AdminUsersHandler` re-implemented a paginated list | `Marten::Handlers::RecordList`; `paginate_queryset` reuses `Accounts.admin_page` so page 0 and negative pages stay page 1 |
| 2 | `SignInHandler` re-implemented the schema lifecycle | `Marten::Handlers::Schema`; credential check and session rotation in `process_valid_schema`, GET/POST only (spec: PUT gets 405), same message and dummy bcrypt work |
| 3 | Above `UInt64::MAX`, `<id:int>` failed in route resolution with a 500, before the handler guard ran | Deviation from the finding: instead of keeping the guard *and* adding a route fix, a `<id:pk>` route parameter (`Hedgerow::RecordIdParameter`) parses Int64 and answers 404 for anything larger; `Accounts.record_id` deleted, handlers use `params["id"].as(Int64)`. Spec covers `Int64::MAX + 1` and a value above `UInt64::MAX` through the full request path |

Astra kept sign-up, account deletion and the settings forms as plain handlers on purpose: a generic
handler would not remove their own logic *(verified: review text)*.

**Gate** *(verified: reviewer run, 2026-11-23)*: `bin/test-all` passed in 3 min 40 s (114 + 114
Crystal examples, Playwright 90 + 20). The `Containerfile` did not change; smoke not re-run.

*(assessment)* The first round's audit found real bugs but fixed one of them in the handler instead
of at the routing boundary, and it missed the second boundary. The owner's doubt, not an agent,
started the second pass. Asking "is this idiomatic for the framework?" is a separate review
question from "is this correct?" and is worth asking explicitly.

### Third pass (owner's review, GPT 6.2 Astra, fixes by Claude Opus 5.5)

On 2026-11-23 the owner reviewed the result personally. Asked in the Astra session `01a1ff44`
(07:54–07:55 CET, about 700 output tokens) whether `collectartifacts` could replace the
`Containerfile`'s separate `COPY` of the Stimulus controllers, Astra said yes, through Marten's
`artifact_dirs` hook, and that its first answer had missed it *(verified: Codex transcript)*.
The owner handed that to Claude Code (`claude-opus-5-5`, session `3f758fa2`, 07:56–08:06 CET,
11,305 output tokens) and, while rejecting its first plan, added a finding of their own: the
`.as(Int64)` casts in the three admin handlers are unnecessary *(verified: transcript)*.

- `Hedgerow::App#artifact_dirs` adds `src/assets/js/controllers` to Marten's defaults; the
  controller `COPY` is gone. `bin/smoke-container` now fails if the directory is missing in the
  container, since the importmap would silently pin no controllers and `/health` would still pass.
- The admin handlers pass `params["id"]` straight to the query; `<id:pk>` already makes it Int64.

**Gate** *(verified: reviewer runs, 2026-11-23)*: `bin/test-all` passed (114 + 114, Playwright
90 + 20, 4 min 40 s); `bin/smoke-container` passed with the controllers check.

*(assessment)* Both points came from the owner reading the code, not from an agent: the
Containerfile line was a leftover the first round should have removed, and the casts were noise
the second round introduced. A human pass over agent-reviewed code still found something.

## Phase 1.2: Fetching core (Claude Opus 5.5, review GPT 6.2 Sol)

**Timeline.** The phase prompt arrived at 10:25 CET on 2026-11-23 and the build report at
12:35 CET. In between, the session was compacted once (11:02) and stopped at the usage limit from
11:25 to 12:31, so about 64 minutes were working time *(verified: Claude Code transcript
`d90db6f1`, synthetic usage-limit messages)*. The Codex review ran 12:42–12:51 CET (session
`01a20836`, `gpt-6.2-sol`, effort high). The fixes ran 14:12–14:55 CET in the same Claude session
*(verified: transcripts)*.

**Tokens.** Build: 267,354 output tokens in the main session, plus 29,958 and 47,009 for two
Explore subagents (lexbor/sanitize APIs, project patterns) and 3,780 for a web-fetch subagent
(the owner's writing voice for the README), 348,101 in all. Review: 20,866 (10,829 of them
reasoning). Fixes: 82,016 *(verified: output tokens summed by assistant message ID; Codex
`token_count` events)*.

**Owner input.** Two questions during the build: the README (PLAN puts it in Phase 1.6; the owner
asked for a minimal one now, "in my voice from dev.to/treagod with no sign of AI slop text") and
image buffering (ADR-0011 says the proxy streams; the owner accepted buffering at most 10 MB as a
noted deviation). Two during the fixes: keep buffering (review finding 5) and the reading of
ADR-0008's candidate cap (finding 6: only the page-link steps are capped, all 7 well-known paths
are tried) *(verified: `AskUserQuestion` answers in the transcript)*.

**As delivered.** The gate passed: 272 + 272 examples, Playwright 90 + 20; `bin/smoke-container`
passed, image 99 MB *(verified: build report; the reviewer's rerun in a temporary copy got the
same counts)*. The agent reported one further deviation from ADR-0009: SafeHTTP writes the request
and reads the response itself instead of handing the socket to `HTTP::Client`, whose retry
swallowed the body-size error and reconnected by host name *(verified: build report and
`src/apps/fetching/safe_http.cr`)*.

**Review: 14 findings** (2 high, 6 medium, 6 low), verdict "incomplete" *(verified: Codex
transcript)*.

| # | Severity | Finding | Outcome |
| --- | --- | --- | --- |
| 1 | High | Control characters in the request target could inject header lines towards the checked peer | Fixed: `bad-url` on every hop, request line percent-encoded |
| 2 | High | Local-use NAT64 `64:ff9b:1::/48` could pass via the private-network allowlist | Fixed: always blocked |
| 3 | Medium | Bad ports and malformed redirects escaped `SafeHTTP::Error` (image proxy 500) | Fixed; also `ImageURL.verify` no longer parses the URL itself |
| 4 | Medium | Caller headers could override `Host` and `User-Agent` | Fixed: transport headers set last |
| 5 | Medium | The image proxy buffers instead of streaming | Rejected by the owner (kept buffering) |
| 6 | Medium | Discovery never reached `/index.xml` and `/feed.json`; weak specs; default deadline untested | Fixed with the owner's reading of ADR-0008 |
| 7 | Medium | The pass-3 refusal spec bypassed `clean` | Fixed with a test-only hook; found a real bug on the way (`&#13;` made whole entries refused) |
| 8 | Medium | The guid fallback used the raw link spelling | Fixed: resolved URL |
| 9 | Low | `width=" 1 "` tracking pixels survived; known-host video embeds dropped | Fixed |
| 10 | Low | Case-sensitive `<img` precheck; the 200-item spec could not catch wrong ordering | Fixed / coverage added |
| 11 | Low | A UTF-8 BOM was lost in `Result#text` | Fixed |
| 12 | Low | Allowlist tested only on `allowed?`; the `HTTP::Client` guard scanned `.cr` files only | Fixed: dialer hook, whole `src/` scanned |
| 13 | Low | No spec for the limit on decompressed bodies | Coverage added |
| 14 | Low | README missed `HEDGEROW_CONTACT_URL`; an unrelated admin assertion in the diff | README fixed; the admin line predates the phase and is left to the owner |

The agent ran each new spec against the old code; it failed there except for findings 10, 11
(parser side) and 13, which closed coverage gaps rather than bugs *(verified: fix report)*.

**Gate after the fixes** *(verified: coordinator runs, 2026-11-23)*: `bin/test-all` passed
(291 + 291 examples, SQLite 1 min 27 s, PostgreSQL 1 min 30 s; Playwright 90 + 20);
`bin/smoke-container` passed (10 s from cached layers).

*(assessment)* Both high findings were real SSRF-boundary bugs that every delivered spec missed,
and the cross-model review found them in nine minutes. Three ADRs disagreed with the code
afterwards, two by the owner's decision (ADR-0008 cap, ADR-0011 buffering) and one by the agent's
(ADR-0009, no `HTTP::Client`).

**Resolved by the owner (2026-11-23):** all three ADRs were corrected to match the code, each with
a dated correction note *(verified: ADR diffs in the Phase 1.2 commit)*.

## Phase 1.3: Feeds, subscriptions and the worker (Claude Opus 5.5, reviews GPT 6.2 Sol and Astra)

**Timeline.** The phase prompt arrived at 19:32 CET on 2026-11-23; the owner approved the plan at
19:46; the build report came at 20:57. One owner question in between ("Do Marten CLI commands
really need translations?"), and one compaction. The two reviews ran in parallel: Sol 20:59–21:17,
Astra 21:00–21:03. Both reports went to Opus in one message at 21:17; it planned, asked four
questions, had the fix plan approved at 21:31 and reported at 22:40 CET *(verified: Claude Code
transcript `dbc9b5a7`, Codex transcripts `01a209fe-1574` and `01a209fe-59be`)*.

**Tokens.** Build 251,191 output tokens, fixes 206,227, no subagents. Sol 36,292 (18,995
reasoning), Astra 5,557 (315 reasoning) *(verified: summed by assistant message ID; Codex
`token_count` events)*.

**As delivered.** The gate passed: 367 + 367 examples, Playwright 135 + 30; smoke passed, image
114 MB. Sol's rerun from a temporary copy reproduced the counts *(verified: PLAN gate record, Sol
report)*.

**Reviews.** Sol: 3 high, 9 medium and six groups of low findings and gate gaps; verdict "still
open". Astra: 2 high, 10 medium, 2 low *(verified: Codex transcripts)*. Overlap: both found the
same two high findings (cleanup deleting a row starred between select and delete; on PostgreSQL,
ingest racing subscribe or unsubscribe), per-host serialization ending at the process boundary,
the HTTP→HTTPS permanent redirect that keeps the `url_key`, and cleanup stopping after one batch.
Only Sol found the per-user limit race (third high), the stale-lease write, the gone-feed snapshot,
the conditional-GET loss, the UTF-16 OPML entity bypass, OPML walker and empty-folder gaps, and the
weak gate specs. Only Astra found the 3,600-feeds-per-30-minutes ceiling, per-entry inserts
(`bulk_create` exists), the `resanitize` overwrite, the content hash missing the base URL, lost
OPML names on a fresh instance, the missing graceful stop, the 1.4 index, and the add-feed handler
re-implementing `Marten::Handlers::Schema`.

**Owner decisions during the fixes** *(verified: `AskUserQuestion` answers)*: document the
per-host limit across processes (no host lease); keep ADR-0007's throughput and document it;
an OPML file naming a gone feed subscribes and gets the "Try again" treatment; CLI output of
`worker`, `vacuum` and `resanitize` stays English.

**Fixes.** Opus merged both reports into 20 numbered findings plus the gate gaps. Fixed: all three
high (row locks `lock_feed`/`lock_user` with a fixed lock order; filters re-applied on each delete
batch; limits rechecked under the user's lock) and most medium and low ones. Documented instead of
fixed, by the owner's decision: M4, M5. Rejected with reasons: the OPML due-row case in M6 (ADR-0007
forbids a row before the inline fetch), the 1.4 index (no queries to plan against yet; noted for
1.4), and four gate-gap suggestions (raw portable `COUNT` in a spec, `dialect_spec` naming SQLite on
purpose, booting a web process for external mode, localized CLI output). Each fixed bug got a spec
that failed on the old code; the three feed-writer races fail only on PostgreSQL, forced with
`Hedgerow::Checkpoint` *(verified: fix report, PLAN gate record)*. The agent changed three existing
specs and listed each; none loosened an assertion *(assessment, from the listed diffs)*.

**Deviations recorded in PLAN** (folded into ADR-0007, 0008, 0014 and 0027 with dated correction notes after the owner's approval, 2026-11-24 *(verified: ADR diffs in the Phase 1.3 commit)*): back-off counting and jitter after the cap,
percent-encoded `url_key`, OPML refusing any `<!DOCTYPE`, non-200 2xx as failure, the per-host and
throughput limits, English CLI output, `Discovery::Error#kind`.

**Gate after the fixes** *(verified: coordinator runs, 2026-11-24)*: `bin/test-all` passed
(402 + 402 examples, SQLite 2 min 9 s, PostgreSQL 1 min 55 s; Playwright 135 + 30);
`bin/smoke-container` passed (11 s from cached layers).

*(assessment)* Two reviewers paid off in the largest phase. Astra spent a sixth of Sol's tokens and
three minutes, found both data-loss races Sol found, and added findings Sol did not make: about
performance and scale, and about framework features that already exist. Sol alone found the third
high finding and almost all the weak gate specs. They overlap on the worst bugs and otherwise
cover different ground.

### Owner's review before Phase 1.4 (fixes by Claude Opus 5.5)

On 2026-11-25 the owner read the Phase 1.3 code and sent five points to the same Claude Code
session (`dbc9b5a7`) at 08:13 CET: use Marten's included routes for the feed paths and look for
other places to apply them; `feed_edit_handler.cr` fits the Schema handler better; one handler per
file (`feed_edit_handler.cr` and `folder_handlers.cr` held three each); could the `Feeds::Page`
base become a template or schema handler; `Page#user` used `not_nil!` although marten_auth has a
sign-in concern; and why `Feeds::Folder` was reopened in its own file *(verified: transcript)*.
Opus asked two questions: the owner extended the change to the Phase 1.1 settings handlers and
chose the `RequireSignIn` middleware plus a small `Accounts::SignedIn` concern for a typed `user`
(Hedgerow has no generated auth app, so marten_auth's handler concern is not there). It finished
at 08:50 CET, 72,287 output tokens *(verified: transcript)*.

- Routes in one map per path prefix (`Feeds::FEED_ROUTES`, `FOLDER_ROUTES`, `OPML_ROUTES`,
  `Accounts::SETTINGS_ROUTES`, `ADMIN_ROUTES`), names now `feeds:edit`, `settings:theme`;
  `csrf_spec` walks the included maps.
- Feed and folder handlers on `RecordUpdate`, `RecordDelete`, `RecordRetrieving` and `Schema`, one
  per file, with `queryset user.subscriptions…` / `user.folders` and `lookup_param :id`, so a
  foreign id stays a 404. `Feeds::Page` deleted; `Accounts::SettingsPage` became a module the
  settings `Schema` handlers include. `Folder` is one class definition.

The coordinator checked the diff against the old handlers: no stale route names, throttles keyed
by path, the same user scoping, and Marten's string field still strips input (`strip: true` by
default), so dropping the explicit `.strip` changes nothing *(verified: source)*.

**Gate** *(verified: coordinator runs, 2026-11-25)*: `bin/test-all` passed (402 + 402, SQLite
2 min 15 s, PostgreSQL 1 min 58 s; Playwright 135 + 30); `bin/smoke-container` passed.

*(assessment)* As after Phase 1.1, the owner's reading found framework features two agent reviews
had missed or only partly named (Astra had flagged one handler re-implementing `Schema`). Agents
here default to hand-written handlers; telling the 1.4 builder to use Marten's generic handlers
and included routes up front should save a round.

**Follow-up** (same session, 08:56–09:08 CET, 4,571 output tokens *(verified: transcript)*): the
owner noticed that `FeedRefreshHandler`, a plain `Marten::Handler`, mixed in
`RecordRetrieving` for `model`, `queryset` and `lookup_param`. That module is the generic
handlers' internal part. Opus changed it to look the subscription up through
`user.subscriptions` and raise `NotFound`, as the admin handlers do. It also extended the PLAN
note: generic handlers need `model` next to `queryset`. The coordinator confirmed in Marten's
`record_retrieving.cr` that only the `model` macro defines `record` *(verified: source)*. Gate:
`bin/test-all` passed (402 + 402; Playwright 135 + 30) *(verified: coordinator run,
2026-11-25)*. Smoke was not rerun for this one-handler change.

*(assessment)* The 08:13 refactor had introduced this, and the coordinator's check of that diff
missed it. The owner's reading caught it.

## Phase 1.4: App shell and opening articles (Claude Opus 5.5, reviews GPT 6.2 Sol and Astra started by Opus)

**Timeline** *(verified: Claude Code transcripts `e22ce749` and `3a14a2c4`, Codex transcripts
`01a212b5-6daa-79c0` (Sol) and `01a212b5-6daa-7062` (Astra))*:
- Build: prompt 10:20 CET, gate passed and reported about 11:25. Two compactions; one "go on" after
  an interruption. The prompt now named the handler and route conventions up front.
- Owner's walk-through: the owner ran the app, clicked through it, and sent points to a second
  Opus session (`3a14a2c4`), 11:36–13:22 CET with a usage-limit pause
  (11:24 local notice, resumed 12:51). Points: settings and "add feed", "new folder", "import
  OPML" as dialogs (as `shourney-marten` does), export out of the import dialog, a drag-and-drop
  OPML box, the theme chooser without an "apply" button, the sidebar artwork at the very bottom,
  an animation for the phone drawer, and the phone's "Feeds" tab feeling odd. Result: the `modal`
  and `dropzone` controllers, added to ADR-0002 at the owner's request.
- Reviews: for the first time Opus started them itself, at the owner's request, with
  `codex exec -s read-only -o tmp/reviews/<name>.md` and prompts kept outside the repository. Both
  ran in parallel: Sol 13:36–13:44, Astra 13:36–13:46 CET. A Codex auto-approval reviewer
  (`codex-auto-review`, effort low) approved Astra's browser reproduction.
- Fixes: 13:46–14:56; then five owner questions, answered at 15:08 together with a new request
  (feed and folder settings, unsubscribe and folder delete as their own dialogs), done at 15:37 CET.

**Tokens** *(verified: summed by assistant message ID; Codex `token_count` events)*: build 260,125
output tokens; owner's walk-through session 111,017; fixes 141,990; questions and the dialog
request 75,747; no subagents. Sol 16,713 (7,480 reasoning), Astra 16,718 (4,726 reasoning),
auto-approval 468.

**Reviews.** Sol: 0 high, 6 medium, 5 low; verdict "not done", no security finding. Astra: 2 high,
6 medium, 3 low, plus a section on what is sound (cursor semantics, handler conventions, layout
against demo.html) *(verified: `tmp/reviews/sol.md`, `tmp/reviews/astra.md`)*. Overlap: stale
Turbo snapshot on Back (Astra high, Sol medium), the live list keeping opened cards, and a
malformed cursor on an entry URL marking the entry read. Only Sol: the next link across a page
boundary, weak list, authorization, Today and browser assertions, the stale gate record, the
no-JavaScript System theme loading both artworks, the page walk, closing the OPML dialog, the
ingest-to-render security case. Only Astra, mostly from measurements on 200,000 rows: the cursor
walking the user's rows (now a row-value comparison), the sidebar count without a covering index,
card pages loading article bodies, two simultaneous opens rendering a card unread, the expired
session inside a frame, folders reopening on every sidebar reload and a 30 px toggle,
`Vary: Turbo-Frame`, the reader data at the 8-key limit.

**Fixes** *(verified: Opus's per-finding report against both review files)*: every one of the 22
findings appears in the report. Fixed: most, each bug with a spec that failed before. Rejected
with reasons: Sol's next link across the page boundary (ADR-0003 puts `current=` on 1.5's
pagination frames), Astra's card bodies (Marten has no column deferral, at most 30 rows),
normal PostgreSQL planner settings in the plan check, the count running twice per open (ADR-0003
prescribes it). Owner decisions: keep the list as built and amend ADR-0003; accept the second
artwork download for System without JavaScript; collapsed folders stored server-side in 1.5;
amend ADR-0002's `list-state` line; patch Marten's `Template::Value#hash` in `src/ext` (the
upstream issue text is drafted, not filed). ADR-0002 and 0003 got dated amendments "at the
owner's request".

**Gate as reported by Opus**: 428 + 428 examples, Playwright 359 passed (296 + 63), 26 skipped;
smoke passed, image 114 MB *(verified: PLAN gate record)*.

**Gate on the final tree** *(verified: coordinator runs, 2026-11-25)*: `bin/test-all` passed
(428 + 428 examples, SQLite 2 min 15 s, PostgreSQL 2 min 0 s; Playwright 296 + 63 passed, 26
skipped); `bin/smoke-container` passed.

*(assessment)*
- **Opus starting the reviews worked.** It removed two relays, the original reports stayed on disk
  for comparison, and Opus did not drop a finding.
- **The two reviewers again covered different ground.** Astra measured plans on large synthetic
  data and reproduced Turbo behaviour in a browser; Sol checked the gate bullet by bullet.
- **The owner's walk-through found what no review looks for**: how the app feels (dialogs instead
  of pages, an "apply" button that should not exist, the drawer).
- **Coordinator slip.** The coordinator started a gate run while Opus's final run was still going.
  It stopped its run after about 20 seconds, still compiling, before any database access.
- **Outside the phase.** Sol (effort medium) filled the development database for the owner's
  account, writing only under `tmp/`.

## Phase 1.5: Reading actions, feed management, the full page matrix (Claude Opus 5.5, reviews GPT 6.2 Sol and Astra started by Opus)

**Timeline** *(verified: Claude Code transcript `5143cdf8`, Codex transcripts `01a21448-35cb-7561`
(Sol) and `01a21448-35cb-7410` (Astra))*:
- Build: prompt 15:54 CET on 2026-11-25. A usage-limit pause ended at 17:52. Two owner answers at
  19:06: amend ADR-0002 for focus handling and the star error line, and keep the list on the
  phone. Status at 19:45: the gate was running. The prompt asked for `--effort xhigh`; the
  transcript does not record the effort.
- Owner's walk-through in the same session, 19:58–20:56 CET:
  - `bin/dev` failed on the owner's populated development database. The new `collapsed`
    migration hit "FOREIGN KEY constraint failed" on SQLite.
  - UI points: a double checkmark, styled tooltips for the reader icons, the star icon
    misleading, unstar in Starred not removing the card (still there after a reload), a better
    icon for "mark unread", and previous/next arrows only useful on the phone.
  - Two answers: an envelope icon for "mark unread", previous/next on the phone only.
  - Two follow-ups: re-starring brings the card back; "Nothing starred yet" after the last card
    goes.
- Reviews: started by Opus at 20:56. Sol 20:56–21:04, Astra 20:56–21:06 CET. Two
  `codex-auto-review` approvals (effort low) ran alongside.
- Fixes: 21:06 to 23:35 CET. A usage-limit pause ended at 22:51. The owner asked for a shortcut
  list (21:24) and answered two questions: shortcuts get an on/off switch in Settings, and admin
  tables become cards on phones.

**Tokens** *(verified: summed by assistant message ID; Codex `token_count` events)*: build 217,924
output tokens, walk-through 113,748, fixes 233,258 (session 564,930); no subagents. Sol 17,125
(8,126 reasoning), Astra 19,372 (6,099 reasoning), auto-approvals 1,833.

**Reviews** *(verified: `tmp/reviews/sol-1.5.md`, `tmp/reviews/astra-1.5.md`)*:
- **Sol**: 2 high, 7 medium, 3 low; verdict "incomplete".
- **Astra**: 2 high, 6 medium, 3 low, plus a section on queries, framework use and replay.
- **Overlap (six findings)**: the history test timing out in six projects, because the owner's
  change hid "Next" on wide screens and the test still clicked it, so the reviewed tree did not
  pass its gate; the tooltip test reading CSS too early; the folder toggle overwriting a
  concurrent rename; the open card lost at a page boundary; "Load more" on exactly 30 rows; the
  page walk depending on test order.
- **Only Sol**: focus falling to `<body>`; single-key shortcuts firing from anywhere; a row
  arriving between the list query and the `MAX(id)` cutoff; the weak ADR-0028 spec; missing
  authorization and replay cases; the phone Invitations table clipping "Revoke".
- **Only Astra**, from reproductions with held requests and the schema editor:
  - a late Star answer showing the old article under the new URL;
  - lazily loaded cards laid out side by side;
  - the `collapsed` migration unable to roll back on populated SQLite;
  - a plain-text 502 leaving Star silently unchanged;
  - every `AbortError` suppressed;
  - the cutoff's 11 ms on SQLite.

**Fixes** *(verified: Opus's per-finding table against both review files)*:
- All 23 findings are answered: 22 fixed, Astra 10 rejected with a measurement (`LIMIT 1` makes
  PostgreSQL walk the primary key).
- Each fixed bug got a test that failed before; Sol 7, 10 and 11 are new coverage.
- The first gate run after the fixes failed 2 of 539 browser tests (controllers loading after a
  first tap, focus lost to a sidebar reload). Both were fixed, and the focus tests then passed 160
  repeated runs.
- New `src/ext` patches, each with a spec and a draft in `docs/upstream/`: Marten's `maximum` as
  Int32, Marten's SQLite `add_column`/`drop_column` table rebuild under `foreign_keys=true`. Turbo
  8.0.23's frame-advance `AbortError` is recorded upstream only; it has no workaround.

**Gate as reported by Opus**: 447 + 447 examples, Playwright 651 passed (539 + 112), 86 skipped;
smoke passed, image 115 MB *(verified: PLAN gate record)*.

**Gate on the final tree** *(verified: coordinator runs, 2026-11-26)*: `bin/test-all` failed once:
447 + 447 examples passed (SQLite 2 min 24 s, PostgreSQL 2 min 11 s), Playwright SQLite 539
passed, PostgreSQL 111 passed and 1 failed. `reading.spec.ts:244` ("an article opened past the
first page keeps its card"), `desktop-light`, passed every assertion, then hung in
`context.close()` until the 30 s timeout; it took 2–4 s in Opus's run. Repeated 20 times on
PostgreSQL it passed 20 of 20, so it is flaky (1 in 21), not broken. `bin/smoke-container`
passed.

**Flake fix by the coordinator** (owner's go-ahead, 2026-11-26): the two tests that hold a
request with `page.route` (`reading.spec.ts`, the page-boundary test and the late Star answer)
call `page.unrouteAll({ behavior: "ignoreErrors" })` before `context.close()`, because a held
request that Turbo cancelled stays open and `close()` waits for it. Each test then passed
20 of 20 on both databases. Gate *(verified: coordinator runs, 2026-11-26)*: `bin/test-all`
passed (447 + 447 examples, SQLite 2 min 21 s, PostgreSQL 2 min 14 s; Playwright 539 + 112
passed, 86 skipped); `bin/smoke-container` passed.

*(assessment)*
- **The owner's real database found what the suite cannot.** Every spec and e2e database starts
  empty, so a migration that only fails with rows passed everywhere. Opus proposed an upgrade test
  on a populated database for Phase 1.6.
- **Both reviewers caught that the tree did not pass its own gate** after the owner's UI change.
  The owner's walk-through came between Opus's last gate run and the reviews; the review message
  did not ask for a gate run first.
- **Astra again reproduced instead of reading.** Its high findings came from held requests in a
  browser and a real schema editor run.
- **The phase grew.** The page matrix now runs 651 browser tests, against 359 in Phase 1.4.

## Phase 1.6: Deploy and documentation (Claude Opus 5.5, reviews GPT 6.2 Sol and Astra started by Opus)

**Timeline** *(verified: Claude Code transcript `279a5556`, Codex transcripts `01a21811-a248`
(Sol) and `01a21811-a247` (Astra))*:
- Build: prompt 13:17 CET on 2026-11-26. One round of two owner answers at 13:34:
  - the Meridian examples make a best effort for the proxy subnet, plus an upstream request;
  - only `HEDGEROW_DATABASE_PASSWORD`, no `DATABASE_PASSWORD`.
- Report at 14:21: gate passed, including `bin/smoke-container` twice in a row and both
  `meridian plan`.
- No owner walk-through this time.
- Reviews: Opus ran the gate first, then started both. Sol 14:35–14:41, Astra 14:35–14:42 CET.
  One `codex-auto-review` approval (effort low) ran alongside.
- Fixes: 14:42–15:45 CET. The owner sent "Go ahead" (14:50) and "continue" (15:03).
- Other Codex sessions that day belonged to other projects and are not counted.

**Tokens** *(verified: summed by assistant message ID; Codex `token_count` events)*: build 185,119
output tokens, reviews and fixes 226,003 (session 411,122); no subagents. Sol 13,400 (4,842
reasoning), Astra 9,982 (2,129 reasoning), auto-approval 160.

**Reviews** *(verified: `tmp/reviews/sol-1.6.md`, `tmp/reviews/astra-1.6.md`)*:
- **Sol**: 2 high, 8 medium, 2 low; verdict "still open".
- **Astra**: 3 high, 8 medium, 3 low, plus a section on what is fine.
- **Overlap**:
  - backup and restore able to destroy the last good copy (both high);
  - the `DATABASE_PASSWORD` rename;
  - rollback steps;
  - the Docker build needing `-f Containerfile`;
  - the Meridian admin command echoing the password and first-deploy prerequisites;
  - the PostgreSQL major-version boundary and the last-admin rule (Sol 12 and Astra 14, answered
    together).
- **Only Sol**:
  - Compose trusting its whole subnet, PostgreSQL included;
  - the worker and HTTPS smoke checks able to pass while broken;
  - secret files readable under a `022` umask;
  - the smoke run reachable from the network;
  - the Lucide and Feather notices.
- **Only Astra**:
  - the Meridian restore naming containers that do not exist;
  - the blue/green window not tested;
  - `pg_isready` without `-h`;
  - Podman's 10 s stop timeout cutting the worker's drain;
  - Compose ignoring settings the README names;
  - a project-name collision;
  - leaked anonymous volumes;
  - a second smoke run tearing down the first.

**Fixes** *(verified: Opus's per-finding table against both review files)*:
- All 26 findings are answered.
- Rejected with reasons (one whole finding, the rest parts of findings):
  - the empty-secret hook (Podman refuses the empty input);
  - `/health` passing while pages refuse (Meridian's probe bypasses the proxy);
  - the `DATABASE_PASSWORD` rename note (no release ever named it);
  - Alpine and static-library notices (no image is published);
  - a subnet clash with a live deployment (`compose up` fails first).
- Everything else is fixed. Opus put each fixed bug back once and saw its check fail. Compose now
  trusts only Caddy's fixed address, by the owner's decision.
- Two new upstream drafts for Meridian: a fixed proxy address and the stop timeout.
- Still open for the owner:
  - on rootless Podman the rate limit may see every visitor as Caddy's address, to be checked on
    the first real deploy;
  - notices for a published image.

**Incident: other projects' data deleted.** Astra found leaked anonymous volumes. To sort
Hedgerow's from others', Opus looked into all 31 anonymous Podman volumes with
`podman run --rm -v <volume>:/v:ro alpine …`. `--rm` deletes anonymous volumes attached to the
container, even read-only ones, so the loop deleted all 31.
- 12 were Hedgerow's smoke leftovers.
- 19 were not Hedgerow's: 10 PostgreSQL data directories and 9 Dragonfly dumps from July and
  November. Their pairing suggests test runs of another project; `lagerfeuer` uses PostgreSQL
  and Dragonfly.
- None was in use. Named volumes (`lagerfeuer_*`, `shourney-*`, `sailfish_cr_freshrss_*`,
  `hedgerow_pgdata`) are untouched.
- There is no backup. Opus stopped, reported it at once (14:48 CET), and saved a memory note.
  The owner answered "Go ahead".
- *(verified: transcript commands at 14:46 CET and Opus's report)*

The coordinator then added a rule to AGENTS.md: remove only what the session created, checked
by name or ID; never prune; never mount an existing volume into `run --rm`.

**Gate as reported by Opus**:
- 448 + 448 examples, Playwright 539 + 112 passed, 86 skipped.
- `bin/smoke-container` passed twice (81 s each), with nothing left behind.
- `meridian plan` exit 0 for both examples.
- *(verified: PLAN gate record)*

**Gate on the final tree** *(verified: coordinator runs, 2026-11-26)*:
- `bin/test-all` passed: 448 + 448 examples (SQLite 2 min 22 s, PostgreSQL 2 min 14 s);
  Playwright 539 + 112 passed, 86 skipped.
- `bin/smoke-container` passed (single, compose, worker, upgrade), with `SMOKE_HTTP_PORT=18080`.
- `meridian plan` exited 0 for both examples.
- The Podman volume list was identical before and after the runs.

*(assessment)*
- **The worst event of the experiment so far happened outside the code.** An inspection command
  with a side effect destroyed data from other projects. No prompt or AGENTS.md rule covered the
  shared container runtime.
- **The reviews again found operational faults, not code faults.** Both reviewers' high findings
  were about backups and restore, the part a self-hoster relies on once.
- **Proving each check by putting the bug back** made the fix report the most checkable one so
  far.

## Phase 2.1: Extraction engine (Claude Opus 5.5, reviews by two Opus 5.5 subagents)

**Timeline** *(verified: Claude Code transcript `7bce45f8` and its subagent transcripts
`a3b0fdad` and `ad7f60d7`)*:
- Build: prompt 19:57 CET on 2026-11-27, effort `xhigh`. One round of three owner answers at
  20:19:
  - "passes the sanitizer unchanged" means sanitizing keeps the output;
  - robots.txt failures are not cached, only real answers;
  - Opus may run the extractor read-only over the spike's private pages.
- Report at 21:32: gate passed, timings measured, three upstream drafts.
- No owner walk-through (no UI in this phase).
- The owner had asked for the reviews to be done by Opus subagents instead of Codex. Opus ran
  the gate first (one flaky Playwright test on the first run, `reading.spec.ts:372`, the known
  Turbo abort; the rerun passed), then started two fresh `Plan` subagents at 22:12 with the two
  prompt files unchanged plus one read-only line. They finished at 22:32 (Sol's prompt) and 22:29
  (Astra's prompt). Opus saved both reports verbatim before acting on them.
- Fixes: 22:31 CET. A usage limit stopped the session at 22:40; it resumed at 00:06 and asked
  four questions at 00:17, which the owner answered at 08:06. Report at 08:53 CET on 2026-11-28.
- A separate session on the same morning of 2026-11-27 (`543e9706`) made the `update_columns`
  change on the branch `use-update-columns` (`f4ebcfe`, pushed). Phase 2.1 was built on top of
  that branch, not on `main`.

**Tokens** *(verified: summed by assistant message ID)*: build 296,105 output tokens; gate and
review start 6,761; fixes 302,354 (main session 605,220 in 369 responses). Reviewer with Sol's
prompt 116,772 in 61 responses, with Astra's prompt 92,171 in 52. Codex was not used.

**Reviews** *(verified: `tmp/reviews/opus-sol-2.1.md`, `tmp/reviews/opus-astra-2.1.md`)*:
- **Sol's prompt** (gate, security, licence): 2 high, 7 medium, 9 low; verdict "not done".
  - High: `<noscript>` content parsed again without the parse limits; lexbor quadratic in the
    attributes of one tag.
  - Medium: robots.txt without a size cap and with O(pieces × offset) matching; the paywall check
    failing open; a port beyond Int32 raising; the sanitizer gate assertion weaker than written;
    no memory bound; the gate record claiming no ADR was edited; robots not checked for redirect
    targets.
- **Astra's prompt** (port fidelity, lexbor, Phase 2.2): 2 high, 7 medium, 8 low, plus sections
  on performance, 2.2 readiness, what is fine and the spike file.
  - High: `<div>` paragraphs deleted by conditional cleaning; robots returning the same `false`
    for "disallowed" and "unreachable".
  - Medium and low: mostly places where the port differs from Readability.js 0.6.0 (form and
    fieldset, title headings, scoring one point low, ancestor depth, `href="#"`, preparation
    order), a memoization, work lost when the limit runs out, Windows-1252 decoding, srcset-only
    images.
- **Overlap**: the srcset-only images and the ISO-8859-1 versus Windows-1252 decoding.
- Both reviewers ran commands (release-build probes, timings) and gave measured numbers, not
  only readings.

**Fixes** *(verified: Opus's per-finding table against both review files)*:
- All 35 findings are answered.
- Rejected with reasons:
  - "a page that cannot be parsed counts as paywalled": `extract` refuses the same pages, so no
    text comes from them;
  - `base-href/absent.txt` with one line: that case tests URL resolution exactly.
- Deferred to 2.2 and written into the gate record: `extract` refusing a declared paywall page
  (the pipeline calls both), robots for redirect targets, and the 2.2 readiness notes.
- By the owner's decisions: robots raises `SafeHTTP::Error` when unreachable; the 17 WHATWG
  labels of windows-1252 are decoded as windows-1252 (Phase 1.2 code); the spike file is
  deleted.
- Everything else is fixed, including a third `src/ext/` patch (`URI.parse` port overflow) with
  an upstream draft. Opus ran the new specs once against the code from before the review: 32
  examples fail there. The ones that pass there guard new code only.
- Open for the owner: a cap on the number of robots.txt rules (a hostile 512 KB file costs up to
  0.57 s per check), microdata paywall markup, the limits in ADR-0012's known gaps, robots
  behind too many redirects, and switching feed discovery to the bounded parse.
- ADR-0012 differs from the last commit in lines 18–19 and 46–48. No agent session wrote it
  (file time 15:23 CET on 2026-11-27, before the phase; no matching tool call in the Claude or
  Codex transcripts of that day); it is probably the owner's edit.

**Bugs found outside the phase's code**:
- Crystal's `String.new(…, invalid: :skip)` dropped a character about every kilobyte. Every
  non-UTF-8 page and feed had been affected since Phase 1.2. Found by the build, through the
  `latin1` fixture.
- lexbor's parse is quadratic in nesting depth, `<option>` count and attributes per tag.
- Feed discovery (Stage 1) still parses with the unbounded parser.

**Gate as reported by Opus**:
- 531 + 531 examples, Playwright 651 passed, 86 skipped, 11 min 57 s.
- *(verified: PLAN gate record)*

**Gate on the final tree** *(verified: coordinator run, 2026-11-28)*:
- `bin/test-all` passed: 531 + 531 examples (SQLite 2 min 28 s, PostgreSQL 2 min 23 s);
  Playwright 539 + 112 passed, 86 skipped.
- The Podman volume list was identical before and after the run.
- Privacy scan of the uncommitted files: no personal paths, addresses or private page content;
  the spike pages appear only by the IDs `docs/spike-readability.md` already lists.

*(assessment)*
- **Opus reviewers worked well for this phase.** They found 35 findings, more than any Codex
  pair in Stage 1, and both backed theirs with measurements. Most were real: the fixes table
  rejects two. Shared blind spots between builder and reviewer did not show; Astra's prompt in
  particular found fidelity gaps to Readability.js that the builder had not looked for. One
  phase is not enough to say whether an Opus reviewer misses what a different model would find.
- **The cost moved to tokens.** The two reviews took 208,943 output tokens, against 23,382 for
  the Codex pair in Phase 1.6.
- **The most valuable finds were outside the plan**: the Crystal decoding bug in Stage 1 code,
  and lexbor's quadratic parse, which also affects feed discovery today.

## Phase 2.2: Pipeline, reader states, reading typography (Claude Opus 5.5, reviews by two Opus 5.5 subagents)

**Timeline** *(verified: Claude Code transcript `af472420` and its subagent transcripts
`aad4dde7` and `a042e6dc`)*:
- Build: prompt 20:00 CET on 2026-11-28, effort `xhigh`. The context was compacted once (20:24).
  No questions during the build. Report at 20:54: gate passed, both 2.1 open items closed (a cap of
  2,000 robots.txt rules; feed discovery on `Lexbor::Parser.bounded`), no new dependency bug, five
  decisions for the owner, and a recipe for trying every reader state with `bin/dev` and the
  fixture feed.
- No owner walk-through: the owner sent the review message at 21:16 straight after the build.
- Gate before the reviews: the first run (21:16–21:48) failed on PostgreSQL, one failure, 28.5 min
  instead of about 2.5; the Mac had slept during it. Opus started `caffeinate`, saved a memory to
  keep it running through review rounds, and the rerun (21:48–22:00) passed.
- Reviews: two fresh `Plan` subagents started at 22:01 with the two prompt files unchanged plus the
  read-only line; they finished at 22:14 (Sol's prompt) and 22:15 (Astra's prompt). Opus saved
  both reports before acting on them.
- Fixes: 22:15 CET, one more compaction at 22:27. One gate run failed (22:42–22:45, two
  assertions in `entry_spec.cr` that did not expect the new `data-reading-source` attribute); the
  next one passed (22:45–22:58). Report at 22:59 CET.

**Tokens** *(verified: summed by assistant message ID)*: build 172,681 output tokens; gate and
review start 6,701; fixes 132,473 (main session 311,855 in 255 responses). Reviewer with Sol's
prompt 75,460 in 60 responses, with Astra's prompt 82,960 in 58. Codex was not used.

**Reviews** *(verified: `tmp/reviews/opus-sol-2.2.md`, `tmp/reviews/opus-astra-2.2.md`, both
identical to the subagents' hand-back text)*:
- **Sol's prompt** (gate, paywall, robots, SSRF and deadlines, sanitizing, authorization, abuse):
  1 high, 6 medium, 8 low; verdict "Phase 2.2 is not done, so Stage 2 is not done either".
  - High: `GET /entries/<id>/full-text` extracted with no rate limit and no bound on concurrency,
    while the gate record said both routes were throttled.
  - Medium: the robots cache unbounded and keyed by hosts an attacker chooses; entries nobody can
    read extracted; one slow host stalling feed fetching; robots.txt of a redirect target read
    after its page was requested, middle hops never checked; a content change resetting the
    attempts of a pending entry; the e2e test not proving the lazy frame loads.
  - It named M3 (slow host) and M4 (robots per hop) as owner decisions, possibly separate tickets.
- **Astra's prompt** (claim and worker, queries and migrations, Turbo, typography, Stages 3 and 4):
  2 high, 3 medium, 9 low. It found the claim itself correct.
  - High: an unexpected exception refetching the page every 2 minutes forever; the extraction pass
    holding up feed fetching for up to 10 minutes.
  - Medium: a reader's 10 s timeout using up an attempt and locking the entry for 30 minutes; the
    worker extracting entries nobody reads; the robots cache never evicting.
  - Low: permanent errors retried, Retry-After ignored, a sort on PostgreSQL, two parses per page,
    focus and Turbo details, CSS tokens, preparation for Stage 3's `reading_source`, the runtime
    diagram.
- **Overlap**: five issues (robots cache, unread entries extracted, the slow host, the attempt
  reset, the unexpected exception), so 24 distinct findings.

**Fixes** *(verified: Opus's per-finding table against both review files; spot-checked in the
code: `before_hop` in `SafeHTTP.get`, `Robots::MAX_RULE_BYTES` and `MAX_ORIGINS`,
`Pipeline::READER_SLOTS = 4`, the `EXISTS` on `user_entries` in `Feeds::Queries.PENDING_ENTRIES`)*:
- All 29 findings are answered.
- Fixed, among others: at most 4 extractions inside readers' requests per process, one per host, a
  5 s wait for a slot (the gate record now says the GET is limited, not throttled); 64 KB of robots
  patterns per origin and at most 500 origins; only entries with a `user_entries` row are
  extracted; the worker's pass stops claiming after 30 s; robots.txt checked before every redirect
  hop; unexpected exceptions logged and counted as an attempt; permanent `SafeHTTP` errors fail at
  once; Retry-After honoured up to a day; `id` added to the index; `Entry#reading_html` with its
  source for Stage 3.
- Opus fixed M3 and M4 itself, although Sol's reviewer had marked them as owner decisions.
- Rejected outright: a former subscriber's starred row loading full text (Sol L3), a cross-site GET
  changing state (Sol L4), a slow DNS answer not bounded by the deadline (Sol L8, Phase 1.2 code,
  now an open question), a cheap text check before the paywall parse (Astra L4, it would open a
  way around the guard).
- Rejected in part: counting the attempt at claim time (Astra H1), unread rows only and newest
  first (Astra M2), an age limit on re-extraction (Astra L5).
- Left to the owner: Microdata `isAccessibleForFree` (Sol L6, still open from 2.1).
- With all fixes turned off at once, the new specs give 17 failures and 1 error on SQLite; the
  reader limit and the focus fix were also turned off one at a time, and their specs failed.
- Two wrong statements in the gate record corrected: the throttling claim, and DNS-less e2e
  entries failing at once (they are retried and fail after about 90 minutes).
- Still unanswered from the build report: per-user extraction state (text is shared per entry), a
  failed re-extraction keeping the old text without saying so, the setting change re-checking only
  the 50 newest entries, and `blocked` using the "could not be loaded" label plus a note.

**Gate as reported by Opus**:
- 581 + 581 examples, Playwright 582 + 121 passed, 89 skipped (86 as in 2.1, plus the new focus
  test in the three runs without JavaScript).
- *(verified: PLAN gate record)*

**Gate on the final tree** *(verified: coordinator run, 2026-11-28)*:
- `bin/test-all` passed: 581 + 581 examples (SQLite 2 min 44 s, PostgreSQL 2 min 40 s);
  Playwright 582 + 121 passed, 89 skipped.
- The Podman volume list was identical before and after the run.
- Privacy scan of the uncommitted files: no personal paths, addresses or names; the full-text
  fixtures are synthetic ("Written for the Hedgerow test suite").

*(assessment)*
- **The Opus reviewers held up a second time, at lower cost.** 29 findings for 158,420 output
  tokens, against 35 for 208,943 in 2.1. Both again backed findings with line numbers and runs,
  and the overlap of five gave independent confirmation of the most important worker problems.
  Opus rejected four outright, each with a stated reason.
- **The builder's own gate record was wrong on the most important security point.** It said the
  full-text routes were throttled; only the POST was. A reviewer reading the code against the
  record caught it, which is what the review step is for.
- **Fixing an owner decision without asking** (M3, M4) went well here, since both fixes are small
  and specced, but it skipped a decision the reviewer had explicitly left to the owner.
- **No walk-through.** This is the first phase with a new reader UI that went to review without
  the owner clicking through it. The build report's `bin/dev` recipe is still worth running before
  the commit.

### Owner's answers after the commit (Claude Opus 5.5, same session)

*(verified: transcript `af472420`, gate log)*
- Phase 2.2 was committed as `e33f5d3` on 2026-11-29 with five decisions open. The owner answered
  them in one message at 07:43 CET on 2026-11-30, from a prompt the coordinator drafted with a
  recommendation per point. Report at 08:05 CET; 34,996 output tokens in 32 responses.
- Changed:
  - Paywall markers are read in JSON-LD, Microdata and RDFa, in the same bounded parse; ADR-0012
    has a "Corrected 2026-11-29" line.
  - A subscriber whose setting is `never` sees the feed content and no lazy frame; "Load full text"
    shows stored text without fetching again. Nothing is stored per user.
  - "Load full text" no longer starts the extractor for an entry that is not pending.
- Recorded in the gate record only: a failed re-extraction keeps the old text, the setting change
  re-checks the 50 newest entries, `blocked` keeps the "could not be loaded" label.
- New specs fail on the old code, except the false-positive guard ("a page that only mentions the
  word"), which passes there by design.
- Gate: 586 + 586 examples, Playwright 582 + 121 passed, 89 skipped; only `docs/PLAN.md` changed
  after the run.
- Opus noted one limit itself: with JavaScript, the URL keeps no `full_text=1`, so a reload shows the
  feed content again.

## Phase 3.1: Install and service worker (Claude Opus 5.5 subagent)

*(verified: transcript `a4236248`, working tree)*
- The owner asked whether an installable manifest was planned; it is Phase 3.1 (ADR-0021). The
  coordinator gave a subagent the plan's prompt plus the machine rules. No questions back.
- Built: `/manifest.webmanifest`, five icons rendered with `rsvg-convert` (already installed),
  `/sw.js` (embedded at compile time, no build step), `/offline`, the `offline` Stimulus controller
  that registers the worker. CSP unchanged.
- Decisions where ADR-0021 left room: cache names carry 16 hex digits of a SHA-256 over the asset
  manifest; three caches (static, images capped at 400, pages capped at 200, the latter cap its
  own choice); `skipWaiting()` without `clients.claim()`; only `mode: "navigate"` requests are
  cached, Turbo fetches are left alone; manifest colours follow the viewer's theme.
- "Old caches deleted when the hash changes" could not swap `/sw.js` in a test (the worker fetch
  bypasses `context.route`); the e2e test plants caches with another hash before registration.
- Left for 3.2: cached pages are not separated per account until sign-out clears them.
- Gate: 594 + 594 examples, Playwright 599 + 127 passed, 121 skipped (`e2e/pwa.spec.ts` runs only
  in desktop-light and phone-light). Not committed.

### Owner's use on the phone, review and fixes (Claude Opus 5.5 subagents, GPT 6.2 Sol)

*(verified: transcripts `a0d044bc`, `a589c86b`, `tmp/reviews/sol-3.1.md`)*
- The owner wanted the PWA at once: the uncommitted phase was deployed before any review.
- Using it on Android, the owner found two bugs: the theme switch reloaded the whole page (a
  Turbo-tracked meta), and a tap beside the open drawer reached the article beneath (Chromium gives
  a popover's `::backdrop` no pointer events). Fixed with a `theme` controller that saves in the
  background and a scrim button that targets the popover.
- Sol's review found the deployed worker kept private pages and `/img/` responses readable after
  sign-out. The fix stops caching them, deletes the old caches on update and sends
  `Clear-Site-Data` on sign-out; the owner redeployed the same day.
- Sol's four-second navigation cutoff was kept by the owner although it also shows `/offline` on a
  slow but working first load.
- `e2e/reading.spec.ts:36` (star button focus) failed alone 1 in 8 with the old worker and 3 in 8
  with the new one; left open.
- Gate after the fixes: 596 + 596 examples, Playwright 622 + 131 passed, 149 skipped. Two earlier
  runs failed (machine load, the flake above).

### Second round of phone findings (Claude Opus 5.5 subagent `a0b7a316`)

*(verified: transcript `a0b7a316`, working tree)*
- 2026-12-03, 15:11–15:45 CET, 45,796 output tokens, one prompt written by the coordinator from
  the owner's three notes and a screenshot.
- Starring mid-article scrolled to the top (the reader frame's `autoscroll`); heading permalinks
  showed their URL (the sanitizer gave every empty link its `href` as text, meant only for video
  embeds); and, as a feature the owner asked for "only if not too complicated", starred cards now
  carry a star outside the Starred list, from the rows the list query already loads.
- Gate: the first run failed once on an unrelated PostgreSQL plan spec, the second passed
  (601 + 601 examples, Playwright 638 + 134). `reading.spec.ts:36` passed 45 of 45 alone.
