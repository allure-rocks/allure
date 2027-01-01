// The month curve's geometry: points on equal slots, joined by a monotone cubic
// (Fritsch–Carlson), so the line never dips under zero or climbs past a value it
// does not have. Pure numbers in, SVG path strings out.

const round = (value) => Math.round(value * 100) / 100;

// `values` holds every month; only the first `count` are drawn (a live year
// stops at the current month), each in the middle of its own of `slots` columns.
export function curvePoints(values, { width, height, top = 0, bottom = 0, count = values.length, slots = values.length }) {
  const drawn = values.slice(0, Math.max(0, count)).map((value) => Math.max(0, Number(value) || 0));
  const maximum = Math.max(0, ...drawn);
  const baseline = height - bottom;
  const span = Math.max(0, baseline - top);
  const points = drawn.map((value, index) => ({
    x: round(((index + 0.5) * width) / slots),
    y: round(baseline - (maximum > 0 ? (value / maximum) * span : 0)),
  }));

  // January alone still draws a line: it rises from the start of its column.
  if (points.length === 1) points.unshift({ x: round(points[0].x - (width / slots / 2)), y: round(baseline) });
  return points;
}

export function tangents(points) {
  const count = points.length;
  if (count < 2) return points.map(() => 0);

  const slopes = points.slice(1).map((point, index) => (point.y - points[index].y) / (point.x - points[index].x));
  const result = points.map((_point, index) => {
    if (index === 0) return slopes[0];
    if (index === count - 1) return slopes[count - 2];
    return slopes[index - 1] * slopes[index] <= 0 ? 0 : (slopes[index - 1] + slopes[index]) / 2;
  });

  slopes.forEach((slope, index) => {
    if (slope === 0) {
      result[index] = 0;
      result[index + 1] = 0;
      return;
    }
    const before = result[index] / slope;
    const after = result[index + 1] / slope;
    const length = Math.hypot(before, after);
    if (length <= 3) return;
    result[index] = (3 / length) * before * slope;
    result[index + 1] = (3 / length) * after * slope;
  });

  return result;
}

// Cubic Bézier segments as [start, control, control, end].
export function curveSegments(points) {
  const slopes = tangents(points);
  return points.slice(1).map((end, index) => {
    const start = points[index];
    const third = (end.x - start.x) / 3;
    return [
      start,
      { x: start.x + third, y: start.y + (slopes[index] * third) },
      { x: end.x - third, y: end.y - (slopes[index + 1] * third) },
      end,
    ];
  });
}

export function curvePath(points) {
  if (points.length === 0) return "";
  const head = `M ${round(points[0].x)} ${round(points[0].y)}`;
  const tail = curveSegments(points).map(([, first, second, end]) =>
    `C ${round(first.x)} ${round(first.y)} ${round(second.x)} ${round(second.y)} ${round(end.x)} ${round(end.y)}`);
  return [head, ...tail].join(" ");
}

export function areaPath(points, baseline) {
  if (points.length === 0) return "";
  return `${curvePath(points)} L ${round(points.at(-1).x)} ${round(baseline)} L ${round(points[0].x)} ${round(baseline)} Z`;
}
