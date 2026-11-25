# ADR-0013: Theme stored per user and rendered by the server

Status: Accepted (2026-11-17)

Corrected 2026-11-25 (Phase 1.4 review): with JavaScript off, browsers ignore `loading="lazy"`, so
a `system` user without JavaScript downloads both artwork files (about 2 KB extra). Accepted by the
owner; see the artwork bullet.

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
- **Artwork**: the sidebar landscape exists in a light and a dark file. For an explicit theme only
  the matching `<img>` is rendered. For `system` both are in the markup, **both** with
  `loading="lazy"`, and CSS hides the one that does not match `prefers-color-scheme`; a hidden lazy
  image is not fetched. Without JavaScript `loading="lazy"` is ignored and both files load
  (owner's decision, 2026-11-25: accepted).
- `<meta name="theme-color">` is rendered twice with `media="(prefers-color-scheme: …)"` for
  `system`, once for an explicit choice.

## Consequences
- The theme follows the account to every device; signed-out pages follow the last account used in
  that browser.
- Changing the theme is a round trip to the server. With Turbo it is not noticeable.
- Rejected: mirroring the theme into `localStorage` with a boot script. It needs a controller and a
  render-blocking script, and `Clear-Site-Data: "storage"` at sign-out would erase it.
