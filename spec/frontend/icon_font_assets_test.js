import assert from "node:assert/strict";
import { existsSync } from "node:fs";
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

test("every icon font the stylesheet requests is served from public/", () => {
  const { css } = sass.compile(join(root, "app/frontend/styles/application.scss"), {
    loadPaths: [join(root, "node_modules")],
    silenceDeprecations: ["import", "global-builtin", "color-functions"],
    quietDeps: true,
  });

  const files = [...css.matchAll(/url\(["']?\/fonts\/tabler\/([^"')?]+)/g)].map((match) => match[1]);

  assert.ok(files.length > 0, "the stylesheet declares no icon font under /fonts/tabler");
  for (const file of new Set(files.filter((name) => name.endsWith(".woff2")))) {
    assert.ok(existsSync(join(root, "public/fonts/tabler", file)), `public/fonts/tabler/${file} is missing`);
  }
});
