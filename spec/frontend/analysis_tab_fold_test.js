import assert from "node:assert/strict";
import test from "node:test";

import { visibleTabCount } from "../../app/frontend/lib/analysis_tab_fold.js";

const count = (tabWidths, available, toggleWidth) => visibleTabCount({
  tabWidths,
  lineWidth: tabWidths.reduce((sum, width) => sum + width, 0),
  available,
  toggleWidth,
});

test("every tab stays when the line fits, without room for Plus", () => {
  assert.equal(count([ 100, 100, 100 ], 300, 90), 3);
  assert.equal(count([ 100, 100, 100 ], 299, 90), 3, "a pixel of rounding is tolerated");
});

test("the toggle is counted at the width it is shown with, its badge included", () => {
  // « Plus » measures 62px bare and 84px with its count: the second tab ends
  // at 319px and would be drawn under a toggle that starts at 301px.
  const tabs = [ 176, 143, 120 ];

  assert.equal(count(tabs, 385, 62), 2);
  assert.equal(count(tabs, 385, 84), 1);
});

test("a narrow tab folds with the wider one before it", () => {
  assert.equal(count([ 120, 200, 60, 40 ], 300, 80), 1);
});

test("no tab fits beside the toggle", () => {
  assert.equal(count([ 200, 200 ], 220, 80), 0);
});
