// The styleguide in a real browser (DESIGN.md §22). Run it through
// script/browser-checks, which serves the application.
import assert from "node:assert/strict";
import { after, before, describe, test } from "node:test";
import exceptions from "./exceptions.js";
import { assertClean } from "./support/assert.js";
import { launchBrowser, openStyleguide, setTheme } from "./support/browser.js";
import { RULES as KEYBOARD_RULES } from "./support/keyboard.js";
import {
  accessibility, applyExceptions, colourContrast, eventRules, layoutRules, pageRules, screenRules, unusedExceptions,
  touchTargets,
} from "./support/rules.js";

const LANGUAGES = ["fr", "en", "de", "es", "nl"];
const WIDTHS = [375, 768, 1440];
const THEMES = ["light", "dark"];
const AXE_LANGUAGES = ["fr", "de"];
const AXE_WIDTHS = [375, 1440];
// Contrast does not depend on the language.
const CONTRAST_LANGUAGE = "fr";
// Fingers: the narrowest phone, the reference language and the longest one.
const TOUCH_LANGUAGES = ["fr", "de"];
const TOUCH_WIDTH = 360;

let browser;

before(async () => {
  browser = await launchBrowser();
});

after(async () => {
  await browser?.close();
});

describe("styleguide", () => {
  const found = [];
  const unrendered = [];
  const used = new Set();
  const loaded = [];

  before(async () => {
    for (const language of LANGUAGES) {
      for (const width of WIDTHS) {
        const view = await openStyleguide(browser, { language, width });
        const { page } = view;
        let theme;
        const record = async (violations) => {
          const result = await applyExceptions(page, violations, exceptions, view);
          result.used.forEach((entry) => used.add(entry));
          found.push(...result.kept.map((violation) => ({ language, width, theme, ...violation })));
        };

        // A rule that measures nothing passes, so prove there is something.
        const rendered = await page.evaluate(() => ({
          language: document.documentElement.lang,
          tiles: document.querySelectorAll("#sg-tiles .allure-metric-tile").length,
          sports: Boolean(document.querySelector("#sg-icons")),
          samples: [
            "#sg-sport-filter .allure-sport-filter__count", "#sg-sort-header .allure-sort-link--active",
            "#sg-bottom-bar .bottom-bar-item.active", "#sg-heart-rate-zones .allure-zone-bar .progress-bar:nth-child(5)",
          ].filter((selector) => document.querySelector(selector)).length,
          fields: document.querySelectorAll("#sg-fields :is(.form-control, .form-select, .form-check-input)").length,
          hubItems: document.querySelectorAll("#sg-section-hub .settings-hub .list-group-item").length,
          fitTable: Boolean(document.querySelector("#sg-tables .allure-fit--wide > .allure-fit-table table")),
          fitList: Boolean(document.querySelector("#sg-tables .allure-fit--wide > .allure-fit-list")),
          longWordTitle: Boolean(document.querySelector('#sg-page-headers [data-styleguide-header-case="long_word"] h3.page-title')),
        }));
        if (rendered.language !== language || rendered.tiles < 8 || !rendered.sports || rendered.fields < 10 ||
          rendered.samples < 4 || rendered.hubItems < 2 || !rendered.fitTable || !rendered.fitList || !rendered.longWordTitle) {
          unrendered.push({ language, width, ...rendered });
        }

        for (theme of THEMES) {
          await setTheme(page, theme);
          for (const rule of [...layoutRules, ...pageRules]) await record(await rule.check(page));
          if (theme === "light") {
            for (const rule of screenRules) await record(await rule.check(page));
          }
          if (language === CONTRAST_LANGUAGE && AXE_WIDTHS.includes(width)) await record(await colourContrast(page));
        }

        theme = "light";
        if (AXE_LANGUAGES.includes(language) && AXE_WIDTHS.includes(width)) {
          await setTheme(page, theme);
          await record(await accessibility(page));
        }

        theme = "both themes";
        found.push(...view.problems.map((violation) => ({ language, width, theme, ...violation })));
        loaded.push(`${language} ${width}`);
        await view.close();
      }
    }

    for (const language of TOUCH_LANGUAGES) {
      const view = await openStyleguide(browser, { language, width: TOUCH_WIDTH, touch: true });
      const where = { language, width: TOUCH_WIDTH, theme: "light" };
      await setTheme(view.page, where.theme);
      for (const rule of screenRules) {
        const applied = await applyExceptions(view.page, await rule.check(view.page), exceptions, view);
        applied.used.forEach((entry) => used.add(entry));
        found.push(...applied.kept.map((violation) => ({ ...where, ...violation })));
      }
      const result = await applyExceptions(view.page, await touchTargets(view.page), exceptions, view);
      result.used.forEach((entry) => used.add(entry));
      found.push(...result.kept.map((violation) => ({ ...where, ...violation })));
      found.push(...view.problems.map((violation) => ({ ...where, ...violation })));
      await view.close();
    }
  });

  test("renders what the rules measure, in every configuration", () => {
    assert.equal(loaded.length, LANGUAGES.length * WIDTHS.length);
    assert.deepEqual(unrendered, [], "expected the metric tiles, the fields, the samples and the sport catalog (seed the test database)");
  });

  const names = [...layoutRules.map((rule) => rule.name), ...pageRules.map((rule) => rule.name),
    ...screenRules.map((rule) => rule.name), ...eventRules, "Accessibility", "Colour contrast", "Touch target"];
  for (const name of names) {
    test(name, () => assertClean(found.filter((violation) => violation.rule === name)));
  }

  // The keyboard's entries belong to keyboard_test.js.
  test("No stale exception", () => {
    const own = exceptions.filter((entry) => !Object.values(KEYBOARD_RULES).includes(entry.rule));

    assertClean(unusedExceptions(own, used));
  });
});

async function compactPaginationMetrics(page, selector) {
  return page.evaluate((selector) => {
    const nav = document.querySelector(selector);
    const position = nav.querySelector(".allure-pagination-position");
    const link = position.closest(".page-link");
    const style = getComputedStyle(position);
    const linkStyle = getComputedStyle(link);
    const context = document.createElement("canvas").getContext("2d", { willReadFrequently: true });
    const paint = (layers) => {
      context.clearRect(0, 0, 1, 1);
      for (const color of ["#fff", ...layers]) {
        context.fillStyle = color;
        context.fillRect(0, 0, 1, 1);
      }
      return [...context.getImageData(0, 0, 1, 1).data].slice(0, 3);
    };
    const backgroundsFor = (element) => {
      const layers = [];
      for (let node = element; node; node = node.parentElement) layers.unshift(getComputedStyle(node).backgroundColor);
      return layers;
    };
    const luminance = (colour) => colour
      .map((channel) => channel / 255)
      .map((channel) => (channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4))
      .reduce((sum, channel, index) => sum + channel * [0.2126, 0.7152, 0.0722][index], 0);
    const contrast = (first, second) => {
      const [low, high] = [luminance(first), luminance(second)].sort((a, b) => a - b);
      return (high + 0.05) / (low + 0.05);
    };
    const backgrounds = backgroundsFor(link);
    const background = paint(backgrounds);
    const foreground = paint([...backgrounds, style.color]);
    const range = document.createRange();
    range.selectNodeContents(position);
    const textBox = range.getBoundingClientRect();
    const linkBox = link.getBoundingClientRect();
    const arrows = [...nav.querySelectorAll(".allure-pagination-arrow > .page-link")].map((arrow) => {
      const arrowStyle = getComputedStyle(arrow);
      const arrowBox = arrow.getBoundingClientRect();
      const arrowBackgrounds = backgroundsFor(arrow);
      const borderColor = arrowStyle.borderTopColor;
      return {
        active: !arrow.closest(".disabled"),
        centerY: arrowBox.top + arrowBox.height / 2,
        width: arrowBox.width,
        height: arrowBox.height,
        left: arrowBox.left,
        right: arrowBox.right,
        borderWidth: Number.parseFloat(arrowStyle.borderTopWidth),
        borderColor,
        borderContrast: contrast(paint(arrowBackgrounds), paint([...arrowBackgrounds, borderColor])),
        backgroundColor: arrowStyle.backgroundColor,
        radius: arrowStyle.borderTopLeftRadius,
        color: arrowStyle.color,
        glyphHeight: arrow.querySelector(".ti")?.getBoundingClientRect().height ?? null,
      };
    });
    const reference = document.querySelector(".filter-toggle.btn-outline-secondary");
    const referenceStyle = reference ? getComputedStyle(reference) : null;
    return {
      backgroundColor: linkStyle.backgroundColor,
      borderWidths: ["Top", "Right", "Bottom", "Left"].map((side) => Number.parseFloat(linkStyle[`border${side}Width`])),
      fontVariantNumeric: style.fontVariantNumeric,
      contrast: contrast(background, foreground),
      arrows,
      textCenterY: textBox.top + textBox.height / 2,
      textHeight: textBox.height,
      gaps: arrows.length === 2 ? [linkBox.left - arrows[0].right, arrows[1].left - linkBox.right] : [],
      reference: referenceStyle ? {
        borderColor: referenceStyle.borderTopColor,
        radius: referenceStyle.borderTopLeftRadius,
        backgroundColor: referenceStyle.backgroundColor,
      } : null,
      positionDisplay: style.display,
      numberDisplay: getComputedStyle(nav.querySelector(".allure-pagination-number")).display,
    };
  }, selector);
}

