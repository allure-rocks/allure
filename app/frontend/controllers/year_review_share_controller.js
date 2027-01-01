import { Controller } from "@hotwired/stimulus";
import { SharePreview, canShareFiles, imageAddress, imageFileName } from "../lib/year_review/share.js";

// The year story's share sheet (DESIGN.md §10.9): a modal dialog with a live
// preview of the image for the chosen format, style and name setting. Nothing
// is fetched until it opens.
export default class extends Controller {
  static targets = ["dialog", "preview", "image", "errorText", "name", "share", "download", "status", "unsupported"];
  static values = { url: String, year: Number, failed: String, rateLimited: String };

  connect() {
    this.defaultError = this.errorTextTarget.textContent;
    this.loader = new SharePreview({
      fetcher: (...args) => fetch(...args),
      createFile: (blob, name) => new File([blob], name, { type: "image/png" }),
      createURL: (blob) => URL.createObjectURL(blob),
      revokeURL: (url) => URL.revokeObjectURL(url),
      onChange: () => this.render(),
    });
    this.supported = canShareFiles(navigator);
    if (this.hasShareTarget) this.shareTarget.hidden = !this.supported;
    if (this.hasUnsupportedTarget) this.unsupportedTarget.hidden = this.supported;
    this.beforeCache = this.beforeCache.bind(this);
    document.addEventListener("turbo:before-cache", this.beforeCache);
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.beforeCache);
    this.beforeCache();
  }

  // The cached page holds a closed sheet and no image.
  beforeCache() {
    this.opener = null;
    if (this.dialogTarget.open) this.dialogTarget.close();
    this.loader.clear();
    this.statusTarget.textContent = "";
  }

  open(event) {
    this.opener = event.currentTarget;
    this.dispatch("open");
    this.dialogTarget.showModal();
    this.load();
  }

  close() {
    this.dialogTarget.close();
  }

  // Every way out, Escape included, ends here.
  closed() {
    this.loader.clear();
    this.statusTarget.textContent = "";
    this.opener?.focus({ preventScroll: true });
  }

  // A click beside the panel lands on the dialog itself.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close();
  }

  change() {
    this.load();
  }

  retry() {
    this.load();
  }

  load() {
    const choice = this.choice();
    const address = imageAddress(this.urlValue, choice);
    this.previewTarget.dataset.format = choice.format;
    if (this.hasDownloadTarget) {
      this.downloadTarget.setAttribute("href", address);
      // The companion reads this one (bridge--download).
      if (this.downloadTarget.dataset.controller) {
        this.downloadTarget.setAttribute("data-bridge--download-url-value", address);
      }
    }
    this.loader.load(imageAddress(this.urlValue, choice, { preview: true }), imageFileName(this.yearValue, choice.format));
  }

  choice() {
    const checked = (name) => this.dialogTarget.querySelector(`input[name="${name}"]:checked`).value;
    return {
      format: checked("year-review-share-format"),
      style: checked("year-review-share-style"),
      name: this.nameTarget.checked,
    };
  }

  render() {
    const { state, reason, url } = this.loader;
    this.previewTarget.dataset.state = state;
    this.imageTarget.hidden = state !== "ready";
    if (state === "ready") this.imageTarget.src = url;
    else this.imageTarget.removeAttribute("src");
    this.errorTextTarget.textContent = reason === "rate" ? this.rateLimitedValue : this.defaultError;
    if (this.hasShareTarget) this.shareTarget.disabled = state !== "ready";
    if (state === "loading") this.statusTarget.textContent = "";
  }

  share() {
    this.statusTarget.textContent = "";
    // Called straight from the tap: see SharePreview#share.
    this.loader.share(navigator).then((outcome) => {
      if (outcome === "failed") this.statusTarget.textContent = this.failedValue;
    });
  }
}
