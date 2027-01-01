import { easeOutBack, easeOutCubic } from "../motion.js";

// The year is dealt back as one card, fact by fact.
export default function recap({ screen, driver }) {
  const restorers = [];
  const tween = (element, options, apply) => {
    if (!element) return;
    const restore = () => {
      element.style.removeProperty("transform");
      element.style.removeProperty("opacity");
    };
    restorers.push(restore);
    driver.add({ ...options, update: (progress) => apply(element, progress), complete: restore });
  };
  const rise = (distance) => (element, progress) => {
    element.style.opacity = String(progress);
    element.style.transform = `translate3d(0, ${(1 - easeOutCubic(progress)) * distance}px, 0)`;
  };

  tween(screen.querySelector(".year-review__recap-card"), { duration: 750 }, (card, progress) => {
    const eased = easeOutBack(progress);
    card.style.opacity = String(Math.min(1, progress * 2));
    card.style.transform = `translate3d(0, ${(1 - eased) * 60}px, 0) rotate(${(1 - eased) * -3}deg)`;
  });
  screen.querySelectorAll(".year-review__recap-facts > div").forEach((fact, index) => {
    tween(fact, { duration: 500, delay: 350 + (index * 90) }, rise(16));
  });
  [".year-review__equipment", ".year-review__previous", ".year-review__live-note", ".year-review__recap-actions"]
    .forEach((selector, index) => {
      tween(screen.querySelector(selector), { duration: 550, delay: 900 + (index * 110) }, rise(14));
    });

  return () => restorers.reverse().forEach((restore) => restore());
}
