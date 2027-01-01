import { AnimationDriver, easeOutCubic } from "./motion.js";
import opening from "./screens/opening.js";
import distance from "./screens/distance.js";
import elevation from "./screens/elevation.js";
import time from "./screens/time.js";
import sports from "./screens/sports.js";
import months from "./screens/months.js";
import outing from "./screens/outing.js";
import records from "./screens/records.js";
import recap from "./screens/recap.js";

const SCREEN_MODULES = { opening, distance, elevation, time, sports, months, outing, records, recap };
const noop = () => {};

// A screen module builds its starting state and returns how to undo it: a
// function, or { cleanup, play, pause, resume, rest } when it also owns loops
// outside the screen's clock. `play` starts them, `rest` shows them still.
const hooksFrom = (result) => ({
  cleanup: noop, play: noop, pause: noop, resume: noop, rest: noop,
  ...(typeof result === "function" ? { cleanup: result } : result),
});

// The artwork layers rise into place, the nearer the farther they travel.
function riseLayers(screen, driver) {
  const layers = [...screen.querySelectorAll("[data-depth]")];
  layers.forEach((layer) => {
    const depth = Number(layer.dataset.depth) || 1;
    driver.add({
      duration: 1_000 + (depth * 120),
      update: (progress) => {
        layer.style.transform = `translate3d(0, ${(1 - easeOutCubic(progress)) * depth * 5}%, 0)`;
      },
      complete: () => layer.style.removeProperty("transform"),
    });
  });
  return () => layers.forEach((layer) => layer.style.removeProperty("transform"));
}

// The screen's fact follows its figure: the sentence rises under it.
const NOTE_DELAY = { recap: 1_150 };

function enterNote(screen, driver) {
  const fact = screen.querySelector(".year-review__note-fact");
  if (!fact) return () => {};

  const restore = () => {
    fact.style.removeProperty("transform");
    fact.style.removeProperty("opacity");
  };
  driver.add({
    duration: 500,
    delay: NOTE_DELAY[screen.dataset.screen] || 750,
    update: (progress) => {
      fact.style.opacity = String(Math.min(1, progress * 2));
      fact.style.transform = `translate3d(0, ${(1 - easeOutCubic(progress)) * 14}px, 0)`;
    },
    complete: restore,
  });
  return restore;
}

// Prepares screens before they are shown, so that a screen change has nothing
// left to build, and owns one animation clock per prepared screen. The
// controller's enter/landed/leave/pause/resume events drive the visible ones.
export class YearReviewAnimations {
  constructor(root) {
    this.root = root;
    this.entries = new Map();
    this.handlers = {
      "year-review:enter": (screen) => this.prepare(screen),
      "year-review:landed": (screen, detail) => this.play(screen, detail),
      "year-review:leave": (screen) => this.freeze(screen),
      "year-review:pause": (screen) => this.pause(screen),
      "year-review:resume": (screen) => this.resume(screen),
      "year-review:motion-changed": (screen, detail) => {
        this.release(screen);
        this.play(screen, detail);
      },
    };
    this.onEvent = this.onEvent.bind(this);
  }

  connect() {
    Object.keys(this.handlers).forEach((name) => this.root.addEventListener(name, this.onEvent));
  }

  onEvent(event) {
    if (!event.target.matches("[data-year-review-target='screen']")) return;
    this.handlers[event.type](event.target, event.detail || {});
  }

  prepare(screen) {
    let entry = this.entries.get(screen);
    if (entry) return entry;

    const driver = new AnimationDriver();
    const restoreArtwork = riseLayers(screen, driver);
    const restoreNote = enterNote(screen, driver);
    const restoreLayers = () => {
      restoreArtwork();
      restoreNote();
    };
    const animate = SCREEN_MODULES[screen.dataset.screen];
    const hooks = hooksFrom(animate?.({ screen, driver, locale: document.documentElement.lang || "en" }));
    entry = { driver, hooks, restoreLayers, started: false, still: false };
    this.entries.set(screen, entry);
    return entry;
  }

  play(screen, { animated = true } = {}) {
    const entry = this.prepare(screen);
    if (!animated) {
      entry.driver.finish();
      entry.hooks.rest();
      entry.still = true;
      screen.classList.add("is-paused");
      return;
    }
    if (entry.started || entry.still) return;
    entry.started = true;
    screen.classList.remove("is-paused");
    entry.driver.start();
    entry.hooks.play();
  }

  // The screen being left keeps the picture it has until it is off screen.
  freeze(screen) {
    const entry = this.entries.get(screen);
    entry?.driver.pause();
    entry?.hooks.pause();
  }

  pause(screen) {
    if (!this.entries.has(screen)) return;
    screen.classList.add("is-paused");
    this.freeze(screen);
  }

  resume(screen) {
    const entry = this.entries.get(screen);
    if (!entry) return;
    screen.classList.remove("is-paused");
    if (entry.still) {
      this.release(screen);
      this.play(screen);
    } else if (entry.started) {
      entry.driver.resume();
      entry.hooks.resume();
    }
  }

  release(screen) {
    const entry = this.entries.get(screen);
    if (!entry) return;
    this.entries.delete(screen);
    entry.driver.cancel();
    entry.hooks.cleanup();
    entry.restoreLayers();
    screen.classList.remove("is-paused");
  }

  releaseExcept(...keep) {
    [...this.entries.keys()].filter((screen) => !keep.includes(screen)).forEach((screen) => this.release(screen));
  }

  cleanup() {
    this.releaseExcept();
    Object.keys(this.handlers).forEach((name) => this.root.removeEventListener(name, this.onEvent));
  }
}
