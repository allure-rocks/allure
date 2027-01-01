import { Controller } from "@hotwired/stimulus";
import { YearReviewPlayer, gestureIntent, keyNavigation } from "../lib/year_review/player.js";
import { YearReviewAnimations } from "../lib/year_review/animations.js";
import { ScreenStage } from "../lib/year_review/stage.js";
import { runTransition, transitionType } from "../lib/year_review/transitions.js";
import { fitScreen, restoreFitScreen } from "../lib/year_review/dom.js";

// The data check stands before the first screen in the story's order.
const CHECK = -1;
// Neighbouring screens are built shortly after a change has landed, clear of
// the first frames of the landed screen's own animation.
const PRIME_AFTER = 260;
const SCREEN_CLASSES = ["is-active", "is-leaving", "is-primed", "is-staging", "is-paused"];

// Owner-only year story player. The server renders every figure and every
// screen; this controller navigates, owns playback state, runs the change from
// one screen to the next and emits the events consumed by the per-screen
// animation modules.
export default class extends Controller {
  static targets = [
    "screen", "story", "check", "wipe", "controls", "progress", "progressSegment", "progressFill",
    "previous", "next", "play", "playLabel", "playIcon", "announcement", "close", "start",
    "enhancedOnly", "shareFallback",
  ];

  connect() {
    this.screens = this.screenTargets;
    this.checking = this.hasCheckTarget;
    this.renderedIndex = null;
    this.frame = null;
    this.lastFrame = null;
    this.pointerStart = null;
    this.animationPaused = false;
    this.primeTimer = null;
    this.toneTimer = null;
    this.resizeTimer = null;
    this.progressValues = [];
    this.themeColor = document.querySelector('meta[name="theme-color"]');
    this.initialThemeColor = this.themeColor?.content;
    this.media = window.matchMedia("(prefers-reduced-motion: reduce)");
    this.numberFormat = new Intl.NumberFormat(document.documentElement.lang || undefined);
    this.player = new YearReviewPlayer({
      count: this.screens.length,
      durations: this.screens.map((screen) => screen.dataset.duration),
      reducedMotion: this.media.matches,
    });
    this.animations = new YearReviewAnimations(this.element);
    this.animations.connect();
    this.stage = new ScreenStage({
      begin: (change) => this.beginChange(change),
      play: (change) => this.playChange(change),
      settle: (change) => this.settleChange(change),
    });

    this.element.classList.add("year-review--enhanced");
    this.element.classList.toggle("year-review--reduced", this.player.reducedMotion);
    this.element.classList.toggle("year-review--checking", this.checking);
    if (this.checking) this.checkTarget.hidden = false;
    this.controlsTargets.forEach((control) => { control.hidden = this.checking; });
    this.enhancedOnlyTargets.forEach((control) => { control.hidden = false; });
    this.shareFallbackTargets.forEach((link) => { link.hidden = true; });
    if (!this.checking) this.player.start({ autoplay: false });

    ["onKeydown", "onVisibility", "onFocusIn", "onPointerDown", "onPointerUp", "onPointerCancel",
      "onMotionChange", "onResize", "onFrame", "beforeCache"].forEach((name) => { this[name] = this[name].bind(this); });

    document.addEventListener("keydown", this.onKeydown);
    document.addEventListener("visibilitychange", this.onVisibility);
    document.addEventListener("turbo:before-cache", this.beforeCache);
    window.addEventListener("resize", this.onResize);
    this.element.addEventListener("focusin", this.onFocusIn);
    this.element.addEventListener("pointerdown", this.onPointerDown);
    this.element.addEventListener("pointerup", this.onPointerUp);
    this.element.addEventListener("pointercancel", this.onPointerCancel);
    this.media.addEventListener("change", this.onMotionChange);

    this.cleared = [];
    this.clearFrame();
    this.size = this.measure();
    this.screens.forEach(fitScreen);
    if (this.checking) {
      this.hideScreens();
      this.tone(this.screens[0]);
      this.prime([0]);
      this.updateControls();
      this.updateProgress();
    } else {
      this.render();
    }
  }

  disconnect() {
    this.cleanup();
    this.reset();
  }

  beforeCache() {
    this.cleanup();
    this.reset();
  }

