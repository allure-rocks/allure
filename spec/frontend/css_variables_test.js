import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

import * as sass from "sass";

// A custom property nothing defines fails silently: the declaration that reads
// it is dropped and the colour or radius is lost. This build compiles Tabler's
// SCSS without its `--tblr-` prefix, so a name copied from Tabler's own
// documentation does exactly that.
const root = join(dirname(fileURLToPath(import.meta.url)), "../..");

const sources = ["app/frontend", "app/views", "app/helpers", "devtools"].flatMap((directory) =>
  readdirSync(join(root, directory), { recursive: true, withFileTypes: true })
    .filter((entry) => entry.isFile() && /\.(scss|css|js|erb|rb)$/.test(entry.name))
    .map((entry) => {
      const path = join(entry.parentPath, entry.name);
      return { path: relative(root, path), content: readFileSync(path, "utf8") };
    }),
);

// `var(--name)` without a fallback, and the names given to `cssColor`. A name
// built by interpolation is not followed by `)` or a quote, so it is skipped.
const reads = [/var\(\s*(--[\w-]+)\s*\)/g, /cssColor\(\s*["'`](--[\w-]+)["'`]/g];

// `--name:` in a stylesheet or a `style` attribute, and `setProperty`.
const definitions = [/(?<![\w-])(--[\w-]+)\s*:/g, /setProperty\(\s*["'`](--[\w-]+)["'`]/g];

const names = (content, patterns) => patterns.flatMap((pattern) => [...content.matchAll(pattern)]);

test("every custom property our sources read is defined somewhere", () => {
  const { css } = sass.compile(join(root, "app/frontend/styles/application.scss"), {
    loadPaths: [join(root, "node_modules")],
    silenceDeprecations: ["import", "global-builtin", "color-functions"],
    quietDeps: true,
  });

  const defined = new Set(
    [css, ...sources.map((source) => source.content)].flatMap((content) =>
      names(content, definitions).map((match) => match[1]),
    ),
  );

  const undefinedReads = sources.flatMap(({ path, content }) =>
    names(content, reads)
      .filter((match) => !defined.has(match[1]))
      .map((match) => `${path}:${content.slice(0, match.index).split("\n").length} ${match[1]}`),
  );

  assert.deepEqual(undefinedReads, [], `custom properties nothing defines:\n${undefinedReads.join("\n")}`);
});
