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

// Surfaces and edges on a poor screen (DESIGN.md §18.1).

const CARD_ON_PAGE = 1.12;
const EDGE_ON_CARD = 1.55;
const EDGE_ON_PAGE = 1.4;
const FIELD_EDGE = 3;

// Runs in the page: `allurePaint` composites colours, bottom layer first, on a
// one-pixel canvas, which reads every CSS colour space and every alpha.
async function definePaint(page) {
  await page.evaluate(() => {
    if (window.allurePaint) return;

    const context = document.createElement("canvas").getContext("2d", { willReadFrequently: true });
    window.allurePaint = (layers) => {
      context.clearRect(0, 0, 1, 1);
      for (const colour of ["#fff", ...layers]) {
        context.fillStyle = colour;
        context.fillRect(0, 0, 1, 1);
      }
      return [...context.getImageData(0, 0, 1, 1).data].slice(0, 3);
    };
    // The backgrounds behind and including an element, bottom first.
    window.allureBackgrounds = (element) => {
      const layers = [];
      for (let node = element; node; node = node.parentElement) {
        layers.unshift(getComputedStyle(node).backgroundColor);
      }
      return layers;
    };
    window.allureContrast = (first, second) => {
      const luminance = (colour) => colour
        .map((channel) => channel / 255)
        .map((channel) => (channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4))
        .reduce((sum, channel, index) => sum + channel * [0.2126, 0.7152, 0.0722][index], 0);
      const [low, high] = [luminance(first), luminance(second)].sort((a, b) => a - b);
      return (high + 0.05) / (low + 0.05);
    };
    // The weakest of the four sides; no border is no contrast at all.
    window.allureEdges = (element) => {
      const style = getComputedStyle(element);
      const behind = window.allureBackgrounds(element);
      return ["Top", "Right", "Bottom", "Left"].map((side) => window.allurePaint(
        parseFloat(style[`border${side}Width`]) > 0 && style[`border${side}Style`] !== "none"
          ? [...behind, style[`border${side}Color`]]
          : behind,
      ));
    };
    window.allureShortfalls = (element, comparisons) => comparisons
      .filter(([, ratio, minimum]) => ratio < minimum)
      .map(([what, ratio, minimum]) => ({
        selector: window.allureDescribe(element),
        measured: `${ratio.toFixed(2)}:1 ${what}`,
        expected: `at least ${minimum}:1`,
      }));
  });
}

// A card inside a card sits on its parent, not on the page.
async function cardStandsOut(page) {
  await definePaint(page);
  return page.evaluate((minimum) => [...document.querySelectorAll(".card")]
    .filter((card) => card.checkVisibility() && !card.parentElement.closest(".card"))
    .flatMap((card) => {
      const surface = window.allurePaint(window.allureBackgrounds(card));
      const around = window.allurePaint(window.allureBackgrounds(card.parentElement));
      return window.allureShortfalls(card, [["card against page", window.allureContrast(surface, around), minimum]]);
    }), CARD_ON_PAGE);
}

async function cardEdgeIsVisible(page) {
  await definePaint(page);
  return page.evaluate(([onCard, onPage]) => [...document.querySelectorAll(".card")]
    .filter((card) => card.checkVisibility() && !card.parentElement.closest(".card"))
    .flatMap((card) => {
      const surface = window.allurePaint(window.allureBackgrounds(card));
      const around = window.allurePaint(window.allureBackgrounds(card.parentElement));
      const edges = window.allureEdges(card);
      const weakest = (other) => Math.min(...edges.map((edge) => window.allureContrast(edge, other)));
      return window.allureShortfalls(card, [
        ["edge against card", weakest(surface), onCard],
        ["edge against page", weakest(around), onPage],
      ]);
    }), [EDGE_ON_CARD, EDGE_ON_PAGE]);
}

// A ticked control is told by its fill and a disabled one is exempt. A switch
// that is off has no border: its track is the edge, and the knob sits in it.
async function fieldEdgeIsVisible(page) {
  await definePaint(page);
  return page.evaluate((minimum) => [...document.querySelectorAll(
    ".form-control, .form-select, .form-check-input, .input-group-text",
  )]
    .filter((field) => field.checkVisibility() && !field.matches(":checked, :disabled"))
    .flatMap((field) => {
      const surface = window.allurePaint(window.allureBackgrounds(field));
      const around = window.allurePaint(window.allureBackgrounds(field.parentElement));
      if (field.matches(".form-switch > .form-check-input:not(.is-invalid, .is-valid)")) {
        const knob = window.allurePaint([
          ...window.allureBackgrounds(field),
          getComputedStyle(field, "::before").backgroundColor,
        ]);
        return window.allureShortfalls(field, [
          ["knob against track", window.allureContrast(knob, surface), minimum],
          ["track against what surrounds it", window.allureContrast(surface, around), minimum],
        ]);
      }

      const edges = window.allureEdges(field);
      const weakest = (other) => Math.min(...edges.map((edge) => window.allureContrast(edge, other)));
      return window.allureShortfalls(field, [
        ["edge against field", weakest(surface), minimum],
        ["edge against what surrounds it", weakest(around), minimum],
      ]);
    }), FIELD_EDGE);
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

// Accessibility: WCAG 2.0 and 2.1, levels A and AA. Colour contrast has its own
// rule below, run in both themes; target size is not checked yet.
export async function accessibility(page) {
  const violations = await axeViolations(page, {
    runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"] },
    rules: { "color-contrast": { enabled: false }, "target-size": { enabled: false } },
  }, (result) => `axe ${result.id}: ${result.help}`, () => "no WCAG A or AA violation");

  return violations.map((violation) => ({ rule: "Accessibility", ...violation }));
}

// Text against its background. A single character is judged like any other
// text (`ignoreLength`); what axe cannot judge (text over an image or a
// gradient) it returns as incomplete, which does not fail.
export async function colourContrast(page) {
  const violations = await axeViolations(page, {
    runOnly: { type: "rule", values: ["color-contrast"] },
    checks: { "color-contrast": { options: { ignoreLength: true } } },
  },
    (result, data) => `${data.contrastRatio}:1, ${data.fgColor} on ${data.bgColor}`,
    (data) => `at least ${data.expectedContrastRatio}`);

  return violations.map((violation) => ({ rule: "Colour contrast", ...violation }));
}

async function axeViolations(page, options, measured, expected) {
  if (!(await page.evaluate(() => Boolean(window.axe)))) await page.evaluate(axe.source);

  const results = await page.evaluate(async (runOptions) => {
    const { violations } = await window.axe.run(document, { ...runOptions, resultTypes: ["violations"] });

    return violations.flatMap((result) => result.nodes.map((node) => ({
      id: result.id,
      help: result.help,
      selector: node.target.join(" "),
      data: node.any[0]?.data ?? {},
    })));
  }, options);

  return results.map(({ id, help, selector, data }) => ({
    id, selector, measured: measured({ id, help }, data), expected: expected(data),
  }));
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

export const pageRules = [
  named("No duplicate id", noDuplicateId),
  named("Card stands out from the page", cardStandsOut),
  named("Card edge is visible", cardEdgeIsVisible),
  named("Field edge is visible", fieldEdgeIsVisible),
];

// The clean-page rules that openStyleguide collects from the browser's events.
export const eventRules = ["No console error", "No page error", "No failed response"];
