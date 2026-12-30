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

// One separator between adjacent parts of a card (DESIGN.md §22). Wide
// elements are compared by the centre of each drawn horizontal border, so two
// touching borders are measured rather than inferred from the markup.
async function oneLineBetweenParts(page) {
  return page.evaluate(() => {
    const alpha = (color) => {
      if (color === "transparent") return 0;
      const match = color.match(/rgba?\(([^)]+)\)/);
      if (!match) return 1;
      const parts = match[1].split(/[,/\s]+/).filter(Boolean);
      if (parts.length < 4) return 1;
      const value = parts[3];
      return value.endsWith("%") ? Number.parseFloat(value) / 100 : Number(value);
    };
    const horizontalBorders = (element) => {
      const style = getComputedStyle(element);
      const rect = element.getBoundingClientRect();
      return ["Top", "Bottom"].flatMap((side) => {
        const width = Number.parseFloat(style[`border${side}Width`]) || 0;
        const borderStyle = style[`border${side}Style`];
        const color = style[`border${side}Color`];
        if (!width || borderStyle === "none" || borderStyle === "hidden" || alpha(color) === 0) return [];
        return [{ position: side === "Top" ? rect.top + width / 2 : rect.bottom - width / 2 }];
      });
    };
    const ids = new WeakMap();
    let nextId = 0;
    const id = (element) => {
      if (!ids.has(element)) ids.set(element, nextId += 1);
      return ids.get(element);
    };
    const reported = new Set();
    const found = [];

    for (const card of document.querySelectorAll(".card")) {
      const cardWidth = card.getBoundingClientRect().width;
      if (!cardWidth) continue;
      const elements = [...card.querySelectorAll("*")].filter((element) => {
        if (!element.checkVisibility({ visibilityProperty: true, opacityProperty: true }) || !element.getClientRects().length) return false;
        return element.getBoundingClientRect().width >= cardWidth * 0.9;
      });

      for (let first = 0; first < elements.length; first += 1) {
        for (let second = first + 1; second < elements.length; second += 1) {
          const a = elements[first];
          const b = elements[second];
          if (a.contains(b) || b.contains(a)) continue;
          const aBox = a.getBoundingClientRect();
          const bBox = b.getBoundingClientRect();
          const overlap = Math.min(aBox.right, bBox.right) - Math.max(aBox.left, bBox.left);
          if (overlap <= 0) continue;

          const aBorders = horizontalBorders(a);
          const bBorders = horizontalBorders(b);
          const distances = aBorders.flatMap((aBorder) => bBorders.map((bBorder) =>
            Math.abs(aBorder.position - bBorder.position)));
          const distance = distances.length ? Math.min(...distances) : Infinity;
          if (distance >= 4.5) continue;

          const key = [id(a), id(b)].sort((left, right) => left - right).join(":");
          if (reported.has(key)) continue;
          reported.add(key);
          found.push({
            selector: window.allureDescribe(b),
            measured: `${window.allureDescribe(a)} and ${window.allureDescribe(b)} draw horizontal borders ${distance.toFixed(1)}px apart`,
            expected: "at least 4.5px between horizontal borders",
          });
        }
      }
    }
    return found;
  });
}

// Polishing on a narrow screen (DESIGN.md §18.1): nothing slides sideways,
// no text is cut, and a word stays whole where the design demands it.

const HIDDEN_ON_PURPOSE = ".visually-hidden, .visually-hidden-focusable, .skip-to-content, template, svg, .tooltip";

