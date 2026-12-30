// The keyboard on the styleguide (DESIGN.md §22). Run it through
// script/browser-checks, which serves the application.
import assert from "node:assert/strict";
import { after, before, describe, test } from "node:test";
import exceptions from "./exceptions.js";
import { assertClean } from "./support/assert.js";
import { launchBrowser, openStyleguide } from "./support/browser.js";
import {
  arrowKeys, DIALOGS, dialogScenario, foldedTab, foldedTabs, oneTabStop, RULES, tabState, walkThePage,
} from "./support/keyboard.js";
import { applyExceptions, unusedExceptions } from "./support/rules.js";

const LANGUAGE = "fr";
const WIDTHS = [375, 1440];

let browser;

before(async () => {
  browser = await launchBrowser();
});

after(async () => {
  await browser?.close();
});

const open = (width) => openStyleguide(browser, { language: LANGUAGE, width });

describe("the keyboard", () => {
  const found = [];
  const notes = [];
  const used = new Set();

  before(async () => {
    for (const width of WIDTHS) {
      let view;
      const record = async (violations) => {
        const result = await applyExceptions(view.page, violations, exceptions, view);
        result.used.forEach((entry) => used.add(entry));
        found.push(...result.kept.map((violation) => ({ language: LANGUAGE, width, theme: "light", ...violation })));
      };
      // A fresh page for each scenario: none starts where another one ended.
      const scenario = async (run) => {
        view = await open(width);
        await run(view.page);
        await record(view.problems);
        await view.close();
      };

      for (const dialog of DIALOGS) {
        await scenario(async (page) => record(await dialogScenario(page, dialog)));
      }
      await scenario(async (page) => {
        // With a single visible tab the arrows have nowhere to go.
        const visible = (await tabState(page)).tabs.filter((tab) => tab.visible).length;
        assert.ok(visible > 1, `only ${visible} visible tab at ${width}px`);
        notes.push(`${width}px: arrows through ${visible} visible tab(s)`);
        await record(await oneTabStop(page));
        await record(await arrowKeys(page));
        await record(await oneTabStop(page));
      });
      await scenario(async (page) => {
        const folded = (await foldedTabs(page)).length;
        if (folded === 0) {
          // Nothing to choose in « Plus »: a phone must never get here.
          assert.ok(width > 375, "expected folded tabs at 375px");
          notes.push(`${width}px: all the tabs fit, so there is no folded tab to choose`);
          return;
        }
        notes.push(`${width}px: ${folded} folded tab(s)`);
        await record(await foldedTab(page));
        await record(await oneTabStop(page));
      });
      await scenario(async (page) => {
        const { violations, stops } = await walkThePage(page);
        notes.push(`${width}px: ${stops} Tab stops walked`);
        // A walk that ends early proves nothing about the rest of the guide.
        assert.ok(stops > 40, `only ${stops} Tab stops at ${width}px`);
        await record(violations);
      });
    }
  });

  test("covers folded and unfolded tabs and the whole page", (context) => {
    notes.forEach((note) => context.diagnostic(note));
  });

  for (const name of Object.values(RULES)) {
    test(name, () => assertClean(found.filter((violation) => violation.rule === name)));
  }

  // The other entries belong to styleguide_test.js.
  test("No stale keyboard exception", () => {
    assertClean(unusedExceptions(exceptions.filter((entry) => Object.values(RULES).includes(entry.rule)), used));
  });

  test("Clean page while the keys are pressed", () => {
    assertClean(found.filter((violation) => !Object.values(RULES).includes(violation.rule)));
  });
});

describe("the confirmation tone", () => {
  test("red, then primary, then red again", async () => {
    const view = await open(375);
    try {
      const { page } = view;
      const submit = page.locator("#confirm-modal [data-confirm-target='submit']");
      const tone = () => submit.evaluate((button) => ({
        danger: button.classList.contains("btn-danger"),
        primary: button.classList.contains("btn-primary"),
      }));
      const openDialog = async (selector) => {
        await page.locator(selector).click();
        await page.waitForFunction(() => {
          const modal = document.querySelector("#confirm-modal");
          return modal.classList.contains("show") && modal.contains(document.activeElement);
        });
        return tone();
      };
      const closeDialog = async () => {
        await page.keyboard.press("Escape");
        await page.waitForFunction(() => getComputedStyle(document.querySelector("#confirm-modal")).display === "none");
      };
      const danger = "#sg-modal form:not([data-confirm-tone]) button";
      const primary = "#sg-modal form[data-confirm-tone='primary'] button";

      assert.deepEqual(await openDialog(danger), { danger: true, primary: false });
      await closeDialog();
      assert.deepEqual(await openDialog(primary), { danger: false, primary: true });
      await closeDialog();
      assert.deepEqual(await openDialog(danger), { danger: true, primary: false });
      await closeDialog();
    } finally {
      await view.close();
    }
  });
});

