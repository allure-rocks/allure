import assert from "node:assert/strict";
import test from "node:test";

import { analysisTabStops } from "../../app/frontend/lib/analysis_tab_stops.js";

const tab = (pane) => ({ dataset: { pane } });
const tabs = [ tab("segments"), tab("laps"), tab("climbs"), tab("weather") ];

function stops({ selectedTab = tabs[0], hidden = [], moreVisible = true } = {}) {
  return analysisTabStops({
    tabs,
    selectedTab,
    hiddenPanes: new Set(hidden),
    moreVisible,
  });
}

test("the selected visible tab is the roving stop and Plus remains separate", () => {
  const result = stops({ selectedTab: tabs[1], hidden: [ "weather" ] });

  assert.equal(result.tabStop, tabs[1]);
  assert.equal(result.moreButtonTabIndex, 0);
  assert.equal(result.moreButtonActive, false);
});

test("the first visible tab takes over when the selected tab is folded", () => {
  const result = stops({ selectedTab: tabs[2], hidden: [ "climbs", "weather" ] });

  assert.equal(result.tabStop, tabs[0]);
  assert.equal(result.moreButtonTabIndex, 0);
  assert.equal(result.moreButtonActive, true);
  assert.deepEqual(
    tabs.map((candidate) => candidate === result.tabStop ? 0 : -1),
    [ 0, -1, -1, -1 ]
  );
});

test("the first visible tab is the stop when no tab is selected", () => {
  const result = stops({ selectedTab: null, hidden: [ "weather" ] });

  assert.equal(result.tabStop, tabs[0]);
  assert.equal(result.moreButtonActive, false);
});

test("all visible tabs keep the selected stop and hide Plus", () => {
  const result = stops({ selectedTab: tabs[1], moreVisible: false });

  assert.equal(result.tabStop, tabs[1]);
  assert.equal(result.moreButtonTabIndex, -1);
  assert.equal(result.moreButtonActive, false);
});
