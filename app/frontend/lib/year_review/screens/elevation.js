import { easeOutBack } from "../motion.js";
import { animateCountUp } from "./count_up.js";

// The ascent counts up while the ranges rise, then the flag is planted.
export default function elevation({ screen, driver, locale }) {
  const restorers = [animateCountUp({ screen, driver, name: "total-ascent", locale })];
  const marker = screen.querySelector("[data-year-review-target='summitFlag']");

  if (marker) {
    const restore = () => {
      marker.style.removeProperty("transform");
      marker.style.removeProperty("opacity");
    };
    restorers.push(restore);
    driver.add({
      duration: 700,
      delay: 1_250,
      update: (progress) => {
        marker.style.opacity = String(Math.min(1, progress * 3));
        marker.style.transform = `translateY(${(1 - easeOutBack(progress)) * -46}px)`;
      },
      complete: restore,
    });
  }

  return () => restorers.reverse().forEach((restore) => restore());
}
