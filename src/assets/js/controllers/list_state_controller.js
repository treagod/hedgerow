import { Controller } from "@hotwired/stimulus"

// ADR-0003: after the reader frame navigated, the card of the new URL becomes current and read, the
// phone switches between list and reader, and the sidebar reloads its counts. The server renders the
// same state for every URL; this keeps a page that was not reloaded in step.
// ADR-0002 (amended 2026-11-25): when a frame re-renders under the focus (star, next, a folder
// toggle), the focus goes back to the control with the same id, or to the reader's heading; a form
// in the reader that fails to reach the server shows the reader's error line.
export default class extends Controller {
  static targets = ["sidebar"]
  static values = { sidebarUrl: String }

  connect() {
    // Not known until the reader's next visit: the controllers are imported after the page loads,
    // so a first click can come before this.
    this.opening = null
    this.sync(location.pathname) // also after Turbo restores a cached page
  }

  // The article the reader is on its way to ("" for none): set by each visit of the reader frame
  // (a card, the previous/next or back link), not by its forms. So is the card of the article it
  // leaves (a sidebar that reloads meanwhile syncs to the new URL and clears `aria-current`). A
  // reader request that is cancelled may leave an AbortError behind (ignoreAbort).
  beforeFetch(event) {
    const reader = event.target.closest?.("#article_reader")
    if (!reader) return
    event.detail.fetchOptions.signal?.addEventListener("abort", () => (this.abortedAt = performance.now()), { once: true })
    // Star and mark read answer with the article on show: it renders where the reader is scrolled to.
    if (event.target instanceof HTMLFormElement) this.inPlace = Boolean(event.target.closest(".app-reader-actions"))
    if (event.target !== reader) return
    this.inPlace = false
    this.opening = entryOf(new URL(event.detail.url, location.href).pathname) ?? ""
    this.leaving = this.element.querySelector(".article-preview[aria-current]")
  }

  // A form's answer for another article than the one the reader went to since (star, then j before
  // the answer came) is not shown: the reader stays where the user went. Its change still counts.
  beforeRender(event) {
    this.remember(event)
    if (event.target.id !== "article_reader") return
    if (this.opening !== null && (event.detail.newFrame.querySelector("[data-entry]")?.dataset.entry ?? "") !== this.opening) {
      event.detail.render = () => {}
      this.skipped = true
      return
    }
    // The frame's `autoscroll` puts a new article at its top; Turbo honours it on the frame and on the
    // answer's copy of it, so both go for an answer rendered in place, and it is back for the next.
    event.target.autoscroll = !this.inPlace
    if (this.inPlace) event.detail.newFrame.removeAttribute("autoscroll")
    this.inPlace = false
    // A card's focus goes with the reader: the phone hides the list for the article (the browser
    // then drops the focus to <body>, possibly before this frame has rendered).
    if (document.activeElement?.closest(".app-list")) this.focus = { frame: event.target.id, id: "" }
  }

  // The focused control inside a frame, when one of its forms is sent (Turbo then disables the
  // button, which drops the focus) or just before the frame renders under it. `submit` is listened
  // to in the capture phase: the frame's own form observer stops it from bubbling. A form that
  // targets another frame ("Load full text" renders the whole reader) counts for that frame.
  remember(event) {
    const target = event.target.dataset?.turboFrame
    const frame = (target && document.getElementById(target)) || event.target.closest("turbo-frame")
    const active = document.activeElement
    if (frame && active && active !== document.body && frame.contains(active)) this.focus = { frame: frame.id, id: active.id }
  }

  frameLoaded(event) {
    const frame = event.target
    if (frame.id !== "article_reader") {
      this.restoreFocus(frame)
      this.sync(location.pathname) // a later page of the list may hold the open entry's card
      return
    }
    if (this.skipped) {
      // Turbo has set the frame's src to the answer's URL; the page shows what it showed.
      this.skipped = false
      this.reloadSidebar(location.pathname + location.search)
      return
    }
    const url = new URL(frame.src || location.href, location.href)
    this.sync(url.pathname)
    this.reloadSidebar(url.pathname + url.search)
    this.follow(url)
    // On the phone the list and the reader take turns: the focus goes to the pane that came, to the
    // article's heading or back to the card of the article that was open.
    this.restoreFocus(frame, entryOf(url.pathname) ? frame.querySelector("#reader-title") : this.leaving)
  }

