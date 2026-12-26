// How many analysis tabs stay on their line (DESIGN.md §20.3). When they do not
// all fit, the « Plus » toggle takes its room and the tail folds: the first tab
// that does not fit folds with every tab after it, even a narrower one.
// `toggleWidth` is the toggle's width as it will be shown, its count included.
export function visibleTabCount({ tabWidths, lineWidth, available, toggleWidth, tolerance = 1 }) {
  if (lineWidth <= available + tolerance) return tabWidths.length;

  let used = 0;
  const firstFolded = tabWidths.findIndex((width) => {
    used += width;
    return used > available - toggleWidth;
  });
  return firstFolded === -1 ? tabWidths.length : firstFolded;
}
