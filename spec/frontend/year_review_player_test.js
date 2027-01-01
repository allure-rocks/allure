import assert from "node:assert/strict";
import test from "node:test";

import {
  DEFAULT_DURATION,
  MAX_DURATION,
  MIN_DURATION,
  YearReviewPlayer,
  clampIndex,
  gestureIntent,
  keyNavigation,
  normalizeDuration,
  tapDirection,
} from "../../app/frontend/lib/year_review/player.js";
import { AnimationDriver } from "../../app/frontend/lib/year_review/motion.js";
import { countUpText, unitFromFinalText } from "../../app/frontend/lib/year_review/format.js";
import { ScreenStage } from "../../app/frontend/lib/year_review/stage.js";
import {
  TRANSITION_BY_SCREEN, transitionPlan, transitionType,
} from "../../app/frontend/lib/year_review/transitions.js";
import {
  areaPath, curvePath, curvePoints, curveSegments,
} from "../../app/frontend/lib/year_review/curve.js";
import {
  assignPlaces, freeSlots, placeKeyframes, spreadSlots, visiblePlaces, visualWeights,
} from "../../app/frontend/lib/year_review/places.js";

test("screen durations are bounded and invalid values use the default", () => {
  assert.equal(normalizeDuration(undefined), DEFAULT_DURATION);
  assert.equal(normalizeDuration("not a number"), DEFAULT_DURATION);
  assert.equal(normalizeDuration(1), MIN_DURATION);
  assert.equal(normalizeDuration(120_000), MAX_DURATION);
  assert.equal(normalizeDuration("6500"), 6_500);
});

test("screen indexes clamp to the available story", () => {
  assert.equal(clampIndex(-4, 9), 0);
  assert.equal(clampIndex(3.8, 9), 3);
  assert.equal(clampIndex(20, 9), 8);
  assert.equal(clampIndex(Number.NaN, 9), 0);
});

test("keyboard and tap intents keep their explicit boundaries", () => {
  assert.equal(keyNavigation("ArrowRight"), "next");
  assert.equal(keyNavigation("ArrowLeft"), "previous");
  assert.equal(keyNavigation(" "), "toggle");
  assert.equal(keyNavigation("Escape"), "close");
  assert.equal(keyNavigation("Enter"), null);

  assert.equal(tapDirection({ x: 20, y: 20 }, { x: 22, y: 22 }, 320), "previous");
  assert.equal(tapDirection({ x: 300, y: 20 }, { x: 298, y: 22 }, 320), "next");
  assert.equal(tapDirection({ x: 20, y: 20 }, { x: 20, y: 80 }, 320), null);
  assert.equal(tapDirection(null, { x: 20, y: 20 }, 320), null);
});

test("manual navigation never crosses either end of the story", () => {
  const player = new YearReviewPlayer({ count: 3 });
  assert.equal(player.previous(), false);
  assert.equal(player.index, 0);
  assert.equal(player.next(), true);
  assert.equal(player.next(), true);
  assert.equal(player.index, 2);
  assert.equal(player.next(), false);
  assert.equal(player.index, 2);
  assert.equal(player.previous(), true);
  assert.equal(player.index, 1);
});

test("autoplay uses each screen duration and fills earlier segments", () => {
  const player = new YearReviewPlayer({ count: 3, durations: [1_000, 2_000, 3_000] });
  player.start();
  assert.equal(player.playing, true);

  assert.deepEqual(player.tick(999), { advanced: false, ended: false, progress: 0.999 });
  assert.deepEqual(player.tick(1), {
    advanced: true, previousIndex: 0, index: 1, ended: false, progress: 0,
  });
  assert.equal(player.progressFor(0), 1);
  assert.equal(player.progressFor(1), 0);
  assert.equal(player.progressFor(2), 0);

  assert.equal(player.tick(2_000).advanced, true);
  assert.equal(player.index, 2);
  assert.equal(player.tick(2_999).ended, false);
  assert.deepEqual(player.tick(1), { advanced: false, ended: true, progress: 1 });
  assert.equal(player.playing, false);
  assert.equal(player.progressFor(2), 1);
});

