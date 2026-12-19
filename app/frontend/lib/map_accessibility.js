// MapLibre creates a focusable `role="region"` canvas with its own English
// label. Allure's text equivalent lives beside the map (DESIGN.md §18.7).
// Hide the canvas completely and expose the canvas container as the single
// named, keyboard-focusable region instead. MapLibre listens for keyboard
// input on that container, so arrow-key panning and zoom keep working without
// leaving a focusable element inside an aria-hidden canvas.
export function exposeMapRegion(map, { label, descriptionId = null }) {
  if (typeof label !== "string" || !label.trim()) {
    throw new Error("A localized map region label is required");
  }

  const canvas = map.getCanvas();
  const container = map.getCanvasContainer();

  canvas.setAttribute("aria-hidden", "true");
  canvas.removeAttribute("tabindex");
  canvas.removeAttribute("role");
  canvas.removeAttribute("aria-label");

  container.setAttribute("role", "region");
  container.setAttribute("aria-label", label);
  container.setAttribute("tabindex", "0");
  if (descriptionId) container.setAttribute("aria-describedby", descriptionId);
  else container.removeAttribute("aria-describedby");
}
