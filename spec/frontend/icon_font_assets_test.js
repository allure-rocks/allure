import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

import * as sass from "sass";

// The icon webfont is served from public/fonts/tabler, copied there by
// bin/sync-icon-fonts, while its @font-face comes from the package's SCSS. A
// package release that changes the file names (3.53.0 split the font into
// chunks) compiles cleanly and ships a page of empty boxes, so the compiled
// stylesheet is checked against the files actually copied.
const root = join(dirname(fileURLToPath(import.meta.url)), "../..");

const compileStylesheet = () =>
  sass.compile(join(root, "app/frontend/styles/application.scss"), {
    loadPaths: [join(root, "node_modules")],
    silenceDeprecations: ["import", "global-builtin", "color-functions"],
    quietDeps: true,
  }).css;

test("every icon font the stylesheet requests is served from public/", () => {
  const css = compileStylesheet();

  const files = [...css.matchAll(/url\(["']?\/fonts\/tabler\/([^"')?]+)/g)].map((match) => match[1]);

  assert.ok(files.length > 0, "the stylesheet declares no icon font under /fonts/tabler");
  for (const file of new Set(files.filter((name) => name.endsWith(".woff2")))) {
    assert.ok(existsSync(join(root, "public/fonts/tabler", file)), `public/fonts/tabler/${file} is missing`);
  }
});

// Since 3.60 the package's default stylesheet also holds the filled icons,
// which Allure never draws. Importing the outline stylesheet keeps them out of
// the bundle, and the family name must still be the one the elevation chart
// asks for or its glyphs fall back to the system font.
test("the stylesheet holds no filled icons and declares the chart's icon family", () => {
  const css = compileStylesheet();

  const iconClasses = new Set([...css.matchAll(/\.ti-([a-z0-9-]+):before/g)].map((match) => match[1]));
  const filledVariants = [...iconClasses].filter(
    (name) => name.endsWith("-filled") && iconClasses.has(name.slice(0, -"-filled".length)),
  );
  assert.deepEqual(filledVariants, [], `filled icon variants in the stylesheet: ${filledVariants.join(", ")}`);

  const chartController = readFileSync(
    join(root, "app/frontend/controllers/elevation_chart_controller.js"),
    "utf8",
  );
  const chartFamilies = [...chartController.matchAll(/fontFamily:\s*["']([^"']+)["']/g)].map(
    (match) => match[1],
  );
  assert.ok(chartFamilies.length > 0, "no fontFamily found in the elevation chart controller");
  for (const family of new Set(chartFamilies)) {
    const escaped = family.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    assert.match(
      css,
      new RegExp(`@font-face\\s*\\{[^}]*font-family:\\s*["']?${escaped}["']?\\s*;`),
      `the stylesheet declares no @font-face for the chart family "${family}"`,
    );
    assert.match(
      css,
      new RegExp(`\\.ti\\s*\\{[^}]*font-family:\\s*["']?${escaped}["']?\\s*!important`),
      `the .ti rule does not use the chart family "${family}"`,
    );
  }
});