test("pause freezes elapsed time and play resumes it", () => {
  const player = new YearReviewPlayer({ count: 2, durations: [1_000, 1_000] });
  player.start();
  player.tick(400);
  player.pause();
  player.tick(5_000);
  assert.equal(player.index, 0);
  assert.equal(player.progress, 0.4);
  assert.equal(player.toggle(), true);
  player.tick(600);
  assert.equal(player.index, 1);
});

test("the final screen can be replayed from the beginning", () => {
  const player = new YearReviewPlayer({ count: 1, durations: [1_000] });
  player.start();
  player.tick(1_000);
  assert.equal(player.ended, true);
  assert.equal(player.toggle(), true);
  assert.equal(player.index, 0);
  assert.equal(player.ended, false);
  assert.equal(player.elapsed, 0);
});

test("reduced motion forbids autoplay but keeps manual navigation", () => {
  const player = new YearReviewPlayer({ count: 3, reducedMotion: true });
  player.start();
  assert.equal(player.playing, false);
  assert.equal(player.toggle(), false);
  assert.equal(player.tick(20_000).advanced, false);
  assert.equal(player.index, 0);
  assert.equal(player.next(), true);
  assert.equal(player.index, 1);

  player.setReducedMotion(false);
  assert.equal(player.playing, false, "leaving reduced motion does not surprise with autoplay");
  player.start();
  player.setReducedMotion(true);
  assert.equal(player.playing, false);
});

test("starting from the opening can advance into the story", () => {
  const player = new YearReviewPlayer({ count: 3 });
  player.start({ advance: true, autoplay: false });
  assert.equal(player.index, 1);
  assert.equal(player.playing, false);
  assert.equal(player.started, true);
});

test("count-up text uses the locale and always ends on the exact server string", () => {
  const finalText = "148,44 km";
  assert.equal(countUpText({ target: 148_440, progress: 1, finalText, locale: "fr" }), finalText);
  assert.equal(countUpText({ target: 148_440, progress: 2, finalText, locale: "fr" }), finalText);
  assert.match(countUpText({ target: 148_440, progress: 0.5, finalText, locale: "fr" }), /km$/);
  assert.equal(countUpText({ target: 148_440, progress: 0, finalText, locale: "fr" }), "0 km");

  assert.equal(unitFromFinalText("1,000 ft"), "ft");
  assert.equal(countUpText({ target: 304.8, progress: 1, finalText: "1,000 ft", locale: "en" }), "1,000 ft");
  assert.equal(countUpText({ target: 304.8, progress: 0, finalText: "1,000 ft", locale: "en" }), "0 ft");
});

test("animation pause freezes the shared clock and resume has no timestamp jump", () => {
  const updates = [];
  const driver = new AnimationDriver({ autoStart: false });
  driver.add({ duration: 1_000, update: (progress) => updates.push(progress) });
  driver.start();
  driver.tick(0);
  driver.tick(400);
  driver.pause();
  driver.tick(900);
  assert.equal(updates.at(-1), 0.4);

  driver.resume();
  driver.tick(1_000);
  assert.equal(updates.at(-1), 0.4);
  driver.tick(1_400);
  assert.equal(updates.at(-1), 0.8);
});

test("cancel stops every later frame and replay starts from the initial state", () => {
  const updates = [];
  let completions = 0;
  const driver = new AnimationDriver({ autoStart: false });
  driver.add({
    duration: 1_000,
    update: (progress) => updates.push(progress),
    complete: () => { completions += 1; },
  });
  driver.start();
  driver.tick(0);
  driver.tick(200);
  driver.cancel();
  const count = updates.length;
  driver.tick(1_000);
  assert.equal(updates.length, count);
  assert.equal(driver.cancelled, true);

  driver.restart();
  assert.equal(driver.cancelled, false);
  driver.tick(0);
  driver.tick(500);
  assert.equal(updates.at(-1), 0.5);
  driver.tick(1_000);
  assert.equal(updates.at(-1), 1);
  assert.equal(completions, 1);
  assert.equal(driver.done, true);
});