describe("pagination", () => {
  for (const language of ["fr", "de"]) {
    for (const width of [360, 412, 576, 768, 992, 1280]) {
      test(`${language} ${width}px keeps the full nav inside its card`, async (context) => {
        const view = await openStyleguide(browser, { language, width, touch: width < 768 });
        try {
          const result = await view.page.evaluate(() => {
            const nav = document.querySelector("#sg-pagination .settings-content nav");
            const content = nav.closest(".card-footer") || nav.parentElement;
            const card = nav.closest(".card");
            const box = (element) => {
              const rect = element.getBoundingClientRect();
              return { left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom, width: rect.width, height: rect.height };
            };
            const items = [...nav.querySelectorAll(".page-item")].filter((item) => getComputedStyle(item).display !== "none");
            const position = nav.querySelector(".allure-pagination-position");
            const number = nav.querySelector(".allure-pagination-number");
            return {
              nav: box(nav),
              content: box(content),
              card: box(card),
              current: nav.querySelectorAll('[aria-current="page"]').length,
              currentOnLink: nav.querySelectorAll('span.page-link[aria-current="page"]').length,
              currentOnItem: nav.querySelectorAll('li[aria-current="page"]').length,
              exposedText: [position, number].filter((element) => getComputedStyle(element).display !== "none").length,
              numberDisplay: getComputedStyle(number).display,
              numberBackground: getComputedStyle(number.closest(".page-link")).backgroundColor,
              rows: new Set(items.map((item) => Math.round(item.getBoundingClientRect().top))).size,
              items: items.map((item) => ({ class: item.className, text: item.textContent, display: getComputedStyle(item).display })),
              pageScrollWidth: document.documentElement.scrollWidth,
              innerWidth,
            };
          });
          const where = `${language} ${width}px`;
          context.diagnostic(`${where}: ${JSON.stringify(result)}`);
          assert.ok(result.nav.left >= result.content.left - 1 && result.nav.right <= result.content.right + 1,
            `${where}: navigation escapes its card: ${JSON.stringify(result)}`);
          assert.equal(result.current, 1, `${where}: expected one current page: ${JSON.stringify(result)}`);
          assert.equal(result.currentOnLink, 1, `${where}: aria-current belongs on the page link: ${JSON.stringify(result)}`);
          assert.equal(result.currentOnItem, 0, `${where}: aria-current must not be on the li: ${JSON.stringify(result)}`);
          assert.equal(result.exposedText, 1, `${where}: exactly one position text is exposed: ${JSON.stringify(result)}`);
          if (result.numberDisplay !== "none") {
            assert.ok(!["transparent", "rgba(0, 0, 0, 0)"].includes(result.numberBackground),
              `${where}: full-series current number lost its filled style: ${JSON.stringify(result)}`);
          }
          assert.equal(result.rows, 1, `${where}: navigation wraps: ${JSON.stringify(result)}`);
          assert.ok(result.pageScrollWidth <= result.innerWidth, `${where}: sideways scroll: ${JSON.stringify(result)}`);
        } finally {
          await view.close();
        }
      });
    }
  }

  for (const language of ["fr", "de"]) {
    for (const theme of ["light", "dark"]) {
      test(`${language} compact position is plain readable text in ${theme}`, async (context) => {
        const view = await openStyleguide(browser, { language, width: 412, touch: true });
        try {
          await setTheme(view.page, theme);
          for (const selector of ["#sg-pagination .settings-content nav", "#sg-pagination-compact nav"]) {
            const result = await compactPaginationMetrics(view.page, selector);
            const where = `${language} ${theme} ${selector}`;
            context.diagnostic(`${where}: ${JSON.stringify(result)}`);
            assert.ok(["transparent", "rgba(0, 0, 0, 0)"].includes(result.backgroundColor), `${where}: ${JSON.stringify(result)}`);
            assert.ok(result.borderWidths.every((width) => width === 0), `${where}: ${JSON.stringify(result)}`);
            assert.ok(result.fontVariantNumeric.includes("tabular-nums"), `${where}: ${JSON.stringify(result)}`);
            assert.ok(result.contrast >= 4.5, `${where}: contrast ${result.contrast}: ${JSON.stringify(result)}`);
            assert.ok(result.arrows.every((arrow) => arrow.width >= 43.5 && arrow.height >= 43.5), `${where}: ${JSON.stringify(result)}`);
            assert.notEqual(result.positionDisplay, result.numberDisplay, `${where}: both texts are exposed`);
          }
        } finally {
          await view.close();
        }
      });
    }
  }

  for (const width of [360, 412]) {
    for (const theme of ["light", "dark"]) {
      test(`compact controls align and have visible outlines at ${width}px in ${theme}`, async (context) => {
        const view = await openStyleguide(browser, { language: "fr", width, touch: true });
        try {
          await setTheme(view.page, theme);
          const result = await compactPaginationMetrics(view.page, "#sg-pagination .settings-content nav");
          context.diagnostic(`${width}px ${theme}: ${JSON.stringify(result)}`);
          assert.equal(result.arrows.length, 2, JSON.stringify(result));
          for (const arrow of result.arrows) {
            assert.ok(Math.abs(result.textCenterY - arrow.centerY) <= 1,
              `${width}px ${theme}: text and arrow centres differ: ${JSON.stringify(result)}`);
            assert.ok(arrow.width >= 43.5 && arrow.height >= 43.5, `${width}px ${theme}: ${JSON.stringify(result)}`);
            if (arrow.active) {
              assert.ok(arrow.borderWidth >= 1, `${width}px ${theme}: missing arrow outline: ${JSON.stringify(result)}`);
              assert.ok(arrow.borderContrast >= 3, `${width}px ${theme}: weak arrow outline: ${JSON.stringify(result)}`);
              assert.equal(arrow.borderColor, result.reference?.borderColor, `${width}px ${theme}: wrong border colour`);
              assert.equal(arrow.radius, result.reference?.radius, `${width}px ${theme}: wrong radius`);
              assert.equal(arrow.backgroundColor, result.reference?.backgroundColor, `${width}px ${theme}: wrong background`);
            }
          }
          assert.ok(result.gaps.every((gap) => Math.abs(gap - 8) <= 1),
            `${width}px ${theme}: expected 8px arrow/text gaps: ${JSON.stringify(result)}`);
        } finally {
          await view.close();
        }
      });
    }
  }
});

