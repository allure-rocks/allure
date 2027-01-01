import assert from "node:assert/strict";
import test from "node:test";

import {
  SharePreview, canShareFiles, imageAddress, imageFileName,
} from "../../app/frontend/lib/year_review/share.js";

const deferred = () => {
  let resolve;
  let reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
};

const png = (name = "image") => ({
  ok: true, status: 200, headers: new Headers({ "Content-Type": "image/png" }), blob: async () => name,
});

// A preview whose requests the test answers in the order it likes.
function preview() {
  const requests = [];
  const revoked = [];
  const states = [];
  const loader = new SharePreview({
    fetcher: (address, options) => {
      const answer = deferred();
      requests.push({ address, signal: options.signal, ...answer });
      return answer.promise;
    },
    createFile: (blob, name) => ({ blob, name }),
    createURL: (blob) => `blob:${blob}`,
    revokeURL: (url) => revoked.push(url),
    onChange: ({ state }) => states.push(state),
  });
  return { loader, requests, revoked, states };
}

async function ready(harness, blob = "image") {
  const loading = harness.loader.load("/image?a", "allure-2026-story.png");
  harness.requests.at(-1).resolve(png(blob));
  await loading;
}

test("the image address carries the format, the style and the name choice", () => {
  const base = "/me/year/2026/image";
  assert.equal(imageAddress(base, { format: "story", style: "aurora" }), `${base}?format_name=story&style=aurora`);
  assert.equal(
    imageAddress(base, { format: "square", style: "pop", name: false }, { preview: true }),
    `${base}?format_name=square&style=pop&name=0&preview=1`,
  );
  assert.equal(imageFileName(2026, "story"), "allure-2026-story.png");
});

test("sharing a file is offered only when the browser can take one", () => {
  class FakeFile {
    constructor(parts, name, options) { Object.assign(this, { name, type: options.type }); }
  }
  const share = async () => {};
  let asked;
  assert.equal(canShareFiles({ share, canShare: (data) => { asked = data; return true; } }, FakeFile), true);
  assert.equal(asked.files[0].type, "image/png");
  assert.equal(canShareFiles({ share, canShare: () => false }, FakeFile), false);
  assert.equal(canShareFiles({ share }, FakeFile), false);
  assert.equal(canShareFiles({ canShare: () => true }, FakeFile), false);
  assert.equal(canShareFiles(undefined, FakeFile), false);
  assert.equal(canShareFiles({ share, canShare: () => { throw new TypeError("no files"); } }, FakeFile), false);
});

test("a fetched image becomes a file ready before the tap", async () => {
  const harness = preview();
  await ready(harness);

  assert.equal(harness.loader.state, "ready");
  assert.equal(harness.loader.url, "blob:image");
  assert.deepEqual(harness.loader.file, { blob: "image", name: "allure-2026-story.png" });
  assert.deepEqual(harness.states, ["loading", "ready"]);
});

test("choices changed fast keep only the last image", async () => {
  const harness = preview();
  const first = harness.loader.load("/image?a", "a.png");
  const second = harness.loader.load("/image?b", "b.png");
  assert.equal(harness.requests[0].signal.aborted, true);

  harness.requests[1].resolve(png("second"));
  await second;
  // The first answer arrives after the second, abort or not.
  harness.requests[0].resolve(png("first"));
  await first;

  assert.equal(harness.loader.file.name, "b.png");
  assert.equal(harness.loader.url, "blob:second");
  assert.deepEqual(harness.states, ["loading", "loading", "ready"]);
});

test("a late failure or a slow body of an earlier choice changes nothing", async () => {
  const harness = preview();
  const failing = harness.loader.load("/image?a", "a.png");
  const body = deferred();
  const slow = harness.loader.load("/image?b", "b.png");
  harness.requests[1].resolve({ ...png(), blob: () => body.promise });
  await new Promise((resolve) => setImmediate(resolve));
  const last = harness.loader.load("/image?c", "c.png");
  harness.requests[0].reject(new Error("aborted"));
  body.resolve("second");
  await failing;
  await slow;
  assert.equal(harness.loader.state, "loading");
  assert.equal(harness.loader.file, null);

  harness.requests[2].resolve(png("third"));
  await last;
  assert.equal(harness.loader.url, "blob:third");
});

test("a new choice or a closed sheet drops the file and frees its address", async () => {
  const harness = preview();
  await ready(harness, "one");

  harness.loader.load("/image?b", "b.png");
  assert.equal(harness.loader.file, null);
  assert.deepEqual(harness.revoked, ["blob:one"]);

  harness.loader.clear();
  assert.equal(harness.loader.state, "idle");
  assert.equal(harness.requests[1].signal.aborted, true);
});

test("a refusal, a sign-in page and a lost network are errors", async () => {
  const answers = [
    [{ ok: false, status: 429, headers: new Headers() }, "rate"],
    [{ ok: false, status: 500, headers: new Headers() }, "failed"],
    [{ ok: true, status: 200, headers: new Headers({ "Content-Type": "text/html" }) }, "failed"],
    [null, "failed"],
  ];
  for (const [answer, reason] of answers) {
    const harness = preview();
    const loading = harness.loader.load("/image?a", "a.png");
    if (answer) harness.requests[0].resolve(answer);
    else harness.requests[0].reject(new TypeError("offline"));
    await loading;
    assert.equal(harness.loader.state, "error");
    assert.equal(harness.loader.reason, reason);
    assert.equal(harness.loader.file, null);
  }
});

test("sharing hands over the file inside the tap", async () => {
  const harness = preview();
  await ready(harness);
  const calls = [];
  const outcome = harness.loader.share({ share: (data) => { calls.push(data); return Promise.resolve(); } });

  // Called before anything was awaited.
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0], { files: [harness.loader.file] });
  assert.equal(await outcome, "shared");
});

test("a cancelled share is not a failure", async () => {
  const harness = preview();
  assert.equal(await harness.loader.share({ share: () => assert.fail("nothing to share") }), "unavailable");
  await ready(harness);

  const refuse = (name) => ({ share: () => Promise.reject(Object.assign(new Error(name), { name })) });
  assert.equal(await harness.loader.share(refuse("AbortError")), "cancelled");
  assert.equal(await harness.loader.share(refuse("NotAllowedError")), "failed");
  assert.equal(await harness.loader.share({ share: () => { throw new TypeError("no"); } }), "failed");
});
