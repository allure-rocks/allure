import { Controller } from "@hotwired/stimulus";

// Turbo focuses [autofocus] after a render. Reveal the summary afterwards,
// without taking focus away from it or hiding its beginning under the bars.
export default class extends Controller {
  connect() {
    if (!this.element.hasAttribute("autofocus")) return;

    this.frame = requestAnimationFrame(() => {
      this.element.scrollIntoView({ block: "start" });
    });
  }

  disconnect() {
    if (this.frame) cancelAnimationFrame(this.frame);
  }
}