  // What the server would render for the reader's new URL: the pages still to load list the open
  // article (`current=`, ADR-0003), and "mark all read" returns to it.
  follow(url) {
    const entry = entryOf(url.pathname)
    for (const more of this.element.querySelectorAll("turbo-frame.app-list-more:not([complete])")) {
      const base = more.getAttribute("src").replace(/&current=\d+/, "")
      const src = entry ? `${base}&current=${entry}` : base
      if (src === more.getAttribute("src")) continue
      more.querySelector("a")?.setAttribute("href", src)
      more.setAttribute("src", src)
      // Already loading (in view): Turbo 8 finishes the old URL unless the frame loads eagerly now.
      if (more.hasAttribute("busy")) more.loading = "eager"
    }
    const next = this.element.querySelector("#mark-read-confirm input[name=next]")
    if (next) next.value = url.pathname + url.search
  }

  // A frame answer without the frame, such as the sign-in page after the session ended: show it as
  // the page instead of Turbo's "Content missing".
  frameMissing(event) {
    event.preventDefault()
    event.detail.visit(event.detail.response)
  }

  submitEnd(event) {
    const form = event.target
    const { success, error, fetchResponse } = event.detail
    // A form that leads to another page (mark unread, mark all read): the focus goes to its heading.
    if (success && (form.dataset.turboFrame === "_top" || !form.closest("turbo-frame"))) {
      document.addEventListener("turbo:load", () => document.querySelector("h1[tabindex='-1']")?.focus(), { once: true })
    }
    // A form in the reader that got no answer (offline, connection lost) or one that is no page (a
    // proxy's plain-text 502). An error page is shown as a page (frameMissing).
    if (!form.closest("#article_reader") || !(error || (!success && !fetchResponse?.isHTML))) return
    const line = this.element.querySelector("#reader-action-error")
    if (line) line.hidden = false
  }

  // Turbo 8.0.23 reads a frame visit's answer once more after rendering it, to record the history
  // entry. When the next visit (j held down, a quick second click) has cancelled that request by then,
  // the read fails as an unhandled AbortError (docs/upstream/turbo-frame-advance-abort.md). Only that
  // one, right after a reader request was cancelled, is dropped.
  ignoreAbort(event) {
    if (event.reason?.name === "AbortError" && performance.now() - (this.abortedAt ?? -Infinity) < 1000) event.preventDefault()
  }

  // The focus fell to <body> when the frame re-rendered under it, or it is on a pane the phone hid:
  // it goes to the control with the same id, else to `fallback`, else to the frame's heading (the
  // reader's, for a frame inside it such as the full text).
  restoreFocus(frame, fallback) {
    const remembered = this.focus?.frame === frame.id ? this.focus : null
    if (remembered) this.focus = null // another frame's (the sidebar reloading meanwhile) stays
    const active = document.activeElement
    if (active && active !== document.body ? shown(active) : !remembered) return
    const same = remembered?.id ? frame.querySelector(`#${CSS.escape(remembered.id)}`) : null
    const heading = (frame.closest("#article_reader") ?? frame).querySelector("h1[tabindex='-1']")
    // The same control is where it was: focusing it must not scroll the reader to it.
    if (shown(same)) same.focus({ preventScroll: true })
    else [fallback, heading].find(shown)?.focus()
  }

  sync(pathname) {
    const entry = /\/entries\/\d+$/.test(pathname)
    // The open entry is not in this list now (unstarred in Starred): its card is hidden, as the server
    // renders it, and shows again when it is starred again.
    const unlisted = Boolean(entry && this.element.querySelector("#article_reader [data-unlisted]"))
    this.element.dataset.mobileView = entry ? "reader" : "list"
    for (const card of this.element.querySelectorAll(".article-preview")) {
      if (entry && new URL(card.href).pathname === pathname) {
        card.hidden = unlisted
        card.setAttribute("aria-current", "true")
        card.classList.add("is-read")
        card.querySelector(".app-unread")?.remove()
        const star = card.querySelector(".app-card-star")
        if (star) star.hidden = this.element.querySelector("#reader-star")?.getAttribute("aria-pressed") !== "true"
      } else {
        card.removeAttribute("aria-current")
      }
    }
  }

  reloadSidebar(path) {
    if (!this.hasSidebarTarget) return
    const src = `${this.sidebarUrlValue}?path=${encodeURIComponent(path)}`
    if (this.sidebarTarget.getAttribute("src") === src) this.sidebarTarget.reload()
    else this.sidebarTarget.src = src
  }
}

function entryOf(pathname) {
  return pathname.match(/\/entries\/(\d+)(?:\/|$)/)?.[1]
}

function shown(element) {
  return Boolean(element?.checkVisibility({ visibilityProperty: true }))
}
