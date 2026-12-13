import { Controller } from "@hotwired/stimulus";

// The game-distance field only exists on a virtual sport
// (docs/dev/VIRTUAL-PLATFORMS.md §7.3): a real recording's distance is
// measured, and the server refuses the mark on it. This controller hides the
// field for a real sport; the model validation stays the authority.
export default class extends Controller {
  static targets = ["sport", "gameDistance"];

  connect() {
    this.toggle();
  }

  toggle() {
    const option = this.sportTarget.selectedOptions[0];
    const virtual = option?.dataset.virtual === "true";
    this.gameDistanceTarget.hidden = !virtual;
    if (virtual) return;

    const input = this.gameDistanceTarget.querySelector("input[type=checkbox]");
    if (input) input.checked = false;
  }
}
