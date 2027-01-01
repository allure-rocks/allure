import { clamp01, easeOutCubic } from "../motion.js";

// The outing redraws itself, one recording segment after the other.
export default function outing({ screen, driver }) {
  const paths = [...screen.querySelectorAll("[data-year-review-target='trackPath']")];
  const marks = ["trackHalo", "trackHead"]
    .map((name) => screen.querySelector(`[data-year-review-target='${name}']`))
    .filter(Boolean);
  const finish = screen.querySelector("[data-year-review-target='trackFinish']");

  const segments = paths.map((path) => ({ path, length: path.getTotalLength() }))
    .filter((segment) => segment.length > 0);
  const total = segments.reduce((sum, segment) => sum + segment.length, 0);
  if (!total) return () => {};

  const restore = () => {
    segments.forEach(({ path }) => {
      path.style.removeProperty("stroke-dasharray");
      path.style.removeProperty("stroke-dashoffset");
      path.style.removeProperty("opacity");
    });
    marks.forEach((mark) => mark.setAttribute("d", ""));
    finish?.style.removeProperty("opacity");
  };
  segments.forEach(({ path }) => { path.style.strokeDasharray = "1 1"; });
  if (finish) finish.style.opacity = "0";

  driver.add({
    duration: 2_800,
    delay: 250,
    update: (progress) => {
      const eased = progress < 1 ? easeOutCubic(progress * 0.5) / easeOutCubic(0.5) : 1;
      let travelled = 0;
      let position = null;
      segments.forEach(({ path, length }) => {
        const start = travelled / total;
        const end = (travelled + length) / total;
        const local = clamp01((eased - start) / (end - start));
        path.style.strokeDashoffset = String(1 - local);
        // A zero-length dash still paints its round cap: hide what is not begun.
        path.style.opacity = local > 0 ? "" : "0";
        if (local > 0 && local < 1) position = path.getPointAtLength(length * local);
        travelled += length;
      });
      const dot = position ? `M ${position.x} ${position.y} h 0.01` : "";
      marks.forEach((mark) => mark.setAttribute("d", dot));
    },
    complete: restore,
  });

  return restore;
}
