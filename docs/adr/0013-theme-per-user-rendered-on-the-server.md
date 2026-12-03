# ADR-0013: Theme stored per user and rendered by the server

Status: Accepted (2026-11-17)

Corrected 2026-11-25 (Phase 1.4 review): with JavaScript off, browsers ignore `loading="lazy"`, so
a `system` user without JavaScript downloads both artwork files (about 2 KB extra). Accepted by the
owner; see the artwork bullet.

Amended 2026-12-02 (owner-reported after Phase 3.1): switching the theme in the sidebar reloaded the
whole page (the tracked `hedgerow-theme` meta) and closed the open drawer. The sidebar's switch now
saves in the background with the `theme` controller (ADR-0002) and applies the theme in place:
`data-theme`, the theme-color metas, the tracked meta, `aria-pressed` and the artwork. Without
JavaScript and on `/settings` it is the form post as before. The artwork is one `<picture>` (see
its bullet), which also ends the double download without JavaScript.
The background request carries `X-Hedgerow-Background: 1` and gets `204` after the write; a
redirect is the sign-in page of an ended session and is followed as a page load, any other answer
reloads the page (a GET), and a network failure changes nothing (another click retries). The post
is never resubmitted. Saves run one at a time across the page; a click while one runs replaces the
waiting choice, so the last choice is saved and applied last (Phase 3.1 review).

## Context
The design system's `theme_controller.js` sets the theme after the page has loaded, so a user who
chose "dark" on a light system sees a light flash on every load.

## Decision
- `users.theme` is `system` (default), `light` or `dark`. The layout renders
  `<html data-theme="light">` or `data-theme="dark"`; for `system` the attribute is omitted and
  `prefers-color-scheme` decides in CSS. No script is involved, so there is nothing to flash.
- The switch is a form under `/settings` and in the sidebar footer: three radio buttons styled as
  a segmented control, `POST /settings/theme`, redirect back.
- **Signed-out pages** (sign-in, sign-up, `/offline`) have no user. Every signed-in response whose
  theme differs from the cookie sets `hedgerow_theme=<system|light|dark>` (`HttpOnly`,
  `SameSite=Lax`, `Secure` as in ADR-0024, `Path=/`, one year). Signed-out pages render
  `data-theme` from that cookie on the server, read in a middleware and passed in the context, so
  the sign-in page matches after signing out, with or without JavaScript. A missing or unknown
  value means `system`. Sign-out's `Clear-Site-Data` does not clear cookies (ADR-0021), so the
  theme survives it. There is no theme script and no `localStorage` key.
- **Artwork**: the sidebar landscape exists in a light and a dark file, in one `<picture>`: a
  `<source>` with the dark file and `media` `all` (dark), `not all` (light) or
  `(prefers-color-scheme: dark)` (system), and an `<img loading="lazy">` with the light file. The
  browser fetches only the file it shows, with or without JavaScript; the `theme` controller changes
  the source's `media` when the theme changes in place.
- `<meta name="theme-color">` is rendered twice with `media="(prefers-color-scheme: …)"` for
  `system`, once for an explicit choice.

## Consequences
- The theme follows the account to every device; signed-out pages follow the last account used in
  that browser.
- Changing the theme is a round trip to the server; in the sidebar it runs in the background and the
  page stays as it is.
- Rejected: mirroring the theme into `localStorage` with a boot script. It needs a controller and a
  render-blocking script, and `Clear-Site-Data: "storage"` at sign-out would erase it.
