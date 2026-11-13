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
| Implementation agents | not started yet | One fresh session per phase, prompt from `docs/PLAN.md` |
| Human (repo owner) | — | Fixed stack, scope and constraints in the first prompt; chose the name; approved running external shards; added the bring-your-own-AI requirement |

## Summary

| Step | Agent | Wall time | Output tokens | Human messages | Result |
| --- | --- | --- | --- | --- | --- |
| 0 Name and library check | `claude-fable-5-2` | in the first stretch (04:17–04:37 UTC, 2026-11-12) | (in session total) | 1 (answers to two questions) | "Forage" collides; owner chose Hedgerow |
| 1 Readability spike | `claude-fable-5-2` | 09:01–09:35 and 14:01–14:02 UTC, 2026-11-12 | (in session total) | 1 (mid-turn question) | GO for an own lexbor port; NO-GO for `readability.cr` and `fetcher.cr` |
| 2 ADRs, architecture, plan | `claude-fable-5-2`, then `claude-opus-5-5` from 07:36 UTC, 2026-11-13 | to 2026-11-13 | (in session total) | 1 (new requirement) | ADR-0001–0022, `ARCHITECTURE.md`, `PLAN.md`, `AGENTS.md`, spike summary, design system v0.2 |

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
