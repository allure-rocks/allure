// The rules of DESIGN.md §22. Each one measures the loaded page and returns
// its violations as { rule, selector, measured, expected }; the caller adds
// the language, the width and the theme. No image is taken or compared.
import { createRequire } from "node:module";

const axe = createRequire(import.meta.url)("axe-core");

// Layout of the metric tiles (DESIGN.md §10.2).

async function nothingIsCut(page) {
  return page.evaluate(() => {
    const boxes = document.querySelectorAll(
      "#sg-tiles .allure-metric-tile, #sg-tiles .allure-metric-tile > dt, #sg-tiles .allure-metric-tile > dd",
    );
    return [...boxes].flatMap((box) => {
      const { scrollWidth, clientWidth, scrollHeight, clientHeight } = box;
      // The two are rounded separately: one pixel apart is not a cut.
      if (scrollWidth - clientWidth <= 1 && scrollHeight - clientHeight <= 1) return [];

      return [{
        selector: window.allureDescribe(box),
        measured: `content ${scrollWidth}×${scrollHeight}px`,
        expected: `within 1px of its box, ${clientWidth}×${clientHeight}px`,
      }];
    });
  });
}

async function valuesAligned(page) {
  return page.evaluate(() => {
    const rows = [...document.querySelectorAll("#sg-tiles dl")].flatMap((list) => {
      const byTop = new Map();
      for (const tile of list.querySelectorAll(":scope > .allure-metric-tile")) {
        const top = Math.round(tile.getBoundingClientRect().top);
        byTop.set(top, [...(byTop.get(top) || []), tile]);
      }
      return [...byTop.values()];
    });

    return rows.flatMap((row) => {
      const values = row.map((tile) => tile.querySelector(":scope > dd.allure-metric-value"));
      const bottoms = values.map((value) => {
        const range = document.createRange();
        range.selectNodeContents(value);
        return Math.max(...[...range.getClientRects()].map((rect) => rect.bottom));
      });
      const spread = Math.max(...bottoms) - Math.min(...bottoms);
      if (spread <= 1) return [];

      return [{
        selector: window.allureDescribe(values[bottoms.indexOf(Math.min(...bottoms))]),
        measured: `last lines end ${spread.toFixed(1)}px apart`,
        expected: "within 1px in one row",
      }];
    });
  });
}

async function equalHeights(page) {
  return page.evaluate(() => [...document.querySelectorAll("#sg-tiles dl")].flatMap((list) => {
    const rows = new Map();
    for (const tile of list.querySelectorAll(":scope > .allure-metric-tile")) {
      const top = Math.round(tile.getBoundingClientRect().top);
      rows.set(top, [...(rows.get(top) || []), tile]);
    }
    return [...rows.values()].flatMap((row) => {
      const heights = row.map((tile) => tile.getBoundingClientRect().height);
      const spread = Math.max(...heights) - Math.min(...heights);
      if (spread <= 1) return [];

      return [{
        selector: window.allureDescribe(row[heights.indexOf(Math.min(...heights))]),
        measured: `heights ${heights.map((height) => height.toFixed(1)).join(", ")}px`,
        expected: "within 1px in one row",
      }];
    });
  }));
}

async function unitAttached(page) {
  return page.evaluate(() => {
    const characters = (root) => {
      const found = [];
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        let offset = 0;
        for (const character of node.data) {
          if (character.trim()) {
            const range = document.createRange();
            range.setStart(node, offset);
            range.setEnd(node, offset + character.length);
            found.push({ character, node, rect: range.getClientRects()[0] });
          }
          offset += character.length;
        }
      }
      return found;
    };
    const sameLine = (a, b) =>
      Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > Math.min(a.height, b.height) / 2;

    return [...document.querySelectorAll("#sg-tiles .allure-metric-value > small")].flatMap((unit) => {
      const all = characters(unit.parentElement);
      const start = all.findIndex((entry) => unit.contains(entry.node));
      const own = all.filter((entry) => unit.contains(entry.node));
      const report = (measured) => [{
        selector: window.allureDescribe(unit),
        measured,
        expected: "the unit in one piece, on the line of the character before it",
      }];

      if (own.some((entry) => !sameLine(entry.rect, own[0].rect))) return report(`“${unit.textContent}” spans two lines`);
      if (start > 0 && !sameLine(all[start - 1].rect, own[0].rect)) {
        return report(`“${unit.textContent}” is on another line than “${all[start - 1].character}”`);
      }
      return [];
    });
  });
}

