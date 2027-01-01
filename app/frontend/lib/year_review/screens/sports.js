import { easeOutBack, easeOutCubic } from "../motion.js";

// Steps rise third, second, first; the icons land on them; the winner catches
// the light.
export default function sports({ screen, driver }) {
  const items = [...screen.querySelectorAll("[data-year-review-target='podiumItem']")];
  const animated = [];
  const tween = (element, { delay = 0, duration = 600, from }) => {
    if (!element) return;
    animated.push(element);
    driver.add({
      duration,
      delay,
      update: (progress) => from(element, progress),
      complete: () => {
        element.style.removeProperty("transform");
        element.style.removeProperty("opacity");
      },
    });
  };

  const count = items.length;
  items.forEach((item, index) => {
    const order = count - 1 - index;
    tween(item.querySelector("[data-year-review-target='podiumStep']"), {
      delay: 100 + (order * 260),
      duration: 620,
      from: (step, progress) => { step.style.transform = `translate3d(0, ${(1 - easeOutCubic(progress)) * 101}%, 0)`; },
    });
    tween(item.querySelector(".year-review__podium-sport-icon"), {
      delay: 250 + (count * 260) + (order * 170),
      duration: 520,
      from: (icon, progress) => {
        icon.style.opacity = String(Math.min(1, progress * 2.5));
        icon.style.transform = `translate3d(0, ${(1 - easeOutBack(progress)) * -70}px, 0)`;
      },
    });
    tween(item.querySelector(".year-review__podium-body"), {
      delay: 400 + (order * 260),
      duration: 500,
      from: (body, progress) => {
        body.style.opacity = String(progress);
        body.style.transform = `translate3d(0, ${(1 - easeOutCubic(progress)) * 18}px, 0)`;
      },
    });
  });

  const lit = 500 + (count * 430);
  tween(screen.querySelector("[data-year-review-target='podiumShine']"), {
    delay: lit,
    duration: 900,
    from: (shine, progress) => {
      shine.style.opacity = progress > 0 && progress < 1 ? "1" : "0";
      shine.style.transform = `translate3d(${-120 + (progress * 340)}%, 0, 0) skewX(-18deg)`;
    },
  });
  tween(screen.querySelector(".year-review__rays"), {
    delay: lit - 200,
    duration: 800,
    from: (rays, progress) => {
      rays.style.opacity = String(progress);
      rays.style.transform = `scale(${0.6 + (0.4 * easeOutCubic(progress))})`;
    },
  });

  return () => animated.forEach((element) => {
    element.style.removeProperty("transform");
    element.style.removeProperty("opacity");
  });
}
