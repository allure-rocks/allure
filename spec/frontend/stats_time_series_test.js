import assert from "node:assert/strict";
import test from "node:test";

import { barLayout, groupStatsByTime } from "../../app/frontend/lib/stats_time_series.js";

const names = Object.fromEntries([ 1, 2, 3, 4, 5, 6, 7 ].map((id) => [ id, `Sport ${id}` ]));
const row = (period, sport_id, total_workouts, total_distance) => ({
  period, sport_id, total_workouts, total_distance,
});

const rows = [
  row("2026-05-01", 1, 1, 1000),
  row("2026-05-01", 2, 2, 2000),
  row("2026-05-01", 3, 1, 3000),
  row("2026-05-01", 4, 1, 4000),
  row("2026-05-01", 5, 1, 5000),
  row("2026-05-01", 6, 1, 6000),
  row("2026-06-01", 1, 2, 0),
  row("2026-06-01", 2, 1, 3000),
  row("2026-06-01", 3, 1, 6000),
  row("2026-06-01", 4, 1, 0),
  row("2026-06-01", 7, 4, 0),
];

test("ranks the four most practised sports and aggregates the rest", () => {
  const model = groupStatsByTime(rows, { sports: names, otherLabel: "Other sports" });

  assert.deepEqual(model.series.map((series) => series.name), [
    "Sport 2", "Sport 1", "Sport 3", "Sport 4", "Other sports",
  ]);
  assert.deepEqual(model.series[4].details.map((sport) => sport.name), [ "Sport 5", "Sport 6" ]);
  assert.equal(model.series[4].data[0].value, 11000);
  assert.equal(model.series[4].data[0].details.length, 2);
  assert.equal(model.periods[0].totalDistance, 21000);
  assert.equal(model.periods[1].totalDistance, 9000);
  for (const series of model.series) {
    assert.equal(series.data.length, model.periods.length);
    assert.deepEqual(series.data.map((point) => point.timestamp), model.periods.map((period) => period.timestamp));
  }
  assert.equal(model.series[1].data[1].value, 0);
  assert.equal(model.series[1].data[1].empty, true);
  assert.equal(model.series.some((series) => series.name === "Sport 7"), false);
});

test("keeps one series per sport when there are at most four", () => {
  const model = groupStatsByTime(rows.filter((entry) => entry.sport_id <= 4), { sports: names });

  assert.deepEqual(model.series.map((series) => series.name), [ "Sport 2", "Sport 1", "Sport 3", "Sport 4" ]);
  assert.equal(model.series.some((series) => series.name === "Other sports"), false);
});

test("keeps the fifth sport named and muted instead of calling it other sports", () => {
  const model = groupStatsByTime(rows.filter((entry) => entry.sport_id <= 5), { sports: names, otherLabel: "Other sports" });

  assert.deepEqual(model.series.map((series) => series.name), [ "Sport 2", "Sport 1", "Sport 3", "Sport 4", "Sport 5" ]);
  assert.equal(model.series[4].muted, true);
  assert.equal(model.series.some((series) => series.name === "Other sports"), false);
});

test("keeps an activity period with no distance as aligned empty entries", () => {
  const model = groupStatsByTime([
    row("2026-05-01", 1, 1, 1000),
    row("2026-06-01", 2, 2, 0),
  ], { sports: names });

  assert.equal(model.periods.length, 2);
  assert.equal(model.periods[1].totalDistance, 0);
  assert.equal(model.periods[1].partsCount, 0);
  for (const series of model.series) {
    assert.equal(series.data[1].value, 0);
    assert.equal(series.data[1].empty, true);
  }
});

test("computes bounded bars with room at both time-axis edges", () => {
  const periods = [ "2026-01-01", "2026-01-02", "2026-01-10" ].map((period) => ({
    period, timestamp: Date.parse(`${period}T00:00:00Z`),
  }));
  const layout = barLayout(periods, { width: 300, granularity: "day" });

  assert.ok(layout.barWidth >= 3 && layout.barWidth <= 24);
  assert.ok(layout.min < periods[0].timestamp);
  assert.ok(layout.max > periods.at(-1).timestamp);

  const dense = barLayout(Array.from({ length: 100 }, (_, index) => ({
    timestamp: Date.UTC(2026, 0, index + 1),
  })), { width: 300, granularity: "day" });
  assert.ok(dense.barWidth >= 3 && dense.barWidth <= 24);

  const single = barLayout([ { timestamp: Date.UTC(2026, 0, 1) } ], { width: 300, granularity: "month" });
  assert.equal(single.barWidth, 24);
  assert.ok(single.min < Date.UTC(2026, 0, 1));
  assert.ok(single.max > Date.UTC(2026, 0, 1));
});
