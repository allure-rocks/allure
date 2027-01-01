import { clamp01, easeOutCubic } from "./motion.js";

const METRES_PER_UNIT = {
  km: 1_000,
  mi: 1_609.344,
  m: 1,
  ft: 0.3048,
};

export function unitFromFinalText(finalText) {
  return finalText.match(/[\p{L}]+$/u)?.[0] || "";
}

// Distance and elevation are persisted in metres. The final server string is
// authoritative: progress 1 always returns it byte-for-byte, including its
// locale's separators, precision and unit. Intermediate values use Intl and
// never replace the accessible server-rendered original.
export function countUpText({ target, progress, finalText, locale = "en" }) {
  if (progress >= 1) return finalText;
  const unit = unitFromFinalText(finalText);
  const metresPerUnit = METRES_PER_UNIT[unit];
  if (!metresPerUnit || !Number.isFinite(target)) return finalText;

  const eased = easeOutCubic(clamp01(progress));
  const value = Math.max(0, target) * eased / metresPerUnit;
  const maximumFractionDigits = unit === "km" || unit === "mi" ? 2 : 0;
  const formatted = new Intl.NumberFormat(locale, {
    maximumFractionDigits,
    minimumFractionDigits: 0,
  }).format(value);
  return `${formatted} ${unit}`;
}
