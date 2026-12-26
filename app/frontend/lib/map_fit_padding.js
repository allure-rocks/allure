// The room a fit keeps around its bounds. On a coarse pointer the map's buttons
// are 44px (DESIGN.md §18.4) and their column, 10px off the right edge, would
// cover what is fitted under it: that side takes more.
const CLEAR_OF_BUTTONS = 68;

export function fitPadding(base) {
  if (!window.matchMedia("(pointer: coarse)").matches) return base;

  return { top: base, bottom: base, left: base, right: Math.max(base, CLEAR_OF_BUTTONS) };
}
