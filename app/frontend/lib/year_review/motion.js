export const clamp01 = (value) => Math.min(1, Math.max(0, value));
export const easeOutCubic = (value) => 1 - ((1 - clamp01(value)) ** 3);
export const easeOutBack = (value) => {
  const progress = clamp01(value);
  const overshoot = 1.70158;
  return 1 + ((overshoot + 1) * ((progress - 1) ** 3)) + (overshoot * ((progress - 1) ** 2));
};

// One RAF owner per screen. Every clip shares the same clock, so pausing the
// story freezes all of them without a timestamp jump on resume. Cancel and
// replay are explicit: fast navigation can never leave an orphaned frame.
export class AnimationDriver {
  constructor({
    reducedMotion = false,
    autoStart = true,
    requestFrame = null,
    cancelFrame = null,
  } = {}) {
    this.reducedMotion = Boolean(reducedMotion);
    this.autoStart = autoStart;
    this.requestFrame = requestFrame || ((callback) => requestAnimationFrame(callback));
    this.cancelFrame = cancelFrame || ((frame) => cancelAnimationFrame(frame));
    this.clips = [];
    this.playing = false;
    this.done = false;
    this.cancelled = false;
    this.lastTimestamp = null;
    this.frame = null;
    this.tick = this.tick.bind(this);
  }

  add({ duration = 1_000, delay = 0, update = () => {}, complete = () => {}, cancel = () => {} }) {
    const clip = {
      duration: Math.max(1, duration),
      delay: Math.max(0, delay),
      elapsed: 0,
      update,
      complete,
      cancel,
      completed: false,
    };
    this.clips.push(clip);

    if (this.reducedMotion) {
      clip.elapsed = clip.delay + clip.duration;
      clip.update(1);
      clip.completed = true;
      clip.complete();
      this.done = this.clips.every((item) => item.completed);
    } else {
      clip.update(0);
      this.done = false;
    }
    return clip;
  }

  start() {
    if (this.reducedMotion) {
      this.finish();
      return false;
    }
    if (this.cancelled || this.done || this.playing) return false;
    if (this.clips.length === 0) {
      this.done = true;
      return false;
    }

    this.playing = true;
    this.lastTimestamp = null;
    if (this.autoStart) this.frame = this.requestFrame(this.tick);
    return true;
  }

  pause() {
    this.playing = false;
    this.lastTimestamp = null;
    this.#cancelFrame();
  }

  resume() {
    if (this.done || this.cancelled) return false;
    return this.start();
  }

  tick(timestamp) {
    if (!this.playing || this.cancelled) return;
    const delta = this.lastTimestamp === null ? 0 : Math.max(0, timestamp - this.lastTimestamp);
    this.lastTimestamp = timestamp;

    this.clips.forEach((clip) => {
      if (clip.completed) return;
      clip.elapsed += delta;
      const progress = clamp01((clip.elapsed - clip.delay) / clip.duration);
      clip.update(progress);
      if (progress >= 1) {
        clip.completed = true;
        clip.complete();
      }
    });

    this.done = this.clips.every((clip) => clip.completed);
    if (this.done) {
      this.playing = false;
      this.#cancelFrame();
    } else if (this.autoStart) {
      this.frame = this.requestFrame(this.tick);
    }
  }

  finish() {
    if (this.cancelled) return;
    this.playing = false;
    this.#cancelFrame();
    this.clips.forEach((clip) => {
      if (clip.completed) return;
      clip.elapsed = clip.delay + clip.duration;
      clip.update(1);
      clip.completed = true;
      clip.complete();
    });
    this.done = true;
    this.lastTimestamp = null;
  }

  cancel() {
    if (this.cancelled) return;
    this.playing = false;
    this.#cancelFrame();
    this.clips.forEach((clip) => clip.cancel());
    this.cancelled = true;
    this.done = true;
    this.lastTimestamp = null;
  }

  restart() {
    this.#cancelFrame();
    this.cancelled = false;
    this.done = false;
    this.playing = false;
    this.lastTimestamp = null;
    this.clips.forEach((clip) => {
      clip.elapsed = 0;
      clip.completed = false;
      if (!this.reducedMotion) clip.update(0);
    });
    this.start();
  }

  #cancelFrame() {
    if (this.frame !== null) this.cancelFrame(this.frame);
    this.frame = null;
  }
}