test("reduced motion and a live finish render the final state immediately", () => {
  const updates = [];
  let completions = 0;
  const reduced = new AnimationDriver({ reducedMotion: true, autoStart: false });
  reduced.add({
    duration: 1_000,
    update: (progress) => updates.push(progress),
    complete: () => { completions += 1; },
  });
  assert.deepEqual(updates, [1]);
  assert.equal(completions, 1);
  reduced.start();
  assert.equal(reduced.done, true);
  assert.equal(reduced.playing, false);

  const live = new AnimationDriver({ autoStart: false });
  live.add({ duration: 500, delay: 500, update: (progress) => updates.push(progress) });
  live.start();
  live.tick(0);
  live.tick(250);
  assert.equal(updates.at(-1), 0);
  live.finish();
  assert.equal(updates.at(-1), 1);
  assert.equal(live.done, true);
});

test("a swipe follows the finger and only a clearly sideways touch counts", () => {
  const from = { x: 200, y: 400 };
  assert.equal(gestureIntent(from, { x: 90, y: 410 }, 390), "next");
  assert.equal(gestureIntent(from, { x: 300, y: 390 }, 390), "previous");
  assert.equal(gestureIntent(from, { x: 215, y: 600 }, 390), null, "vertical scroll");
  assert.equal(gestureIntent(from, { x: 260, y: 460 }, 390), null, "diagonal drag");
  assert.equal(gestureIntent(from, { x: 230, y: 400 }, 390), null, "too short");
  assert.equal(gestureIntent(from, { x: 90, y: 400 }, 390, { swipe: false }), null, "a mouse drag");
  assert.equal(gestureIntent(from, from, 390), "next", "a tap still navigates");
  assert.equal(gestureIntent({ x: 20, y: 20 }, { x: 21, y: 21 }, 390, { swipe: false }), "previous");
});

// A stage with a hand-driven animation, to decide when each change ends.
function fakeStage() {
  const log = [];
  const handles = [];
  const stage = new ScreenStage({
    begin: ({ from, to }) => log.push(`begin ${from}>${to}`),
    play: ({ from, to, direction }) => {
      let resolve;
      const handle = {
        finished: new Promise((done) => { resolve = done; }),
        end: () => resolve(),
        finish: () => { log.push(`finish ${from}>${to}`); resolve(); },
        cancel: () => { log.push(`cancel ${from}>${to}`); resolve(); },
      };
      handles.push(handle);
      log.push(`play ${from}>${to} ${direction}`);
      return handle;
    },
    settle: ({ from, to }) => log.push(`settle ${from}>${to}`),
  });
  return { stage, log, handles };
}

const settled = () => new Promise((resolve) => { setImmediate(resolve); });

test("a screen change stays busy until its animation ends and knows its direction", async () => {
  const { stage, log, handles } = fakeStage();
  stage.go(0, 1);
  assert.equal(stage.busy, true);
  handles[0].end();
  await settled();
  assert.equal(stage.busy, false);
  stage.go(1, 0);
  handles[1].end();
  await settled();
  assert.deepEqual(log, [
    "begin 0>1", "play 0>1 forward", "settle 0>1",
    "begin 1>0", "play 1>0 back", "settle 1>0",
  ]);
  assert.equal(stage.go(2, 2), null);
});

test("an interrupted change is completed before the next one, never queued", async () => {
  const { stage, log, handles } = fakeStage();
  stage.go(0, 1);
  stage.go(1, 2);
  stage.go(2, 3);
  assert.deepEqual(log, [
    "begin 0>1", "play 0>1 forward", "finish 0>1", "settle 0>1",
    "begin 1>2", "play 1>2 forward", "finish 1>2", "settle 1>2",
    "begin 2>3", "play 2>3 forward",
  ]);
  // The late end of an interrupted animation settles nothing.
  handles[0].end();
  handles[1].end();
  await settled();
  assert.equal(stage.busy, true);
  assert.equal(log.filter((entry) => entry.startsWith("settle")).length, 2);
  handles[2].end();
  await settled();
  assert.equal(log.at(-1), "settle 2>3");
});

