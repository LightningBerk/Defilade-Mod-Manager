// Tries the songs of the Radio page in the preview, by keyboard alone: finding, choosing, listening,
// removing and undoing, the menu for adding, the desk for sorting, and 2,000 songs. Needs Playwright,
// and "npm run preview" running.
//   node dev/music/songs.mjs [part of a try's name]
import { createRequire } from "node:module";
import assert from "node:assert/strict";
const { chromium } = createRequire(process.env.NODE_PATH ? `${process.env.NODE_PATH}/` : import.meta.url)("playwright");
const [only = ""] = process.argv.slice(2);

const browser = await chromium.launch();
let page, failed = 0, passed = 0;
async function open(state, tab = "songs") {
  await page?.context().close();
  page = await (await browser.newContext({ viewport: { width: 860, height: 560 } })).newPage();
  page.on("pageerror", (e) => { failed++; console.log("MISTAKE IN THE PAGE", state, e.message); });
  await page.goto(`http://127.0.0.1:5178/?state=${state}`);
  await page.waitForSelector(".station-dial", { timeout: 8000 });
  await page.waitForTimeout(500); // The preview opens the page by itself.
  if (tab !== "stations") await reach(`radio tab stations`), await press("ArrowRight");
}
const press = async (...keys) => { for (const k of keys) await page.keyboard.press(k); await page.waitForTimeout(120); };
const at = () => page.evaluate(() => { const a = document.activeElement; return a?.dataset.focus ?? a?.id ?? a?.tagName; });
// Tab until something has the focus, as somebody without a mouse has to.
async function reach(name, key = "Tab", most = 90) {
  for (let i = 0; i < most; i++) {
    if ((await at()) === name) return i;
    await page.keyboard.press(key);
  }
  throw Error(`Tab never reaches "${name}", it ends at "${await at()}"`);
}
const data = () => page.evaluate(() => JSON.parse(JSON.stringify(window.madeUp())));
const seen = () => page.evaluate(() => document.querySelector("#radio").innerText);
const says = async (text) => assert((await seen()).includes(text), `the page doesn't say "${text}"`);
const chosen = () => page.evaluate(() => document.querySelector(".radio-row.at")?.dataset.id);

async function tries(name, f) {
  if (!name.includes(only)) return;
  try { await f(); passed++; console.log("ok     ", name); }
  catch (e) { failed++; console.log("FAILED ", name, "\n        ", e.message.split("\n")[0]); }
}

