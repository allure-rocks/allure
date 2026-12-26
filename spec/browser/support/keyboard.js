// The keyboard scenarios of DESIGN.md §22. Each presses real keys and returns
// its violations as { rule, selector, measured, expected }, as the rules of
// rules.js do. `focus()` only ever places the keyboard before the step tested.

const TIMEOUT = 3_000;

export const RULES = {
  dialogOpens: "Dialog takes the focus",
  dialogKeeps: "Dialog keeps the focus",
  dialogReturns: "Dialog returns the focus",
  oneStop: "One tab stop",
  arrows: "Arrows move through the tabs",
  folded: "Folded tab keeps the tabs reachable",
  order: "Tab follows the document",
  visible: "Tab stop is visible",
  indicator: "Focus is shown",
};

export const DIALOGS = [
  { trigger: "#sg-modal button", dialog: "#confirm-modal" },
  { trigger: "#sg-unsaved-changes button", dialog: "#unsaved-changes-modal" },
];

const CARD = "#sg-analysis-tabs .allure-analysis-card";
const MORE = "#workout-laps-more";

const violation = (rule, selector, measured, expected) => ({ rule, selector, measured, expected });

const reaches = (page, check, argument) =>
  page.waitForFunction(check, argument, { timeout: TIMEOUT }).then(() => true, () => false);

const focused = (page) => page.evaluate(() => (
  document.activeElement && document.activeElement !== document.body
    ? window.allureDescribe(document.activeElement)
    : "nothing"
));

// Dialogs (DESIGN.md §§10.9, 10.10, 18.2).

export async function dialogScenario(page, { trigger, dialog }) {
  await page.focus(trigger);
  await page.keyboard.press("Enter");
  const inside = await reaches(page, (selector) => {
    const modal = document.querySelector(selector);
    return modal.classList.contains("show") && modal.contains(document.activeElement);
  }, dialog);
  if (!inside) {
    return [violation(RULES.dialogOpens, dialog, `after Enter on ${trigger}, focus on ${await focused(page)}`,
      "the dialog open with the focus inside")];
  }

  const found = [...await dialogCycle(page, dialog)];

  await page.keyboard.press("Escape");
  const closed = await reaches(page, (selector) => getComputedStyle(document.querySelector(selector)).display === "none", dialog);
  if (!closed) {
    found.push(violation(RULES.dialogReturns, dialog, "still open after Escape", "closed"));
  } else if (!(await reaches(page, (selector) => document.activeElement === document.querySelector(selector), trigger))) {
    found.push(violation(RULES.dialogReturns, trigger, `focus on ${await focused(page)}`, "the focus back on the trigger"));
  }

  return found;
}

async function dialogCycle(page, dialog) {
  const controls = page.locator(`${dialog} button:visible`);
  const count = await controls.count();
  if (count < 2) return [violation(RULES.dialogKeeps, dialog, `${count} control(s)`, "at least two controls to cycle")];

  const position = () => page.evaluate((selector) => {
    const all = [...document.querySelectorAll(`${selector} button`)].filter((button) => button.getClientRects().length);
    return all.indexOf(document.activeElement);
  }, dialog);
  const step = async (key, expected) => {
    await page.keyboard.press(key);
    const reached = await position();
    if (reached === expected) return [];

    return [violation(RULES.dialogKeeps, dialog, `${key} reached ${await focused(page)}`,
      `control ${expected + 1} of ${count}`)];
  };

  await controls.last().focus();
  let found = await step("Tab", 0);
  if (found.length) return found;
  found = await step("Shift+Tab", count - 1);
  if (found.length) return found;

  // All the way round, both ways.
  for (let index = 0; index <= count; index += 1) {
    found = await step("Tab", index % count);
    if (found.length) return found;
  }
  for (let index = count - 1; index >= 0; index -= 1) {
    found = await step("Shift+Tab", (index + count) % count);
    if (found.length) return found;
  }

  return [];
}

// Analysis tabs (DESIGN.md §20.3).