async function nothingScrollsSideways(page) {
  return page.evaluate((hiddenSelector) => {
    const closed = (element) =>
      Boolean(element.closest(hiddenSelector)) ||
      Boolean(element.closest(".modal:not(.show), .offcanvas:not(.show), dialog:not([open]), .dropdown-menu:not(.show)")) ||
      (() => {
        const details = element.closest("details:not([open])");
        return Boolean(details) && !element.closest("summary");
      })();
    const visible = (element) =>
      element.checkVisibility({ visibilityProperty: true, opacityProperty: true }) &&
      !closed(element) &&
      element.getClientRects().length > 0;
    const exempt = (element) => element.matches(
      '[data-controller~="scroll-fade"], .allure-sport-filter__options, textarea, pre',
    );

    const found = [];
    const root = document.scrollingElement || document.documentElement;
    const pageOverflow = root.scrollWidth - root.clientWidth;
    if (pageOverflow > 1) {
      found.push({
        selector: "html",
        measured: `page content ${root.scrollWidth}px wide in a ${root.clientWidth}px viewport`,
        expected: "within 1px of the viewport width",
      });
    }

    for (const element of document.body.querySelectorAll("*")) {
      if (!visible(element) || exempt(element)) continue;
      const style = getComputedStyle(element);
      if (!/(auto|scroll)/.test(style.overflowX)) continue;
      if (element.clientWidth <= 0) continue;
      const overflow = element.scrollWidth - element.clientWidth;
      if (overflow <= 1) continue;

      found.push({
        selector: window.allureDescribe(element),
        measured: `${element.scrollWidth}px content in a ${element.clientWidth}px box (${overflow}px sideways, overflow-x ${style.overflowX})`,
        expected: "within 1px of its box",
      });
    }

    return found;
  }, HIDDEN_ON_PURPOSE);
}

async function noTextIsCut(page) {
  return page.evaluate((hiddenSelector) => {
    const closed = (element) =>
      Boolean(element.closest(hiddenSelector)) ||
      Boolean(element.closest(".modal:not(.show), .offcanvas:not(.show), dialog:not([open]), .dropdown-menu:not(.show)")) ||
      (() => {
        const details = element.closest("details:not([open])");
        return Boolean(details) && !element.closest("summary");
      })();
    const visible = (element) =>
      element.checkVisibility({ visibilityProperty: true, opacityProperty: true }) &&
      !closed(element) &&
      element.getClientRects().length > 0;
    const styleCache = new Map();
    const css = (element) => {
      let style = styleCache.get(element);
      if (!style) {
        style = getComputedStyle(element);
        styleCache.set(element, style);
      }
      return style;
    };
    const shorten = (value) => value.trim().replace(/\s+/g, " ").slice(0, 60);
    const readable = (element) => {
      if (element.closest('[data-bs-toggle="tooltip"], [data-controller~="tooltip"]')) return true;
      if (element.closest("a[href]")) return true;
      for (let node = element; node && node !== document.body; node = node.parentElement) {
        const title = node.getAttribute("title");
        if (title && title.trim()) return true;
      }
      return false;
    };

    const found = [];

    // An ellipsis may shorten a line, but the whole text must be readable
    // somewhere: its title, a tooltip, or the link it sits in.
    for (const element of document.body.querySelectorAll("*")) {
      if (!visible(element)) continue;
      const style = css(element);
      if (style.textOverflow !== "ellipsis" || !/(hidden|clip)/.test(style.overflowX)) continue;
      if (element.clientWidth <= 0 || element.scrollWidth - element.clientWidth <= 1) continue;
      const content = (element.innerText || element.textContent || "").trim();
      if (!content || readable(element)) continue;

      found.push({
        selector: window.allureDescribe(element),
        measured: `ellipsis shortens “${shorten(content)}” (${element.scrollWidth}px content in ${element.clientWidth}px) with no title, tooltip or link`,
        expected: "the whole text readable or wrapped",
      });
    }

    // Hard cuts: text clipped by a hidden box or the screen edge, with no
    // ellipsis.
    const viewport = document.documentElement.clientWidth;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      if (!node.data.trim()) continue;
      const parent = node.parentElement;
      if (!parent || !visible(parent)) continue;
      if (parent.closest("option, script, style, noscript")) continue;

      const range = document.createRange();
      range.selectNodeContents(node);
      const rects = [...range.getClientRects()].filter((rect) => rect.width > 1 && rect.height > 1);
      if (!rects.length) continue;

      let left = 0;
      let right = viewport;
      let clipper = null;
      let scrolled = false;
      let ellipsis = false;
      for (let ancestor = parent; ancestor && ancestor !== document.body && ancestor !== document.documentElement;
        ancestor = ancestor.parentElement) {
        const style = css(ancestor);
        if (/(auto|scroll)/.test(style.overflowX)) {
          scrolled = true;
          break;
        }
        if (/(hidden|clip)/.test(style.overflowX)) {
          const box = ancestor.getBoundingClientRect();
          const boxLeft = box.left + ancestor.clientLeft;
          const boxRight = boxLeft + ancestor.clientWidth;
          if (boxLeft > left) {
            left = boxLeft;
            clipper = ancestor;
          }
          if (boxRight < right) {
            right = boxRight;
            clipper = ancestor;
          }
          if (style.textOverflow === "ellipsis") ellipsis = true;
        }
      }
      if (scrolled || ellipsis || right - left <= 2) continue;

      const over = Math.max(
        ...rects.map((rect) => rect.right - right),
        ...rects.map((rect) => left - rect.left),
      );
      if (over <= 1.5) continue;

      found.push({
        selector: window.allureDescribe(parent),
        measured: `“${shorten(node.data)}” cut ${Math.round(over)}px by ${clipper ? window.allureDescribe(clipper) : "the screen edge"}`,
        expected: "within 1.5px of its box or the screen edge",
      });
    }

    return found;
  }, HIDDEN_ON_PURPOSE);
}

