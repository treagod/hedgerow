# ADR-0001: Name and scope

Status: Accepted (2026-11-17). Name accepted by the owner on 2026-11-12.

## Context
The working name "Forage" collides with a self-hosted RSS reader PWA of the same name
(`douglangille/forage`, indexed with releases from October 2026, repositories returning 404 on
2026-11-12) and sits one letter from Foragd, an active web feed reader. The design system was
drawn for "Forage" (leaf mark, landscape illustrations, tagline "Gather, read, repeat.").

## Decision
- The project is called **Hedgerow**. No RSS or reader project of that name was found on GitHub,
  in a web search or in the App Store (DE, US) on 2026-11-12. Google Play and trademark registers
  were not checked.
- Binary, image, service and database names are `hedgerow`. Environment variables use the prefix
  `HEDGEROW_`. The wordmark in the UI is lowercase `hedgerow`.
- The leaf mark, the illustrations and the tagline stay. `docs/design-system/` keeps its file names.
- Scope of the MVP is the three stages in `docs/PLAN.md`: RSS basics, full-text reader, mobile PWA.
- Out of scope for the MVP: a single-page app, a separate REST API, WebSockets, AI text
  extraction or summaries, the Google Reader and Fever APIs (ADR-0018), e-mail delivery, search.
- Bring-your-own AI (per-user provider keys) is a later Stage 4 (ADR-0022). It never does text
  extraction; ADR-0012 does that.

## Consequences
- Repository and private directory are named `hedgerow` and `hedgerow-private` (renamed
  2026-11-13).
- Features outside the scope list are not built "while we are there". A phase that seems to need
  one stops and reports instead.