async function noCutInsideAWord(page) {
  return page.evaluate(() => {
    const values = [...document.querySelectorAll("#sg-tiles .allure-metric-value")]
      .filter((value) => !value.querySelector(":scope > small"));

    return values.flatMap((value) => {
      const walker = document.createTreeWalker(value, NodeFilter.SHOW_TEXT);
      for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        let offset = 0;
        let previous = null;
        for (const character of node.data) {
          let current = null;
          if (/\p{L}/u.test(character)) {
            const range = document.createRange();
            range.setStart(node, offset);
            range.setEnd(node, offset + character.length);
            current = { character, rect: range.getClientRects()[0] };
          }
          if (previous && current && current.rect.top - previous.rect.top > previous.rect.height / 2) {
            return [{
              selector: window.allureDescribe(value),
              measured: `line break between “${previous.character}” and “${character}” in “${value.textContent.trim()}”`,
              expected: "no line break between two letters",
            }];
          }
          previous = current;
          offset += character.length;
        }
      }
      return [];
    });
  });
}

// Clean page. Console errors, page errors and failed responses are events, so
// openStyleguide collects them (support/browser.js).

async function noDuplicateId(page) {
  return page.evaluate(() => {
    const counts = new Map();
    for (const element of document.querySelectorAll("[id]")) counts.set(element.id, (counts.get(element.id) || 0) + 1);

    return [...counts].filter(([, count]) => count > 1).map(([id, count]) => ({
      selector: `[id="${id}"]`,
      measured: `${count} elements`,
      expected: "one element",
    }));
  });
}

// Accessibility: WCAG 2.0 and 2.1, levels A and AA. Colour contrast and target
// size are not checked yet.
export async function accessibility(page) {
  if (!(await page.evaluate(() => Boolean(window.axe)))) await page.evaluate(axe.source);

  const violations = await page.evaluate(async () => {
    const results = await window.axe.run(document, {
      runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"] },
      rules: { "color-contrast": { enabled: false }, "target-size": { enabled: false } },
      resultTypes: ["violations"],
    });

    return results.violations.flatMap((result) => result.nodes.map((node) => ({
      id: result.id,
      selector: node.target.join(" "),
      measured: `axe ${result.id}: ${result.help}`,
      expected: "no WCAG A or AA violation",
    })));
  });

  return violations.map((violation) => ({ rule: "Accessibility", ...violation }));
}

// Splits violations between the recorded exceptions (spec/browser/exceptions.js)
// and the rest, and says which exceptions were needed.
export async function applyExceptions(page, violations, exceptions, { language, width }) {
  const kept = [];
  const used = [];
  for (const violation of violations) {
    let excused;
    for (const entry of exceptions) {
      if (entry.rule !== (violation.id || violation.rule)) continue;
      if (entry.language && entry.language !== language) continue;
      if (entry.width && entry.width !== width) continue;

      const matches = await page.evaluate(
        ([reported, allowed]) => Boolean(document.querySelector(reported)?.matches(allowed)),
        [violation.selector, entry.selector],
      );
      if (matches) excused = entry;
    }
    if (excused) used.push(excused);
    else kept.push(violation);
  }

  return { kept, used };
}

export function unusedExceptions(exceptions, used) {
  return exceptions.filter((entry) => !used.has(entry)).map((entry) => ({
    rule: "No stale exception",
    selector: entry.selector,
    language: entry.language || "all",
    width: entry.width || "all",
    theme: "all",
    measured: `${entry.rule} no longer reports it`,
    expected: "the exception removed from spec/browser/exceptions.js",
  }));
}

const named = (name, check) => ({
  name,
  check: async (page) => (await check(page)).map((violation) => ({ rule: name, ...violation })),
});

export const layoutRules = [
  named("Nothing is cut", nothingIsCut),
  named("Values aligned", valuesAligned),
  named("Equal heights", equalHeights),
  named("Unit attached", unitAttached),
  named("No cut inside a word", noCutInsideAWord),
];

export const pageRules = [named("No duplicate id", noDuplicateId)];

// The clean-page rules that openStyleguide collects from the browser's events.
export const eventRules = ["No console error", "No page error", "No failed response"];