async function sectionShellMetrics(page) {
  return page.evaluate(() => {
    const frame = document.querySelector("#sg-section-shell");
    const body = frame.querySelector(".settings-content > .card-body");
    const inner = document.querySelector("#sg-shell-inner-card");
    const footer = document.querySelector("#sg-shell-card-footer");
    const primary = document.querySelector("#sg-shell-primary");
    const cancel = document.querySelector("#sg-shell-cancel");
    const frameStyle = getComputedStyle(frame);
    const bodyStyle = getComputedStyle(body);
    const footerStyle = getComputedStyle(footer);
    const box = (element) => {
      const rect = element.getBoundingClientRect();
      return { left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom, width: rect.width, height: rect.height };
    };
    return {
      frameDisplay: frameStyle.display,
      frameBorder: frameStyle.borderTopWidth,
      frameBackground: frameStyle.backgroundColor,
      frameShadow: frameStyle.boxShadow,
      bodyDisplay: bodyStyle.display,
      bodyPadding: bodyStyle.paddingLeft,
      inner: box(inner),
      page: box(document.querySelector("#sg-section-hub")),
      footerDisplay: footerStyle.display,
      footerDirection: footerStyle.flexDirection,
      primary: box(primary),
      cancel: box(cancel),
    };
  });
}

describe("card rhythm", () => {
  for (const width of [360, 768]) {
    test(`${width}px keeps the phone card gap without changing the desktop gutter`, async (context) => {
      const view = await openStyleguide(browser, { language: "fr", width, touch: width < 768 });
      try {
        const result = await view.page.evaluate(() => {
          const first = document.querySelector("#sg-rhythm-first").getBoundingClientRect();
          const second = document.querySelector("#sg-rhythm-second").getBoundingClientRect();
          const row = document.querySelector("#sg-card-rhythm");
          return {
            gap: second.top - first.bottom,
            gutterY: getComputedStyle(row).getPropertyValue("--gutter-y").trim(),
            pageScrollWidth: document.documentElement.scrollWidth,
            innerWidth,
          };
        });
        context.diagnostic(`${width}px: ${JSON.stringify(result)}`);
        assert.ok(result.pageScrollWidth <= result.innerWidth, JSON.stringify(result));
        if (width < 768) assert.ok(Math.abs(result.gap - 16) <= 1, JSON.stringify(result));
        else assert.ok(Math.abs(result.gap - 8) <= 1, JSON.stringify(result));
      } finally {
        await view.close();
      }
    });
  }
});

describe("section shell", () => {
  for (const width of [360, 768]) {
    test(`${width}px keeps the shell frame and footer in their breakpoints`, async (context) => {
      const view = await openStyleguide(browser, { language: "fr", width, touch: width < 768 });
      try {
        const result = await sectionShellMetrics(view.page);
        context.diagnostic(`${width}px: ${JSON.stringify(result)}`);
        if (width < 768) {
          assert.equal(result.frameDisplay, "contents", JSON.stringify(result));
          assert.equal(result.bodyDisplay, "contents", JSON.stringify(result));
          assert.ok(Math.abs(result.inner.left - result.page.left) <= 1, JSON.stringify(result));
          assert.equal(result.footerDisplay, "flex", JSON.stringify(result));
          assert.equal(result.footerDirection, "row-reverse", JSON.stringify(result));
        } else {
          assert.equal(result.frameDisplay, "flex", JSON.stringify(result));
          assert.ok(Number.parseFloat(result.bodyPadding) > 0, JSON.stringify(result));
          assert.equal(result.footerDirection, "row", JSON.stringify(result));
          assert.ok(result.primary.left <= result.cancel.left, JSON.stringify(result));
        }
      } finally {
        await view.close();
      }
    });
  }
});

describe("segment header", () => {
  test("360px keeps the icon star and overflow menu on the title row", async (context) => {
    const view = await openStyleguide(browser, { language: "fr", width: 360, touch: true });
    try {
      const result = await view.page.evaluate(() => {
        const header = document.querySelector('[data-styleguide-header-case="segment"] .allure-page-header');
        const box = (element) => {
          const rect = element.getBoundingClientRect();
          return { left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom, width: rect.width, height: rect.height, centerY: rect.top + rect.height / 2 };
        };
        const favorites = [...header.querySelectorAll(".allure-favorite-button")].filter((element) => element.getClientRects().length > 0);
        const menu = header.querySelector(".allure-page-header__overflow > button");
        const title = header.querySelector(".page-title");
        const range = document.createRange();
        range.selectNodeContents(title);
        return {
          favoriteCount: header.querySelectorAll(".allure-favorite-button").length,
          menuFavoriteCount: header.querySelectorAll(".allure-page-header__overflow .allure-favorite-button").length,
          favorite: favorites[0] ? { ...box(favorites[0]), label: favorites[0].getAttribute("aria-label"), pressed: favorites[0].getAttribute("aria-pressed") } : null,
          menu: box(menu),
          title: box(title),
          titleLines: range.getClientRects().length,
          pageScrollWidth: document.documentElement.scrollWidth,
          innerWidth,
        };
      });
      context.diagnostic(JSON.stringify(result));
      assert.equal(result.favoriteCount, 1, JSON.stringify(result));
      assert.equal(result.menuFavoriteCount, 0, JSON.stringify(result));
      assert.ok(result.favorite.width >= 43.5 && result.favorite.height >= 43.5, JSON.stringify(result));
      assert.ok(result.favorite.label.includes("Un très long nom de segment"), JSON.stringify(result));
      assert.ok(result.favorite.pressed === "false" || result.favorite.pressed === "true", JSON.stringify(result));
      assert.ok(Math.abs(result.favorite.centerY - result.menu.centerY) <= 1, JSON.stringify(result));
      assert.ok(Math.abs((result.menu.left - result.favorite.right) - 8) <= 1, JSON.stringify(result));
      assert.ok(result.titleLines > 1, JSON.stringify(result));
      assert.ok(result.pageScrollWidth <= result.innerWidth, JSON.stringify(result));
    } finally {
      await view.close();
    }
  });
});

describe("detail layout", () => {
  test("1280px keeps cards at the normal gap beside a tall map", async (context) => {
    const view = await openStyleguide(browser, { language: "fr", width: 1280 });
    try {
      const result = await view.page.evaluate(() => {
        const measure = (prefix) => {
          const before = document.querySelector(`#${prefix}-before`).getBoundingClientRect();
          const after = document.querySelector(`#${prefix}-after`).getBoundingClientRect();
          return { gap: after.top - before.bottom, beforeBottom: before.bottom, afterTop: after.top };
        };
        const layout = document.querySelector("#sg-detail-segment");
        const layoutStyle = getComputedStyle(layout);
        return {
          segment: measure("sg-detail"),
          workout: measure("sg-workout"),
          gridRows: layoutStyle.gridTemplateRows,
          gridHeight: layout.getBoundingClientRect().height,
          mapHeight: document.querySelector("#sg-detail-segment .allure-detail-map-panel").getBoundingClientRect().height,
        };
      });
      context.diagnostic(JSON.stringify(result));
      assert.ok(Math.abs(result.segment.gap - 16) <= 1, JSON.stringify(result));
      assert.ok(Math.abs(result.workout.gap - 368.015625) <= 1, JSON.stringify(result));
    } finally {
      await view.close();
    }
  });
});

