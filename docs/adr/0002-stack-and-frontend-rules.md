# ADR-0002: Marten, Turbo and Stimulus; server first, CSS before JS

Status: Accepted (2026-11-17)

Corrected 2026-11-20 (Phase 1.0 review, at the owner's request): the Shards bullet required a
commit "on `main` at or after `6179eb89`". No such commit exists: `6179eb89` is only on the branch
`fix-template-query-params-segfault` (PR #448, unmerged), and `main`'s head `b4937ace` (0.7.2) does
not contain it. The bullet now states the real pin and the local patch.

## Context
The owner fixed the stack: Crystal with Marten, Marten templates, marten-turbo and marten-stimulus.
`docs/design-system/` is the visual spec (v0.2).

## Decision
- **Shards**: `marten` pinned to a commit on `main` (in `shard.yml` and `shard.override.yml`, since
  the companion shards declare version ranges a commit pin does not satisfy), never a floating
  branch. The fix for the query-parameter crash in templates (`6179eb89`, PR
  martenframework/marten#448) is not on `main` yet; until it is merged, Hedgerow carries it as a
  local patch in `src/ext/marten_query_params_template_fix.cr` with Marten's own specs. Once #448
  is merged: re-pin to a `main` commit that contains it and delete the patch and its spec.
  `marten_turbo` 0.4.0 (`tag:`,
  its tags have no `v` prefix), `marten_stimulus` ~> 0.1.1 with `marten_importmap`, `marten_auth`
  (ADR-0004), `marten_throttle` ~> 0.2.0 (ADR-0017), `marten_lucide` (`treagod/marten-lucide`,
  ADR-0015), `sqlite3` and `pg` (ADR-0005), `lexbor` ~> 3.6 and `sanitize` pinned by commit
  (ADR-0010).
- **No build step.** No bundler, no npm package in the running app. JavaScript is ES modules through
  the importmap; Turbo and Stimulus are vendored files. Node is used only to run Playwright.
- **Server first.** Every page and every action works as a plain link or form with JavaScript
  switched off. Turbo and Stimulus only improve on that.
- **CSS before JS.** Use nesting, `:has()`, container queries, cascade layers, `<dialog>`, the
  `popover` attribute and view transitions before reaching for a controller. Concretely: the
  sidebar drawer on tablet and phone is a `popover` (its `::backdrop` lets taps through, so a
  transparent `popovertargetaction="hide"` button behind the open drawer takes the tap beside it); confirmation prompts are `popover` elements
  opened with `popovertarget`, which needs no JavaScript (a modal `<dialog>` does), except that
  deleting a folder and unsubscribing confirm in their own `modal` dialog (a page without
  JavaScript); light and dark
  artwork is chosen in CSS; the theme of signed-out pages comes from a cookie (ADR-0013).
- **Stimulus only where the platform has no answer.** The complete list for Stage 1 is:
  `list-state` (selection highlight and list scroll after a frame navigation, sidebar reload, and a
  full page visit when a frame answer has no matching frame, such as the sign-in page after the
  session ended; amended 2026-11-25 at the owner's answer: after a frame renders under the focus it
  puts the focus back on the control with the same id, or on the frame's heading, and a reader form
  that gets no answer at all shows the reader's error line),
  `keyboard` (`j`/`k`/`s`/`m`/`o` shortcuts and `?`, which opens the shortcut help `<dialog>`;
  amended 2026-11-25 at the owner's answer (WCAG 2.1.4): single-key shortcuts can be turned off in
  Settings (`users.keyboard_shortcuts`, on by default), where the shortcuts are also listed; turned
  off, the controller is not attached, the help dialog is not rendered and the tooltips name no key),
  `modal` (shows the `<dialog>` the server sends into the `modal` frame: add feed, new folder, OPML
  import, feed settings, unsubscribe, folder settings and delete folder open in a dialog; a redirect
  ends the dialog with a page visit, except one back to the dialog's own page, which stays in it,
  and after that visit the focus is on the new page's `h1` (amended 2026-11-25, owner's answer);
  without JavaScript the same links open the page) and `dropzone`
  (the OPML drop box marks a dragged file and imports as soon as a file is chosen; the file input
  itself takes the drop). `modal` and `dropzone` were added at the owner's request (2026-11-25), as
  were the settings dialogs and the `list-state` page visit (Phase 1.4 review).
  Stage 3 adds `offline`, `reading-position` and `swipe`. Added 2026-12-02 (owner-reported after
  Phase 3.1): `theme`, on the sidebar's theme form, saves the choice in the background and applies
  it in place (ADR-0013), so the page and the open drawer stay; without JavaScript the form posts.
  A new controller needs a line in this ADR.
- **CSS layout**: three files as in the design system, `tokens.css`, `layout.css`, `components.css`,
  plus `reader.css` for article content, declared in cascade layers
  `@layer tokens, base, layout, components, reader, utilities`. Components use semantic tokens
  only. Class prefix `forage-` becomes `app-`; everything else keeps the design system's names.
- The design system's tokens, grid, breakpoints (1200 px, 768 px), typography, component states and
  "non-negotiable details" are requirements. Its two JavaScript files are not used (ADR-0003,
  ADR-0013).

## Consequences
- A reviewer can disable JavaScript and still add a feed, read, star and sign out. Playwright runs
  one such pass (ADR-0020).
- No inline `<script>` and no inline event handlers anywhere, so the Content-Security-Policy can
  forbid them (ADR-0017). The importmap is the one inline script and is allowed by nonce or hash.
- Never read request params in a template; read them in the handler and pass them in the context.
