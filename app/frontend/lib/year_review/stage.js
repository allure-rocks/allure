// Which screen change is in flight. There is never a queue: a new request first
// completes the running one, so at most the two screens of the latest change are
// alive. DOM work belongs to the hooks:
// - begin(change): put both screens in their transition state;
// - play(change): animate, returning { finished, finish(), cancel() } or null;
// - settle(change): leave only the destination on screen.
export class ScreenStage {
  constructor({ begin = () => {}, play = () => null, settle = () => {} } = {}) {
    this.begin = begin;
    this.play = play;
    this.settle = settle;
    this.active = null;
  }

  get busy() {
    return this.active !== null;
  }

  go(from, to, { instant = false } = {}) {
    this.finish();
    if (from === to) return null;

    const change = { from, to, direction: from === null || to > from ? "forward" : "back" };
    const active = { change, handle: null };
    this.active = active;
    this.begin(change);

    const handle = instant || from === null ? null : this.play(change);
    if (!handle) {
      this.#complete(active);
      return change;
    }
    active.handle = handle;
    handle.finished.then(() => this.#complete(active), () => this.#complete(active));
    return change;
  }

  // Jump to the end of the running change.
  finish() {
    const { active } = this;
    if (!active) return;
    active.handle?.finish();
    this.#complete(active);
  }

  // Drop the running change without settling it, for teardown.
  abort() {
    const { active } = this;
    this.active = null;
    active?.handle?.cancel();
  }

  #complete(active) {
    if (this.active !== active) return;
    this.active = null;
    this.settle(active.change);
  }
}