describe("equipment header", () => {
  test("360px shows the plus and the equipment type tile", async (context) => {
    const view = await openStyleguide(browser, { language: "fr", width: 360, touch: true });
    try {
      const result = await view.page.evaluate(() => {
        const header = document.querySelector('[data-styleguide-header-case="plain"] .allure-page-header');
        return {
          plus: header.querySelectorAll(".allure-page-header__actions .ti-plus").length,
          tiles: header.querySelectorAll(".equipment-type-tile").length,
          pageScrollWidth: document.documentElement.scrollWidth,
          innerWidth,
        };
      });
      context.diagnostic(JSON.stringify(result));
      assert.equal(result.plus, 1, JSON.stringify(result));
      assert.equal(result.tiles, 1, JSON.stringify(result));
      assert.ok(result.pageScrollWidth <= result.innerWidth, JSON.stringify(result));
    } finally {
      await view.close();
    }
  });
});

describe("records sport strip", () => {
  test("360px fades only while more sports remain off-screen", async (context) => {
    const view = await openStyleguide(browser, { language: "fr", width: 360, touch: true });
    try {
      const strip = view.page.locator("#sg-records-sports");
      await strip.evaluate((element) => { element.scrollLeft = 0; });
      const initial = await strip.evaluate((element) => ({
        controller: element.getAttribute("data-controller"),
        end: element.classList.contains("is-scrollable-end"),
        mask: getComputedStyle(element).maskImage,
        scrollWidth: element.scrollWidth,
        clientWidth: element.clientWidth,
      }));
      context.diagnostic(`initial: ${JSON.stringify(initial)}`);
      assert.ok(initial.controller.includes("scroll-fade"), JSON.stringify(initial));
      assert.ok(initial.scrollWidth > initial.clientWidth, JSON.stringify(initial));
      assert.ok(initial.end, JSON.stringify(initial));
      assert.ok(initial.mask !== "none", JSON.stringify(initial));

      await strip.evaluate((element) => { element.scrollLeft = element.scrollWidth; });
      await view.page.waitForFunction(() => document.querySelector("#sg-records-sports").classList.contains("is-scrollable-start"));
      const end = await strip.evaluate((element) => ({
        start: element.classList.contains("is-scrollable-start"),
        end: element.classList.contains("is-scrollable-end"),
        mask: getComputedStyle(element).maskImage,
      }));
      context.diagnostic(`end: ${JSON.stringify(end)}`);
      assert.ok(end.start, JSON.stringify(end));
      assert.ok(!end.end, JSON.stringify(end));
      assert.ok(end.mask !== initial.mask, JSON.stringify({ initial, end }));
    } finally {
      await view.close();
    }
  });
});

describe("detail document order and sticky map", () => {
  test("phone and desktop keep details, map and profile in DOM order", async (context) => {
    for (const width of [412, 1280]) {
      const view = await openStyleguide(browser, { language: "fr", width, touch: width < 768 });
      try {
        const order = await view.page.evaluate(() => [...document.querySelector("#sg-detail-segment").children].map((element) => element.className));
        context.diagnostic(`${width}px: ${JSON.stringify(order)}`);
        assert.deepEqual(order, ["allure-detail-before-map", "allure-detail-map", "allure-detail-after-map"]);
      } finally {
        await view.close();
      }
    }
  });

  test("1280px keeps the map panel at the top after scrolling 600px", async (context) => {
    const view = await openStyleguide(browser, { language: "fr", width: 1280 });
    try {
      await view.page.evaluate(() => {
        const panel = document.querySelector("#sg-detail-segment .allure-detail-map-panel");
        window.scrollTo(0, panel.getBoundingClientRect().top + window.scrollY);
      });
      const before = await view.page.evaluate(() => ({
        scrollY,
        mapTop: document.querySelector("#sg-detail-segment .allure-detail-map-panel").getBoundingClientRect().top,
      }));
      await view.page.evaluate(() => window.scrollBy(0, 600));
      const after = await view.page.evaluate(() => {
        const panel = document.querySelector("#sg-detail-segment .allure-detail-map-panel");
        return {
          scrollY,
          mapTop: panel.getBoundingClientRect().top,
          panelPosition: getComputedStyle(panel).position,
          panelTop: getComputedStyle(panel).top,
        };
      });
      context.diagnostic(JSON.stringify({ before, after }));
      assert.ok(Math.abs(after.scrollY - before.scrollY - 600) <= 1, JSON.stringify({ before, after }));
      assert.equal(after.panelPosition, "sticky", JSON.stringify(after));
      assert.ok(Math.abs(after.mapTop - 16) <= 1, JSON.stringify(after));
    } finally {
      await view.close();
    }
  });
});

describe("segment header with context", () => {
  test("412px keeps the icon actions on the title row and metadata below", async (context) => {
    const view = await openStyleguide(browser, { language: "fr", width: 412, touch: true });
    try {
      const result = await view.page.evaluate(() => {
        const header = document.querySelector('[data-styleguide-header-case="segment"] .allure-page-header');
        const box = (element) => {
          const rect = element.getBoundingClientRect();
          return { left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom, width: rect.width, height: rect.height, centerY: rect.top + rect.height / 2 };
        };
        const favorite = [...header.querySelectorAll(".allure-favorite-button")].find((element) => element.getClientRects().length > 0);
        const menu = header.querySelector(".allure-page-header__overflow > button");
        const metadata = header.querySelector(".allure-page-header__metadata");
        const title = header.querySelector(".allure-page-header__title");
        return {
          favoriteCount: header.querySelectorAll(".allure-favorite-button").length,
          favorite: { ...box(favorite), pressed: favorite.getAttribute("aria-pressed") },
          menu: box(menu),
          title: box(title),
          metadata: box(metadata),
          header: box(header),
          actionsClass: header.querySelector(".allure-page-header__actions").className,
          pageScrollWidth: document.documentElement.scrollWidth,
          innerWidth,
        };
      });
      context.diagnostic(JSON.stringify(result));
      assert.equal(result.favoriteCount, 1, JSON.stringify(result));
      assert.ok(Math.abs(result.favorite.centerY - result.menu.centerY) <= 1, JSON.stringify(result));
      assert.ok(Math.abs((result.menu.left - result.favorite.right) - 8) <= 1, JSON.stringify(result));
      assert.ok(Math.abs(result.favorite.top - result.title.top) <= 1, JSON.stringify(result));
      assert.ok(Math.abs(result.menu.right - result.header.right) <= 1, JSON.stringify(result));
      assert.ok(result.metadata.top >= result.title.bottom - 1, JSON.stringify(result));
      assert.ok(result.metadata.width >= result.header.width - 1, JSON.stringify(result));
      assert.ok(result.pageScrollWidth <= result.innerWidth, JSON.stringify(result));

      await view.page.setViewportSize({ width: 800, height: 900 });
      const tablet = await view.page.evaluate(() => {
        const favorites = [...document.querySelectorAll('[data-styleguide-header-case="segment"] .allure-favorite-button')];
        return {
          count: favorites.length,
          visible: favorites.filter((element) => element.getClientRects().length > 0).length,
          labelDisplay: getComputedStyle(favorites[0].querySelector(".allure-favorite-label")).display,
          pressed: favorites[0].getAttribute("aria-pressed"),
        };
      });
      context.diagnostic(`tablet: ${JSON.stringify(tablet)}`);
      assert.equal(tablet.count, 1, JSON.stringify(tablet));
      assert.equal(tablet.visible, 1, JSON.stringify(tablet));
      assert.notEqual(tablet.labelDisplay, "none", JSON.stringify(tablet));
      assert.equal(tablet.pressed, result.favorite.pressed, JSON.stringify({ result, tablet }));
    } finally {
      await view.close();
    }
  });
});

