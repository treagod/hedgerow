// Stimulus controller for importmap / Hotwire projects.
// Usage: <div data-controller="theme"><button data-action="theme#cycle">...</button></div>
// Supports system (default), light, and dark. System reacts to OS changes through CSS.
import { Controller } from "@hotwired/stimulus";

const STORAGE_KEY = "forage-theme";
const THEMES = ["system", "light", "dark"];

export default class extends Controller {
  static targets = ["label"];

  connect() {
    let stored = "system";
    try { stored = localStorage.getItem(STORAGE_KEY) || "system"; } catch (_e) { /* storage unavailable */ }
    this.apply(THEMES.includes(stored) ? stored : "system");
  }

  cycle() {
    const current = document.documentElement.dataset.theme || "system";
    const next = THEMES[(THEMES.indexOf(current) + 1) % THEMES.length];
    this.apply(next);
    try { localStorage.setItem(STORAGE_KEY, next); } catch (_e) { /* storage unavailable */ }
  }

  set(event) {
    const next = event.params.mode;
    if (!THEMES.includes(next)) return;
    this.apply(next);
    try { localStorage.setItem(STORAGE_KEY, next); } catch (_e) { /* storage unavailable */ }
  }

  apply(theme) {
    document.documentElement.dataset.theme = theme;
    if (this.hasLabelTarget) this.labelTarget.textContent = {system:"System",light:"Hell",dark:"Dunkel"}[theme];
  }
}
