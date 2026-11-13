// Stimulus progressive enhancement: stacked mobile list / reader panes.
// Render list and reader on the server and navigate by real URLs as fallback.
import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static targets = ["reader", "list"];

  open() {
    if (!window.matchMedia("(max-width: 767px)").matches) return;
    this.element.dataset.mobileView = "reader";
    this.readerTarget.scrollTop = 0;
  }

  back() {
    this.element.dataset.mobileView = "list";
  }
}
