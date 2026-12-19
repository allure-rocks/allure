import assert from "node:assert/strict";
import test from "node:test";

import { exposeMapRegion } from "../../app/frontend/lib/map_accessibility.js";

class FakeElement {
  constructor(attributes = {}) {
    this.attributes = new Map(Object.entries(attributes));
  }

  setAttribute(name, value) {
    this.attributes.set(name, String(value));
  }

  getAttribute(name) {
    return this.attributes.has(name) ? this.attributes.get(name) : null;
  }

  hasAttribute(name) {
    return this.attributes.has(name);
  }

  removeAttribute(name) {
    this.attributes.delete(name);
  }
}

function fixture() {
  const canvas = new FakeElement({ tabindex: "0", role: "region", "aria-label": "Map" });
  const container = new FakeElement({ "aria-describedby": "stale-description" });
  const map = {
    getCanvas: () => canvas,
    getCanvasContainer: () => container,
  };
  return { map, canvas, container };
}

test("hides the canvas and exposes one localized keyboard region", () => {
  const { map, canvas, container } = fixture();

  exposeMapRegion(map, { label: "Carte de l’activité", descriptionId: "workout-summary" });

  assert.equal(canvas.getAttribute("aria-hidden"), "true");
  assert.equal(canvas.hasAttribute("tabindex"), false);
  assert.equal(canvas.hasAttribute("role"), false);
  assert.equal(canvas.hasAttribute("aria-label"), false);
  assert.equal(container.getAttribute("role"), "region");
  assert.equal(container.getAttribute("aria-label"), "Carte de l’activité");
  assert.equal(container.getAttribute("tabindex"), "0");
  assert.equal(container.getAttribute("aria-describedby"), "workout-summary");
});

test("reapplication replaces the name and clears an absent description", () => {
  const { map, container } = fixture();

  exposeMapRegion(map, { label: "Première carte", descriptionId: "first-summary" });
  exposeMapRegion(map, { label: "Carte des parcours" });

  assert.equal(container.getAttribute("aria-label"), "Carte des parcours");
  assert.equal(container.getAttribute("tabindex"), "0");
  assert.equal(container.hasAttribute("aria-describedby"), false);
});

test("refuses to create an unnamed region", () => {
  const { map, canvas, container } = fixture();

  assert.throws(() => exposeMapRegion(map, { label: " " }), /localized map region label/);
  assert.equal(canvas.getAttribute("aria-label"), "Map");
  assert.equal(container.hasAttribute("role"), false);
});