describe("offline map", () => {
  const openOfflineMap = async (options = {}) => {
    const view = await openStyleguide(browser, { language: "fr", width: 1280, ...options });
    await view.page.waitForFunction(() => {
      const element = document.querySelector("#sg-offline-map");
      const controller = element && window.Stimulus?.getControllerForElementAndIdentifier(element, "map");
      return Boolean(controller?.map?.getSource("allure-track"));
    }, null, { timeout: 10_000 });
    return view;
  };

  test("exposes one keyboard region, pans, makes no external request, and releases on Turbo navigation", async () => {
    const view = await openOfflineMap();
    try {
      const initial = await view.page.evaluate(() => {
        const element = document.querySelector("#sg-offline-map");
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "map");
        const region = element.querySelector(".maplibregl-canvas-container");
        const canvas = element.querySelector("canvas");
        return {
          role: region.getAttribute("role"),
          label: region.getAttribute("aria-label"),
          tabindex: region.getAttribute("tabindex"),
          canvasHidden: canvas.getAttribute("aria-hidden"),
          canvasTabindex: canvas.getAttribute("tabindex"),
          canvasRole: canvas.getAttribute("role"),
          center: controller.map.getCenter().toArray(),
        };
      });
      assert.equal(initial.role, "region");
      assert.equal(initial.label, "Carte du parcours");
      assert.equal(initial.tabindex, "0");
      assert.equal(initial.canvasHidden, "true");
      assert.equal(initial.canvasTabindex, null);
      assert.equal(initial.canvasRole, null);

      await view.page.locator("#sg-offline-map .maplibregl-canvas-container").focus();
      await view.page.keyboard.press("ArrowRight");
      await view.page.waitForFunction((center) => {
        const element = document.querySelector("#sg-offline-map");
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "map");
        const current = controller.map.getCenter();
        return Math.abs(current.lng - center[0]) > 0.0001 || Math.abs(current.lat - center[1]) > 0.0001;
      }, initial.center);
      const outline = await view.page.locator("#sg-offline-map .allure-map").evaluate((element) => getComputedStyle(element).outlineStyle);
      assert.notEqual(outline, "none");

      const external = await view.page.evaluate(() => performance.getEntriesByType("resource")
        .map((entry) => entry.name)
        .filter((url) => new URL(url).origin !== location.origin));
      assert.deepEqual(external, []);

      await view.page.evaluate(() => {
        const element = document.querySelector("#sg-offline-map");
        const controller = window.Stimulus.getControllerForElementAndIdentifier(element, "map");
        const map = controller.map;
        const remove = map.remove.bind(map);
        window.__offlineMapRemoved = false;
        map.remove = () => {
          window.__offlineMapRemoved = true;
          return remove();
        };
        window.Turbo.visit("/styleguide?locale=fr#sg-tiles");
      });
      await view.page.waitForURL("**/styleguide?locale=fr*");
      await view.page.waitForFunction(() => window.__offlineMapRemoved === true);
      assert.equal(await view.page.evaluate(() => window.__offlineMapRemoved), true);
      assert.deepEqual(view.problems.filter((problem) => problem.rule === "No page error"), []);
    } finally {
      await view.close();
    }
  });

  test("keeps translated 44px touch controls and dark-theme icons", async () => {
    const view = await openOfflineMap({ width: 360, touch: true });
    try {
      const controls = await view.page.locator("#sg-offline-map .maplibregl-ctrl-group button").evaluateAll((buttons) => buttons.map((button) => {
        const box = button.getBoundingClientRect();
        return { label: button.getAttribute("aria-label"), width: box.width, height: box.height };
      }));
      assert.ok(controls.length >= 3);
      for (const control of controls) {
        assert.ok(control.label, JSON.stringify(control));
        assert.ok(control.width >= 43.5 && control.height >= 43.5, JSON.stringify(control));
      }
      const labels = await view.page.locator("#sg-offline-map").evaluate((element) => Object.values(JSON.parse(element.dataset.mapLocaleValue)));
      for (const control of controls) assert.ok(labels.includes(control.label), JSON.stringify({ control, labels }));

      await view.page.evaluate(() => {
        document.documentElement.dataset.bsTheme = "dark";
        window.dispatchEvent(new CustomEvent("allure:theme-changed", { detail: { theme: "dark" } }));
      });
      await view.page.waitForFunction(() => document.querySelector("#sg-offline-map .allure-map")?.dataset.bsTheme === "dark");
      const dark = await view.page.locator("#sg-offline-map .maplibregl-ctrl-group").first().evaluate((group) => {
        const canvas = document.createElement("canvas");
        canvas.width = canvas.height = 1;
        const context = canvas.getContext("2d", { willReadFrequently: true });
        const rgb = (color) => {
          context.clearRect(0, 0, 1, 1);
          context.fillStyle = "#010203";
          context.fillStyle = color;
          context.fillRect(0, 0, 1, 1);
          return [...context.getImageData(0, 0, 1, 1).data].slice(0, 3);
        };
        const luminance = (value) => {
          const channels = value.map((channel) => {
            const part = channel / 255;
            return part <= 0.04045 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4;
          });
          return channels.reduce((sum, channel, index) => sum + channel * [ 0.2126, 0.7152, 0.0722 ][index], 0);
        };
        const background = rgb(getComputedStyle(group).backgroundColor);
        const filter = getComputedStyle(group.querySelector(".maplibregl-ctrl-icon")).filter;
        // MapLibre's icons are #333; the dark rule inverts them to #ccc.
        const foreground = filter.includes("invert(1)") ? [ 204, 204, 204 ] : [ 51, 51, 51 ];
        const values = [ luminance(background), luminance(foreground) ].sort((a, b) => a - b);
        return { background, filter, contrast: (values[1] + 0.05) / (values[0] + 0.05) };
      });
      assert.notEqual(dark.background.join(","), "255,255,255");
      assert.match(dark.filter, /invert\(1\)/);
      assert.ok(dark.contrast >= 3, JSON.stringify(dark));
      assert.deepEqual(view.problems.filter((problem) => problem.rule === "No page error"), []);
    } finally {
      await view.close();
    }
  });
});

describe("validation summary", () => {
  test("aligns an outside marker with a wrapped block link and keeps its touch area", async () => {
    const view = await openStyleguide(browser, { language: "de", width: 375, touch: true });
    const result = await view.page.evaluate(() => {
      const item = document.querySelector("#sg-fields .form-errors-list li");
      const link = item.querySelector("a");
      link.textContent = "Benutzername muss ausgefüllt werden, weil es leer ist";
      const itemBox = item.getBoundingClientRect();
      const linkBox = link.getBoundingClientRect();
      const range = document.createRange();
      range.selectNodeContents(link);

      return {
        markerPosition: getComputedStyle(item).listStylePosition,
        display: getComputedStyle(link).display,
        itemTop: itemBox.top,
        linkTop: linkBox.top,
        itemHeight: itemBox.height,
        linkHeight: linkBox.height,
        lines: range.getClientRects().length,
      };
    });

    assert.ok(result.lines >= 2, `expected a wrapped message: ${JSON.stringify(result)}`);
    assert.ok(
      Math.abs(result.itemTop - result.linkTop) <= 2 && result.itemHeight <= result.linkHeight + 2,
      `wrapped block geometry: ${JSON.stringify(result)}`
    );
    assert.equal(result.markerPosition, "outside");
    assert.equal(result.display, "block");

    const touch = await touchTargets(view.page, { within: "#sg-fields" });
    assert.deepEqual(touch.filter((violation) => violation.selector.includes("alert-link")), []);
    await view.close();
  });
});

