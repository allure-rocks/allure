import assert from "node:assert/strict";
import { after, before, describe, test } from "node:test";
import { launchBrowser, openStyleguide } from "./support/browser.js";

let browser;

before(async () => {
  browser = await launchBrowser();
});

after(async () => {
  await browser?.close();
});

describe("stats bars drawing", () => {
  const openStats = async (granularity, width) => {
    const view = await openStyleguide(browser, { language: "fr", width, touch: width < 768 });
    await view.page.waitForFunction((name) => {
      const element = document.querySelector(`#sg-stats-${name} [data-controller="stats-chart"]`);
      const controller = element && window.Stimulus?.getControllerForElementAndIdentifier(element, "stats-chart");
      return Boolean(controller?.mounted?.chart && controller.rows);
    }, granularity, { timeout: 10_000 });
    return view;
  };

  const measure = async (view, granularity) => view.page.evaluate((name) => {
    const element = document.querySelector(`#sg-stats-${name} [data-controller="stats-chart"]`);
    const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "stats-chart");
    const chart = controller.mounted.chart;
    const payload = JSON.parse(element.dataset.statsChartInlinePayloadValue);
    const container = element.querySelector("[data-stats-chart-target='container']");
    const containerBox = container.getBoundingClientRect();
    const periodMap = new Map();
    for (const row of payload.buckets) {
      const timestamp = new Date(`${row.period}T00:00:00`).getTime();
      if (!periodMap.has(timestamp)) periodMap.set(timestamp, { period: row.period, timestamp, totalDistance: 0 });
      periodMap.get(timestamp).totalDistance += Number(row.total_distance) || 0;
    }
    const periods = [ ...periodMap.values() ].sort((first, second) => first.timestamp - second.timestamp);
    const allPaths = [ ...element.querySelectorAll("svg path") ].map((path) => {
      const box = path.getBoundingClientRect();
      const style = getComputedStyle(path);
      return {
        fill: path.getAttribute("fill"), fillOpacity: path.getAttribute("fill-opacity"), opacity: Number(style.opacity), display: style.display,
        left: box.left, right: box.right, top: box.top, bottom: box.bottom,
        width: box.width, height: box.height,
      };
    });
    const paths = allPaths.filter((bar) => bar.height > 0 && bar.width > 0 && bar.opacity > 0 && bar.display !== "none" &&
      bar.fill && bar.fill !== "none" && bar.fill !== "transparent" && !bar.fill.includes("rgba(0, 0, 0, 0)"));
    const emptyArtifacts = allPaths.filter((bar) => bar.height > 0 &&
      (bar.fill === "none" || bar.fill === "transparent" || bar.opacity === 0 || bar.fillOpacity === "0")).length;
    const grid = chart.getModel().getComponent("grid").coordinateSystem.getRect();
    const plot = {
      left: containerBox.left + grid.x, right: containerBox.left + grid.x + grid.width,
      top: containerBox.top + grid.y, bottom: containerBox.top + grid.y + grid.height,
    };
    const violations = [];
    const used = new Set();
    const metrics = periods.map((period) => {
      const x = chart.convertToPixel({ xAxisIndex: 0 }, period.timestamp) + containerBox.left;
      const group = paths.filter((bar) => Math.abs((bar.left + bar.right) / 2 - x) <= 2);
      group.forEach((bar) => used.add(bar));
      if (period.totalDistance === 0) {
        if (group.length) violations.push(`${period.period}: empty period has ${group.length} bars`);
        return { period: period.period, expectedTotal: 0, height: 0 };
      }
      if (!group.length) {
        violations.push(`${period.period}: no bars for ${period.totalDistance / 1000} km`);
        return { period: period.period, expectedTotal: period.totalDistance / 1000, height: 0 };
      }
      const baseline = chart.convertToPixel({ yAxisIndex: 0 }, 0) + containerBox.top;
      const expectedTop = chart.convertToPixel({ yAxisIndex: 0 }, period.totalDistance / 1000) + containerBox.top;
      const bottom = Math.max(...group.map((bar) => bar.bottom));
      const top = Math.min(...group.map((bar) => bar.top));
      const height = bottom - top;
      const expectedHeight = baseline - expectedTop;
      const ordered = [ ...group ].sort((first, second) => second.bottom - first.bottom);
      let maxHole = 0;
      for (let index = 1; index < ordered.length; index += 1) {
        maxHole = Math.max(maxHole, ordered[index - 1].top - ordered[index].bottom);
      }
      if (Math.abs(bottom - baseline) > 1) violations.push(`${period.period}: baseline delta ${bottom - baseline}`);
      if (maxHole > 1.5) violations.push(`${period.period}: hole ${maxHole}`);
      if (Math.abs(height - expectedHeight) > 2) {
        violations.push(`${period.period}: height ${height}, expected ${expectedHeight}`);
      }
      const minHeight = Math.min(...group.map((bar) => bar.height));
      if (minHeight < 2) violations.push(`${period.period}: height ${minHeight}`);
      for (const bar of group) {
        if (bar.width < 3) violations.push(`${period.period}: width ${bar.width}`);
        if (bar.left < plot.left - 1 || bar.right > plot.right + 1 || bar.top < plot.top - 1 || bar.bottom > plot.bottom + 1) {
          violations.push(`${period.period}: bar crosses plot edge`);
        }
      }
      return {
        period: period.period, expectedTotal: period.totalDistance / 1000,
        height, expectedHeight, baselineDelta: bottom - baseline, maxHole,
        minWidth: Math.min(...group.map((bar) => bar.width)), minHeight,
      };
    });
    const unassigned = paths.filter((bar) => !used.has(bar)).length;
    if (unassigned) violations.push(`${unassigned} bars outside the payload periods`);
    if (emptyArtifacts) violations.push(`${emptyArtifacts} visible zero-entry artifacts`);
    const tooltipOptions = chart.getOption().tooltip;
    const tooltip = Array.isArray(tooltipOptions) ? tooltipOptions[0] : tooltipOptions;
    const emptyTooltip = tooltip.formatter([ {
      data: { empty: true }, value: [ periods[0].timestamp, 0 ], seriesName: "empty",
    } ]);
    if (emptyTooltip !== "") violations.push("zero entry appears in tooltip");
    const external = performance.getEntriesByType("resource").map((entry) => entry.name)
      .filter((url) => new URL(url).origin !== location.origin);
    const statsRequests = performance.getEntriesByType("resource").map((entry) => entry.name)
      .filter((url) => url.includes("/stats/"));
    return { periods: metrics, unassigned, emptyArtifacts, emptyTooltip, violations, external, statsRequests };
  }, granularity);

  for (const granularity of [ "month", "year" ]) {
    for (const width of [ 360, 1280 ]) {
      test(`${width}px ${granularity} draws aligned, bounded stacks`, async (context) => {
        const view = await openStats(granularity, width);
        try {
          const result = await measure(view, granularity);
          context.diagnostic(JSON.stringify(result));
          assert.deepEqual(result.violations, [], JSON.stringify(result));
          assert.deepEqual(result.external, [], JSON.stringify(result.external));
          assert.deepEqual(result.statsRequests, [], JSON.stringify(result.statsRequests));
        } finally {
          await view.close();
        }
      });
    }
  }
});