test("first render and reduced motion change at once; teardown settles nothing", async () => {
  const { stage, log } = fakeStage();
  stage.go(null, 0);
  stage.go(0, 1, { instant: true });
  assert.equal(stage.busy, false);
  assert.deepEqual(log, ["begin null>0", "settle null>0", "begin 0>1", "settle 0>1"]);
  stage.go(1, 2);
  stage.abort();
  await settled();
  assert.equal(stage.busy, false);
  assert.equal(log.at(-1), "cancel 1>2");
});

test("every screen change moves only transform and opacity, within 450 to 700 ms", () => {
  const allowed = new Set(["offset", "easing", "transform", "opacity"]);
  Object.values(TRANSITION_BY_SCREEN).forEach((type) => {
    ["forward", "back"].forEach((direction) => {
      const plan = transitionPlan(type, direction);
      assert.ok(plan.duration >= 450 && plan.duration <= 700, `${type} ${plan.duration}`);
      const tracks = [plan.incoming, plan.outgoing, ...Object.values(plan.wipe)];
      tracks.forEach((frames) => {
        assert.ok(frames.length >= 2);
        frames.forEach((frame) => Object.keys(frame).forEach((key) => assert.ok(allowed.has(key), `${type}: ${key}`)));
        const offsets = frames.map((frame) => frame.offset).filter((offset) => offset !== undefined);
        assert.deepEqual(offsets, [...offsets].sort((a, b) => a - b), `${type} offsets`);
      });
      tracks.forEach((frames) => {
        const shapes = frames.filter((frame) => frame.transform)
          .map((frame) => frame.transform.replace(/\([^)]*\)/g, ""));
        assert.equal(new Set(shapes).size, 1, `${type} ${direction}: ${shapes}`);
      });
      // The destination always ends at rest and fully shown.
      assert.equal(plan.incoming.at(-1).opacity, 1, `${type} ${direction}`);
    });
  });
});

