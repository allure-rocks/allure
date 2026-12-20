const ACTION_SELECTOR = "button, input[type='submit'], input[type='button']";
const TOGGLE_SELECTOR = ":scope > [data-bs-toggle='dropdown']";

export const CONFIRM_FOCUS_RESTORE_EVENT = "confirm:focus-restore";

// Bootstrap can restore focus after hidden.bs.modal, where relatedTarget may
// be null. Signal the resolved control first so it can suppress its tooltip.
// `focus: false` covers Bootstrap-owned restoration without focusing twice.
export function restoreConfirmFocus(target, { focus = true } = {}) {
  if (!target) return;
  target.dispatchEvent(new CustomEvent(CONFIRM_FOCUS_RESTORE_EVENT));
  if (focus) target.focus?.();
}

// Resolve the control that opened the confirmation, then substitute its own
// dropdown toggle when Bootstrap has closed its menu. A hidden menu item must
// never receive focus back (DESIGN.md §§7.4, 10.10 and 18.2).
export function confirmFocusTarget(target, form) {
  if (!target || !form) return null;

  const action = target.closest(ACTION_SELECTOR);
  const initiator = action && form.contains(action) ? action : target;
  const menu = initiator.closest(".dropdown-menu");
  if (!menu || menu.classList.contains("show")) return initiator;

  const toggle = menu.closest(".dropdown")?.querySelector(TOGGLE_SELECTOR);
  if (!toggle || toggle.getClientRects().length === 0) return null;
  return window.getComputedStyle(toggle).visibility === "visible" ? toggle : null;
}
