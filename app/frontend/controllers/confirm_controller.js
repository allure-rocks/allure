import { Controller } from "@hotwired/stimulus";
import { confirmFocusTarget, restoreConfirmFocus } from "../lib/confirm_focus.js";

// Confirmation (DESIGN.md §10.10).
//
// Replaces the browser-native `data-turbo-confirm` dialog, which cannot state
// consequences, cannot be translated, and cannot be styled. Forms carry
// data-confirm-title / data-confirm-body / data-confirm-verb (on the form or
// the button); a click anywhere inside such a form opens the shared modal
// instead of submitting. The confirm button repeats the verb and is red when
// something is lost or withdrawn, or primary with data-confirm-tone="primary";
// cancel is focused on open, and Escape/backdrop cancel via Bootstrap's own
// behaviour.
export default class extends Controller {
  static targets = ["title", "body", "submit", "cancel"];

  connect() {
    this.allowOnce = null;
    this.trigger = null;
    this.cacheMeta = null;
    this.previousCacheMeta = null;
    this.modal = new window.bootstrap.Modal(this.element);
    this.onShown = () => this.cancelTarget.focus();
    this.onHidden = () => {
      this.#restoreCachePolicy();
      const form = this.confirmedForm;
      const trigger = confirmFocusTarget(this.trigger, this.pendingForm ?? form);
      this.confirmedForm = null;
      this.pendingForm = null;
      this.trigger = null;
      const restoreFocus = !form?.isConnected;
      restoreConfirmFocus(trigger, { focus: restoreFocus });
      if (restoreFocus) return;
      // Let Bootstrap finish its transition before Turbo can replace the page
      // and dispose the modal. Submitting during hide() races _resetAdjustments.
      this.allowOnce = form;
      form.requestSubmit();
    };
    this.element.addEventListener("shown.bs.modal", this.onShown);
    this.element.addEventListener("hidden.bs.modal", this.onHidden);
  }

  disconnect() {
    this.#restoreCachePolicy();
    this.element.removeEventListener("shown.bs.modal", this.onShown);
    this.element.removeEventListener("hidden.bs.modal", this.onHidden);
    this.modal?.dispose();
    this.modal = null;
    this.allowOnce = null;
    this.trigger = null;
    this.pendingForm = null;
    this.confirmedForm = null;
  }

  maybeAsk(event) {
    const scope = event.target instanceof Element ? event.target.closest("[data-confirm-title]") : null;
    if (!scope) return;
    const form = scope instanceof HTMLFormElement ? scope : scope.closest("form");
    if (!form) return;
    if (this.allowOnce === form) {
      this.allowOnce = null;
      return;
    }
    event.preventDefault();
    this.trigger = event.target instanceof Element ? event.target : null;
    this.pendingForm = form;
    this.#exemptPageFromCache();
    this.titleTarget.textContent = scope.dataset.confirmTitle ?? "";
    this.bodyTarget.textContent = scope.dataset.confirmBody ?? "";
    this.submitTarget.textContent = scope.dataset.confirmVerb ?? "";
    const primary = scope.dataset.confirmTone === "primary";
    this.submitTarget.classList.toggle("btn-primary", primary);
    this.submitTarget.classList.toggle("btn-danger", !primary);
    this.modal.show();
  }

  confirm() {
    if (!this.pendingForm) return;
    this.confirmedForm = this.pendingForm;
    this.pendingForm = null;
    this.modal.hide();
  }

  // Turbo checks cacheability before turbo:before-cache. Replace any existing
  // policy with our own marker until hidden; its private attribute keeps it
  // distinct from the next document's meta when Turbo merges the head.
  #exemptPageFromCache() {
    if (this.cacheMeta) return;
    const doc = this.element.ownerDocument;
    const previous = doc.head.querySelector('meta[name="turbo-cache-control"]');
    const meta = doc.createElement("meta");
    meta.setAttribute("name", "turbo-cache-control");
    meta.setAttribute("content", "no-cache");
    meta.setAttribute("data-confirm-cache-control", "");
    if (previous) previous.replaceWith(meta);
    else doc.head.appendChild(meta);
    this.previousCacheMeta = previous;
    this.cacheMeta = meta;
  }

  #restoreCachePolicy() {
    const meta = this.cacheMeta;
    const previous = this.previousCacheMeta;
    this.cacheMeta = null;
    this.previousCacheMeta = null;

    // Turbo has already removed our marker during a page render. In particular,
    // disconnect must not put the old policy back into the next document.
    if (!meta?.isConnected) return;
    if (previous) meta.replaceWith(previous);
    else meta.remove();
  }
}
