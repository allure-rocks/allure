import { clamp01, easeOutBack } from "../motion.js";
import { makeVisualCopy } from "../dom.js";
import {
  assignPlaces, freeSlots, placeFontSize, placeKeyframes, spreadSlots, visiblePlaces, visualWeights,
} from "../places.js";

const TURN = 4_600;

// The year's digits drop in one by one; then the places it happened in drift
// by, a handful at a time, in the space around the title.
export default function opening({ screen, driver }) {
  const restorers = [];
  const figure = screen.querySelector("[data-figure='opening-year']");

  if (figure) {
    const restore = makeVisualCopy(figure, "year-review__opening-burst");
    restorers.push(restore);
    const clone = figure.nextElementSibling;
    clone.textContent = "";
    const digits = [...figure.textContent].map((character) => {
      const span = document.createElement("span");
      span.className = "year-review__opening-digit";
      span.textContent = character;
      clone.appendChild(span);
      return span;
    });
    digits.forEach((span, index) => {
      driver.add({
        duration: 700,
        delay: index * 90,
        update: (progress) => {
          const eased = easeOutBack(progress);
          span.style.opacity = String(clamp01(progress * 1.5));
          span.style.transform = `translateY(${(1 - eased) * 0.6}em) rotate(${(1 - eased) * (index % 2 ? 8 : -8)}deg)`;
        },
      });
    });
    driver.add({ duration: 1, delay: (digits.length * 90) + 700, complete: restore });
  }

  const places = placeNames(screen);

  return {
    cleanup: () => {
      places.cleanup();
      restorers.reverse().forEach((restore) => restore());
    },
    play: places.play,
    pause: places.pause,
    resume: places.resume,
    rest: places.rest,
  };
}

// The boxes the names must keep clear of, relative to the screen: the drawn
// text of each line of content rather than its full-width block.
function contentBoxes(screen) {
  const origin = screen.getBoundingClientRect();
  return [...screen.querySelectorAll(".year-review__opening > *")].map((element) => {
    let box = element.getBoundingClientRect();
    if (!element.matches("a, .year-review__lockup")) {
      const range = document.createRange();
      // The year sits in a full-width block, beside its animated copy while it
      // drops in: measure its own digits.
      const year = element.matches(".year-review__opening-year") ? element.querySelector("[data-figure]") : null;
      range.selectNodeContents(year || element);
      box = range.getBoundingClientRect();
    }
    return {
      left: box.left - origin.left,
      right: box.right - origin.left,
      top: box.top - origin.top + screen.scrollTop,
      bottom: box.bottom - origin.top + screen.scrollTop,
    };
  }).filter((box) => box.right > box.left);
}

function placeNames(screen) {
  const noop = () => {};
  const list = screen.querySelector("[data-year-review-target='places']");
  const items = list ? [...list.children] : [];
  const width = screen.clientWidth;
  const height = screen.clientHeight;
  if (!items.length || !width || !height) return { cleanup: noop, play: noop, pause: noop, resume: noop, rest: noop };

  // A phone on its side is as short of room as one held upright.
  const room = Math.min(width, height * 1.5);
  const weights = visualWeights(items.map((item) => Number(item.dataset.weight) || 0));
  const words = items.map((item, index) => {
    const weight = weights[index];
    item.style.fontSize = `${placeFontSize(weight, room)}px`;
    item.dataset.tone = weight > 0.66 ? "near" : weight > 0.33 ? "middle" : "far";
    return { name: item.textContent, weight, width: item.offsetWidth, height: item.offsetHeight };
  });
  const largest = placeFontSize(1, room);
  const count = visiblePlaces(room);
  // The story's own padding carries the device's insets: no name goes there.
  const frame = getComputedStyle(screen.closest(".year-review"));
  const inset = (side) => parseFloat(frame[`padding${side}`]) || 0;
  const slots = spreadSlots(freeSlots({
    width,
    height,
    exclusions: contentBoxes(screen),
    margin: Math.max(10, inset("Left") + 8, inset("Right") + 8),
    top: 74 + inset("Top"),
    // Above the controls and whatever covers the end of the page, which the
    // margin under the screen's words already clears.
    bottom: Math.max(74, parseFloat(getComputedStyle(screen.querySelector(".year-review__opening")).marginBottom) - 6),
    rowHeight: largest * 1.7,
    minWidth: room < 600 ? 86 : 150,
    maxWidth: room < 600 ? 190 : 340,
  }), count);
  const placed = assignPlaces(words, slots);

  placed.forEach(({ index, scale }) => {
    if (scale < 1) items[index].style.fontSize = `${placeFontSize(words[index].weight, room) * scale}px`;
  });
  const opacity = (index) => 0.36 + (words[index].weight * 0.52);
  let animations = [];
  const stop = () => {
    animations.forEach((animation) => animation.cancel());
    animations = [];
  };

  return {
    play() {
      stop();
      animations = placed.map((place) => items[place.index].animate(
        placeKeyframes({ ...place, opacity: opacity(place.index) }),
        {
          duration: place.turns * TURN,
          delay: (place.slot % count) * 420,
          iterations: Number.POSITIVE_INFINITY,
          fill: "backwards",
        },
      ));
    },
    pause: () => animations.forEach((animation) => animation.pause()),
    resume: () => animations.forEach((animation) => animation.play()),
    // Still: one name per slot, faint.
    rest() {
      stop();
      placed.filter((place) => place.turn === 0).forEach((place) => {
        const item = items[place.index];
        item.style.transform = `translate3d(${place.x.toFixed(1)}px, ${place.y.toFixed(1)}px, 0)`;
        item.style.opacity = String(opacity(place.index) * 0.7);
      });
    },
    cleanup() {
      stop();
      items.forEach((item) => {
        item.removeAttribute("style");
        item.removeAttribute("data-tone");
      });
    },
  };
}
