import { clamp01, easeOutBack, easeOutCubic } from "../motion.js";

const CONFETTI_COLOURS = ["#ffffff", "#fde68a", "#fb7185", "#c4b5fd", "#f9a8d4"];

export default function records({ screen, driver }) {
  const restorers = [];
  const tween = (element, options, apply) => {
    const restore = () => {
      element.style.removeProperty("transform");
      element.style.removeProperty("opacity");
    };
    restorers.push(restore);
    driver.add({ ...options, update: (progress) => apply(element, progress), complete: restore });
  };

  screen.querySelectorAll("[data-year-review-target='record']").forEach((row, index) => {
    tween(row, { duration: 520, delay: index * 110 }, (element, progress) => {
      element.style.opacity = String(progress);
      element.style.transform = `translate3d(${(1 - easeOutCubic(progress)) * 48}px, 0, 0)`;
    });
  });
  screen.querySelectorAll("[data-year-review-target='recordTrophy']").forEach((trophy, index) => {
    tween(trophy, { duration: 550, delay: 180 + (index * 110) }, (element, progress) => {
      const eased = easeOutBack(progress);
      element.style.opacity = String(clamp01(progress * 2));
      element.style.transform = `scale(${eased}) rotate(${(1 - eased) * -24}deg)`;
    });
  });

  const canvas = screen.querySelector("[data-year-review-target='confetti']");
  if (canvas) {
    const width = screen.clientWidth;
    const height = screen.clientHeight;
    const ratio = Math.min(window.devicePixelRatio || 1, 2);
    const context = canvas.getContext("2d");
    canvas.width = Math.max(1, Math.round(width * ratio));
    canvas.height = Math.max(1, Math.round(height * ratio));
    canvas.classList.add("is-active");
    context?.setTransform(ratio, 0, 0, ratio, 0, 0);

    const particles = Array.from({ length: 90 }, (_, index) => ({
      x: width * (0.35 + (((index * 37) % 30) / 100)),
      y: height * 0.34,
      vx: (((index * 73) % 200) - 100) * 2.2,
      vy: -(((index * 31) % 160) + 60) * 2.2,
      size: 5 + (index % 6),
      spin: (index % 2 ? 1 : -1) * (1.5 + (index % 4)),
      colour: CONFETTI_COLOURS[index % CONFETTI_COLOURS.length],
    }));

    const restoreCanvas = () => {
      context?.clearRect(0, 0, width, height);
      canvas.classList.remove("is-active");
      canvas.removeAttribute("width");
      canvas.removeAttribute("height");
    };
    restorers.push(restoreCanvas);

    driver.add({
      duration: 1_800,
      delay: 250,
      update: (progress) => {
        if (!context) return;
        context.clearRect(0, 0, width, height);
        if (progress === 0) return;
        const time = progress * 1.8;
        particles.forEach((particle) => {
          context.save();
          context.translate(particle.x + (particle.vx * time), particle.y + (particle.vy * time) + (380 * time * time));
          context.rotate(particle.spin * time);
          context.globalAlpha = 1 - (progress * 0.85);
          context.fillStyle = particle.colour;
          context.fillRect(-particle.size / 2, -particle.size / 2, particle.size, particle.size * 0.6);
          context.restore();
        });
      },
      complete: restoreCanvas,
    });
  }

  return () => restorers.reverse().forEach((restore) => restore());
}
