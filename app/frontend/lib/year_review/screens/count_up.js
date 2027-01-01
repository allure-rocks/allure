import { countUpText } from "../format.js";
import { makeVisualCopy } from "../dom.js";

export function animateCountUp({ screen, driver, name, locale, duration = 1_200 }) {
  const original = screen.querySelector(`[data-figure="${name}"]`);
  if (!original) return () => {};
  const finalText = original.textContent;
  const target = Number(original.dataset.value);
  const restore = makeVisualCopy(original, "year-review__count-up");
  const clone = original.nextElementSibling;

  driver.add({
    duration,
    update: (progress) => {
      clone.textContent = countUpText({ target, progress, finalText, locale });
    },
    complete: restore,
  });
  return restore;
}
