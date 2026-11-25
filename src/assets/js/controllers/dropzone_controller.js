import { Controller } from "@hotwired/stimulus"

// The OPML drop box (ADR-0002). The file input covers the box, so dropping a file needs no script;
// this marks the box while a file is dragged over it and imports as soon as a file is chosen.
// Without JavaScript the import button below does it.
export default class extends Controller {
  connect() {
    this.element.classList.add("is-enhanced")
  }

  enter() {
    this.element.classList.add("is-dragging")
  }

  leave() {
    this.element.classList.remove("is-dragging")
  }

  submit(event) {
    if (event.target.files.length > 0) event.target.form.requestSubmit()
  }
}
