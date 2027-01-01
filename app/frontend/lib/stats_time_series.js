// Pure grouping and geometry for the statistics-by-time bars. The rows are the
// existing StatsController JSON rows; no payload field is added here.
const DAY = 24 * 60 * 60 * 1000;

const finite = (value) => Number.isFinite(Number(value)) ? Number(value) : 0;

const timestampFor = (value) => {
  const [ year, month = 1, day = 1 ] = String(value).slice(0, 10).split("-").map(Number);
  if (!year || !month || !day) return Number.NaN;
  return new Date(year, month - 1, day).getTime();
};

const nameFor = (sports, id) => sports[String(id)] || sports[id] || `#${id}`;

const periodDuration = (timestamp, granularity) => {
  const date = new Date(timestamp);
  switch (granularity) {
    case "week": return 7 * DAY;
    case "month": return new Date(date.getFullYear(), date.getMonth() + 1, date.getDate()).getTime() - timestamp;
    case "year": return new Date(date.getFullYear() + 1, date.getMonth(), date.getDate()).getTime() - timestamp;
    default: return DAY;
  }
};

// Group the existing rows into the five most practised sports when there are
// exactly five, or four plus a remainder when there are more. Ranking includes
// zero-distance rows, but a sport with no distance anywhere is not a series.
export function groupStatsByTime(rows, { sports = {}, otherLabel = "Autres sports" } = {}) {
  const totals = new Map();
  for (const row of rows || []) {
    const id = String(row.sport_id);
    if (!totals.has(id)) totals.set(id, { id, name: nameFor(sports, id), activities: 0, distance: 0 });
    const total = totals.get(id);
    total.activities += finite(row.total_workouts);
    total.distance += finite(row.total_distance);
  }

  const ranked = [ ...totals.values() ]
    .filter((sport) => sport.activities > 0 && sport.distance > 0)
    .sort((first, second) => second.activities - first.activities ||
      second.distance - first.distance || first.name.localeCompare(second.name));

  let selected;
  if (ranked.length === 5) {
    selected = ranked.map((sport, index) => ({ ...sport, other: false, muted: index === 4 }));
  } else {
    const leading = ranked.slice(0, 4);
    const remaining = ranked.slice(4);
    selected = leading.map((sport) => ({ ...sport, other: false, muted: false }));
    if (remaining.length) {
      selected.push({
        id: "other",
        name: otherLabel,
        other: true,
        muted: true,
        details: [ ...remaining ].sort((first, second) => first.name.localeCompare(second.name)),
      });
    }
  }

  const periods = new Map();
  const values = new Map(selected.map((series) => [ series.id, new Map() ]));
  for (const row of rows || []) {
    const activities = finite(row.total_workouts);
    const distance = finite(row.total_distance);
    const timestamp = timestampFor(row.period);
    if ((activities <= 0 && distance <= 0) || !Number.isFinite(timestamp)) continue;

    if (!periods.has(timestamp)) {
      periods.set(timestamp, {
        period: row.period,
        timestamp,
        totalDistance: 0,
        activities: 0,
        sports: new Set(),
      });
    }
    const period = periods.get(timestamp);
    period.totalDistance += distance;
    period.activities += activities;
    if (distance > 0) period.sports.add(String(row.sport_id));
    if (distance <= 0) continue;

    const id = String(row.sport_id);
    const series = selected.find((candidate) => candidate.other
      ? candidate.details.some((sport) => sport.id === id)
      : candidate.id === id);
    if (!series) continue;
    if (!values.get(series.id).has(timestamp)) {
      values.get(series.id).set(timestamp, {
        timestamp, value: 0, activities: 0, details: new Map(), empty: true,
      });
    }
    const point = values.get(series.id).get(timestamp);
    point.value += distance;
    point.activities += activities;
    point.empty = false;
    const detailId = series.other ? id : series.id;
    const detailName = series.other ? nameFor(sports, id) : series.name;
    if (!point.details.has(detailId)) point.details.set(detailId, { id: detailId, name: detailName, value: 0 });
    point.details.get(detailId).value += distance;
  }

  const sortedPeriods = [ ...periods.values() ]
    .sort((first, second) => first.timestamp - second.timestamp)
    .map((period) => ({
      period: period.period,
      timestamp: period.timestamp,
      totalDistance: period.totalDistance,
      activities: period.activities,
      sportsCount: period.sports.size,
      partsCount: selected.filter((series) => (values.get(series.id).get(period.timestamp)?.value || 0) > 0).length,
    }));

  return {
    periods: sortedPeriods,
    series: selected.map((series) => ({
      id: series.id,
      name: series.name,
      muted: Boolean(series.muted),
      details: series.details?.map(({ id, name }) => ({ id, name })) || [],
      // ECharts stacks by array position. Every series therefore carries the
      // same periods in the same order, with an explicitly empty zero entry
      // where that sport has no distance in the period.
      data: sortedPeriods.map((period) => {
        const point = values.get(series.id).get(period.timestamp);
        if (!point || point.value <= 0) {
          return { timestamp: period.timestamp, value: 0, activities: 0, details: [], empty: true };
        }
        return {
          timestamp: point.timestamp,
          value: point.value,
          activities: point.activities,
          details: [ ...point.details.values() ]
            .sort((first, second) => first.name.localeCompare(second.name)),
          empty: false,
        };
      }),
    })),
  };
}

// ECharts centres a time-axis bar on its timestamp. Extend the axis by half a
// bar at either end, and use the closest pair of periods to choose a width that
// fits whenever the plot has room for it.
export function barLayout(periods, { width = 0, granularity = "day" } = {}) {
  const times = [ ...new Set((periods || []).map((period) => Number(period.timestamp)).filter(Number.isFinite)) ]
    .sort((first, second) => first - second);
  if (!times.length) return { min: undefined, max: undefined, barWidth: 24 };

  const plotWidth = Math.max(0, finite(width));
  if (times.length === 1) {
    const timestamp = times[0];
    const half = periodDuration(timestamp, granularity) / 2;
    return { min: timestamp - half, max: timestamp + half, barWidth: 24 };
  }

  const span = times.at(-1) - times[0];
  const pixelsPerMillisecond = span > 0 ? plotWidth / span : 0;
  let closest = Infinity;
  for (let index = 1; index < times.length; index += 1) {
    closest = Math.min(closest, (times[index] - times[index - 1]) * pixelsPerMillisecond);
  }
  const barWidth = Math.max(3, Math.min(24, closest * 0.72));
  const padding = pixelsPerMillisecond > 0 ? (barWidth / 2) / pixelsPerMillisecond : 0;
  return { min: times[0] - padding, max: times.at(-1) + padding, barWidth };
}
