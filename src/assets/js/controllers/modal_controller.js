import { Controller } from "@hotwired/stimulus"

// The `modal` frame (ADR-0002): links with data-turbo-frame="modal" load a page here, the server
// answers with layouts/modal.html, a <dialog>, and this shows it as a modal. Errors and the feed
// choice come back into the frame; a redirect means done and becomes a page visit. Without
// JavaScript the same links open the page.
export default class extends Controller {
  static targets = ["changed"]

  open() {
    const dialog = this.element.querySelector("dialog")
    if (dialog && !dialog.open) dialog.showModal()
  }

  // A redirect back to the dialog's own page (Fetch now in feed settings) stays in the dialog: the
  // redirected request kept its Turbo-Frame header, so the answer is the dialog again.
  follow(event) {
    const { fetchResponse } = event.detail
    if (!fetchResponse.redirected) return
    const own = new URL(this.element.getAttribute("src") || "/", location.href).pathname
    if (fetchResponse.location.pathname === own) return
    event.preventDefault()
    visit(fetchResponse.location)
  }

  // Closed (Escape, backdrop, close button) or leaving the page: empty, so the cached page and the
  // next click start fresh. A dialog Turbo replaced is no longer connected and changes nothing.
  // Closing a dialog whose form changed the library (the OPML report) reloads the page under it.
  reset(event) {
    if (!event.target.isConnected) return
    const changed = event.type === "close" && this.hasChangedTarget
    this.element.removeAttribute("src")
    this.element.replaceChildren()
    if (changed) visit(location.href, { action: "replace" })
  }
}

// The page the dialog ended in gets the focus on its heading (ADR-0002, amended 2026-11-25), not
// <body>: the next Tab continues from there.
function visit(url, options = {}) {
  document.addEventListener("turbo:load", () => document.querySelector("h1[tabindex='-1']")?.focus(), { once: true })
  window.Turbo.visit(url, options)
}