// Each scenario must be able to fail: break the loaded page and expect it to be
// reported.
describe("a broken keyboard is reported", () => {
  let view;
  const load = async () => {
    await view?.close();
    view = await open(375);
    return view.page;
  };
  // `broken` names the element broken on purpose: the guide's recorded defects
  // must not make a test pass.
  const expectReport = (context, violations, rule, broken) => {
    const reported = violations.find((violation) =>
      violation.rule === rule && `${violation.selector} ${violation.measured}`.includes(broken));

    assert.ok(reported, `${rule} reported nothing about ${broken}: ${JSON.stringify(violations)}`);
    context.diagnostic(`${reported.selector} | ${reported.measured}`);
  };

  after(async () => {
    await view?.close();
  });

  const dialogs = {
    // The focus is dropped once the dialog is shown.
    [RULES.dialogOpens]: () => document.addEventListener("shown.bs.modal", () => document.activeElement.blur()),
    // The controller never hears Tab, so the focus walks out of the dialog.
    [RULES.dialogKeeps]: () => window.addEventListener("keydown", (event) => {
      if (event.key === "Tab") event.stopImmediatePropagation();
    }, true),
    // The trigger is replaced while the dialog is open: there is nothing left
    // to give the focus back to.
    [RULES.dialogReturns]: () => document.addEventListener("shown.bs.modal", () => {
      const trigger = document.querySelector("#sg-modal button");
      trigger.replaceWith(trigger.cloneNode(true));
    }),
  };

  for (const [name, breakPage] of Object.entries(dialogs)) {
    test(name, async (context) => {
      const page = await load();
      await page.evaluate(breakPage);

      expectReport(context, await dialogScenario(page, DIALOGS[0]), name, name === RULES.dialogReturns ? "#sg-modal" : "#confirm-modal");
    });
  }

  test(RULES.oneStop, async (context) => {
    const page = await load();
    await page.evaluate(() => {
      document.querySelectorAll("#sg-analysis-tabs [role=tab]").forEach((tab) => tab.setAttribute("tabindex", "0"));
    });

    expectReport(context, await oneTabStop(page), RULES.oneStop, "workout-laps-tab-");
  });

  test(RULES.arrows, async (context) => {
    const page = await load();
    await page.evaluate(() => window.addEventListener("keydown", (event) => {
      if (event.key === "ArrowRight") event.stopImmediatePropagation();
    }, true));

    expectReport(context, await arrowKeys(page), RULES.arrows, "after ArrowRight");
  });

  // The regression that reached main: the Tab stop followed the selected tab
  // alone, so choosing a folded one left every visible tab at -1.
  test(RULES.folded, async (context) => {
    const page = await load();
    await page.evaluate(() => {
      const tabs = [...document.querySelectorAll("#sg-analysis-tabs [role=tab]")];
      const regress = () => tabs.forEach((tab) => {
        const index = tab.getAttribute("aria-selected") === "true" ? "0" : "-1";
        if (tab.getAttribute("tabindex") !== index) tab.setAttribute("tabindex", index);
      });
      tabs.forEach((tab) => new MutationObserver(regress).observe(tab, { attributes: true }));
    });

    expectReport(context, await foldedTab(page), RULES.folded, "after Shift+Tab");
    expectReport(context, await oneTabStop(page), RULES.oneStop, "(folded)");
  });

  const walks = {
    [RULES.order]: (page) => page.evaluate(() => {
      document.querySelector("#sg-toasts button").setAttribute("tabindex", "1");
    }),
    [RULES.visible]: (page) => page.evaluate(() => {
      const button = Object.assign(document.createElement("button"), { textContent: "unseen" });
      button.style.opacity = "0";
      document.querySelector("#sg-toasts .card-body").append(button);
    }),
    [RULES.indicator]: (page) => page.addStyleTag({
      content: "#sg-toasts button, #sg-toasts button:focus-visible { all: unset !important; }",
    }),
  };

  for (const [name, breakPage] of Object.entries(walks)) {
    test(name, async (context) => {
      const page = await load();
      await breakPage(page);

      expectReport(context, (await walkThePage(page)).violations, name, "#sg-toasts");
    });
  }
});
