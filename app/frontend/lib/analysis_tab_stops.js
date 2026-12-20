// The analysis tablist always keeps one roving Tab stop among its visible tabs.
// When the selected tab folds into « Plus », the first visible tab takes over;
// the independent toggle remains a Tab stop whenever the layout shows it.
export function analysisTabStops({ tabs, selectedTab, hiddenPanes, moreVisible }) {
  const visibleTabs = tabs.filter((tab) => !hiddenPanes.has(tab.dataset.pane));
  const selectedHidden = Boolean(selectedTab && hiddenPanes.has(selectedTab.dataset.pane));

  return {
    tabStop: visibleTabs.includes(selectedTab) ? selectedTab : (visibleTabs[0] ?? null),
    moreButtonTabIndex: moreVisible ? 0 : -1,
    moreButtonActive: selectedHidden,
  };
}
