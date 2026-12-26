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
];
