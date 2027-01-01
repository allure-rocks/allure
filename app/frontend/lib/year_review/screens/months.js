import { areaPath, curvePath, curvePoints } from "../curve.js";
import { clamp01 } from "../motion.js";

const easeInOut = (value) => {
  const t = clamp01(value);
  return t < 0.5 ? 4 * (t ** 3) : 1 - (((-2 * t) + 2) ** 3) / 2;
};

// The year's rhythm as one line: it draws itself behind a glowing head while
// the colour rises beneath, then the peak starts to pulse.
export default function months({ screen, driver }) {
  const box = screen.querySelector("[data-year-review-target='curve']");
  const svg = box?.querySelector("svg");
  const line = screen.querySelector("[data-year-review-target='curveLine']");
  const area = screen.querySelector("[data-year-review-target='curveArea']");
  const head = screen.querySelector("[data-year-review-target='curveHead']");
  const reveal = screen.querySelector("[data-year-review-target='curveReveal']");
  const peak = screen.querySelector("[data-year-review-target='curvePeak']");
  const items = [...screen.querySelectorAll("[data-year-review-target='month']")];
  const width = box?.clientWidth || 0;
  const height = box?.clientHeight || 0;
  if (!svg || !line || !area || !width || !height) return () => {};

  const values = items.map((item) => Number(item.dataset.value));
  const count = items.filter((item) => item.dataset.future !== "true").length;
  const geometry = { width, height, top: 58, bottom: 4, count, slots: items.length };
  const points = curvePoints(values, geometry);
  const baseline = height - geometry.bottom;
  svg.setAttribute("viewBox", `0 0 ${width} ${height}`);
  line.setAttribute("d", curvePath(points));
  area.setAttribute("d", areaPath(points, baseline));

  const length = line.getTotalLength();
  const highest = points.reduce((best, point) => (point.y < best.y ? point : best), points[0]);
  let peakAt = 1;
  if (peak && highest) {
    peak.style.left = `${(highest.x / width) * 100}%`;
    peak.style.top = `${(highest.y / height) * 100}%`;
    peak.dataset.side = highest.x < width * 0.22 ? "start" : highest.x > width * 0.78 ? "end" : "middle";
    peakAt = points.length > 1 ? (highest.x - points[0].x) / (points.at(-1).x - points[0].x) : 1;
  }

  line.style.strokeDasharray = "1 1";
  driver.add({
    duration: 2_200,
    delay: 150,
    update: (progress) => {
      const eased = easeInOut(progress);
      line.style.strokeDashoffset = String(1 - eased);
      const point = line.getPointAtLength(length * eased);
      head?.setAttribute("transform", `translate(${point.x} ${point.y})`);
      head?.setAttribute("opacity", progress > 0 ? "1" : "0");
      area.style.opacity = String(clamp01(progress * 1.3));
      reveal?.setAttribute("width", String(point.x));
      const risen = easeInOut(progress * 1.25);
      area.setAttribute("transform", `translate(0 ${baseline * (1 - (0.35 + (0.65 * risen)))}) scale(1 ${0.35 + (0.65 * risen)})`);
      if (peak) peak.classList.toggle("is-reached", progress > 0 && point.x >= highest.x - 1 && eased >= peakAt - 0.02);
    },
    complete: () => {
      line.style.removeProperty("stroke-dasharray");
      line.style.removeProperty("stroke-dashoffset");
      area.style.removeProperty("opacity");
      reveal?.setAttribute("width", "100%");
      area.removeAttribute("transform");
      head?.setAttribute("opacity", "0");
      peak?.classList.add("is-reached");
    },
  });

  return () => {
    line.removeAttribute("d");
    area.removeAttribute("d");
    area.removeAttribute("transform");
    svg.removeAttribute("viewBox");
    [line, area].forEach((element) => element.removeAttribute("style"));
    reveal?.setAttribute("width", "100%");
    head?.setAttribute("opacity", "0");
    head?.removeAttribute("transform");
    peak?.removeAttribute("style");
    peak?.removeAttribute("data-side");
    peak?.classList.remove("is-reached");
  };
}
