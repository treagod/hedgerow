# ADR-0013: Theme stored per user and rendered by the server

Status: Proposed (2026-11-12)

## Context
The design system's `theme_controller.js` sets the theme after the page has loaded, so a user who
chose "dark" on a light system sees a light flash on every load.

## Decision
- `users.theme` is `system` (default), `light` or `dark`. The layout renders
  `<html data-theme="light">` or `data-theme="dark"`; for `system` the attribute is omitted and
  `prefers-color-scheme` decides in CSS. No script is involved, so there is nothing to flash.
- The switch is a form under `/settings` and in the sidebar footer: three radio buttons styled as
  a segmented control, `POST /settings/theme`, redirect back.
- **Signed-out pages** (sign-in, sign-up) have no user. A small external script,
  `theme-boot.js`, loaded synchronously in `<head>`, copies `localStorage["hedgerow-theme"]` to
  `data-theme` before first paint. The `theme` Stimulus controller writes that key whenever a
  signed-in page renders, so the sign-in page matches after signing out. Without JavaScript these
  pages follow the system.
- **Artwork**: the sidebar landscape exists in a light and a dark file. Both `<img>` elements are in
  the markup and CSS shows the one that matches (`data-theme`, else `prefers-color-scheme`); the
  hidden one has `loading="lazy"` and is not fetched.
- `<meta name="theme-color">` is rendered twice with `media="(prefers-color-scheme: …)"` for
  `system`, once for an explicit choice.

## Consequences
- The theme follows the account to every device.
- Changing the theme is a round trip to the server. With Turbo it is not noticeable.
