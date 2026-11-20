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
| Human (repo owner) | — | Fixed stack, scope and constraints in the first prompt; chose the name; approved running external shards; added the bring-your-own-AI requirement |

## Summary

| Step | Agent | Wall time | Output tokens | Human messages | Result |
| --- | --- | --- | --- | --- | --- |
| 0 Name and library check | `claude-fable-5-2` | in the first stretch (04:17–04:37 UTC, 2026-11-12) | (in session total) | 1 (answers to two questions) | "Forage" collides; owner chose Hedgerow |
| 1 Readability spike | `claude-fable-5-2` | 09:01–09:35 and 14:01–14:02 UTC, 2026-11-12 | (in session total) | 1 (mid-turn question) | GO for an own lexbor port; NO-GO for `readability.cr` and `fetcher.cr` |
| 2 ADRs, architecture, plan | `claude-fable-5-2`, then `claude-opus-5-5` from 07:36 UTC, 2026-11-13 | to 2026-11-13 | (in session total) | 1 (new requirement) | ADR-0001–0022, `ARCHITECTURE.md`, `PLAN.md`, `AGENTS.md`, spike summary, design system v0.2 |
| Phase 1.0 Skeleton | Gemini 4 Neon (`agy`) | 13:52–16:49 CET, 2026-11-19 (first file 15:30, all files by about 15:58) | 50,394 main session + 22,356 `DeepInvestigator` + 17,600 `DeepCoder` | 4 | Gate passed as delivered; the review fixed 4 defects and corrected ADR-0002 |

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