export async function tabState(page) {
  return page.evaluate(([card]) => {
    const tabs = [...document.querySelectorAll(`${card} [role=tab]`)];
    const panes = [...document.querySelectorAll(`${card} [role=tabpanel]`)];

    return {
      tabs: tabs.map((tab) => ({
        id: tab.id,
        pane: tab.dataset.pane,
        visible: tab.getClientRects().length > 0,
        stop: tab.tabIndex >= 0,
      })),
      focused: document.activeElement?.id || null,
      selected: tabs.filter((tab) => tab.getAttribute("aria-selected") === "true").map((tab) => tab.id),
      shown: panes.filter((pane) => pane.getClientRects().length > 0).map((pane) => pane.id),
    };
  }, [CARD]);
}

export async function oneTabStop(page) {
  const { tabs } = await tabState(page);
  const stops = tabs.filter((tab) => tab.stop);
  if (stops.length === 1 && stops[0].visible) return [];

  const measured = stops.map((tab) => `${tab.id}${tab.visible ? "" : " (folded)"}`).join(", ") || "none";
  return [violation(RULES.oneStop, CARD, `Tab stops: ${measured}`, "exactly one, on a visible tab")];
}

// Presses `key` and expects that tab focused, selected and its panel alone.
async function moveTo(page, rule, key, tab) {
  await page.keyboard.press(key);
  const state = await tabState(page);
  if (state.focused === tab.id && state.selected.join() === tab.id && state.shown.join() === tab.pane) return [];

  return [violation(rule, `#${tab.id}`,
    `after ${key}: focus on ${await focused(page)}, panel ${state.shown.join() || "none"}`,
    `${tab.id} focused and ${tab.pane} shown`)];
}

export async function arrowKeys(page) {
  const visible = (await tabState(page)).tabs.filter((tab) => tab.visible);
  const last = visible.length - 1;
  await page.focus(`${CARD} [role=tab][tabindex="0"]`);

  const steps = [["Home", 0]];
  // Once past the end, to wrap.
  for (let index = 1; index <= visible.length; index += 1) steps.push(["ArrowRight", index % visible.length]);
  steps.push(["ArrowLeft", last], ["Home", 0], ["End", last], ["ArrowRight", 0]);

  for (const [key, index] of steps) {
    const found = await moveTo(page, RULES.arrows, key, visible[index]);
    if (found.length) return found;
  }
  return [];
}

export async function foldedTabs(page) {
  return (await tabState(page)).tabs.filter((tab) => !tab.visible);
}

// Chooses a folded tab in « Plus », then comes back to the visible tabs.
export async function foldedTab(page) {
  const fail = async (selector, step, expected) =>
    [violation(RULES.folded, selector, `after ${step}: focus on ${await focused(page)}`, expected)];
  const { tabs } = await tabState(page);
  const visible = tabs.filter((tab) => tab.visible);

  await page.focus(`${CARD} [role=tab][tabindex="0"]`);
  await page.keyboard.press("Tab");
  if ((await tabState(page)).focused !== MORE.slice(1)) return fail(MORE, "Tab", "« Plus » focused");

  await page.keyboard.press("Enter");
  const menu = "#workout-laps-more-menu";
  if (!(await reaches(page, (selector) => document.querySelector(selector).classList.contains("show"), menu))) {
    return fail(menu, "Enter on « Plus »", "the menu open");
  }
  await page.keyboard.press("ArrowDown");
  const pane = await page.evaluate(() => document.activeElement?.dataset.pane || null);
  const chosen = tabs.find((tab) => tab.pane === pane);
  if (!chosen || chosen.visible) return fail(menu, "ArrowDown", "a folded tab's entry focused");

  await page.keyboard.press("Enter");
  if ((await tabState(page)).shown.join() !== chosen.pane) return fail(`#${chosen.pane}`, "Enter", `${chosen.pane} shown`);

  await page.keyboard.press("Shift+Tab");
  const { focused: back } = await tabState(page);
  const from = visible.findIndex((tab) => tab.id === back);
  if (from === -1) return fail(CARD, "Shift+Tab from « Plus »", "a visible tab focused");
  const right = await moveTo(page, RULES.folded, "ArrowRight", visible[(from + 1) % visible.length]);
  if (right.length) return right;
  return moveTo(page, RULES.folded, "ArrowLeft", visible[from]);
}