test("going back retraces the change that led forward, mirrored", () => {
  assert.equal(transitionType({ from: "opening", to: "distance", direction: "forward" }), "push");
  assert.equal(transitionType({ from: "distance", to: "opening", direction: "back" }), "push");
  assert.equal(transitionType({ from: "recap", to: "opening", direction: "back" }), "bloom");

  const forward = transitionPlan("push", "forward");
  const back = transitionPlan("push", "back");
  assert.match(forward.incoming[0].transform, /translate3d\(100%/);
  assert.match(back.outgoing.at(-1).transform, /translate3d\(100%/);
  assert.equal(back.outgoingOver, true);
  assert.equal(forward.outgoingOver, false);
});

// Sample every Bézier segment of a curve.
function samples(points) {
  return curveSegments(points).flatMap(([p0, p1, p2, p3]) => Array.from({ length: 21 }, (_, step) => {
    const t = step / 20;
    const at = (axis) => ((1 - t) ** 3 * p0[axis]) + (3 * (1 - t) ** 2 * t * p1[axis])
      + (3 * (1 - t) * t ** 2 * p2[axis]) + (t ** 3 * p3[axis]);
    return { x: at("x"), y: at("y") };
  }));
}

test("the month curve never dips under zero or climbs past its peak", () => {
  const values = [0, 0, 12_000, 100, 0, 0, 30_000, 29_900, 0, 5_000, 0, 0];
  const points = curvePoints(values, { width: 1_200, height: 300, top: 50, bottom: 10 });
  assert.equal(points.length, 12);
  assert.equal(points[0].x, 50);
  assert.equal(points[6].y, 50, "the peak reaches the top margin");
  samples(points).forEach(({ y }) => {
    assert.ok(y <= 290 + 1e-6, `under zero at ${y}`);
    assert.ok(y >= 50 - 1e-6, `overshoot at ${y}`);
  });
  // Between two months the line stays between their two values.
  curveSegments(points).forEach(([start, first, second, end]) => {
    const [low, high] = [Math.min(start.y, end.y) - 1e-6, Math.max(start.y, end.y) + 1e-6];
    assert.ok(first.y >= low && first.y <= high && second.y >= low && second.y <= high);
  });
  assert.match(curvePath(points), /^M 50 290 C /);
  assert.match(areaPath(points, 290), / L 1150 290 L 50 290 Z$/);
});

test("months still to come are not drawn, and a single month still draws a line", () => {
  const values = [4, 7, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  const live = curvePoints(values, { width: 1_200, height: 200, count: 3 });
  assert.deepEqual(live.map((point) => point.x), [50, 150, 250]);

  const january = curvePoints(values, { width: 1_200, height: 200, count: 1 });
  assert.deepEqual(january, [{ x: 0, y: 200 }, { x: 50, y: 0 }]);
  assert.match(curvePath(january), /^M 0 200 C .* 50 0$/);

  const flat = curvePoints([0, 0], { width: 100, height: 40 });
  assert.deepEqual(flat.map((point) => point.y), [40, 40]);
  assert.equal(curvePath([]), "");
});

const overlap = (a, b) => a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;

test("place names take disjoint slots clear of the content and inside the screen", () => {
  const content = { left: 40, top: 200, right: 350, bottom: 600 };
  const free = freeSlots({
    width: 390, height: 844, exclusions: [content], top: 74, bottom: 74, rowHeight: 40,
    minWidth: 86, maxWidth: 190,
  });
  const slots = spreadSlots(free, visiblePlaces(390));
  assert.equal(slots.length, 5);
  slots.forEach((slot, index) => {
    assert.ok(slot.x >= 0 && slot.x + slot.width <= 390 && slot.y >= 74 && slot.y + slot.height <= 770);
    assert.ok(slot.y + slot.height <= content.top || slot.y >= content.bottom, "crosses the content");
    slots.slice(index + 1).forEach((other) => assert.equal(overlap(slot, other), false));
  });
  assert.ok(slots.some((slot) => slot.y < content.top) && slots.some((slot) => slot.y > content.bottom));
  assert.equal(visiblePlaces(1_440), 10);

  const words = Array.from({ length: 12 }, (_, index) => ({ name: `Place ${index}`, width: 90, height: 24 }));
  words.splice(2, 0, { name: "A name far too long for any slot on a phone", width: 600, height: 24 });
  const placed = assignPlaces(words, slots);
  assert.equal(placed.some((place) => place.index === 2), false, "the long name is skipped");
  assert.equal(placed.length, 12);
  assert.deepEqual(placed, assignPlaces(words, slots), "placement is deterministic");
  placed.forEach((place) => {
    const slot = slots[place.slot];
    const width = words[place.index].width * place.scale;
    assert.ok(place.x - 10 >= slot.x - 1e-6 && place.x + width + 10 <= slot.x + slot.width + 1e-6);
  });
  // Words sharing a slot take turns.
  const turns = placed.map((place) => `${place.slot}:${place.turn}`);
  assert.equal(new Set(turns).size, turns.length);
});

test("a place shows only during its turn", () => {
  const frames = placeKeyframes({ x: 100, y: 50, drift: 10, turn: 1, turns: 3, opacity: 0.6 });
  const offsets = frames.map((frame) => frame.offset);
  assert.deepEqual(offsets, [...offsets].sort((a, b) => a - b));
  assert.equal(offsets[0], 0);
  assert.equal(offsets.at(-1), 1);
  const shown = frames.filter((frame) => frame.opacity > 0).map((frame) => frame.offset);
  assert.ok(shown.every((offset) => offset > 1 / 3 && offset < 2 / 3));
  frames.forEach((frame) => assert.match(frame.transform, /^translate3d\(/));
});

test("bunched place weights are stretched so that sizes still differ", () => {
  const stretched = visualWeights([1, 0.8, 0.7, 0.6]);
  assert.equal(stretched[0], 1);
  assert.equal(stretched.at(-1), 0);
  assert.deepEqual(stretched, [...stretched].sort((a, b) => b - a));
  assert.deepEqual(visualWeights([0.7, 0.7, 0.7]), [1, 0.5, 0]);
  assert.deepEqual(visualWeights([0.7]), [1]);
});