async function noWordIsBroken(page) {
  return page.evaluate((hiddenSelector) => {
    const HOLDER = "h1, h2, h3, h4, h5, h6, .card-title, .page-title, .btn, .badge, .nav-link, " +
      ".dropdown-item, [role=tab], [role=menuitem]";
    const closed = (element) =>
      Boolean(element.closest(hiddenSelector)) ||
      Boolean(element.closest(".modal:not(.show), .offcanvas:not(.show), dialog:not([open]), .dropdown-menu:not(.show)")) ||
      (() => {
        const details = element.closest("details:not([open])");
        return Boolean(details) && !element.closest("summary");
      })();
    const visible = (element) =>
      element.checkVisibility({ visibilityProperty: true, opacityProperty: true }) &&
      !closed(element) &&
      element.getClientRects().length > 0;
    const styleCache = new Map();
    const css = (element) => {
      let style = styleCache.get(element);
      if (!style) {
        style = getComputedStyle(element);
        styleCache.set(element, style);
      }
      return style;
    };

    const found = [];
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      if (!node.data.trim()) continue;
      const parent = node.parentElement;
      if (!parent || !visible(parent)) continue;
      if (parent.closest("option, script, style, noscript")) continue;
      const holder = parent.closest(HOLDER);
      if (!holder) continue;

      // Hyphenation is a deliberate choice except on the page title, which
      // keeps its words whole without hyphenation.
      const onPageTitle = Boolean(parent.closest(".page-title"));
      if (!onPageTitle && (css(parent).hyphens === "auto" || css(holder).hyphens === "auto")) continue;

      const data = node.data;
      const range = document.createRange();
      for (const match of data.matchAll(/[^\s\-‐–—/·]+/g)) {
        const raw = match[0];
        const core = raw.replace(/^[«»"'“”‘’.,;:!?…()\[\]]+|[«»"'“”‘’.,;:!?…()\[\]]+$/g, "");
        if (core.length < 2) continue;
        // Addresses and codes may break anywhere.
        if (/[\d@:_=.?&]/.test(core)) continue;

        const start = match.index + raw.indexOf(core);
        range.setStart(node, start);
        range.setEnd(node, start + core.length);
        const rects = [...range.getClientRects()].filter((rect) => rect.width > 0.5 && rect.height > 0.5);
        if (rects.length < 2) continue;
        const tops = rects.map((rect) => rect.top);
        if (Math.max(...tops) - Math.min(...tops) <= 2) continue;

        found.push({
          selector: window.allureDescribe(holder),
          measured: `line break inside “${core.slice(0, 60)}”`,
          expected: "the word whole on one line",
        });
        break;
      }
    }

    return found;
  }, HIDDEN_ON_PURPOSE);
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

// Touch targets (DESIGN.md §18.4), on a page loaded with a coarse pointer.
// What answers a finger is measured, not the box: from the middle of a control,
// walk outwards with `elementFromPoint` while it still hits the control, what
// it contains or its label. Pseudo-elements and overlaps count. Then every
// point of a neighbour's visible box must still belong to that neighbour.

// 44px less the half pixel the walk can lose at an edge.
const TOUCH_MINIMUM = 43.5;

// The walk is slow: a control whose points half a finger away from its middle
// all answer passes without it, and only the others are walked for a measure.
// `within` judges the controls of one section only, neighbours included.
export async function touchTargets(page, { within = "body" } = {}) {
  const violations = await page.evaluate(([minimum, within]) => {
    const CONTROLS = 'a[href], button, input:not([type=hidden]), select, textarea, summary, [role=button], [role=link], ' +
      '[role=tab], [role=switch], [role=checkbox], [role=radio], [role=menuitem], [role=option], [role=slider], ' +
      '[tabindex]:not([tabindex="-1"])';
    const CONTAINERS = "[role=region], [role=img], [role=tabpanel], [role=dialog], [role=tablist], [role=group]";
    const STEP = 0.5;
    const visible = (element) => element.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
      element.getBoundingClientRect().width > 1 && element.getBoundingClientRect().height > 1;

    // A control and its labels answer as one; a transparent input is only seen
    // through its label.
    const controls = [];
    for (const element of document.querySelectorAll(CONTROLS)) {
      if (element.matches(CONTAINERS) || element.matches(":disabled, .disabled, [aria-disabled=true]") ||
        element.closest("[inert]")) continue;
      // A scrolling box takes the focus for the keyboard, not for a finger.
      if (element.matches("div[tabindex]:not([role]):not([data-action])")) continue;

      const labels = [...(element.labels || [])];
      if (element.matches(".form-selectgroup-input, .nav-link-input, .btn-check") && element.nextElementSibling) {
        labels.push(element.nextElementSibling);
      }
      const faces = [element, ...labels].filter(visible);
      if (faces.length) controls.push({ element, faces, parts: [element, ...labels] });
    }

    const owns = (control, hit) => control.parts.some((part) => part === hit || part.contains(hit));
    const answers = (control, x, y) => {
      const hit = document.elementFromPoint(x, y);
      return Boolean(hit) && owns(control, hit);
    };
    const reach = (control, face) => {
      const box = face.getClientRects()[0];
      let start = null;
      for (const across of [0.5, 0.25, 0.75, 0.1, 0.9]) {
        for (const down of [0.5, 0.25, 0.75]) {
          const x = box.left + box.width * across;
          const y = box.top + box.height * down;
          if (!start && answers(control, x, y)) start = [x, y];
        }
      }
      if (!start) return { width: 0, height: 0 };

      const walk = (dx, dy) => {
        let steps = 0;
        while (steps < 100 && answers(control, start[0] + dx * (steps + 1) * STEP, start[1] + dy * (steps + 1) * STEP)) steps += 1;
        return steps * STEP;
      };
      return { width: walk(-1, 0) + walk(1, 0), height: walk(0, -1) + walk(0, 1) };
    };

    // Accepted exceptions (§18.4): a link inside a sentence, the days of the
    // activity calendar, and a badge or medal that only carries a tooltip.
    const exempt = ({ element }) =>
      (element.localName === "a" && getComputedStyle(element).display === "inline" &&
        [...element.parentElement.childNodes].some((node) => node.nodeType === 3 && /\p{L}{2,}/u.test(node.data))) ||
      element.matches(".stats-calendar-day") ||
      element.matches('span:not([role]):not([data-action]):is(.badge, [data-bs-toggle="tooltip"], [data-controller~="tooltip"])');

    const reaches = (control, face) => {
      const box = face.getClientRects()[0];
      const x = box.left + box.width / 2;
      const y = box.top + box.height / 2;
      const half = minimum / 2;

      return [[0, 0], [-half, 0], [half, 0], [0, -half], [0, half]]
        .every(([dx, dy]) => answers(control, x + dx, y + dy));
    };

    const found = [];
    const section = document.querySelector(within);
    for (const control of controls.filter((each) => section.contains(each.element))) {
      const face = control.faces[0];
      face.scrollIntoView({ block: "center", inline: "center", behavior: "instant" });

      if (!exempt(control) && !control.faces.some((each) => reaches(control, each))) {
        const best = control.faces.map((each) => reach(control, each))
          .reduce((a, b) => (Math.min(a.width, 44) * Math.min(a.height, 44) >= Math.min(b.width, 44) * Math.min(b.height, 44) ? a : b));
        if (best.width < minimum || best.height < minimum) {
          found.push({
            selector: window.allureDescribe(control.element),
            measured: `${best.width}×${best.height}px answers`,
            expected: "at least 44×44px",
          });
        }
      }

      // Its visible box: the middle, and just inside each edge and corner. A
      // link wrapped over two lines has one box per line.
      for (const box of control.faces.flatMap((each) => [...each.getClientRects()])) {
        // The corners stay inside a rounded box: a pill's own corner is empty.
        const radius = Math.min(parseFloat(getComputedStyle(control.faces[0]).borderTopLeftRadius) || 0, box.height / 2);
        const inset = Math.max(3, radius * 0.3 + 1);
        const points = [[box.left + box.width / 2, box.top + 3], [box.left + box.width / 2, box.bottom - 3],
          [box.left + 3, box.top + box.height / 2], [box.right - 3, box.top + box.height / 2],
          [box.left + box.width / 2, box.top + box.height / 2],
          ...[box.left + inset, box.right - inset].flatMap((x) => [box.top + inset, box.bottom - inset].map((y) => [x, y]))];
        const thief = points.map(([x, y]) => document.elementFromPoint(x, y))
          .map((hit) => hit && controls.find((other) => other !== control && owns(other, hit) &&
            !other.element.contains(control.element) && !control.element.contains(other.element)))
          .find(Boolean);
        if (!thief) continue;

        found.push({
          selector: window.allureDescribe(control.element),
          measured: `its visible box answers to ${window.allureDescribe(thief.element)}`,
          expected: "no area over a neighbour",
        });
        break;
      }
    }
    window.scrollTo(0, 0);

    return found;
  }, [TOUCH_MINIMUM, within]);

  return violations.map((violation) => ({ rule: "Touch target", ...violation }));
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
  named("One line between two parts", oneLineBetweenParts),
];

export const pageRules = [
  named("No duplicate id", noDuplicateId),
  named("Card stands out from the page", cardStandsOut),
  named("Card edge is visible", cardEdgeIsVisible),
  named("Field edge is visible", fieldEdgeIsVisible),
];

// Run once per language and width, in the light theme, and in the touch
// contexts: the narrow-screen defects of DESIGN.md §18.1.
export const screenRules = [
  named("Nothing scrolls sideways", nothingScrollsSideways),
  named("No text is cut", noTextIsCut),
  named("No word is broken", noWordIsBroken),
];

// The clean-page rules that openStyleguide collects from the browser's events.
export const eventRules = ["No console error", "No page error", "No failed response"];
