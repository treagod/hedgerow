import { Controller } from "@hotwired/stimulus"

// Registers the service worker (ADR-0021).
export default class extends Controller {
  connect() {
    navigator.serviceWorker?.register("/sw.js", { scope: "/" }).catch((error) => console.warn("Service worker:", error))
  }
}
