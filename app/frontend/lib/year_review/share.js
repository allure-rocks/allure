// The share sheet's rules, free of the DOM: the image's address, which
// browsers can share a file, and which fetched image is the one the current
// choices describe.

export function imageAddress(base, { format, style, name = true }, { preview = false } = {}) {
  const query = new URLSearchParams({ format_name: format, style });
  if (!name) query.set("name", "0");
  if (preview) query.set("preview", "1");
  return `${base}?${query}`;
}

export const imageFileName = (year, format) => `allure-${year}-${format}.png`;

export function canShareFiles(navigatorLike, FileClass = globalThis.File) {
  try {
    if (!navigatorLike?.share || !navigatorLike?.canShare) return false;
    return navigatorLike.canShare({ files: [new FileClass([""], "allure.png", { type: "image/png" })] });
  } catch {
    return false;
  }
}

// One image at a time: the one for the latest choices. A file is ready before
// the tap that shares it, because Safari only lets `navigator.share` run inside
// the gesture itself; a file for earlier choices is dropped at once.
export class SharePreview {
  constructor({ fetcher, createFile, createURL, revokeURL, onChange = () => {} }) {
    Object.assign(this, { fetcher, createFile, createURL, revokeURL, onChange });
    this.state = "idle";
    this.reason = null;
    this.file = null;
    this.url = null;
    this.sequence = 0;
    this.abort = null;
  }

  async load(address, name) {
    this.#release();
    const { sequence } = this;
    const current = () => sequence === this.sequence;
    this.abort = new AbortController();
    this.#set("loading");

    try {
      const response = await this.fetcher(address, {
        signal: this.abort.signal, credentials: "same-origin", headers: { Accept: "image/png" },
      });
      if (!current()) return;
      // A signed-out session answers with the sign-in page, not an image.
      if (!response.ok || !response.headers.get("Content-Type")?.startsWith("image/png")) {
        this.#set("error", response.status === 429 ? "rate" : "failed");
        return;
      }
      const blob = await response.blob();
      if (!current()) return;
      this.file = this.createFile(blob, name);
      this.url = this.createURL(blob);
      this.#set("ready");
    } catch {
      if (current()) this.#set("error", "failed");
    }
  }

  clear() {
    this.#release();
    this.#set("idle");
  }

  // Resolves to "shared", "cancelled", "failed" or "unavailable". Nothing is
  // awaited before `navigator.share`.
  share(navigatorLike) {
    if (!this.file) return Promise.resolve("unavailable");
    const outcome = (error) => (error?.name === "AbortError" ? "cancelled" : "failed");
    try {
      return Promise.resolve(navigatorLike.share({ files: [this.file] })).then(() => "shared", outcome);
    } catch (error) {
      return Promise.resolve(outcome(error));
    }
  }

  #release() {
    this.sequence += 1;
    this.abort?.abort();
    this.abort = null;
    if (this.url) this.revokeURL(this.url);
    this.url = null;
    this.file = null;
  }

  #set(state, reason = null) {
    this.state = state;
    this.reason = reason;
    this.onChange(this);
  }
}
