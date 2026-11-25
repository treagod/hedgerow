import { Controller } from "@hotwired/stimulus"

// ADR-0003: after the reader frame navigated, the card of the new URL becomes current and read, the
// phone switches between list and reader, and the sidebar reloads its counts. The server renders the
// same state for every URL; this keeps a page that was not reloaded in step.
export default class extends Controller {
  static targets = ["sidebar"]
  static values = { sidebarUrl: String }

  connect() {
    this.sync(location.pathname) // also after Turbo restores a cached page
  }

  frameLoaded(event) {
    if (event.target.id !== "article_reader") return
    const url = new URL(event.target.src || location.href, location.href)
    this.sync(url.pathname)
    this.reloadSidebar(url.pathname + url.search)
  }

  // A frame answer without the frame, such as the sign-in page after the session ended: show it as
  // the page instead of Turbo's "Content missing".
  frameMissing(event) {
    event.preventDefault()
    event.detail.visit(event.detail.response)
  }

  sync(pathname) {
    const entry = /\/entries\/\d+$/.test(pathname)
    this.element.dataset.mobileView = entry ? "reader" : "list"
    for (const card of this.element.querySelectorAll(".article-preview")) {
      if (entry && new URL(card.href).pathname === pathname) {
        card.setAttribute("aria-current", "true")
        card.classList.add("is-read")
        card.querySelector(".app-unread")?.remove()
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
