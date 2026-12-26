import assert from "node:assert/strict";

export function assertClean(violations) {
  const lines = violations.map((violation) =>
    `${violation.rule} | ${violation.selector} | ${violation.language} ${violation.width}px ${violation.theme}` +
    ` | measured: ${violation.measured} | expected: ${violation.expected}`);
  const shown = lines.slice(0, 40).join("\n");

  assert.ok(lines.length === 0, `${lines.length} violation(s):\n${shown}`);
}