  start(event) {
    event?.preventDefault();
    const wasChecking = this.checking;
    this.checking = false;
    this.animationPaused = false;
    this.element.classList.remove("year-review--checking");
    this.controlsTargets.forEach((control) => { control.hidden = false; });
    this.player.start({ advance: event?.params?.mode === "advance" });
    if (!wasChecking && this.player.index === this.renderedIndex) {
      this.emit(this.screens[this.renderedIndex], "landed", this.renderedIndex);
      this.updateControls();
      this.syncTimer();
    } else {
      this.render({ announce: true, from: wasChecking ? CHECK : this.renderedIndex });
    }
    const target = this.nextTarget.disabled ? this.previousTarget : this.nextTarget;
    target.focus({ preventScroll: true });
  }

  restart() {
    this.animationPaused = false;
    this.player.restart();
    this.render({ announce: true });
  }

  toggle() {
    if (this.checking) return;
    const wasEnded = this.player.ended;
    this.player.toggle();
    this.animationPaused = !this.player.playing;
    if (wasEnded) this.render({ announce: true });
    else if (!this.stage.busy) {
      this.emit(this.screens[this.player.index], this.player.playing ? "resume" : "pause", this.player.index);
    }
    this.updateControls();
    this.updateProgress();
    this.syncTimer();
  }

  // Something opens over the story (the share sheet): playback stops and the
  // screen behind stands finished and still.
  hold() {
    this.stage.finish();
    this.pause();
    this.animations.play(this.screens[this.player.index], { animated: false });
  }

  next() {
    if (this.checking) return;
    this.player.next();
    this.render({ announce: true });
  }

  previous() {
    if (this.checking) return;
    this.player.previous();
    this.render({ announce: true });
  }

  render({ announce = false, from = this.renderedIndex } = {}) {
    const index = this.player.index;
    if (from === index) return;

    const leaving = from === CHECK ? this.checkTarget : this.screens[from];
    // Focus would be lost with the screen left behind, or with a button that
    // has nowhere further to go.
    const focused = document.activeElement;
    const focusWouldBeLost = leaving?.contains(focused)
      || (focused === this.nextTarget && index === this.player.count - 1)
      || (focused === this.previousTarget && index === 0);
    this.renderedIndex = index;
    this.stage.go(from, index, { instant: this.player.reducedMotion });
    this.updateControls();
    this.updateProgress();
    this.syncTimer();

    if (announce) this.announcementTarget.textContent = this.positionLabel(index);
    if (focusWouldBeLost) {
      const target = this.nextTarget.disabled ? this.previousTarget : this.nextTarget;
      target.focus({ preventScroll: true });
    }
  }

  // Both screens take their transition state at once: the one left behind is
  // already inert, the destination is the current one.
  beginChange({ from, to }) {
    const destination = this.screens[to];
    const leaving = from === CHECK ? this.checkTarget : this.screens[from];
    clearTimeout(this.primeTimer);
    this.destinationReady = destination.classList.contains("is-primed");
    if (from !== null && from !== CHECK) this.emit(leaving, "leave", from);

    this.screens.forEach((screen, index) => {
      screen.classList.remove("is-active", "is-leaving", "is-staging");
      screen.inert = index !== to;
      if (index === to) screen.removeAttribute("aria-hidden");
      else screen.setAttribute("aria-hidden", "true");
    });
    destination.classList.remove("is-primed", "is-paused");
    destination.classList.add("is-active");
    this.rewind(destination);
    if (leaving) {
      leaving.classList.add("is-leaving");
      leaving.inert = true;
      leaving.setAttribute("aria-hidden", "true");
    }
    this.emit(destination, "enter", to);
  }

  playChange({ from, to, direction }) {
    const incoming = this.screens[to];
    const outgoing = from === CHECK ? this.checkTarget : this.screens[from];
    const name = (index) => (index === CHECK ? "opening" : this.screens[index].dataset.screen);
    const type = from === CHECK ? "zoom" : transitionType({ from: name(from), to: name(to), direction });

    const run = () => {
      this.storyTarget.classList.add("is-transitioning");
      if (this.hasWipeTarget) {
        this.wipeTarget.dataset.tone = name(to);
        this.wipeTarget.dataset.direction = direction;
      }
      // The bars take the destination's colours once it covers the screen.
      this.toneTimer = setTimeout(() => this.tone(incoming), 320);
      return runTransition({
        incoming, outgoing, type, direction,
        wipe: this.hasWipeTarget ? this.wipeTarget : null,
      });
    };
    if (this.destinationReady) return run();

    // Not built in advance (a restart): let the browser paint it underneath
    // before anything moves.
    incoming.classList.add("is-staging");
    let handle = null;
    let resolve = () => {};
    const finished = new Promise((done) => { resolve = done; });
    let frame = requestAnimationFrame(() => {
      frame = requestAnimationFrame(() => {
        incoming.classList.remove("is-staging");
        handle = run();
        handle.finished.then(resolve);
      });
    });
    const stop = () => {
      cancelAnimationFrame(frame);
      incoming.classList.remove("is-staging");
      handle?.finish();
      resolve();
    };
    return { finished, finish: stop, cancel: stop };
  }

