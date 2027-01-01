const fitStates = new WeakMap();

// The accessible original keeps its final server text. Only this aria-hidden
// clone changes during count-ups or digit animations.
export function makeVisualCopy(element, extraClass = "") {
  if (!element) return () => {};
  const clone = element.cloneNode(true);
  clone.removeAttribute("data-year-review-target");
  clone.removeAttribute("data-figure");
  clone.removeAttribute("data-value");
  clone.removeAttribute("data-format");
  clone.setAttribute("aria-hidden", "true");
  clone.setAttribute("data-visual-copy", "");
  clone.classList.add("year-review__visual-copy");
  if (extraClass) clone.classList.add(extraClass);
  element.classList.add("year-review__animation-source");
  element.after(clone);

  let restored = false;
  return () => {
    if (restored) return;
    restored = true;
    clone.remove();
    element.classList.remove("year-review__animation-source");
  };
}

// Fit heroic figures to their actual container rather than assuming a character
// count. This keeps long localized units and large numbers on one line. It runs
// for every screen at connect and on resize, never during a screen change.
// Inline styles are runtime-only and every one is removed on Turbo cache.
export function fitScreen(screen) {
  screen.querySelectorAll(".year-review__figure--hero:not([data-visual-copy])").forEach((element) => {
    const parent = element.parentElement;
    const available = parent?.clientWidth || 0;
    if (!available) return;

    if (!fitStates.has(element)) {
      fitStates.set(element, {
        fontSize: element.style.fontSize,
        whiteSpace: element.style.whiteSpace,
        overflowWrap: element.style.overflowWrap,
      });
    }
    element.setAttribute("data-year-review-fit", "");
    element.style.whiteSpace = "nowrap";
    element.style.overflowWrap = "normal";

    const textWidth = () => {
      const range = document.createRange();
      range.selectNodeContents(element);
      return range.getBoundingClientRect().width;
    };
    const opening = screen.dataset.screen === "opening";
    // The screen's own height: in the companion it is well under the window's.
    const height = Math.min(window.innerHeight, screen.clientHeight || window.innerHeight);
    const maximum = Math.max(32, Math.min(available * 0.72, height * (opening ? 0.27 : 0.24), opening ? 300 : 240));
    const minimum = 18;
    let low = minimum;
    let high = maximum;
    for (let iteration = 0; iteration < 9; iteration += 1) {
      const size = (low + high) / 2;
      element.style.fontSize = `${size}px`;
      if (textWidth() <= available * 0.96) low = size;
      else high = size;
    }
    element.style.fontSize = `${low}px`;
    if (textWidth() > available) {
      element.style.whiteSpace = "normal";
      element.style.overflowWrap = "anywhere";
    }
  });
}

export function restoreFitScreen(screen) {
  screen.querySelectorAll("[data-year-review-fit]").forEach((element) => {
    const state = fitStates.get(element);
    if (state) {
      element.style.fontSize = state.fontSize;
      element.style.whiteSpace = state.whiteSpace;
      element.style.overflowWrap = state.overflowWrap;
      fitStates.delete(element);
    } else {
      element.style.removeProperty("font-size");
      element.style.removeProperty("white-space");
      element.style.removeProperty("overflow-wrap");
    }
    element.removeAttribute("data-year-review-fit");
  });
}
