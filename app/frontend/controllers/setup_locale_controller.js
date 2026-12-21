import { Controller } from "@hotwired/stimulus";

// Save the guided-setup preferences and stay on the step so the account's new
// locale renders it. Without JavaScript, the ordinary footer save still works.
export default class extends Controller {
  static targets = ["submit"];

  submit() {
    const form = this.element.closest("form");
    if (!form || !this.hasSubmitTarget || this.submitTarget.form !== form) return;

    form.requestSubmit(this.submitTarget);
  }
}