  // Only the destination stays; its own animation starts now that it has landed.
  settleChange({ from, to }) {
    const destination = this.screens[to];
    clearTimeout(this.toneTimer);
    this.storyTarget.classList.remove("is-transitioning");
    this.screens.forEach((screen) => screen.classList.remove("is-leaving", "is-staging"));
    if (from === CHECK) {
      this.checkTarget.classList.remove("is-leaving");
      this.checkTarget.hidden = true;
    }
    this.tone(destination);
    this.animations.releaseExcept(destination);
    this.screens.forEach((screen) => screen.classList.remove("is-primed"));
    this.emit(destination, "landed", to);
    this.lastFrame = null;
    this.syncTimer();
    this.primeSoon();
  }

  // The root's colours (bars, controls, browser chrome) follow one screen.
  tone(screen) {
    this.element.dataset.yearReviewCurrent = screen.dataset.screen;
    const colour = getComputedStyle(this.element).getPropertyValue("--yr-a").trim();
    if (this.themeColor && colour) this.themeColor.content = colour;
  }

  primeSoon() {
    clearTimeout(this.primeTimer);
    if (this.player.reducedMotion) return;
    this.primeTimer = setTimeout(() => {
      if (!this.stage.busy && !this.checking) this.prime([this.player.index + 1, this.player.index - 1]);
    }, PRIME_AFTER);
  }

  // Lay out, paint and build the screens a change may lead to, hidden under the
  // current one.
  prime(indexes) {
    if (this.player.reducedMotion) return;
    indexes.map((index) => this.screens[index]).filter(Boolean).forEach((screen) => {
      if (screen.classList.contains("is-active")) return;
      screen.classList.add("is-primed");
      this.rewind(screen);
      this.animations.prepare(screen);
    });
  }

  // A screen is read from its top, however it was left.
  rewind(screen) {
    const content = screen.querySelector(".year-review__screen-inner");
    if (content) content.scrollTop = 0;
  }

  hideScreens() {
    this.screens.forEach((screen) => {
      screen.inert = true;
      screen.setAttribute("aria-hidden", "true");
    });
  }

  emit(screen, phase, index) {
    if (!screen) return;
    const reducedMotion = this.player.reducedMotion;
    screen.dispatchEvent(new CustomEvent(`year-review:${phase}`, {
      bubbles: true,
      detail: {
        screen: screen.dataset.screen,
        index,
        reducedMotion,
        animated: !reducedMotion && !this.animationPaused,
        animationPaused: this.animationPaused,
        playing: this.player.playing,
      },
    }));
  }

  updateControls() {
    const last = this.player.count - 1;
    this.previousTarget.disabled = this.checking || this.player.index === 0;
    this.nextTarget.disabled = this.checking || this.player.index === last;
    this.playTarget.disabled = this.player.reducedMotion;

    const text = this.player.reducedMotion ? this.element.dataset.yearReviewReducedText
      : this.player.playing ? this.element.dataset.yearReviewPauseText
        : this.element.dataset.yearReviewPlayText;
    this.playLabelTarget.textContent = text;
    this.playTarget.setAttribute("aria-label", text);
    this.playIconTarget.classList.toggle("ti-player-play", !this.player.playing);
    this.playIconTarget.classList.toggle("ti-player-pause", this.player.playing);
  }

  updateProgress() {
    this.progressTarget.setAttribute("aria-valuenow", String(this.player.index + 1));
    this.progressTarget.setAttribute("aria-valuetext", this.positionLabel(this.player.index));
    this.progressSegmentTargets.forEach((segment, index) => {
      segment.classList.toggle("is-current", index === this.player.index);
      segment.classList.toggle("is-complete", index < this.player.index || (this.player.ended && index === this.player.count - 1));
    });
    this.fillProgress();
  }

