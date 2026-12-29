// Tries mouse presses during which the window redraws (`pressName` in ui/main.js), with the made-up mods of
// dev/fake-backend.js: they count, but never for something else than what the press began on. Needs Playwright:
// Also ticks that come quickly, and what was chosen to add when Defilade turned out to run.
//   node dev/presses.mjs
import { spawn } from "node:child_process";
import { createRequire } from "node:module";

const { chromium } = createRequire(import.meta.url)("playwright");
const server = spawn("node", [new URL("preview.mjs", import.meta.url).pathname], { stdio: ["ignore", "pipe", "inherit"] });
const at = await new Promise((done) => server.stdout.once("data", (d) => done(String(d).trim())));
const browser = await chromium.launch();
let failed = 0;

async function begin(state, show) {
  const page = await browser.newPage({ viewport: { width: 1200, height: 900 } });
  await page.goto(`${at}/?state=${state}`);
  await page.waitForFunction(() => view.mods.length && document.querySelector("#mods input"));
  await page.evaluate(show);
  return page;
}

// Presses the first of these, and in between does what the window might do by itself.
async function press(page, what, during, key) {
  const target = page.locator(what).first();
  await target.scrollIntoViewIfNeeded();
  const box = await target.boundingBox();
  if (key) await page.keyboard.down(key);
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.evaluate(during);
  await page.mouse.up();
  if (key) await page.keyboard.up(key);
  await page.waitForTimeout(200);
}

const expect = (name, is, wanted) => {
  const good = JSON.stringify(is) === JSON.stringify(wanted);
  if (!good) failed++;
  console.log(good ? `ok      ${name}` : `FAILED  ${name}: ${JSON.stringify(is)}, not ${JSON.stringify(wanted)}`);
};

const BOX = '#mods input[data-focus^="on "]:not(:disabled)';
const isOn = (page) => page.evaluate((box) => document.querySelector(box).checked, BOX);

let page = await begin("none", () => {});
const was = await isOn(page);
await press(page, BOX, () => drawTable());
expect("a press counts, although the list was drawn anew", await isOn(page), !was);
for (const key of ["Control", "Shift"]) {
  await press(page, BOX, () => drawTable(), key);
  expect(`with ${key}, which chooses mods, none is turned on or off`, await isOn(page), !was);
}
await page.close();

page = await begin("devgame", () => {
  picked = keyOf(view.mods.find((m) => m.entry === "drone"));
  showTab("pages");
  window.sent = [];
  sendPress = async (entry, { row }) => sent.push(row);
});
await page.waitForSelector(".page-table button:not(:disabled)");
await press(page, ".page-table button", () => loadPage());
expect("a button in a table on a mod's page counts for its row", await page.evaluate(() => sent), ["A"]);
await press(page, ".page-table button", async () => { times.shift(); await loadPage(); });
expect("but not for the row that took its place", await page.evaluate(() => sent), ["A"]);
await page.close();

page = await begin("risky", () => {
  window.accepted = [];
  trust = async (_, kinds) => accepted.push(kinds);
});
await page.waitForFunction(() => view.mods.some((m) => unasked(checkOf(m)).length));
await page.evaluate(() => { picked = keyOf(view.mods.find((m) => unasked(checkOf(m)).length)); draw(); });
const ACCEPT = '[data-focus="trust"]';
await press(page, ACCEPT, () => { shown = ""; draw(); });
expect("a warning is accepted", await page.evaluate(() => accepted.length), 1);
await press(page, ACCEPT, () => {
  checkOf(pickedMod()).findings.unshift({ ...checkOf(pickedMod()).findings[0], places: ["another.gd"] });
  shown = "";
  draw();
  // Where the button was, also with a longer list.
  document.querySelector('[data-focus="trust"]').style.cssText = "position: fixed; inset: 0; width: 100%; height: 100%";
});
expect("but not one that came during the press", await page.evaluate(() => accepted.length), 1);

