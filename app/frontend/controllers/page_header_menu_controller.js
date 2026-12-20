import { Controller } from "@hotwired/stimulus";
import { CONFIRM_FOCUS_RESTORE_EVENT } from "../lib/confirm_focus.js";

const SHOW_DELAY = 150;

// The wrapper owns the Tooltip and the button owns the native Dropdown: Tabler's
// Bootstrap permits only one plugin per element. No wrapper focus stop is added.
export default class extends Controller {
  static values = { label: String };

  connect() {
    this.button = this.element.querySelector('[data-bs-toggle="dropdown"]');
    if (!this.button) return;

    this.clearPopovers(); // Also normalizes stale state in a Turbo snapshot.
    this.suppressed = false;
    this.abortController = new AbortController();
    this.tooltip = new window.bootstrap.Tooltip(this.element, { trigger: "manual", title: this.labelValue });
    const options = { signal: this.abortController.signal };

    this.button.addEventListener("pointerenter", () => {
      // Fresh hover is deliberate; focus restoration alone never clears this.
      if (this.button.getAttribute("aria-expanded") !== "true") this.suppressed = false;
      this.scheduleShow();
    }, options);
    this.button.addEventListener("pointerleave", () => {
      if (this.suppressed || document.activeElement !== this.button) this.hide();
    }, options);
    this.button.addEventListener("pointerdown", (event) => { if (event.button === 0) this.suppress(); }, options);
    this.button.addEventListener(CONFIRM_FOCUS_RESTORE_EVENT, () => this.suppress(), options);
    this.element.addEventListener("focusin", (event) => {
      if (event.target !== this.button) return this.hide();
      // Modal confirmation restores focus; it is not a deliberate Tab stop.
      if (event.relatedTarget?.closest?.(".modal")) this.suppress();
      else this.scheduleShow();
    }, options);
    this.element.addEventListener("focusout", (event) => {
      if (event.relatedTarget && this.element.contains(event.relatedTarget)) return;
      this.suppressed = false;
      if (!this.element.matches(":hover") || this.button.getAttribute("aria-expanded") === "true") this.hide();
    }, options);
    this.element.addEventListener("show.bs.dropdown", () => this.suppress(), options);
    this.element.addEventListener("hidden.bs.dropdown", () => {
      if (!this.element.contains(document.activeElement)) this.suppressed = false;
      this.hide();
    }, options);
    // Disconnect can follow Turbo's snapshot; each instance cleans only itself.
    document.addEventListener("turbo:before-cache", () => this.clearPopovers(), options);
  }

  disconnect() {
    this.abortController?.abort();
    this.clearPopovers();
    this.button = null;
  }

  scheduleShow() {
    window.clearTimeout(this.showTimer);
    if (this.suppressed || this.button.getAttribute("aria-expanded") === "true") return;
    if (!this.element.matches(":hover") && document.activeElement !== this.button) return;

    this.showTimer = window.setTimeout(() => {
      if (!this.suppressed && this.button.getAttribute("aria-expanded") !== "true" &&
          (this.element.matches(":hover") || document.activeElement === this.button)) {
        this.tooltip?.show();
      }
    }, SHOW_DELAY);
  }

  suppress() {
    this.suppressed = true;
    this.hide();
  }

  hide() {
    window.clearTimeout(this.showTimer);
    this.tooltip?.hide();
  }

  clearPopovers() {
    if (!this.button) return;
    window.clearTimeout(this.showTimer);
    const menu = this.element.querySelector(".dropdown-menu");
    const open = this.button.getAttribute("aria-expanded") === "true" || menu?.classList.contains("show");
    let dropdown = window.bootstrap.Dropdown.getInstance(this.button);
    if (!dropdown && open) dropdown = window.bootstrap.Dropdown.getOrCreateInstance(this.button);
    if (dropdown) { if (open) dropdown.hide(); dropdown.dispose(); }

    // Also cover a snapshot whose Bootstrap instance was already lost.
    this.button.setAttribute("aria-expanded", "false");
    this.button.classList.remove("show");
    menu?.classList.remove("show");
    this.tooltip?.hide();
    this.tooltip?.dispose();
    this.tooltip = null;
    this.element.removeAttribute("aria-describedby");
    this.suppressed = true;
  }
}
