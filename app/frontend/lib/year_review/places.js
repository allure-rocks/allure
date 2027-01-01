// Where the year's place names may drift on the opening screen. Words are given
// disjoint slots in the space the content leaves free, so two can never overlap
// and none can cross the year, the figures or the button. Everything is derived
// from the names and the measured boxes: replaying draws the same picture.

export function hash(text) {
  let value = 2166136261;
  for (let index = 0; index < text.length; index += 1) {
    value ^= text.charCodeAt(index);
    value = Math.imul(value, 16777619);
  }
  return (value >>> 0) / 4294967296;
}

// How many names are on screen at once.
export function visiblePlaces(width) {
  if (width < 600) return 5;
  return width < 900 ? 7 : 10;
}

// Weights bunch together on a small year: stretch what there is over the whole
// visual range, leaning on the rank so that equal places still differ in size.
export function visualWeights(weights) {
  const low = Math.min(...weights);
  const spread = Math.max(...weights) - low;
  return weights.map((weight, index) => {
    const rank = weights.length > 1 ? 1 - (index / (weights.length - 1)) : 1;
    if (spread < 0.02) return rank;
    return (((weight - low) / spread) * 0.65) + (rank * 0.35);
  });
}

export function placeFontSize(weight, width) {
  const amount = Math.min(1, Math.max(0, weight));
  return width < 600 ? 13 + (amount * 11) : 16 + (amount * 22);
}

// Rows of free space left by the excluded boxes, cut into word-sized columns.
export function freeSlots({
  width, height, exclusions = [], top = 0, bottom = 0, margin = 10, clearance = 8,
  rowHeight = 40, minWidth = 90, maxWidth = 240,
}) {
  const slots = [];
  for (let y = top; y + rowHeight <= height - bottom; y += rowHeight) {
    let free = [[margin, width - margin]];
    exclusions.forEach((box) => {
      if (box.top - clearance >= y + rowHeight || box.bottom + clearance <= y) return;
      const left = box.left - clearance;
      const right = box.right + clearance;
      free = free.flatMap(([start, end]) => [[start, Math.min(end, left)], [Math.max(start, right), end]]
        .filter(([from, to]) => to > from));
    });

    free.forEach(([start, end]) => {
      const span = end - start;
      if (span < minWidth) return;
      const count = Math.max(1, Math.ceil(span / maxWidth));
      const columns = span / count >= minWidth ? count : 1;
      for (let column = 0; column < columns; column += 1) {
        slots.push({ x: start + ((span / columns) * column), y, width: span / columns, height: rowHeight });
      }
    });
  }
  return slots;
}

// The `count` slots lying farthest from one another, so the names surround the
// content instead of stacking on one side.
export function spreadSlots(slots, count) {
  if (slots.length <= count) return [...slots];
  const centre = (slot) => ({ x: slot.x + (slot.width / 2), y: slot.y + (slot.height / 2) });
  // Rows are close together: weigh the vertical distance more.
  const distance = (a, b) => Math.hypot(centre(a).x - centre(b).x, (centre(a).y - centre(b).y) * 1.8);
  const remaining = [...slots];
  const chosen = remaining.splice(Math.floor(remaining.length * 0.12), 1);

  while (chosen.length < count && remaining.length) {
    let best = 0;
    let bestScore = -1;
    remaining.forEach((slot, index) => {
      const score = Math.min(...chosen.map((other) => distance(slot, other)));
      if (score > bestScore) {
        best = index;
        bestScore = score;
      }
    });
    chosen.push(...remaining.splice(best, 1));
  }
  return chosen;
}

// Deal the words, most important first, over the slots. A word too long for
// every slot, even shrunk, is left out.
export function assignPlaces(words, slots, { drift = 10, minScale = 0.75 } = {}) {
  const loads = slots.map(() => 0);
  const placed = [];

  words.forEach((word, index) => {
    let target = -1;
    let scale = 0;
    slots.forEach((slot, slotIndex) => {
      const fit = Math.min(1, (slot.width - (drift * 2)) / word.width);
      if (fit < minScale || word.height * fit > slot.height) return;
      if (target === -1 || loads[slotIndex] < loads[target]) {
        target = slotIndex;
        scale = fit;
      }
    });
    if (target === -1) return;

    const slot = slots[target];
    const room = slot.width - (drift * 2) - (word.width * scale);
    const seed = hash(word.name);
    placed.push({
      index,
      slot: target,
      turn: loads[target],
      scale,
      x: slot.x + drift + (room * seed),
      y: slot.y + ((slot.height - (word.height * scale)) * ((seed * 7.3) % 1)),
      drift: (hash(`${word.name}·`) < 0.5 ? -1 : 1) * drift,
    });
    loads[target] += 1;
  });

  return placed.map((place) => ({ ...place, turns: loads[place.slot] }));
}

// One word's loop: it has its slot for one turn out of `turns`, fading in,
// drifting and fading out, and is invisible the rest of the time.
export function placeKeyframes({ x, y, drift, turn, turns, opacity }) {
  const at = (progress) => `translate3d(${(x + (drift * ((progress * 2) - 1))).toFixed(1)}px, ${(y + (4 * (1 - (progress * 2)))).toFixed(1)}px, 0)`;
  const window = (progress) => (turn + progress) / turns;
  const frames = [
    { offset: window(0), opacity: 0, transform: at(0) },
    { offset: window(0.24), opacity, transform: at(0.24) },
    { offset: window(0.76), opacity, transform: at(0.76) },
    { offset: Math.min(1, window(1)), opacity: 0, transform: at(1) },
  ];
  if (turn > 0) frames.unshift({ offset: 0, opacity: 0, transform: at(0) });
  if (turn < turns - 1) frames.push({ offset: 1, opacity: 0, transform: at(1) });
  return frames;
}
