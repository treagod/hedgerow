# ADR-0003: Real URLs for every view; Turbo Frames with history

Status: Accepted (2026-11-17)

## Context
The design system's `mobile_reader_controller.js` only flips a data attribute. Its README demands
that the reader works as a direct URL (deep link, reload, share) and that the phone's back
navigation goes through Turbo history.

## Decision
**Every state the user can see has a URL, and the server can render that URL from scratch.**

| URL | Shows |
| --- | --- |
| `/` | redirects to `/unread` |
| `/unread`, `/starred`, `/today`, `/all` | a list scope |
| `/feeds/<subscription_id>`, `/folders/<folder_id>` | a list scope; `?show=all` includes read entries |
| `<scope>/entries/<entry_id>` | the same list with that entry open in the reader |

- A scope URL renders the whole shell: sidebar, list, and the reader's empty state. An entry URL
  renders the whole shell with the entry in the reader, the entry's card marked
  `aria-current="true"`, and `data-mobile-view="reader"` on the shell. All of that is decided on the
  server, so reload and deep links need no JavaScript.
- **The open entry stays in its list.** On an entry URL the list query is "the scope's rows, or the
  open entry", in the scope's order, so `/unread/entries/812` still lists 812 after opening marked it
  read. Pagination frames on that page carry `current=<entry_id>` so the entry also appears when it
  sorts onto a later page.
- **Entry not in scope**: 404 when the user has no `user_entries` row for the entry, or when a
  feed or folder scope does not contain the entry's feed. State and time scopes (`/unread`,
  `/starred`, `/today`, `/all`) accept any entry the user has a row for, so a state change in the
  reader never makes the open URL fail on reload.
- The reader is `<turbo-frame id="article_reader">`. Cards link to the entry URL with
  `data-turbo-frame="article_reader"` and `data-turbo-action="advance"`. The server always answers
  with the full page; Turbo takes the frame out of it and pushes the URL.
- The reader shows **previous and next links**: the open entry's neighbours in the scope's order,
  computed with the cursor below. `j`/`k` (ADR-0002) and the Stage 3 swipe follow them.
- After a frame navigation the `list-state` controller (ADR-0002) moves `aria-current` to the card
  whose `href` equals the location, marks it read, sets `data-mobile-view` from the URL, and
  reloads `<turbo-frame id="sidebar" src="/sidebar">` so the counters are right.
- The phone's back control is a link to the scope URL (`<a href="/unread">`), not a script. The
  browser's back button works because each open article is a history entry.
- **Lists page by cursor**, ordered `published_at DESC, user_entries.id DESC`. The cursor is
  `before=<published_at as Unix seconds>,<user_entries.id>`, meaning
  `published_at < t OR (published_at = t AND id < i)`. `Feeds::Ingest` stores `published_at` in
  whole seconds, so the cursor compares exactly on both databases. The last element of a page is
  `<turbo-frame loading="lazy" src="<scope>?before=<cursor>">`, which loads the next 30 entries
  when it scrolls into view. Without JavaScript it is a "Load more" link. A malformed cursor
  answers 400.
- **Opening an entry marks it read.** The `GET` of an entry URL sets `read = true` for the signed-in
  user. A request carrying `Sec-Purpose: prefetch`, `X-Sec-Purpose: prefetch` or
  `X-Hedgerow-Precache: 1` does not. Marking unread, starring and "mark all read" (ADR-0028) are
  `POST`.

## Consequences
- A `GET` with a side effect is deliberate: it is the only way to mark an article read on open
  without JavaScript. The exemption headers keep Turbo's hover prefetch and the Stage 3 offline
  precache from marking things read.
- Opening an article costs one full page render on the server. Crystal renders it in a few
  milliseconds; the response is larger than a frame-only answer and that is accepted.
- The gate for this ADR is a Playwright spec per viewport: deep link, reload, back button, and the
  same flow with JavaScript disabled; plus specs for the open entry staying in `/unread` after a
  reload, the 404 for an entry outside a feed scope, and the cursor over equal timestamps.
