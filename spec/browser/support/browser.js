// The browser the checks of DESIGN.md §22 run in: signed out, other origins
// blocked, reduced motion, and everything a page complains about collected.
import { chromium } from "playwright-core";

// The measures depend on the font the system stack resolves to, so it is pinned:
// a wide one, installed wherever these checks run.
const FONT = "DejaVu Sans";

export function baseURL() {
  const url = process.env.BROWSER_BASE_URL;
  if (!url) throw new Error("BROWSER_BASE_URL is not set: run script/browser-checks (dip browser_checks).");

  return url;
}

export async function launchBrowser() {
  const executablePath = process.env.CHROMIUM_EXECUTABLE_PATH;
  if (!executablePath) {
    throw new Error("CHROMIUM_EXECUTABLE_PATH is not set: name the Chromium or Chrome executable to run.");
  }

  return chromium.launch({
    executablePath,
    headless: true,
    // Hinting changes glyph widths from one machine to another.
    args: ["--disable-dev-shm-usage", "--font-render-hinting=none"],
  });
}

// Loads the styleguide in one language at one width, with a mouse or with a
// finger (`touch`: a coarse pointer). `problems` keeps filling for as long as
// the page lives.
export async function openStyleguide(browser, { language, width, touch = false }) {
  const origin = new URL(baseURL()).origin;
  const context = await browser.newContext({
    viewport: { width, height: 900 }, reducedMotion: "reduce", hasTouch: touch, isMobile: touch,
  });
  const blocked = new Set();

  await context.route("**/*", (route) => {
    const url = route.request().url();
    if (new URL(url).origin === origin) return route.continue();

    blocked.add(url);
    return route.abort();
  });
  await context.addInitScript(defineDescribe);
  // Before the application's controllers connect, so that what they measure on
  // connect (the analysis tabs' line) is measured with the pinned font.
  await context.addInitScript((font) => {
    document.addEventListener("DOMContentLoaded", () => {
      document.documentElement.style.setProperty("--font-sans-serif", `"${font}"`);
    }, { once: true });
  }, FONT);

  const page = await context.newPage();
  const problems = [];

  page.on("console", (message) => {
    // Chromium reports the requests blocked above as console errors.
    if (message.type() !== "error" || blocked.has(message.location().url)) return;

    problems.push({ rule: "No console error", selector: message.location().url || "page", measured: message.text(), expected: "no console error" });
  });
  page.on("pageerror", (error) => {
    problems.push({ rule: "No page error", selector: "page", measured: error.message, expected: "no uncaught error" });
  });
  page.on("response", (response) => {
    if (new URL(response.url()).origin !== origin || response.status() < 400) return;

    problems.push({ rule: "No failed response", selector: response.url(), measured: response.status(), expected: "a status below 400" });
  });

  const response = await page.goto(`${baseURL()}/styleguide?locale=${language}`, { waitUntil: "networkidle" });
  if (response.status() !== 200) throw new Error(`/styleguide answered ${response.status()} in ${language}`);
  await checkFont(page);

  return { page, problems, language, width, close: () => context.close() };
}

export async function setTheme(page, theme) {
  await page.evaluate((value) => {
    document.documentElement.setAttribute("data-bs-theme", value);
    // A colour that is still changing would be measured half way.
    for (const animation of document.getAnimations()) {
      if (animation instanceof CSSTransition) animation.finish();
    }
  }, theme);
  await fontsReady(page);
}

async function checkFont(page) {
  await fontsReady(page);

  const session = await page.context().newCDPSession(page);
  await session.send("DOM.enable");
  await session.send("CSS.enable");
  const { root } = await session.send("DOM.getDocument", { depth: -1 });
  const { nodeId } = await session.send("DOM.querySelector", { nodeId: root.nodeId, selector: "#sg-tiles dd" });
  const { fonts } = await session.send("CSS.getPlatformFontsForNode", { nodeId });
  await session.detach();
  if (fonts.some(({ familyName }) => familyName !== FONT)) {
    throw new Error(`The checks measure with ${FONT}; install it (fonts-dejavu-core).`);
  }
  if (fonts.length === 0) throw new Error("No font was reported for the metric tiles.");
}

async function fontsReady(page) {
  await page.evaluate(() => document.fonts.ready.then(() => true));
}

// Runs in the page: a selector a reader can paste into the console.
function defineDescribe() {
  window.allureDescribe = (element) => {
    const parts = [];
    for (let node = element; node && node !== document.body; node = node.parentElement) {
      if (node.id) {
        parts.unshift(`#${node.id}`);
        break;
      }
      let part = node.localName;
      const tileCase = node.getAttribute("data-styleguide-tile-case");
      if (tileCase) part += `[data-styleguide-tile-case="${tileCase}"]`;
      else if (node.classList.length) part += `.${node.classList[0]}`;
      const twins = [...(node.parentElement?.children || [])].filter((child) => child.localName === node.localName);
      if (!tileCase && twins.length > 1) part += `:nth-of-type(${twins.indexOf(node) + 1})`;
      parts.unshift(part);
    }
    return parts.join(" > ");
  };
}
