import assert from "node:assert/strict";
import test, { afterEach } from "node:test";

import {
  CONFIRM_FOCUS_RESTORE_EVENT,
  confirmFocusTarget,
  restoreConfirmFocus,
} from "../../app/frontend/lib/confirm_focus.js";

const ACTION_SELECTOR = "button, input[type='submit'], input[type='button']";
const TOGGLE_SELECTOR = ":scope > [data-bs-toggle='dropdown']";
const originalWindow = globalThis.window;

afterEach(() => {
  if (originalWindow === undefined) delete globalThis.window;
  else globalThis.window = originalWindow;
});

// Only the DOM collaborators used by the selection function are stubbed; the
// function under test is the same one imported by the Stimulus controller.
function fakeElement({ action = null, selfAction = false, menu = null, dropdown = null, open = false } = {}) {
  const element = {
    classList: { contains: (name) => name === "show" && open },
    closest(selector) {
      if (selector === ACTION_SELECTOR) return selfAction ? element : action;
      if (selector === ".dropdown-menu") return menu;
      if (selector === ".dropdown") return dropdown;
      return null;
    },
  };
  return element;
}

function dropdownFixture({ open = false, rects = true } = {}) {
  const toggle = { getClientRects: () => rects ? [{}] : [] };
  const fixture = { toggle, queriedSelector: null };
  const dropdown = {
    querySelector(selector) {
      fixture.queriedSelector = selector;
      return toggle;
    },
  };
  const menu = fakeElement({ dropdown, open });
  const item = fakeElement({ selfAction: true, menu });
  const icon = fakeElement({ action: item });
  const form = { contains: (candidate) => candidate === item };
  return Object.assign(fixture, { dropdown, menu, item, icon, form });
}

test("an outside nested icon restores its actual initiating button", () => {
  const button = fakeElement({ selfAction: true });
  const icon = fakeElement({ action: button });
  const form = { contains: (candidate) => candidate === button };

  assert.equal(confirmFocusTarget(icon, form), button);
});

test("a closed dropdown restores its own visible toggle, not the menu item or icon", () => {
  const fixture = dropdownFixture();
  globalThis.window = { getComputedStyle: () => ({ visibility: "visible" }) };

  assert.equal(confirmFocusTarget(fixture.icon, fixture.form), fixture.toggle);
  assert.equal(fixture.queriedSelector, TOGGLE_SELECTOR);
});

test("an open dropdown keeps its actual initiating item", () => {
  const fixture = dropdownFixture({ open: true });

  assert.equal(confirmFocusTarget(fixture.icon, fixture.form), fixture.item);
  assert.equal(fixture.queriedSelector, null);
});

test("a closed dropdown never falls back to its item when the toggle has no box", () => {
  const fixture = dropdownFixture({ rects: false });

  assert.equal(confirmFocusTarget(fixture.icon, fixture.form), null);
});

test("a closed dropdown never falls back to its item when the toggle is CSS-hidden", () => {
  const fixture = dropdownFixture();
  globalThis.window = { getComputedStyle: () => ({ visibility: "hidden" }) };

  assert.equal(confirmFocusTarget(fixture.icon, fixture.form), null);
});

test("modal focus restoration signals the resolved toggle before focusing it", () => {
  const calls = [];
  let event;
  const toggle = {
    dispatchEvent(dispatched) { event = dispatched; calls.push(dispatched.type); },
    focus() { calls.push("focus"); },
  };

  restoreConfirmFocus(toggle);

  assert.equal(event.type, CONFIRM_FOCUS_RESTORE_EVENT);
  assert.equal(event.bubbles, false);
  assert.deepEqual(calls, [CONFIRM_FOCUS_RESTORE_EVENT, "focus"]);
});

test("Bootstrap-owned focus restoration is signalled without focusing twice", () => {
  const calls = [];
  const toggle = {
    dispatchEvent(event) { calls.push(event.type); },
    focus() { calls.push("focus"); },
  };

  restoreConfirmFocus(toggle, { focus: false });

  assert.deepEqual(calls, [CONFIRM_FOCUS_RESTORE_EVENT]);
});
