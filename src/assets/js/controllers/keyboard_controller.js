import { Controller } from "@hotwired/stimulus"

// ADR-0002: j/k next and previous article, s star, m mark read or unread, o open the original, ?
// this list. Each key clicks a control the server rendered, so a key does exactly what the button or
// link does. Keys are left alone while typing, with a modifier, and while a dialog or popover is open
// (Escape and the keys there belong to it).
const CONTROLS = {
  j: "#article_reader a[rel=next]",
  k: "#article_reader a[rel=prev]",
  s: "#reader-star",
  m: "#reader-read",
  o: "#reader-original",
}

export default class extends Controller {
  static targets = ["help"]

  // The tooltips show a control's key only while the keys work (components.css).
  connect() { this.element.dataset.keyboard = "" }
  disconnect() { delete this.element.dataset.keyboard }

  press(event) {
    if (event.defaultPrevented || event.ctrlKey || event.metaKey || event.altKey) return
    if (event.target.closest?.("input, textarea, select, [contenteditable]")) return
    if (document.querySelector("dialog[open], :popover-open")) return

    if (event.key === "?") {
      event.preventDefault()
      this.helpTarget.showModal()
      return
    }
    const control = CONTROLS[event.key] && this.element.querySelector(CONTROLS[event.key])
    if (!control) return
    event.preventDefault()
    control.click()
  }
}
