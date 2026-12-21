import { Controller } from "@hotwired/stimulus";

// Suggest the browser's IANA zone without prefilling the account setting. The
// server renders the translated message with its %{zone} placeholder; the
// option's own label replaces it so the suggestion matches the select.
export default class extends Controller {
  static targets = ["suggestion", "message"];

  connect() {
    this.suggestionTarget.hidden = true;
    this.detectedZone = null;
    this.select = this.element.querySelector("select");
    if (!this.select) return;

    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    const option = Array.from(this.select.options).find((item) => item.value === zone);
    if (!option || option.value === this.select.value) return;

    this.detectedZone = option.value;
    const template = this.element.dataset.timeZoneSuggestionTemplate ?? this.messageTarget.textContent;
    this.element.dataset.timeZoneSuggestionTemplate = template;
    this.messageTarget.textContent = template.replace("%{zone}", option.textContent);
    this.suggestionTarget.hidden = false;
  }

  use() {
    if (!this.detectedZone) return;

    this.select.value = this.detectedZone;
    this.select.dispatchEvent(new Event("change", { bubbles: true }));
    this.select.focus();
    this.suggestionTarget.hidden = true;
  }
}