async function stackedHeaderMeasurements(page) {
  return page.evaluate(() => {
    const header = document.querySelector("#sg-stacked-card-header > .card-header");
    const title = header.querySelector(":scope > :first-child");
    const actions = header.querySelector(":scope > .card-actions");
    const select = actions.querySelector("select.form-select");
    const arrows = [...actions.querySelectorAll("button.hub-touch-target")];
    const box = (element) => {
      const rect = element.getBoundingClientRect();
      return {
        left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom,
        width: rect.width, height: rect.height, centerY: rect.top + rect.height / 2,
      };
    };
    const headerBox = header.getBoundingClientRect();
    const headerStyle = getComputedStyle(header);
    const innerLeft = headerBox.left + Number.parseFloat(headerStyle.borderLeftWidth) + Number.parseFloat(headerStyle.paddingLeft);
    const innerRight = headerBox.right - Number.parseFloat(headerStyle.borderRightWidth) - Number.parseFloat(headerStyle.paddingRight);
    const titleBox = box(title);
    const actionsBox = box(actions);
    const selectBox = box(select);
    const arrowBoxes = arrows.map(box);
    const lastArrow = arrowBoxes.at(-1);
    const round = (value) => Math.round(value * 100) / 100;

    return {
      controlsLeftDelta: round(Math.abs(actionsBox.left - titleBox.left)),
      titleControlsGap: round(actionsBox.top - titleBox.bottom),
      selectArrowsSameLine: arrowBoxes.every((arrow) => Math.abs(arrow.centerY - selectBox.centerY) <= 1),
      lastArrowRightDelta: round(Math.abs(innerRight - lastArrow.right)),
      titleControlsCenterDelta: round(Math.abs(titleBox.centerY - actionsBox.centerY)),
      titleControlsOverlap: titleBox.top < actionsBox.bottom && actionsBox.top < titleBox.bottom,
      title: titleBox,
      actions: actionsBox,
      select: selectBox,
      arrows: arrowBoxes,
      innerLeft,
      innerRight,
    };
  });
}

describe("right-aligned card header actions", () => {
  test("keeps text buttons together and right aligned at phone widths", async (context) => {
    for (const language of ["fr", "de"]) {
      for (const width of [360, 390, 412]) {
        const view = await openStyleguide(browser, { language, width, touch: true });
        try {
          const result = await view.page.evaluate(() => {
            const card = document.querySelector("#sg-actions-right-card-header");
            const header = card.querySelector(".card-header");
            const title = header.querySelector(".card-title");
            const actions = header.querySelector(".card-actions");
            const buttons = [...actions.querySelectorAll("button")];
            const cardBox = card.getBoundingClientRect();
            const actionsBox = actions.getBoundingClientRect();
            const range = document.createRange();
            range.selectNodeContents(title);

            return {
              buttonTops: buttons.map((button) => button.getBoundingClientRect().top),
              buttons: buttons.map((button) => {
                const box = button.getBoundingClientRect();
                return { left: box.left, right: box.right, top: box.top, width: box.width, height: box.height };
              }),
              cardRight: cardBox.right,
              actionsRight: actionsBox.right,
              expectedRight: cardBox.right - 13,
              titleLines: new Set([...range.getClientRects()].map((rect) => rect.top)).size,
              pageScrollWidth: document.documentElement.scrollWidth,
              innerWidth,
            };
          });
          const where = `${language} ${width}px`;
          context.diagnostic(`${where}: ${JSON.stringify(result)}`);

          assert.ok(
            result.buttonTops.every((top) => Math.abs(top - result.buttonTops[0]) <= 1),
            `${where}: buttons do not share a line: ${JSON.stringify(result)}`
          );
          assert.ok(
            Math.abs(result.actionsRight - result.expectedRight) <= 2,
            `${where}: actions are not right aligned: ${JSON.stringify(result)}`
          );
          assert.equal(result.titleLines, 1, `${where}: title wraps: ${JSON.stringify(result)}`);
          assert.ok(result.pageScrollWidth <= result.innerWidth, `${where}: sideways scroll: ${JSON.stringify(result)}`);
        } finally {
          await view.close();
        }
      }
    }
  });
});

describe("inline alerts", () => {
  test("keeps icons, wrapped text and dismissal readable at 360 px", async (context) => {
    for (const theme of ["light", "dark"]) {
      const view = await openStyleguide(browser, { language: "fr", width: 360, touch: true });
      try {
        await setTheme(view.page, theme);
        const result = await view.page.evaluate(() => {
          const rectBox = (rect) => ({ left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom, width: rect.width, height: rect.height });
          const box = (element) => rectBox(element.getBoundingClientRect());
          const textLines = (element) => {
            const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
            const lines = [];
            let node;
            while ((node = walker.nextNode())) {
              if (!node.textContent.trim()) continue;
              const range = document.createRange();
              range.selectNodeContents(node);
              lines.push(...[...range.getClientRects()].map(rectBox));
            }
            return lines.sort((a, b) => a.top - b.top || a.left - b.left);
          };
          const linkMetrics = (content, link) => {
            const linkBox = box(link);
            const previous = link.previousSibling;
            let previousWordRight = null;
            let whitespaceWidth = 0;
            let opensLine = false;
            if (previous?.nodeType === Node.TEXT_NODE) {
              const text = previous.textContent;
              const trimmed = text.replace(/\s+$/, "");
              const wordRange = document.createRange();
              wordRange.setStart(previous, 0);
              wordRange.setEnd(previous, trimmed.length);
              const wordRects = [...wordRange.getClientRects()];
              previousWordRight = wordRects.at(-1)?.right ?? null;
              const spaceRange = document.createRange();
              spaceRange.setStart(previous, trimmed.length);
              spaceRange.setEnd(previous, text.length);
              whitespaceWidth = [...spaceRange.getClientRects()].reduce((sum, rect) => sum + rect.width, 0);
              opensLine = wordRects.length > 0 && linkBox.top > wordRects.at(-1).top + 1;
            }
            return {
              box: linkBox,
              previousWordRight,
              whitespaceWidth,
              opensLine,
              contentLeft: box(content).left,
              marginLeft: getComputedStyle(link).marginLeft,
              touchHeight: Number.parseFloat(getComputedStyle(link, "::before").height),
            };
          };
          const alerts = [...document.querySelectorAll("#sg-alerts .alert")].map((alert) => {
            const icon = alert.querySelector(".alert-icon");
            const content = alert.querySelector(":scope > div");
            const close = alert.querySelector(":scope > .btn-close");
            return {
              icon: icon ? box(icon) : null,
              fontSize: icon ? getComputedStyle(icon).fontSize : null,
              beforeFontSize: icon ? getComputedStyle(icon, "::before").fontSize : null,
              content: box(content),
              lines: textLines(content),
              close: close ? box(close) : null,
              links: [...alert.querySelectorAll(".alert-link")].map((link) => linkMetrics(content, link)),
              linkDecorations: [...alert.querySelectorAll(".alert-link")].map((link) => getComputedStyle(link).textDecorationLine),
              buttonLinks: [...alert.querySelectorAll("a.btn, button.btn")].map((button) => ({
                alertLink: button.classList.contains("alert-link"),
                color: getComputedStyle(button).color,
              })),
            };
          });
          const long = document.querySelector("#sg-alert-long");
          const longContent = long.querySelector(":scope > div");

          return {
            alerts,
            longLines: textLines(longContent),
          };
        });
        context.diagnostic(`${theme}: ${JSON.stringify(result)}`);

        for (const alert of result.alerts) {
          assert.ok(alert.icon, `${theme}: missing alert icon`);
          assert.ok(alert.lines.length > 0, `${theme}: missing alert text`);
          assert.ok(alert.icon.right <= alert.lines[0].left + 1,
            `${theme}: icon and text are not side by side: ${JSON.stringify(alert)}`);
          assert.ok(Math.abs(alert.icon.width - 20) <= 0.5 && Math.abs(alert.icon.height - 20) <= 0.5,
            `${theme}: icon is not 20 px: ${JSON.stringify(alert.icon)}`);
          const gap = alert.lines[0].left - alert.icon.right;
          assert.ok(gap >= 8 && gap <= 12, `${theme}: icon gap is ${gap}px: ${JSON.stringify(alert)}`);
          const centreDelta = Math.abs((alert.icon.top + alert.icon.height / 2) - (alert.lines[0].top + alert.lines[0].height / 2));
          assert.ok(centreDelta <= 2, `${theme}: icon is not centred on the first line: ${JSON.stringify(alert)}`);
          assert.equal(alert.fontSize, "20px", `${theme}: icon font-size is wrong: ${JSON.stringify(alert)}`);
          assert.equal(alert.beforeFontSize, "20px", `${theme}: icon ::before font-size is wrong: ${JSON.stringify(alert)}`);
          for (const link of alert.links) {
            assert.ok(link.touchHeight >= 44, `${theme}: link lost its vertical touch area: ${JSON.stringify(link)}`);
            assert.equal(link.marginLeft, "0px", `${theme}: alert link has inline margin: ${JSON.stringify(link)}`);
            if (link.opensLine) {
              assert.ok(Math.abs(link.box.left - link.contentLeft) <= 1,
                `${theme}: line-opening link is indented: ${JSON.stringify(link)}`);
            } else if (link.previousWordRight !== null) {
              const gap = link.box.left - link.previousWordRight;
              assert.ok(Math.abs(gap - link.whitespaceWidth) <= 1,
                `${theme}: link does not have one ordinary space: ${JSON.stringify(link)}`);
            }
          }
          assert.ok(alert.linkDecorations.every((decoration) => decoration.includes("underline")),
            `${theme}: alert link is not underlined: ${JSON.stringify(alert.linkDecorations)}`);
          assert.ok(alert.buttonLinks.every((button) => !button.alertLink),
            `${theme}: button carries alert-link: ${JSON.stringify(alert.buttonLinks)}`);
          if (alert.close) {
            const overlaps = alert.lines.some((line) => line.right > alert.close.left && line.left < alert.close.right &&
              line.top < alert.close.bottom && line.bottom > alert.close.top);
            assert.equal(overlaps, false, `${theme}: text goes under the close button: ${JSON.stringify(alert)}`);
          }
        }

        assert.ok(result.longLines.length >= 2, `${theme}: long alert did not wrap: ${JSON.stringify(result.longLines)}`);
        assert.ok(Math.abs(result.longLines[0].left - result.longLines[1].left) <= 2,
          `${theme}: second line is not aligned with the first: ${JSON.stringify(result.longLines)}`);

        const contrast = await applyExceptions(view.page, await colourContrast(view.page), exceptions, view);
        assert.deepEqual(contrast.kept, [], `${theme}: ${JSON.stringify(contrast.kept)}`);
      } finally {
        await view.close();
      }
    }
  });
});