await tries("the tabs go by arrows", async () => {
  await open("radio");
  assert.equal(await at(), "radio tab songs");
  await press("ArrowRight"); assert.equal(await at(), "radio tab settings");
  await press("ArrowLeft"); assert.equal(await at(), "radio tab songs");
});
await tries("find a song, open it, change its title", async () => {
  await open("radio");
  await reach("radio find"); await page.keyboard.type("slow wa"); await press();
  assert.equal(await at(), "radio find");
  await page.keyboard.press("Tab"); await reach("radio list songs");
  await press("ArrowDown", "Enter");
  await says("Slow Water");
  const title = await page.evaluate(() => [...document.querySelectorAll("#radio .radio-panel input")].find((i) => i.value === "Slow Water")?.dataset.focus);
  assert(title, "no field with the title");
  await reach(title); await press("Control+a"); await page.keyboard.type("Fast Water"); await press("Enter");
  assert((await data()).songs.some((s) => s.title === "Fast Water"), "the title is the old one");
});
await tries("listen with Space, pause and stop", async () => {
  await open("radio"); await reach("radio list songs");
  await press("ArrowDown", " "); await page.waitForTimeout(400);
  const id = await chosen();
  assert.equal(await page.evaluate(() => radio.heard()), id);
  assert.equal(await at(), "radio list songs");
  await press(" "); assert.equal(await page.evaluate(() => radio.heard()), "");
  await press(" "); assert.equal(await page.evaluate(() => radio.heard()), id);
  await reach("radio quiet"); await press("Enter");
  assert(!(await page.$(".radio-bar")), "the bar is still there");
});
await tries("choose several, remove, undo", async () => {
  await open("radio"); await reach("radio list songs");
  const before = (await data()).songs.length;
  await press("ArrowDown", "Shift+ArrowDown", "Shift+ArrowDown", "Delete");
  assert.equal((await data()).songs.length, before - 3);
  await reach("radio undo"); await press("Enter");
  assert.equal((await data()).songs.length, before);
});
await tries("the menu for adding", async () => {
  await open("radio"); await reach("radio add"); await press("Enter");
  assert.equal(await at(), "radio files");
  await press("Escape"); assert.equal(await at(), "radio add");
  const before = (await data()).songs.length;
  await press("Enter", "Enter"); await page.waitForTimeout(2500);
  assert((await data()).songs.length > before, "nothing was added");
});
await tries("sort new songs, a new station, and back", async () => {
  await open("radio"); await reach("radio sort them"); await press("Enter");
  const before = await data();
  await press("n"); await page.waitForTimeout(300);
  assert.equal((await data()).stations.length, before.stations.length + 1);
  await press("u"); await page.waitForTimeout(300);
  assert.equal((await data()).stations.length, before.stations.length, "the new station stayed, empty");
  await press("1"); await page.waitForTimeout(300); await press("l"); await page.waitForTimeout(300);
  assert(!(await page.$("dialog.radio-desk[open]")), "the desk is still open");
  assert.equal(await page.evaluate(() => radio.heard()), "");
  // Closed before the program has answered: a mistake in the page would count as failed.
  await open("radio"); await reach("radio sort them"); await press("Enter");
  await page.evaluate(() => { document.querySelector('[data-focus="desk 1"]').click(); document.querySelector(".radio-desk").dispatchEvent(new Event("cancel", { cancelable: true })); });
  await page.waitForTimeout(400);
});
await tries("stations: the keyboard goes on where it was", async () => {
  await open("radio", "stations");
  await reach("radio open a2"); await press("Enter");
  assert.equal(await page.evaluate(() => document.activeElement.innerText), "Calm evening");
  await reach("radio more"); await press("Enter", "Escape");
  assert.equal(await at(), "radio more");
  assert.equal(await page.locator(".station-menu").count(), 0);
  await press("Enter", "Tab", "Tab", "Enter"); // Repeat one song.
  assert.equal(await at(), "radio more");
  const takes = await page.evaluate(() => [...document.querySelectorAll('[data-focus^="radio take "]')].map((n) => n.dataset.focus));
  await reach(takes[0]); await press("Enter");
  assert.equal(await at(), takes[1]);
  await reach("radio dial a1", "Shift+Tab"); await press("Enter");
  assert.equal(await page.evaluate(() => document.activeElement.innerText), "Winter road");
  await press("Shift+Tab", "Enter");
  assert.equal(await at(), "radio open a1");
  await reach("radio new station", "Shift+Tab"); await press("Enter"); await page.keyboard.type("By keys"); await press("Enter");
  assert.equal(await page.evaluate(() => document.activeElement.innerText), "By keys");
  await reach("radio add here"); await press("Enter", "Escape");
  assert.equal(await at(), "radio add here");
});
await tries("2,000 songs", async () => {
  await open("radiomany"); await reach("radio list songs");
  const from = Date.now();
  await press("End"); const last = await chosen();
  await press("Home"); assert.notEqual(await chosen(), last);
  await press("Control+a");
  await reach("radio find", "Shift+Tab"); await page.keyboard.type("gravel 12"); await press();
  const [rows, ms] = [await page.locator(".radio-list .radio-row").count(), Date.now() - from];
  assert(rows > 0 && rows < 60, `${rows} rows are drawn`);
  assert(ms < 4000, `it took ${ms} ms`);
});
await tries("hundreds come in, and the window goes on", async () => {
  await open("radio");
  const [longest, drawn] = await page.evaluate(async () => {
    window.slowSongs = 1;
    let last = performance.now(), longest = 0, drawn = 0;
    const clock = setInterval(() => { const at = performance.now(); longest = Math.max(longest, at - last); last = at; }, 10);
    new MutationObserver(() => drawn++).observe(document.querySelector("#radio"), { childList: true, subtree: true });
    await radio.add(Array.from({ length: 400 }, (_, i) => `C:/Music/Zebra ${i}.mp3`), { station: "a2" });
    clearInterval(clock);
    return [Math.round(longest), drawn];
  });
  assert(longest < 400, `it stood still for ${longest} ms`);
  assert(drawn < 100, `it was drawn ${drawn} times`);
});
await tries("no more than 2,000", async () => {
  await open("radiomany");
  const own = (await data()).songs.filter((s) => !s.of_the_mod).length;
  await page.evaluate((n) => { window.slowSongs = 1; radio.add(Array.from({ length: n }, (_, i) => `C:/Music/Zebra ${i}.mp3`), { station: "a2" }); }, 2005 - own);
  await page.waitForTimeout(900);
  await says("5 files stayed out");
  assert(!(await seen()).includes("need a look"), "each of them stands there, too");
});
await tries("a first visit, with the mod off", async () => {
  await open("radionew", "stations");
  await says("Add your own songs"); await reach("radio turn on"); await press("Enter"); await page.waitForTimeout(500);
  assert(!(await seen()).includes("The radio is off"), "it still says that the radio is off");
  await reach("first songs"); await press("Enter"); await page.waitForTimeout(2500);
  assert(!(await seen()).includes("Add your own songs"), "it still asks for the first songs");
});

await browser.close();
console.log(`${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
