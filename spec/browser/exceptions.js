// Violations that belong to a product component and wait for their own fix.
// `rule` is an axe rule id or the name of a layout rule, `selector` a CSS
// selector the reported element matches; `language` and `width` narrow an entry
// to where the defect shows. The run fails when an entry no longer matches
// anything, so remove it with the fix. The styleguide's own demonstration
// markup is fixed, never listed.
export default [
  {
    rule: "No cut inside a word",
    selector: '#sg-tiles [data-styleguide-tile-case="text_value"] dd.allure-metric-value',
    language: "nl",
    width: 375,
    reason: "Metric tile (DESIGN.md §10.2): in the wide font these checks pin, « geklasseerd » (136.7px) is " +
      "wider than the 129px value box of a two-column tile and is cut. A narrower system font may fit it: " +
      "the risk is for wide fonts and enlarged text, not a cut every member sees.",
  },
  {
    rule: "Touch target",
    selector: "#workout-laps-tab-stops",
    language: "de",
    width: 360,
    reason: "Analysis tabs (DESIGN.md §20.3): in the wide font these checks pin, the last tab kept on the line " +
      "is drawn under « Plus ». The overlap is there with a mouse too: it is a layout defect, not the touch area.",
  },
  {
    rule: "Touch target",
    selector: "#sg-notifications .card-footer > button:first-child",
    language: "de",
    width: 360,
    reason: "Notification menu footer (DESIGN.md §10.16): the two German labels do not fit side by side and the " +
      "first is drawn under the second, with a mouse too: the footer needs its own layout.",
  },
];
