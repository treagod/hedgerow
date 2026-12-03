# ADR-0003: Real URLs for every view; Turbo Frames with history

Status: Accepted (2026-11-17)

Amended 2026-11-25 (Phase 1.4 review, at the owner's request): the list is not reloaded when an
entry opens, so cards opened during a visit stay until a reload or Back; shell pages are not cached;
entry links do not prefetch; the open entry and the cursor are queried so that both keep the list's
index; `list-state` reloads the sidebar with the page's path and turns a frame answer without its
frame into a page visit.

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
- **The open entry stays in its list.** On an entry URL the list shows "the scope's rows, or the
  open entry", in the scope's order, so `/unread/entries/812` still lists 812 after opening marked it
  read. The page is the scope's own query; the open row is read by itself and merged in where it
  sorts onto the page, so the list query keeps its index. Pagination frames on that page carry
  `current=<entry_id>` so the entry also appears when it sorts onto a later page.
  2026-11-25 (owner's request, Phase 1.5): Starred is the exception. An open entry that was
  unstarred stays open in the reader, but its card is hidden; starred again, the card shows again.
  The server renders the card with `hidden`, and with JavaScript `list-state` sets or clears
  `hidden` when the reader frame renders. Starred's empty state is on its first page with the
  cards and shows (CSS `:has()`) while no card is visible.
- **Entry not in scope**: 404 when the user has no `user_entries` row for the entry, or when a
  feed or folder scope does not contain the entry's feed. State and time scopes (`/unread`,
  `/starred`, `/today`, `/all`) accept any entry the user has a row for, so a state change in the
  reader never makes the open URL fail on reload.
- The reader is `<turbo-frame id="article_reader">`. Its `autoscroll` shows a new article from its
  top; the answer of the reader's star and mark-read forms renders in place without it (added
  2026-12-03, owner-reported: starring mid-article jumped to the top). Without JavaScript that
  answer is a new page, opened at the top. Cards link to the entry URL with
  `data-turbo-frame="article_reader"` and `data-turbo-action="advance"`. The server always answers
  with the full page; Turbo takes the frame out of it and pushes the URL. Entry links never
  prefetch (`data-turbo-prefetch="false"` on the list and reader frames): Turbo reuses a hover
  prefetch's response for the click, and a prefetch does not mark read. Scope links still prefetch.
- The reader shows **previous and next links**: the open entry's neighbours in the scope's order,
  computed with the cursor below. `j`/`k` (ADR-0002) and the Stage 3 swipe follow them.
  2026-11-25 (owner's answer, Phase 1.5): the links are shown on the phone only; where the list
  stands beside the reader, it is the way on, and `j`/`k` still click the links.
- After a frame navigation the `list-state` controller (ADR-0002) moves `aria-current` to the card
  whose `href` equals the location, marks it read (and, added 2026-12-03, shows or hides its star
  marker as the reader's star button is pressed or not; outside Starred a starred card carries a
  small star with the text "Starred"), sets `data-mobile-view` from the URL, and
  reloads `<turbo-frame id="sidebar">` from `/sidebar?path=<location>` so the counters are right
  (the path marks the current list and gives the theme form its return address). A frame answer
  that lacks its frame (the sign-in page after the session ended, an error page) becomes a full
  page visit.
- **The list itself is not reloaded.** A card opened during the visit stays in the list, dimmed,
  after another card opens; a fresh render of the URL lists only the scope's rows and the open
  entry. The list catches up on a reload or Back. Reconciling it on every open would move the cards
  under the reader's eyes, lose the scroll position and drop the pages loaded below.
- **Shell pages are not cached**: `Cache-Control: no-store` and
  `<meta name="turbo-cache-control" content="no-cache">`. Back and Forward render read state and
  counts from the server, with and without JavaScript.
- The phone's back control is a link to the scope URL (`<a href="/unread">`), not a script. The
  browser's back button works because each open article is a history entry.
  2026-11-25 (owner's answer, Phase 1.5): the link targets `article_reader` with
  `data-turbo-action="advance"`, so with JavaScript only the reader frame changes and the list
  keeps its scroll position. On the phone the hidden list is `visibility: hidden` (positioned out of
  the flow), not `display: none`, so it keeps its scroll position too. Without JavaScript it is still
  a plain link to the scope URL.
- **Lists page by cursor**, ordered `published_at DESC, user_entries.id DESC`. The cursor is
  `before=<published_at as Unix seconds>,<user_entries.id>`, meaning
  `published_at < t OR (published_at = t AND id < i)`, queried as the row value
  `(published_at, id) < (t, i)` so both databases seek to it in the index. `Feeds::Ingest` stores
  `published_at` in whole seconds, so the cursor compares exactly on both databases. The last
  element of a page is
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
- The live list can differ from a fresh render of its URL: it keeps the cards opened during the
  visit. That is deliberate (owner's decision, 2026-11-25); "every state has a URL" holds for what a
  reload shows.
- Back costs one server render instead of a cached snapshot.
- The gate for this ADR is a Playwright spec per viewport: deep link, reload, back button, and the
  same flow with JavaScript disabled; plus specs for the open entry staying in `/unread` after a
  reload, the 404 for an entry outside a feed scope, and the cursor over equal timestamps.
