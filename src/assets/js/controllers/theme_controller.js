import { Controller } from "@hotwired/stimulus"

// ADR-0013 (amended 2026-12-02): the sidebar's theme switch saves the choice in the background and
// applies it to this page, so the page, the open drawer, the focus and the scroll stay. Without
// JavaScript the form posts and the page renders again.
// The canvas colours of base.html's theme-color metas (and Pwa::ManifestHandler::CANVAS).
const CANVAS = { light: "#F7F6F1", dark: "#101B16" }

// One save at a time, for every instance (a Turbo visit brings a new sidebar): a click while one
// runs replaces the waiting choice, so the last choice is saved last and applied last.
let waiting = null
let saving = null

export default class extends Controller {
  submit(event) {
    const theme = event.submitter?.value
    if (!theme) return
    event.preventDefault()
    waiting = { theme, action: this.element.action, body: new FormData(this.element, event.submitter) }
    saving ??= save().finally(() => (saving = null))
  }
}

async function save() {
  while (waiting) {
    const { theme, action, body } = waiting
    waiting = null
    let response
    try {
      response = await fetch(action, {
        method: "POST",
        body,
        headers: { "X-Hedgerow-Background": "1", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content ?? "" },
      })
    } catch {
      continue // Network failure: nothing saved, nothing changes; another click tries again.
    }
    // 204 is the save (Accounts::ThemeHandler). A redirect is the sign-in page of an ended
    // session; any other answer (an old CSRF token) is fixed by loading the page again, a GET.
    if (response.status === 204) apply(theme)
    else return window.location.assign(response.redirected ? response.url : window.location.href)
  }
}

// What base.html and the sidebar render for *theme*, changed in place.
function apply(theme) {
  const root = document.documentElement
  if (theme === "system") root.removeAttribute("data-theme")
  else root.dataset.theme = theme

  const head = document.head
  for (const meta of head.querySelectorAll("meta[name=theme-color]")) meta.remove()
  const anchor = head.querySelector("meta[name=hedgerow-theme]")
  for (const scheme of theme === "system" ? ["light", "dark"] : [theme]) {
    const meta = document.createElement("meta")
    meta.name = "theme-color"
    if (theme === "system") meta.media = `(prefers-color-scheme: ${scheme})`
    meta.content = CANVAS[scheme]
    head.insertBefore(meta, anchor)
  }
  // Turbo tracks this one: left stale, the next visit would load the whole page again.
  anchor?.setAttribute("content", theme)

  for (const source of document.querySelectorAll("source[data-scheme]")) source.media = mediaFor(theme, source.dataset.scheme)
  for (const button of document.querySelectorAll(".app-theme-form button[name=theme]")) {
    button.setAttribute("aria-pressed", String(button.value === theme))
  }
}

// Matches when *scheme* is the one *theme* shows (the same values as feeds/_sidebar.html).
function mediaFor(theme, scheme) {
  if (theme === "system") return `(prefers-color-scheme: ${scheme})`
  return theme === scheme ? "all" : "not all"
}