// The whole guide, Tab after Tab (DESIGN.md §18.2, §18.3).

export async function walkThePage(page) {
  // A transition would be read half way.
  await page.addStyleTag({ content: "*, *::before, *::after { transition: none !important; }" });
  await page.evaluate(() => {
    const look = (element) => {
      const style = getComputedStyle(element);
      const drawn = (width, kind, color) => (kind === "none" || width === "0px" ? "none" : `${width} ${kind} ${color}`);

      return JSON.stringify([
        drawn(style.outlineWidth, style.outlineStyle, style.outlineColor),
        style.boxShadow,
        ...["Top", "Right", "Bottom", "Left"].map((side) =>
          drawn(style[`border${side}Width`], style[`border${side}Style`], style[`border${side}Color`])),
        style.backgroundColor,
        style.backgroundImage,
      ]);
    };
    const seen = new Set();
    let first = null;
    let previous = null;
    let shown = null;

    // A select group's input is transparent: its label is what the reader sees,
    // and what takes the focus ring.
    const face = (element) => (element.matches(".form-selectgroup-input") ? element.nextElementSibling : element);

    // Looks at where one Tab landed; returns null once the focus left the page.
    window.allureStep = () => {
      const element = document.activeElement === document.body ? null : document.activeElement;
      const found = [];
      // The previous stop has lost the focus: compare both of its looks.
      if (previous && previous !== element && look(face(previous)) === shown) {
        found.push({ kind: "indicator", selector: window.allureDescribe(previous) });
      }
      // Past the end, the focus leaves the page or starts again at the top.
      if (!element || (element === first && element !== previous)) return { done: true, found, count: seen.size };
      if (seen.has(element) && element !== previous) {
        return { done: true, count: seen.size, found: [...found, { kind: "order",
          selector: window.allureDescribe(element), measured: `reached again after ${window.allureDescribe(previous)}` }] };
      }
      if (element === previous) {
        return { done: true, count: seen.size,
          found: [{ kind: "order", selector: window.allureDescribe(element), measured: "Tab does not move the focus" }] };
      }

      const selector = window.allureDescribe(element);
      if (previous && !(previous.compareDocumentPosition(element) & Node.DOCUMENT_POSITION_FOLLOWING)) {
        found.push({ kind: "order", selector, measured: `reached after ${window.allureDescribe(previous)}` });
      }
      const box = face(element).getBoundingClientRect();
      const visible = face(element).checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
        box.width > 1 && box.height > 1 &&
        box.bottom > 0 && box.right > 0 && box.top < innerHeight && box.left < innerWidth;
      if (!visible) {
        found.push({ kind: "visible", selector,
          measured: `${box.width.toFixed(0)}×${box.height.toFixed(0)}px at ${box.left.toFixed(0)},${box.top.toFixed(0)}` });
      }
      first ||= element;
      seen.add(element);
      previous = element;
      shown = look(face(element));
      return { done: false, found, count: seen.size };
    };
  });

  const expectations = {
    order: "a stop further down the document than the one before",
    visible: "a visible element in the viewport",
    indicator: "an outline, shadow, border or background that differs from the unfocused one",
  };
  const found = [];
  let step = { done: false, count: 0 };
  for (let presses = 0; !step.done && presses < 1_000; presses += 1) {
    await page.keyboard.press("Tab");
    step = await page.evaluate(() => window.allureStep());
    found.push(...step.found.map((entry) => violation(RULES[entry.kind], entry.selector,
      entry.measured || "same look focused and unfocused", expectations[entry.kind])));
  }
  if (!step.done) found.push(violation(RULES.order, "body", "1000 presses without leaving the page", "an end"));

  return { violations: found, stops: step.count };
}
