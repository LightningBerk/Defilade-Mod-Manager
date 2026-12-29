// Presses, types, drags and undoes at random all over the Radio page in the preview, and looks for what
// may never happen: errors, two stations on one place, a station of a mod that moved, odd words, a page
// that sticks out or has nothing to press. Needs Playwright, and "npm run preview" running.
//   node dev/music/random.mjs [steps in each run] [number of a run]...
import { createRequire } from "node:module";
const { chromium } = createRequire(process.env.NODE_PATH ? `${process.env.NODE_PATH}/` : import.meta.url)("playwright");
const [steps = 150, ...only] = process.argv.slice(2).map(Number);
const seeds = only.length ? only : [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
const states = ["radio", "radiomods", "radiofirst", "radiogone", "radiogame", "radionew", "radiomission", "radioautooff"];
const WORDS = ["", " ", "Night", "<b>x</b>", "49.5", "99", "-1", "Ambience", "ü ß 雪", "x".repeat(200), "Night road, a station\n1. A | B | 3:00"];
const KEYS = ["Escape", "Enter", "Tab", "ArrowRight", "ArrowLeft", "ArrowDown", "Delete", "Control+z", " "];
const sizes = [[1180, 740], [720, 560], [1600, 900]];

const browser = await chromium.launch();
let bad = 0;
for (const seed of seeds) {
  let s = seed * 7919 + 1;
  const r = (n) => ((s = (s * 1103515245 + 12345) & 0x7fffffff), (s >> 8) % n);
  const state = states[seed % states.length];
  const [width, height] = sizes[seed % sizes.length];
  const page = await browser.newPage({ viewport: { width, height } });
  page.setDefaultTimeout(1000);
  const log = [], found = new Set();
  page.on("pageerror", (e) => found.add(`error: ${e.message}`));
  page.on("dialog", (d) => d.dismiss());
  await page.goto(`http://127.0.0.1:5178/?state=${state}`);
  await page.waitForSelector("#radio", { timeout: 8000 });
  await page.waitForTimeout(700);
  const first = await page.evaluate(() => madeUp().stations.filter((s) => s.from).map((s) => `${s.id} ${s.dial}`).join());
  for (let i = 0; i < steps && !found.size; i++) {
    const kind = r(10);
    try {
      if (kind < 7) {
        const all = await page.locator("#radio button:visible, #radio [role=button]:visible, #radio input:visible, #radio select:visible, #radio textarea:visible, dialog[open] button:visible").all();
        if (!all.length) { found.add("nothing to press"); break; }
        const it = all[r(all.length)];
        const what = await it.evaluate((n) => `${n.tagName} ${n.type ?? ""} ${n.dataset.focus ?? n.getAttribute("aria-label") ?? n.textContent.slice(0, 30)}`);
        log.push(what);
        if (/^(INPUT (text|search|number)|TEXTAREA)/.test(what)) { await it.fill(WORDS[r(WORDS.length)]); if (r(2)) await page.keyboard.press("Enter"); }
        else if (what.startsWith("SELECT")) await it.selectOption({ index: r(3) });
        else await it.click();
      } else if (kind === 7) { const key = KEYS[r(KEYS.length)]; log.push(key); await page.keyboard.press(key); }
      else if (kind === 8) {
        const all = await page.locator('#radio .station-song:visible, #radio .dial-station:visible, #radio [draggable="true"]:visible').all();
        const box = all.length && (await all[r(all.length)].boundingBox());
        if (box) {
          log.push("drag");
          await page.mouse.move(box.x + 9, box.y + 9); await page.mouse.down();
          await page.mouse.move(box.x + r(300) - 150, box.y + r(300) - 150, { steps: 4 });
          if (!r(4)) await page.keyboard.press("Escape");
          await page.mouse.up();
        }
      } else { log.push("wait"); await page.waitForTimeout(r(600)); }
    } catch (e) { log.push(`(${e.message.split("\n")[0].slice(0, 60)})`); await page.mouse.up(); }
    for (const one of await page.evaluate((first) => {
      const out = [], all = madeUp().stations, root = document.querySelector("#radio");
      if (!root) return pages.at?.entry === "defilade_radio" && !document.querySelector("#pages[hidden]") ? ["the page is gone"] : [];
      const dials = all.map((s) => s.dial);
      if (new Set(dials).size < dials.length) out.push(`two on one place: ${dials.sort()}`);
      if (all.filter((s) => s.from).map((s) => `${s.id} ${s.dial}`).join() !== first) out.push("a mod's station changed");
      const odd = root.innerText.match(/undefined|NaN|\[object|Infinity|\bnull\b/);
      if (odd) out.push(`odd word: ${odd[0]}`);
      if (root.scrollWidth > root.clientWidth + 1) out.push(`sticks out by ${root.scrollWidth - root.clientWidth}`);
      if (document.querySelector("#radio b b, #radio b:only-child > b")) out.push("a tag from a name");
      return out;
    }, first).catch((e) => [`look: ${e.message}`])) found.add(one);
    if (!(await page.locator("#radio").count())) { await page.evaluate(() => { document.querySelector("dialog[open]")?.close(); showTab("pages"); }); await page.waitForTimeout(500); }
  }
  bad += found.size;
  console.log(`${found.size ? "FAILED" : "ok    "} run ${seed}, ${state}, ${log.length} steps, ${log.filter((l) => l.startsWith("(")).length} without effect${[...found].map((f) => `\n        ${f}`).join("")}${found.size ? `\n        last: ${log.slice(-7).join(" | ")}` : ""}`);
  await page.close();
}
await browser.close();
process.exitCode = bad ? 1 : 0;