// Ticks that come while the window still works on the one before.
const boxes = (page) => page.evaluate((box) => [...document.querySelectorAll(box)].map((b) => b.checked), BOX);
const quickly = async (page, places, pause = 40) => {
  for (const { x, y } of places) {
    await page.mouse.move(x, y);
    await page.mouse.down();
    await page.mouse.up();
    await page.waitForTimeout(pause);
  }
};
const settled = async (page) => {
  await page.waitForTimeout(100);
  await page.waitForFunction(() => !ticking && !document.body.inert);
};
// Mods that need no question and no other mod.
const plainBoxes = (page) => page.evaluate((box) => [...document.querySelectorAll(box)].map((b, i) => {
  const mod = view.mods.find((m) => b.dataset.focus === `on ${placeOf(m)}`);
  const { left, top, width, height } = b.getBoundingClientRect();
  const twice = view.mods.filter((m) => m.id === mod.id).length > 1;
  return { i, x: left + width / 2, y: top + height / 2, plain: !twice && !mod.missing.length && !mod.needs.length && !unasked(checkOf(mod)).length };
}).filter((b) => b.plain), BOX);

page = await begin("none", () => {});
await page.evaluate(() => { window.slow.set_all_enabled = 200; });
await page.waitForFunction(() => view.mods.every((m) => m.problem || checkOf(m)));
let some = (await plainBoxes(page)).slice(0, 8);
let before = await boxes(page);
await quickly(page, some);
await settled(page);
let after = await boxes(page);
expect(`${some.length} quick ticks on different boxes all count`, some.map((b) => after[b.i]), some.map((b) => !before[b.i]));
expect("and no other box changes", after.filter((_, i) => !some.some((b) => b.i === i)), before.filter((_, i) => !some.some((b) => b.i === i)));
await quickly(page, [some[0], some[1], some[1]]);
await settled(page);
expect("two quick ticks on one box take each other back", (await boxes(page)).slice(0), after.map((on, i) => (i === some[0].i ? !on : on)));
before = await boxes(page);
const play = await page.locator("#play").boundingBox();
await page.evaluate(() => { window.calls.length = 0; });
await quickly(page, [some[0], { x: play.x + play.width / 2, y: play.y + play.height / 2 }]);
await settled(page);
expect("Play isn't pressed while a tick is under way", await page.evaluate(() => window.calls.some(([name]) => name === "play")), false);
await page.evaluate(() => { window.failing.set_all_enabled = "It didn't work"; });
before = await boxes(page);
await quickly(page, some.slice(0, 3));
await settled(page);
expect("if one fails, the boxes show what is so", await boxes(page), before);
expect("and the reason stays", await page.evaluate(() => $("message-text").textContent), "It didn't work");
await page.close();

// Defilade starts while the window with what was found is open.
page = await begin("none", () => {});
await page.waitForFunction(() => !document.body.inert);
await page.evaluate(() => $("add-folder").click());
await page.waitForSelector("#review[open]");
await page.evaluate(() => window.startGame());
const picks = await page.evaluate(() => $("review-yes").textContent);
await page.click("#review-yes");
await page.waitForSelector('[data-focus="unadded-forget"]');
expect("mods that couldn't be added can't be added yet", await page.locator('[data-focus="unadded"]').count(), 0);
await page.evaluate(() => { window.closeGame(); return refresh(); });
expect("they are still there once Defilade is closed", await page.locator('[data-focus="unadded"]').textContent(), picks);
await page.click('[data-focus="unadded"]');
await page.waitForFunction(() => !document.body.inert && $("message-text").textContent.startsWith("Added"));
expect("and are gone from there once added", await page.locator('[data-focus="unadded-forget"]').count(), 0);
await page.close();

await browser.close();
server.kill();
console.log(failed ? `${failed} failed` : "All good");
process.exit(failed ? 1 : 0);
