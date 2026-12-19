import { Controller } from "@hotwired/stimulus";

// Keep Tab navigation inside the visible modal. Tabler's FocusTrap redirects
// focusin events, but some browsers move focus to `document` when Tab leaves
// the last control; that event is ignored by the library. Handling the two
// boundaries here prevents the escape instead of chasing it afterwards.
const FOCUSABLE = ["a", "button", "input", "textarea", "select", "details", "summary", "[tabindex]", "[contenteditable=\"true\"]"]
  .map((selector) => `${selector}:not([tabindex^="-"])`)
  .join(",");

export default class extends Controller {
  connect() {
    this.onKeydown = (event) => this.#trapTab(event);
    document.addEventListener("keydown", this.onKeydown);
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKeydown);
  }

  #trapTab(event) {
    const openModals = document.querySelectorAll(".modal.show");
    if (event.key !== "Tab" || openModals[openModals.length - 1] !== this.element) return;

    const focusable = Array.from(this.element.querySelectorAll(FOCUSABLE)).filter((element) => {
      const style = window.getComputedStyle(element);
      return !element.disabled && style.visibility !== "hidden" && element.getClientRects().length > 0;
    });

    if (focusable.length === 0) {
      event.preventDefault();
      this.element.focus();
      return;
    }

    const first = focusable[0];
    const last = focusable[focusable.length - 1];
    const active = document.activeElement;

    if (event.shiftKey && (active === first || !this.element.contains(active))) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && (active === last || !this.element.contains(active))) {
      event.preventDefault();
      first.focus();
    }
  }
}