  // Called on every frame of autoplay: touch only the bar that moved.
  fillProgress() {
    this.progressFillTargets.forEach((fill, index) => {
      const progress = this.player.progressFor(index).toFixed(4);
      if (this.progressValues[index] === progress) return;
      this.progressValues[index] = progress;
      fill.setAttribute("transform", `scale(${progress} 1)`);
    });
  }

  positionLabel(index) {
    const current = this.numberFormat.format(index + 1);
    const total = this.numberFormat.format(this.player.count);
    return `${this.screenLabel(this.screens[index])} — ${current}/${total}`;
  }

  screenLabel(screen) {
    const heading = screen?.querySelector("h1, h2");
    return heading?.textContent.replace(/\s+/g, " ").trim() || screen?.dataset.screen || "";
  }

  onKeydown(event) {
    // An open dialog owns the keyboard, Escape included.
    if (this.element.querySelector("dialog[open]")) return;
    const action = keyNavigation(event.key);
    if (!action) return;
    if (action === "close") {
      event.preventDefault();
      this.closeTarget.click();
      return;
    }
    if (event.altKey || event.ctrlKey || event.metaKey) return;

    const target = event.target instanceof Element ? event.target : null;
    if (target?.closest("input, textarea, select, [contenteditable='true']")) return;
    if (action === "toggle" && this.interactive(target)) return;
    if (this.checking) return;

    event.preventDefault();
    if (action === "toggle") this.toggle();
    else if (action === "next") this.next();
    else if (action === "previous") this.previous();
  }

  onVisibility() {
    if (!document.hidden) return;
    this.stage.finish();
    this.pause();
  }

  onFocusIn(event) {
    const target = event.target instanceof Element ? event.target : null;
    if (target?.closest("a")) this.pause();
  }

  onMotionChange() {
    this.stage.finish();
    this.player.setReducedMotion(this.media.matches);
    this.element.classList.toggle("year-review--reduced", this.player.reducedMotion);
    this.rebuild("motion-changed");
    this.updateControls();
    this.updateProgress();
    this.syncTimer();
  }

  // Figures and drawings are measured: redo them when the box really changes
  // (a rotation, not a browser bar reporting the same size).
  onResize() {
    clearTimeout(this.resizeTimer);
    this.resizeTimer = setTimeout(() => {
      this.clearFrame();
      const size = this.measure();
      if (size === this.size) return;
      this.size = size;
      this.stage.finish();
      this.rebuild("landed");
    }, 140);
  }

  // The companion's web view under the status bar (a top inset) has no room for
  // what the layout draws before the story: notices, the demo strip. Under the
  // app's own bar they stay (DESIGN.md §7.7).
  clearFrame() {
    if (!this.element.classList.contains("year-review--native")) return;
    if (!(parseFloat(getComputedStyle(this.element).paddingTop) > 0)) return;

    for (let node = this.element; node.parentElement && node.parentElement !== document.body; node = node.parentElement) {
      for (let before = node.previousElementSibling; before; before = before.previousElementSibling) {
        if (before.hidden) continue;
        before.hidden = true;
        this.cleared.push(before);
      }
    }
  }

  measure() {
    return `${this.element.clientWidth}x${this.element.clientHeight}`;
  }

  rebuild(phase) {
    clearTimeout(this.primeTimer);
    const current = this.checking ? null : this.screens[this.player.index];
    this.animations.releaseExcept(current);
    this.screens.forEach((screen) => screen.classList.remove("is-primed"));
    if (phase === "landed" && current) this.animations.release(current);
    this.screens.forEach(fitScreen);
    if (this.checking) {
      this.prime([0]);
      return;
    }
    this.emit(current, phase, this.player.index);
    this.primeSoon();
  }

  onPointerDown(event) {
    if (event.button !== 0 || this.interactive(event.target)) return;
    this.pointerStart = { x: event.clientX, y: event.clientY, id: event.pointerId };
  }

  onPointerUp(event) {
    const start = this.pointerStart;
    this.pointerStart = null;
    if (!start || start.id !== event.pointerId || this.interactive(event.target)) return;
    const direction = gestureIntent(start, { x: event.clientX, y: event.clientY }, this.element.clientWidth,
      { swipe: event.pointerType !== "mouse" });
    if (direction === "next") this.next();
    else if (direction === "previous") this.previous();
  }

  onPointerCancel() {
    this.pointerStart = null;
  }

  interactive(target) {
    return target instanceof Element
      ? target.closest("a, button, input, select, textarea, summary, dialog, [role='button'], [contenteditable='true']")
      : null;
  }

