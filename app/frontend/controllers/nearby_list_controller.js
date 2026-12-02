import { Controller } from "@hotwired/stimulus";

// The Découvrir tab's « around your places » list (docs/dev/SEGMENTS.md
// §7.1). A viewer with anchored workouts never touches it — the Turbo Frame
// loads its own URL once. Without anchors the list follows the map's viewport:
// every `segments-map:viewport` event (bbox included, dispatched by
// `segments_map_controller` after a settled read) schedules one framed fetch,
// debounced so a pan loads the place the reader stopped on. Turbo supersedes
// an older frame navigation, so an in-flight read never lands stale rows.
const BBOX_DEBOUNCE_MS = 400;

export default class extends Controller {
  static values = { anchored: Boolean, url: String };

  #onViewport = null;
  #timer = null;

  connect() {
    if (this.anchoredValue) return;

    this.#onViewport = (event) => this.#schedule(event.detail?.bbox);
    this.element.addEventListener("segments-map:viewport", this.#onViewport);
  }

  disconnect() {
    this.element.removeEventListener("segments-map:viewport", this.#onViewport);
    clearTimeout(this.#timer);
    this.#onViewport = null;
    this.#timer = null;
  }

  #schedule(bbox) {
    if (!bbox || !this.#frame) return;

    clearTimeout(this.#timer);
    this.#timer = setTimeout(() => {
      const url = new URL(this.urlValue, window.location.origin);
      url.searchParams.set("bbox", bbox);
      this.#frame.src = `${url.pathname}?${url.searchParams.toString()}`;
    }, BBOX_DEBOUNCE_MS);
  }

  get #frame() {
    return this.element.querySelector("turbo-frame");
  }
}
