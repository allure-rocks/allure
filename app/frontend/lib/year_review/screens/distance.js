import { easeOutCubic } from "../motion.js";
import { animateCountUp } from "./count_up.js";

// The distance counts up while a traveller walks the trail into the hills.
export default function distance({ screen, driver, locale }) {
  const restorers = [animateCountUp({ screen, driver, name: "total-distance", locale })];
  const road = screen.querySelector("[data-year-review-target='distanceRoad']");
  const head = screen.querySelector("[data-year-review-target='distanceHead']");
  const length = road?.getTotalLength() || 0;

  if (road && length) {
    road.style.strokeDasharray = "1 1";
    restorers.push(() => {
      road.style.removeProperty("stroke-dasharray");
      road.style.removeProperty("stroke-dashoffset");
      head?.setAttribute("opacity", "0");
      head?.removeAttribute("transform");
    });

    const walk = (progress) => {
      const eased = easeOutCubic(progress);
      road.style.strokeDashoffset = String(1 - eased);
      if (!head) return;
      const point = road.getPointAtLength(length * eased);
      // Smaller as it walks away from the reader.
      head.setAttribute("transform", `translate(${point.x} ${point.y}) scale(${1.25 - (eased * 0.8)})`);
      head.setAttribute("opacity", progress > 0 ? "1" : "0");
    };
    driver.add({ duration: 3_200, delay: 200, update: walk });
  }

  return () => restorers.reverse().forEach((restore) => restore());
}
