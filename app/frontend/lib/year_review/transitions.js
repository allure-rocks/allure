// One family of screen changes: the destination arrives while the screen left
// behind recedes. Only transform and opacity move, so the compositor (Safari's
// included) runs every frame without layout or paint.

export const TRANSITION_BY_SCREEN = {
  opening: "bloom",
  distance: "push",
  elevation: "rise",
  time: "zoom",
  sports: "bloom",
  months: "sweep",
  outing: "push",
  records: "zoom",
  recap: "bloom",
};

export const TRANSITION_DURATIONS = { push: 600, rise: 620, zoom: 560, bloom: 680, sweep: 700 };

// Going back plays the forward change of the screen being left, in reverse, so
// the story always retraces its own steps.
export function transitionType({ from, to, direction }) {
  const name = direction === "back" ? from : to;
  return TRANSITION_BY_SCREEN[name] || "zoom";
}

// Leaves promptly, so a tap is answered at once, and settles gently.
const GLIDE = "cubic-bezier(.5, .05, .15, 1)";
const SETTLE = "cubic-bezier(.22, 1, .36, 1)";
const REST = "translate3d(0, 0, 0) scale(1)";

const move = (from, to) => [{ ...from }, { ...to }];
// Not quite zero: a fully transparent layer may be dropped and painted again
// at the moment it shows.
const HIDDEN = 0.001;
// Visible before the halfway swap, hidden after it (or the reverse).
const swap = (before, after, rest = REST, enter = rest) => [
  { offset: 0, opacity: before, transform: rest },
  { offset: 0.5, opacity: before, transform: rest },
  { offset: 0.501, opacity: after, transform: enter },
  { offset: 1, opacity: after, transform: rest },
];

export function transitionPlan(type, direction = "forward") {
  const back = direction === "back";
  const sign = back ? -1 : 1;
  const duration = TRANSITION_DURATIONS[type] || TRANSITION_DURATIONS.zoom;
  const plan = { duration, easing: "linear", outgoingOver: false, incoming: [], outgoing: [], wipe: {} };

  switch (type) {
    case "push":
    case "rise": {
      // Every transform of a plan lists the same functions, so that browsers
      // interpolate them on the compositor without building matrices.
      const away = type === "push" ? "translate3d(100%, 0, 0) scale(1)" : "translate3d(0, 100%, 0) scale(1)";
      const under = type === "push" ? "translate3d(-30%, 0, 0) scale(.9)" : "translate3d(0, -12%, 0) scale(.9)";
      const covering = move({ transform: away, opacity: 1 }, { transform: REST, opacity: 1 });
      const covered = move({ transform: REST, opacity: 1 }, { transform: under, opacity: 0.25 });
      plan.easing = GLIDE;
      plan.incoming = back ? [covered[1], covered[0]] : covering;
      plan.outgoing = back ? [covering[1], covering[0]] : covered;
      plan.outgoingOver = back;
      break;
    }
    case "bloom": {
      // A disc of the destination's colour grows over the screen, the change
      // happens beneath it, and it dissolves.
      plan.wipe.disc = [
        // Accelerating, so the screen is only fully covered around the swap.
        { offset: 0, transform: "scale(0)", opacity: 1, easing: "cubic-bezier(.45, 0, .8, .7)" },
        { offset: 0.5, transform: "scale(10.6)", opacity: 1 },
        { offset: 0.54, transform: "scale(10.6)", opacity: 1, easing: "ease-out" },
        { offset: 1, transform: "scale(11)", opacity: 0 },
      ];
      plan.outgoing = swap(1, HIDDEN);
      plan.incoming = swap(HIDDEN, 1, REST, `translate3d(0, 0, 0) scale(${back ? 0.94 : 1.07})`);
      break;
    }
    case "sweep": {
      const band = (arrive, leave) => [
        { offset: 0, transform: `translate3d(${120 * sign}%, 0, 0) skewX(-9deg)`, easing: "cubic-bezier(.7, 0, .5, 1)" },
        { offset: arrive, transform: "translate3d(0%, 0, 0) skewX(-9deg)" },
        { offset: arrive + 0.06, transform: "translate3d(0%, 0, 0) skewX(-9deg)", easing: "cubic-bezier(.5, 0, .3, 1)" },
        { offset: leave, transform: `translate3d(${-120 * sign}%, 0, 0) skewX(-9deg)` },
        { offset: 1, transform: `translate3d(${-120 * sign}%, 0, 0) skewX(-9deg)` },
      ];
      plan.wipe.lead = band(0.4, 0.86);
      plan.wipe.main = band(0.47, 0.94);
      plan.wipe.trail = band(0.52, 0.99);
      plan.outgoing = swap(1, HIDDEN);
      plan.incoming = swap(HIDDEN, 1);
      break;
    }
    default: {
      // A card comes forward over the screen, which steps back into the dark.
      // It is opaque early, so the two sets of words never read through.
      const small = "translate3d(0, 16%, 0) scale(.7)";
      const away = "translate3d(0, 0, 0) scale(.88)";
      const card = [
        { offset: 0, opacity: HIDDEN, transform: small },
        { offset: 0.22, opacity: 1 },
        { offset: 1, opacity: 1, transform: REST },
      ];
      const behind = [
        { offset: 0, opacity: 1, transform: REST },
        { offset: 1, opacity: 0.25, transform: away },
      ];
      plan.easing = SETTLE;
      if (back) {
        plan.outgoing = [
          { offset: 0, opacity: 1, transform: REST },
          { offset: 0.5, opacity: 1 },
          { offset: 1, opacity: HIDDEN, transform: small },
        ];
        plan.incoming = [behind[1], behind[0]].map((frame, index) => ({ ...frame, offset: index }));
        plan.outgoingOver = true;
        plan.easing = GLIDE;
      } else {
        plan.incoming = card;
        plan.outgoing = behind;
      }
    }
  }

  return plan;
}

// Run a plan with the Web Animations API. The handle leaves no animation behind
// once finished: the classes set by the caller describe the resting state.
export function runTransition({ incoming, outgoing, wipe, type, direction }) {
  const plan = transitionPlan(type, direction);
  const options = { duration: plan.duration, easing: plan.easing, fill: "both" };
  const animations = [];
  const used = [];
  const animate = (element, keyframes) => {
    if (element && keyframes?.length) animations.push(element.animate(keyframes, options));
  };

  if (plan.outgoingOver) outgoing?.classList.add("is-over");
  animate(incoming, plan.incoming);
  animate(outgoing, plan.outgoing);
  Object.entries(plan.wipe).forEach(([part, keyframes]) => {
    const selector = part === "disc" ? ".year-review__wipe-disc" : `.year-review__wipe-band--${part}`;
    const element = wipe?.querySelector(selector);
    if (element) used.push(element);
    element?.classList.add("is-used");
    animate(element, keyframes);
  });

  let done = false;
  let settle = () => {};
  const finished = new Promise((resolve) => { settle = resolve; });
  // A hidden tab may never report the end of an animation.
  const fallback = setTimeout(() => end(), plan.duration + 250);
  const end = () => {
    if (done) return;
    done = true;
    clearTimeout(fallback);
    animations.forEach((animation) => animation.cancel());
    outgoing?.classList.remove("is-over");
    used.forEach((element) => element.classList.remove("is-used"));
    settle();
  };
  Promise.all(animations.map((animation) => animation.finished)).then(end, () => {});

  return { finished, finish: end, cancel: end };
}