describe("alert link flow", () => {
  test("keeps line-opening links at the text edge and one space after words", async () => {
    const view = await openStyleguide(browser, { language: "fr", width: 412, touch: true });
    try {
      const result = await view.page.evaluate(() => {
        const metrics = (selector) => {
          const alert = document.querySelector(selector);
          const content = alert.querySelector(":scope > div");
          const link = alert.querySelector(".alert-link");
          const linkBox = link.getBoundingClientRect();
          const contentBox = content.getBoundingClientRect();
          const previous = link.previousSibling;
          const text = previous.textContent;
          const trimmed = text.replace(/\s+$/, "");
          const wordRange = document.createRange();
          wordRange.setStart(previous, 0);
          wordRange.setEnd(previous, trimmed.length);
          const wordRects = [...wordRange.getClientRects()];
          const spaceRange = document.createRange();
          spaceRange.setStart(previous, trimmed.length);
          spaceRange.setEnd(previous, text.length);
          return {
            opensLine: wordRects.length > 0 && linkBox.top > wordRects.at(-1).top + 1,
            linkLeft: linkBox.left,
            contentLeft: contentBox.left,
            previousWordRight: wordRects.at(-1)?.right ?? null,
            whitespaceWidth: [...spaceRange.getClientRects()].reduce((sum, rect) => sum + rect.width, 0),
            marginLeft: getComputedStyle(link).marginLeft,
            touchHeight: Number.parseFloat(getComputedStyle(link, "::before").height),
          };
        };
        return { start: metrics("#sg-alert-link-start"), inline: metrics("#sg-alert-link-inline") };
      });

      assert.equal(result.start.opensLine, true, JSON.stringify(result.start));
      assert.ok(Math.abs(result.start.linkLeft - result.start.contentLeft) <= 1, JSON.stringify(result.start));
      assert.equal(result.start.marginLeft, "0px", JSON.stringify(result.start));
      assert.ok(result.start.touchHeight >= 44, JSON.stringify(result.start));
      assert.equal(result.inline.opensLine, false, JSON.stringify(result.inline));
      const gap = result.inline.linkLeft - result.inline.previousWordRight;
      assert.ok(Math.abs(gap - result.inline.whitespaceWidth) <= 1, JSON.stringify(result.inline));
      assert.equal(result.inline.marginLeft, "0px", JSON.stringify(result.inline));
      assert.ok(result.inline.touchHeight >= 44, JSON.stringify(result.inline));
    } finally {
      await view.close();
    }
  });
});

describe("alert buttons", () => {
  test("keeps a sentence and button side by side without changing the button colour", async () => {
    const view = await openStyleguide(browser, { language: "fr", width: 1280 });
    try {
      const wide = await view.page.evaluate(() => {
        const rect = (element) => {
          const box = element.getBoundingClientRect();
          return { left: box.left, right: box.right, top: box.top, bottom: box.bottom, width: box.width, height: box.height };
        };
        const alert = document.querySelector("#sg-alert-button-sample .alert");
        const content = alert.querySelector(":scope > div");
        const sentence = content.querySelector("span");
        const button = content.querySelector(".btn");
        const reference = document.querySelector("#sg-alert-button-reference");
        return {
          sentence: rect(sentence),
          button: rect(button),
          buttonColor: getComputedStyle(button).color,
          referenceColor: getComputedStyle(reference).color,
          alertLink: button.classList.contains("alert-link"),
          pageScrollWidth: document.documentElement.scrollWidth,
          innerWidth,
        };
      });

      assert.ok(wide.sentence.right <= wide.button.left + 1, JSON.stringify(wide));
      const sentenceCentre = wide.sentence.top + wide.sentence.height / 2;
      const buttonCentre = wide.button.top + wide.button.height / 2;
      assert.ok(Math.abs(sentenceCentre - buttonCentre) <= 2, JSON.stringify(wide));
      assert.equal(wide.buttonColor, wide.referenceColor, JSON.stringify(wide));
      assert.equal(wide.alertLink, false, JSON.stringify(wide));
      assert.ok(wide.pageScrollWidth <= wide.innerWidth, JSON.stringify(wide));

      await view.page.setViewportSize({ width: 360, height: 915 });
      const narrow = await view.page.evaluate(() => ({ pageScrollWidth: document.documentElement.scrollWidth, innerWidth }));
      assert.ok(narrow.pageScrollWidth <= narrow.innerWidth, JSON.stringify(narrow));
    } finally {
      await view.close();
    }
  });
});

describe("stacked card headers", () => {
  for (const language of ["fr", "de"]) {
    test(`phone controls align and share a line in ${language}`, async (context) => {
      const view = await openStyleguide(browser, { language, width: 375 });
      try {
        const measure = await stackedHeaderMeasurements(view.page);
        assert.ok(measure.controlsLeftDelta <= 1, JSON.stringify(measure));
        assert.ok(measure.titleControlsGap >= 8, JSON.stringify(measure));
        assert.ok(measure.selectArrowsSameLine, JSON.stringify(measure));
        assert.ok(measure.lastArrowRightDelta <= 1, JSON.stringify(measure));
        context.diagnostic(JSON.stringify(measure));
      } finally {
        await view.close();
      }
    });

    test(`desktop title and controls share a line in ${language}`, async (context) => {
      const view = await openStyleguide(browser, { language, width: 1440 });
      try {
        const measure = await stackedHeaderMeasurements(view.page);
        assert.ok(measure.titleControlsCenterDelta <= 1, JSON.stringify(measure));
        context.diagnostic(JSON.stringify(measure));
      } finally {
        await view.close();
      }
    });
  }
});

