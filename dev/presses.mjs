// Tries mouse presses during which the window redraws (`pressName` in ui/main.js), with the made-up mods of
// dev/fake-backend.js: they count, but never for something else than what the press began on. Needs Playwright:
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

await browser.close();
server.kill();
console.log(failed ? `${failed} failed` : "All good");
process.exit(failed ? 1 : 0);
