export const DEFAULT_DURATION = 8_000;
export const MIN_DURATION = 1_000;
export const MAX_DURATION = 60_000;

export function normalizeDuration(value, fallback = DEFAULT_DURATION) {
  const numeric = Number(value);
  const base = Number.isFinite(numeric) && numeric > 0 ? numeric : fallback;
  return Math.min(MAX_DURATION, Math.max(MIN_DURATION, base));
}

export function clampIndex(index, count) {
  if (!Number.isFinite(index)) return 0;
  return Math.min(count - 1, Math.max(0, Math.trunc(index)));
}

export function keyNavigation(key) {
  switch (key) {
    case "ArrowRight": return "next";
    case "ArrowLeft": return "previous";
    case " ":
    case "Spacebar": return "toggle";
    case "Escape": return "close";
    default: return null;
  }
}

export function tapDirection(start, end, width, maximumDistance = 10) {
  if (!start || !end || !(width > 0)) return null;
  if (Math.hypot(end.x - start.x, end.y - start.y) > maximumDistance) return null;
  return start.x < width / 2 ? "previous" : "next";
}

// A still pointer is a tap; a clearly sideways touch is a swipe, which follows
// the finger: leftwards brings the next screen.
export function gestureIntent(start, end, width, { swipe = true, minimumSwipe = 48 } = {}) {
  if (!start || !end) return null;
  const tap = tapDirection(start, end, width);
  if (tap || !swipe) return tap;

  const across = end.x - start.x;
  const down = end.y - start.y;
  if (Math.abs(across) < minimumSwipe || Math.abs(across) < Math.abs(down) * 1.5) return null;
  return across < 0 ? "next" : "previous";
}

// DOM-free story state. The Stimulus controller owns time and rendering; this
// class owns boundaries, elapsed time, reduced motion and play/pause rules so
// they can be tested without a browser.
export class YearReviewPlayer {
  constructor({ count, durations = [], reducedMotion = false }) {
    if (!Number.isInteger(count) || count < 1) throw new RangeError("A story needs at least one screen");
    this.count = count;
    this.durations = Array.from({ length: count }, (_, index) => normalizeDuration(durations[index]));
    this.reducedMotion = Boolean(reducedMotion);
    this.index = 0;
    this.elapsed = 0;
    this.started = false;
    this.playing = false;
    this.ended = false;
  }

  get duration() {
    return this.durations[this.index];
  }

  get progress() {
    return Math.min(1, Math.max(0, this.elapsed / this.duration));
  }

  start({ advance = false, autoplay = true } = {}) {
    this.started = true;
    this.ended = false;
    if (advance) this.index = clampIndex(this.index + 1, this.count);
    this.elapsed = 0;
    this.playing = autoplay && !this.reducedMotion;
    return this.index;
  }

  restart() {
    this.index = 0;
    return this.start();
  }

  goTo(index) {
    const next = clampIndex(index, this.count);
    const changed = next !== this.index;
    this.index = next;
    this.elapsed = 0;
    this.ended = false;
    return changed;
  }

  next() {
    if (this.index >= this.count - 1) return false;
    return this.goTo(this.index + 1);
  }

  previous() {
    if (this.index <= 0) return false;
    return this.goTo(this.index - 1);
  }

  toggle() {
    if (!this.started) {
      this.start();
      return this.playing;
    }
    if (this.reducedMotion) {
      this.playing = false;
      return false;
    }
    if (this.ended) {
      this.restart();
      return this.playing;
    }
    this.playing = !this.playing;
    if (this.playing && this.elapsed >= this.duration) this.elapsed = 0;
    return this.playing;
  }

  pause() {
    this.playing = false;
  }

  setReducedMotion(reduced) {
    this.reducedMotion = Boolean(reduced);
    if (this.reducedMotion) this.playing = false;
  }

  tick(delta) {
    if (!this.started || !this.playing || this.reducedMotion) {
      return { advanced: false, ended: this.ended, progress: this.progress };
    }

    this.elapsed += Number.isFinite(delta) && delta > 0 ? delta : 0;
    if (this.elapsed < this.duration) {
      return { advanced: false, ended: false, progress: this.progress };
    }

    if (this.index === this.count - 1) {
      this.elapsed = this.duration;
      this.playing = false;
      this.ended = true;
      return { advanced: false, ended: true, progress: 1 };
    }

    const previousIndex = this.index;
    this.index += 1;
    this.elapsed = 0;
    return { advanced: true, previousIndex, index: this.index, ended: false, progress: 0 };
  }

  progressFor(index) {
    if (index < this.index) return 1;
    if (index > this.index) return 0;
    return this.progress;
  }
}