// Each rule must be able to fail: break the loaded page and expect that very
// rule to report it.
describe("a broken page is reported", () => {
  let view;
  const load = async (width = 375, language = "fr") => {
    await view?.close();
    view = await openStyleguide(browser, { language, width });
  };
  const rule = (name) => [...layoutRules, ...pageRules, ...screenRules]
    .find((candidate) => candidate.name === name);
  // The styleguide's own markup is clean; a product component waiting for its
  // fix stays excused by spec/browser/exceptions.js.
  const clean = async (name) => {
    const applied = await applyExceptions(view.page, await rule(name).check(view.page), exceptions, view);
    assert.deepEqual(applied.kept, []);
  };
  const tile = (name) => `#sg-tiles [data-styleguide-tile-case="${name}"] .allure-metric-tile`;

  after(async () => {
    await view?.close();
  });

  const styles = {
    "Nothing is cut": `${tile("long_text")} dd.allure-metric-value { white-space: nowrap; font-size: 2rem; }`,
    "Values aligned": `${tile("alignment")}:first-child dd.allure-metric-value { padding-bottom: 8px; }`,
    "Equal heights": `${tile("alignment")}:first-child { display: block; align-self: start; }`,
    "Unit attached": `${tile("normal")} dd.allure-metric-value > small { display: block; }`,
    "No cut inside a word": `${tile("text_value")} dd.allure-metric-value { width: 2.5em; word-break: break-all; }`,
    "One line between two parts": "#sg-border-top > .list-group { border-bottom: 2px solid #f00 !important; }",
    "Card stands out from the page": "body, .page, .page-wrapper { background: #fbfbfb !important; }",
    "Card edge is visible": ".card { border-color: rgb(0 0 0 / 8%) !important; }",
    "Field edge is visible": "#sg-field-text { border-color: #ccc !important; }",
    "Nothing scrolls sideways":
      "#sg-tables .allure-fit--wide > .allure-fit-table { display: block !important; } " +
      "#sg-tables .allure-fit--wide > .allure-fit-table table { min-width: 60rem; }",
    "No text is cut": "#sg-section-hub .settings-hub .list-group-item:nth-child(2) .badge { width: 32px; }",
  };

  for (const [name, content] of Object.entries(styles)) {
    test(name, async (context) => {
      await load();
      await clean(name);

      await view.page.addStyleTag({ content });
      const applied = await applyExceptions(view.page, await rule(name).check(view.page), exceptions, view);
      const violations = applied.kept;

      assert.ok(violations.length > 0, `${name} reported nothing`);
      assert.equal(violations[0].rule, name);
      context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
    });
  }

  test("Field edge is visible, switch off included", async (context) => {
    await load();
    await view.page.addStyleTag({ content: "#sg-fields .form-switch > input:not(:checked) { background-color: #ccc !important; }" });

    const violations = await rule("Field edge is visible").check(view.page);

    assert.ok(violations.some((violation) => violation.measured.endsWith("track against what surrounds it")), "the switch was not reported");
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  test("No word is broken", async (context) => {
    await load(375, "de");
    await clean("No word is broken");

    await view.page.addStyleTag({
      content: '#sg-page-headers [data-styleguide-header-case="long_word"] .allure-page-header__main { min-width: 0 !important; } ' +
        '#sg-page-headers [data-styleguide-header-case="long_word"] .page-title { overflow-wrap: anywhere !important; hyphens: none !important; }',
    });
    const violations = await rule("No word is broken").check(view.page);

    assert.ok(violations.length > 0, "No word is broken reported nothing");
    assert.equal(violations[0].rule, "No word is broken");
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  test("No duplicate id", async (context) => {
    await load();
    await view.page.evaluate(() => document.body.append(Object.assign(document.createElement("div"), { id: "sg-tiles" })));

    const violations = await rule("No duplicate id").check(view.page);

    assert.deepEqual(violations.map((violation) => violation.selector), ['[id="sg-tiles"]']);
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  const events = {
    "No console error": (page) => page.evaluate(() => console.error("broken on purpose")),
    "No page error": (page) => page.evaluate(() => {
      setTimeout(() => {
        throw new Error("broken on purpose");
      });
    }),
    "No failed response": (page) => page.evaluate(() => {
      document.body.append(Object.assign(document.createElement("img"), { src: "/browser-checks-missing.png", alt: "" }));
    }),
  };

  for (const [name, breakPage] of Object.entries(events)) {
    test(name, async (context) => {
      await load();
      assert.deepEqual(view.problems, []);

      await breakPage(view.page);
      // The browser reports these as events: wait for one, however slow the server.
      const reported = () => view.problems.filter((violation) => violation.rule === name);
      for (let waited = 0; waited < 10_000 && reported().length === 0; waited += 100) await view.page.waitForTimeout(100);
      const violations = reported();

      assert.ok(violations.length > 0, `${name} reported nothing`);
      context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
    });
  }

  test("Accessibility", async (context) => {
    await load();
    await view.page.evaluate(() => document.querySelector("#sg-tiles").append(document.createElement("button")));

    const violations = await accessibility(view.page);

    assert.ok(violations.some((violation) => violation.id === "button-name"), "axe reported nothing");
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  test("Colour contrast", async (context) => {
    await load();
    assert.deepEqual(await colourContrast(view.page), []);

    await view.page.addStyleTag({ content: "#sg-cards .card-footer { color: #bbb !important; }" });
    const violations = await colourContrast(view.page);

    assert.ok(violations.length > 0, "Colour contrast reported nothing");
    assert.equal(violations[0].rule, "Colour contrast");
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  // axe leaves a single character aside unless told otherwise.
  test("Colour contrast, a single character", async (context) => {
    // The sport chips show from `md` up.
    await load(1440);
    assert.deepEqual(await colourContrast(view.page), []);

    const count = "#sg-sport-filter label:last-of-type .allure-sport-filter__count";
    assert.equal((await view.page.textContent(count)).trim().length, 1);
    await view.page.addStyleTag({ content: `${count} { color: #bbb !important; }` });
    const violations = await colourContrast(view.page);

    assert.ok(violations.length > 0, "Colour contrast reported nothing");
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  const touch = async () => {
    await view?.close();
    view = await openStyleguide(browser, { language: "fr", width: TOUCH_WIDTH, touch: true });
  };
  const button = "#sg-buttons .btn-list > .btn-outline-secondary";
  const about = (selector) => touchTargets(view.page, { within: selector });

  test("Touch target, a control that is too small", async (context) => {
    await touch();
    assert.deepEqual(await about("#sg-buttons"), []);

    await view.page.addStyleTag({ content: `${button} { min-height: 0 !important; height: 30px; }` });
    const violations = await about("#sg-buttons");

    assert.ok(violations.some((violation) => violation.measured.endsWith("answers")), "Touch target reported nothing");
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  test("Touch target, an area that covers its neighbour", async (context) => {
    await touch();
    assert.deepEqual(await about("#sg-buttons"), []);

    await view.page.addStyleTag({
      content: `${button} { position: relative; } ${button}::before { content: ""; position: absolute; inset: -60px; }`,
    });
    const violations = await about("#sg-buttons");

    assert.ok(violations.some((violation) => violation.measured.startsWith("its visible box")), "Touch target reported nothing");
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });

  test("No stale exception", async (context) => {
    await load();
    const stale = { rule: "button-name", selector: "#sg-tiles button", reason: "nothing matches it" };

    const { used } = await applyExceptions(view.page, await accessibility(view.page), [stale], view);
    const violations = unusedExceptions([stale], new Set(used));

    assert.deepEqual(violations.map((violation) => violation.selector), [stale.selector]);
    context.diagnostic(`${violations[0].selector} | ${violations[0].measured}`);
  });
});
