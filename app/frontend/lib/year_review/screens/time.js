export default function time({ screen, driver }) {
  const days = [...screen.querySelectorAll("[data-year-review-target='day']")]
    .filter((day) => day.getClientRects().length > 0);
  if (days.length === 0) return () => {};

  const states = new Int8Array(days.length);
  const restore = () => {
    days.forEach((day) => day.classList.remove("is-wave-pending", "is-wave-active", "is-wave-done"));
  };
  days.forEach((day) => day.classList.add("is-wave-pending"));

  driver.add({
    duration: 1_500,
    update: (progress) => {
      // Starting short of the first day: nothing is lit before the wave.
      const wave = (progress * (days.length + 19)) - 1;
      days.forEach((day, index) => {
        const state = index > wave ? 0 : index < wave - 12 ? 2 : 1;
        if (states[index] === state) return;
        states[index] = state;
        day.classList.toggle("is-wave-pending", state === 0);
        day.classList.toggle("is-wave-active", state === 1);
        day.classList.toggle("is-wave-done", state === 2);
      });
    },
    complete: restore,
  });

  return restore;
}