  pause() {
    if (!this.player) return;
    this.animationPaused = true;
    this.player.pause();
    if (!this.checking) this.emit(this.screens[this.player.index], "pause", this.player.index);
    this.updateControls();
    this.updateProgress();
    this.syncTimer();
  }

  // Autoplay time runs only while a screen is at rest.
  syncTimer() {
    if (this.frame !== null) cancelAnimationFrame(this.frame);
    this.frame = null;
    this.lastFrame = null;
    if (!this.player?.playing || this.checking || this.stage.busy || document.hidden || this.player.reducedMotion) return;
    this.frame = requestAnimationFrame(this.onFrame);
  }

  onFrame(timestamp) {
    this.frame = null;
    if (!this.player.playing) return;
    const delta = this.lastFrame === null ? 0 : timestamp - this.lastFrame;
    this.lastFrame = timestamp;
    const result = this.player.tick(delta);
    if (result.advanced) {
      this.render({ announce: true });
      return;
    }
    this.fillProgress();
    if (result.ended) this.updateControls();
    else if (this.player.playing) this.frame = requestAnimationFrame(this.onFrame);
  }

  cleanup() {
    clearTimeout(this.primeTimer);
    clearTimeout(this.toneTimer);
    clearTimeout(this.resizeTimer);
    this.stage?.abort();
    this.animations?.cleanup();
    this.animations = null;
    if (this.frame !== null) cancelAnimationFrame(this.frame);
    this.frame = null;
    this.player?.pause();
    document.removeEventListener("keydown", this.onKeydown);
    document.removeEventListener("visibilitychange", this.onVisibility);
    document.removeEventListener("turbo:before-cache", this.beforeCache);
    window.removeEventListener("resize", this.onResize);
    this.element.removeEventListener("focusin", this.onFocusIn);
    this.element.removeEventListener("pointerdown", this.onPointerDown);
    this.element.removeEventListener("pointerup", this.onPointerUp);
    this.element.removeEventListener("pointercancel", this.onPointerCancel);
    this.media?.removeEventListener("change", this.onMotionChange);
    if (this.themeColor && this.initialThemeColor) this.themeColor.content = this.initialThemeColor;
  }

  reset() {
    this.cleared?.forEach((element) => { element.hidden = false; });
    this.cleared = [];
    this.element.classList.remove("year-review--enhanced", "year-review--reduced", "year-review--checking");
    this.element.dataset.yearReviewCurrent = "opening";
    this.animationPaused = false;
    this.checking = false;
    if (this.hasStoryTarget) this.storyTarget.classList.remove("is-transitioning");
    if (this.hasCheckTarget) {
      this.checkTarget.classList.remove("is-leaving");
      this.checkTarget.hidden = false;
      this.checkTarget.inert = false;
      this.checkTarget.removeAttribute("aria-hidden");
    }
    this.controlsTargets.forEach((control) => { control.hidden = true; });
    this.enhancedOnlyTargets.forEach((control) => { control.hidden = true; });
    this.shareFallbackTargets.forEach((link) => { link.hidden = false; });
    this.screenTargets.forEach((screen) => {
      screen.classList.remove(...SCREEN_CLASSES);
      screen.inert = false;
      screen.removeAttribute("aria-hidden");
      restoreFitScreen(screen);
    });
    this.progressSegmentTargets.forEach((segment) => segment.classList.remove("is-current", "is-complete"));
    this.progressFillTargets.forEach((fill) => fill.setAttribute("transform", "scale(0 1)"));
    this.progressValues = [];
    if (this.hasProgressTarget) {
      this.progressTarget.setAttribute("aria-valuenow", "1");
      this.progressTarget.removeAttribute("aria-valuetext");
    }
    if (this.hasAnnouncementTarget) this.announcementTarget.textContent = "";
    if (this.hasPlayTarget) {
      this.playTarget.disabled = false;
      this.playLabelTarget.textContent = this.element.dataset.yearReviewPlayText;
      this.playTarget.setAttribute("aria-label", this.element.dataset.yearReviewPlayText);
      this.playIconTarget.classList.add("ti-player-play");
      this.playIconTarget.classList.remove("ti-player-pause");
    }
    if (this.hasPreviousTarget) this.previousTarget.disabled = false;
    if (this.hasNextTarget) this.nextTarget.disabled = false;
    this.renderedIndex = null;
    this.pointerStart = null;
  }
}
