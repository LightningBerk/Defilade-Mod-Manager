// Tries the stations of the Radio page in the preview: the dial, making and ordering stations, Auto,
// sharing, settings and what plays. Needs Playwright, and "npm run preview" running.
//   node dev/music/stations.mjs [folder for pictures] [part of a try's name]
import { createRequire } from "node:module";
import assert from "node:assert/strict";
const { chromium } = createRequire(process.env.NODE_PATH ? `${process.env.NODE_PATH}/` : import.meta.url)("playwright");
const [pictures, only = ""] = process.argv.slice(2);

const browser = await chromium.launch();
let page, failed = 0, passed = 0;
async function open(state, size = [1180, 740], scale = 1) {
  await page?.context().close();
  const context = await browser.newContext({ viewport: { width: size[0], height: size[1] }, deviceScaleFactor: scale });
  page = await context.newPage();
  page.setDefaultTimeout(1500);
  page.on("pageerror", (e) => { failed++; console.log("MISTAKE IN THE PAGE", state, e.message); });
  await page.goto(`http://127.0.0.1:5178/?state=${state}`);
  await page.waitForSelector(".station-dial", { timeout: 8000 });
  await settle();
}
const settle = () => page.waitForTimeout(90);
const picture = async (name) => pictures && page.screenshot({ path: `${pictures}/${name}.png` });
const data = () => page.evaluate(() => JSON.parse(JSON.stringify(window.madeUp())));
const station = async (id) => (await data()).stations.find((s) => s.id === id);
const newest = async () => (await data()).stations.at(-1);
const click = async (what) => { await page.locator(what).first().click(); await settle(); };
const setting = (key) => page.evaluate((key) => settings.find((s) => s.key === key).value, key);
const undo = () => click('[data-focus="radio undo"]');
const sees = async (text) => assert(await page.locator("#radio").getByText(text).filter({ visible: true }).count(), `the page doesn't say "${text}"`);
const on = (name) => `.dial-station[aria-label^="${name}"]`;
const middle = async (what, down = 0) => {
  await page.locator(what).first().scrollIntoViewIfNeeded();
  const b = await page.locator(what).first().boundingBox();
  return { x: b.x + b.width / 2, y: b.y + b.height / 2 + down };
};
async function drag(from, to, meanwhile = null) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(from.x + 8, from.y);
  await page.mouse.move(to.x, to.y, { steps: 6 });
  await meanwhile?.();
  await page.mouse.up();
  await settle();
}

const song = (id) => `.station-song[data-song="${id}"]`;
const tries = {
  "a station goes to a free place": async () => {
    await open("radio");
    const [loud, calm] = [await middle(on("Loud")), await middle(on("Calm"))];
    await drag(loud, { x: (loud.x + calm.x) / 2, y: loud.y });
    const { dial } = await station("a3");
    assert(dial > 57 && dial < 61.5, dial);
    await sees(/Loud ones is on/);
    assert.equal(await page.evaluate(() => radio.now.station), "", "letting go opened it");
    await undo();
    assert.equal((await station("a3")).dial, 61.5);
  },
  "with the keyboard alone": async () => {
    await open("radio");
    const focused = () => page.evaluate(() => document.activeElement.dataset.focus ?? "");
    const key = async (...keys) => { for (const k of keys) await page.keyboard.press(k); await settle(); };
    await page.locator(on("Winter")).focus();
    await key("Enter");
    assert.equal(await page.evaluate(() => document.activeElement.closest(".station-head, .station-title") !== null), true, "opened, and the focus is gone");
    await page.locator('[data-focus="radio more"]').focus();
    await key("Enter", "Tab", "Tab");
    assert.equal(await focused(), "radio repeat one");
    await key("Escape");
    assert.equal(await page.locator(".station-menu").count(), 0);
    assert.equal(await focused(), "radio more");
    await key("Enter", ...Array(6).fill("Tab"), "Enter");
    assert.equal((await data()).stations.some((s) => s.id === "a1"), false, "it is still on the dial");
    await undo();
    await drag(await middle(on("Loud")), await middle(on("Winter")));
    await key("Tab", "Enter");
    assert.equal(await page.locator(".station-ask").count(), 0, "the question took no key");
    assert.notEqual((await station("a3")).dial, 61.5);
  },
  "a station is let go on another": async () => {
    await open("radio");
    const onto = async () => drag(await middle(on("Loud")), await middle(on("Winter")));
    await onto();
    await picture("clash");
    await click("text=Change places");
    assert.deepEqual([(await station("a3")).dial, (await station("a1")).dial], [49.5, 61.5]);
    await undo();
    assert.deepEqual([(await station("a3")).dial, (await station("a1")).dial], [61.5, 49.5]);
    await onto();
    await page.keyboard.press("Escape");
    await settle();
    assert.equal(await page.locator(".station-ask").count(), 0);
    await onto();
    await click("text=Put it beside");
    assert([49, 50].includes((await station("a3")).dial));
  },
  "the game's own place stays free": async () => {
    await open("radio");
    await drag(await middle(on("Loud")), await middle(".dial-game"));
    assert([51, 53].includes((await station("a3")).dial));
  },
  "Auto's lines": async () => {
    await open("radio");
    await page.selectOption('[data-focus="radio line menu"]', "a3");
    await settle();
    assert.equal((await data()).auto[0], "a3");
    await undo();
    assert.equal((await data()).auto[0], "ambience");
    await page.selectOption('[data-focus="radio line end"]', "");
    await settle();
    await sees("Nothing plays then");
  },
  "songs in another order": async () => {
    await open("radio");
    await click(on("Winter"));
    const first = async (n) => (await station("a1")).songs.slice(0, n);
    await drag(await middle(`${song("own2")} .grip`), await middle(song("own5"), -12), () => picture("ordering"));
    assert.deepEqual(await first(5), ["own1", "own3", "own4", "own2", "own5"]);
    await undo();
    assert.deepEqual(await first(3), ["own1", "own2", "own3"]);
    await drag(await middle(`${song("own2")} .grip`), await middle(song("own5"), -12), () => page.keyboard.press("Escape"));
    assert.deepEqual(await first(3), ["own1", "own2", "own3"]);
    assert.equal(await page.locator(".station-lift").count(), 0);
    await page.focus(`${song("own1")} .grip`);
    for (const key of ["ArrowDown", "ArrowDown"]) { await page.keyboard.press(key); await settle(); }
    assert.deepEqual(await first(3), ["own2", "own3", "own1"]);
    for (const key of ["ArrowUp", "ArrowUp", "ArrowUp"]) { await page.keyboard.press(key); await settle(); }
    assert.deepEqual(await first(3), ["own1", "own2", "own3"]);
  },
  "a missing song is moved, too": async () => {
    await open("radio");
    await click(on("Loud"));
    await drag(await middle(`${song("w1")} .grip`), await middle(song("own9"), -12));
    assert.equal((await station("a3")).songs[0], "w1");
  },
  "songs in and out": async () => {
    await open("radio");
    await click(on("Winter"));
    await drag(await middle('.station-add li:has-text("Letters Unsent") .row'), await middle(song("own3"), -12));
    assert.equal((await station("a1")).songs[2], "own10");
    await click('.station-add li:has-text("Loud Neighbours") [title^="Add"]');
    assert.equal((await station("a1")).songs.at(-1), "own9");
    await click("#station-find");
    await page.keyboard.type("harb", { delay: 40 });
    await settle();
    assert.equal(await page.inputValue("#station-find"), "harb");
    assert.equal(await page.locator(".station-add ul li").count(), 1);
    await click(`${song("own9")} [title^="Take"]`);
    assert(!(await station("a1")).songs.includes("own9"));
    await undo();
    assert.equal((await station("a1")).songs.at(-1), "own9");
  },
  "another name": async () => {
    await open("radio");
    await click(on("Winter"));
    for (const [typed, key, name] of [["Cold road", "Enter", "Cold road"], ["x", "Escape", "Cold road"]]) {
      await click('[title="Change the name"]');
      await page.keyboard.type(typed);
      await page.keyboard.press(key);
      await settle();
      assert.equal((await station("a1")).name, name);
    }
    await click('[title="Change the name"]');
    await page.keyboard.type("Winter road");
    await page.locator(".dial-scale").click({ position: { x: 300, y: 5 }, force: true });
    await settle();
    assert.equal((await station("a1")).name, "Winter road");
  },
  "steps, shuffle and the menu": async () => {
    await open("radio");
    await click(on("Winter"));
    await click('[title^="Further right"]');
    assert.equal((await station("a1")).dial, 50);
    await click('[data-focus="radio shuffle"]');
    assert.equal((await station("a1")).shuffle, false);
    await click('[title="More"]');
    await picture("menu");
    await click("text=Repeat one song");
    assert.equal((await station("a1")).repeat, "one");
    await click('[title="More"]');
    await page.mouse.click(700, 690);
    await settle();
    assert.equal(await page.locator(".station-menu").count(), 0);
  },
  "tune in, and pause": async () => {
    await open("radiogame");
    await click(on("Winter"));
    await click('[data-focus="radio tune"]');
    assert.equal((await data()).plays.tuned, "a1");
    await sees("Playing");
    await click('[data-focus="radio pause"]');
    assert((await data()).plays.paused);
  },
  "tune in while the game is closed": async () => {
    await open("radio");
    await click(on("Loud"));
    await click('[data-focus="radio tune"]');
    await sees("The radio starts here next time");
  },
  "off the dial and back": async () => {
    await open("radio");
    await click(on("Winter"));
    await click('[title="More"]');
    await click("text=Take it off the dial");
    assert.equal(await station("a1"), undefined);
    await click("text=Removed stations (1)");
    await click('#radio button:text-is("Put back")');
    assert(await station("a1"));
    // One that Auto plays, too: what stands in for it is said, and it can be undone.
    await page.evaluate(() => radio.change({ do: "line", line: "battle", station: "a1" }, null, "station_do"));
    await click(on("Winter"));
    await click('[title="More"]');
    await click("text=Take it off the dial");
    await sees("Auto plays Ambience in the battle now");
    await undo();
    assert(await station("a1"));
  },
  "share": async () => {
    await open("radio");
    await click(on("Loud"));
    await click('[data-focus="radio share"]');
    await picture("share");
    assert((await page.textContent(".station-text")).includes("Roof of Tin | Ina Voss | 4:41"));
    await click('[title="Back"]');
    assert(await page.locator(".station-songs").count());
  },
  "a new station": async () => {
    await open("radio");
    await click("text=New station");
    await page.keyboard.type("Rainy days", { delay: 20 });
    await settle();
    assert.equal(await page.inputValue("#station-new-name"), "Rainy days");
    for (const n of [1, 2]) await page.locator(".station-tick").nth(n).click();
    const sign = await middle(".dial-sign > div");
    await drag(sign, { x: sign.x + 200, y: sign.y });
    await picture("new");
    await click('[data-focus="radio make"]');
    const s = await newest();
    assert.equal(s.name, "Rainy days");
    assert.equal(s.songs.length, 2);
    assert(s.dial > 50, s.dial);
    assert(await page.locator('h3:has-text("Rainy days")').count());
  },
  "a slow click straight from a field": async () => {
    await open("radio");
    await click("text=New station");
    await page.keyboard.type("Slow");
    for (const what of ['.station-tick >> nth=1', '[data-focus="radio make"]']) {
      const at = await middle(what);
      await page.mouse.move(at.x, at.y);
      await page.mouse.down();
      await page.waitForTimeout(150);
      await page.mouse.up();
      await settle();
    }
    const s = await newest();
    assert.deepEqual([s.name, s.songs.length], ["Slow", 1]);
  },
  "a station from a friend": async () => {
    await open("radio");
    await click("text=New station");
    await click("text=From a friend");
    await page.fill("#station-friend-text", "hello");
    await settle();
    await sees(/There is no station/);
    await page.fill("#station-friend-text", "Rainy Outpost, a station for Defilade - Radio\nPlace on the dial: 57.0\n\n1. Paper Harbour | Ina Voss | 4:14\n2. Roof of Tin | Ina Voss | 4:41\n3. Last Ferry | Marl & Tobin | 3:58");
    await settle();
    await picture("friend");
    await click('[data-focus="radio put friend"]');
    const s = await newest();
    assert.deepEqual([s.name, s.songs.length, s.wanted.length], ["Rainy Outpost", 3, 2]);
    assert.notEqual(s.dial, 57);
  },
  "Ambience can only be copied": async () => {
    await open("radio");
    await click(on("Ambience"));
    await picture("ambience");
    assert.equal(await page.locator(".station-songs .grip").count(), 0);
    await click("text=Copy as your own");
    assert.equal((await newest()).name, "My Ambience");
  },
  "Auto can be switched off": async () => {
    await open("radio");
    await page.evaluate(() => radio.go("settings"));
    await settle();
    const auto = page.locator('[data-focus="radio set auto"]');
    assert(await auto.isChecked());
    await sees("Before the first shots");
    await picture("settings");
    await auto.click();
    await page.waitForTimeout(200);
    assert.equal(await setting("auto"), false);
    await sees(/stays on the station you choose/);
    await picture("settings-auto-off");
    await page.evaluate(() => radio.go("stations"));
    await settle();
    assert.equal(await page.locator(".dial-auto, .station-line, .station-in > span").count(), 0, "Auto is still offered");
    await sees("Auto is off.");
    await click('[data-focus="radio auto settings"]');
    await page.locator(".set-auto").click(); // The whole line works.
    await page.waitForTimeout(200);
    assert.equal(await setting("auto"), true);
    await click('[data-focus="radio choose auto"]');
    assert.equal(await page.evaluate(() => document.activeElement.dataset.focus), "radio line menu");
  },
  "settings pressed again while the last answer is still coming": async () => {
    await open("radio");
    await page.evaluate(() => radio.go("settings"));
    await settle();
    await page.evaluate(() => { const load = loadPages; window.loadPages = async () => { await new Promise((r) => setTimeout(r, 400)); return load(); }; });
    const slider = page.locator('[data-focus="radio set volume"]');
    const from = await setting("volume");
    await slider.press("ArrowRight");
    await page.waitForTimeout(400); // Sent, and the page is being read again.
    await slider.press("ArrowRight");
    const last = await slider.inputValue();
    await page.waitForTimeout(1800);
    assert.notEqual(Number(last), from);
    assert.equal(await setting("volume"), Number(last));
    assert.equal(await slider.inputValue(), last);
  },
  "settings": async () => {
    await open("radiogame");
    await page.evaluate(() => radio.go("settings"));
    await page.waitForTimeout(150);
    const back = (key) => page.locator(`[data-focus="radio back ${key}"]`);
    // By keyboard, quickly: the last value counts, and the focus stays.
    const loud = page.locator('[data-focus="radio set volume"]');
    await loud.focus();
    for (let i = 0; i < 4; i++) await page.keyboard.press("ArrowRight");
    await page.waitForTimeout(500);
    assert.equal(await setting("volume"), 60);
    assert.equal(await page.evaluate(() => document.activeElement.dataset.focus), "radio set volume");
    assert.equal((await page.evaluate(() => window.sent)).filter((s) => s === "volume").length, 1, "each step went to the game");
    await back("volume").click();
    await page.waitForTimeout(150);
    assert.equal(await setting("volume"), 40);
    // With the mouse, and the little screen follows.
    const size = page.locator('[data-focus="radio set size"]');
    const { x, y, width, height } = await size.boundingBox();
    const wide = () => page.locator(".set-screen i").evaluate((n) => n.offsetWidth);
    const before = await wide();
    await page.mouse.move(x + width * 0.3, y + height / 2);
    await page.mouse.down();
    await page.mouse.move(x + width, y + height / 2, { steps: 4 });
    assert(await wide() > before);
    await page.mouse.up();
    await page.waitForTimeout(450);
    assert.equal(await setting("size"), 150);
    await click('.set-option:has-text("Keep mine")');
    await click('[data-focus="radio set key Insert"]');
    await click('.set-line:has-text("Name new songs")');
    await click('.set-line:has-text("Printed letters")');
    await page.waitForTimeout(250);
    assert.deepEqual([await setting("missions"), await setting("key"), await setting("slips"), await setting("plain")], ["Keep mine", "Insert", false, true]);
    assert.equal(await page.locator(".set-keys kbd").first().innerText(), "Insert");
    await click('[data-focus="radio look hidden"]');
    await sees(/without a word/);
    await picture("settings-changed");
    // A value of the wheel in the game, between two steps, is shown as it is.
    await page.evaluate(() => { settings.find((s) => s.key === "volume").value = 42; return loadPages(); });
    await settle();
    assert.equal(await loud.inputValue(), "42");
    // What can't be saved goes back.
    await page.evaluate(() => { window.failing.change_setting = "The game didn't answer."; });
    await click('[data-focus="radio set calm"]');
    await page.waitForTimeout(200);
    assert.equal(await page.locator('[data-focus="radio set calm"]').isChecked(), false);
    // Damaged values and settings that the page doesn't know get a plain row.
    await page.evaluate(() => { settings.find((s) => s.key === "size").value = null; settings.find((s) => s.key === "missions").value = "Never"; return loadPages(); });
    await settle();
    assert.equal(await page.locator(".set-box .page-settings .setting").count(), 2);
    await open("radioolder");
    await page.evaluate(() => radio.go("settings"));
    await settle();
    await sees("Static between stations");
    assert.equal(await page.locator(".set-auto").count(), 0);
    // Small, and with larger text.
    await open("radio", [860, 560]);
    await page.evaluate(() => { radio.go("settings"); document.body.style.zoom = 1.3; });
    await settle();
    assert(await page.evaluate(() => { const b = document.querySelector(".radio-body"); return b.scrollWidth <= b.clientWidth + 1; }), "it sticks out");
    await picture("settings-small");
  },
  "own songs go into a new station, and lost ones are named": async () => {
    await open("radiofirst");
    await click('[data-focus="radio new station"]');
    await page.fill("#station-new-name", "Evenings");
    await click('[data-focus="radio new from pc"]');
    await picture("new-from-pc");
    await click('[data-focus="radio folder"]');
    await page.waitForTimeout(2200);
    assert.equal((await newest()).name, "Evenings");
    assert.equal((await newest()).songs.length, 4);
    await open("radiogone");
    await sees("3 songs can't play.");
    await click('[data-focus="radio lost songs"]');
    assert.equal(await page.evaluate(() => radio.now.tab), "songs");
  },
  "files dropped on the dial": async () => {
    await open("radio");
    const where = async (what, down = 0) => page.evaluate((p) => radio.dropAt(p), await middle(what, down));
    assert.deepEqual((await where(on("Winter"))).to, { station: "a1" });
    assert.equal((await where(".dial-scale", 40)).to.new, true);
    assert.equal((await where(on("Ambience"))).to.new, true);
    assert.deepEqual((await where('[data-station="a2"]')).to, { station: "a2" });
    await click(on("Winter"));
    assert.deepEqual((await where(song("own3"))).to, { station: "a1" });
  },
  "stations of other mods": async () => {
    await open("radiomods");
    assert.equal(await page.locator('.station-row:has-text("From a mod")').count(), 7);
    await picture("mods");
    // Any part of Auto can have one, and it can be taken back.
    await page.selectOption('[data-focus="radio line battle"]', "radio_3/Metal");
    await settle();
    assert.equal((await data()).auto[2], "radio_3/Metal");
    await sees("In the battle: Metal.");
    await undo();
    assert.equal((await data()).auto[2], "ambience");
    // Its page has the songs, and nothing to change them with.
    await click(on("Metal"));
    await picture("mods-open");
    await sees("From the mod Metal for Radio, so it can't be changed here");
    assert.equal(await page.locator(".station-song").count(), 8);
    assert.equal(await page.locator('.station-song .grip, .station-song [title^="Take"], .station-add, .station-step, [data-focus="radio copy"], [data-focus="radio more"]').count(), 0);
    await click('.station-song [title^="Listen"]');
    await sees("Only you hear this, here in the window");
    await click('[data-focus="radio tune"]');
    await sees("The radio starts here next time");
    // One of the player's goes beside it, not onto it.
    await click('[title="All stations"]');
    await drag(await middle(on("Loud")), await middle(on("Synth")));
    assert.equal((await station("radio_4/Synth")).dial, 73);
    const loud = (await station("a3")).dial;
    assert(loud !== 73 && Math.abs(loud - 73) <= 1, loud);
    // A mod that is off, as each new one is at first, is named and turned on from here.
    assert.equal(await page.locator(on("Blues")).count(), 0);
    await sees("From mods that are off");
    await page.locator('[data-focus="radio turn on radio_7"]').scrollIntoViewIfNeeded();
    await picture("mods-off");
    await click('[data-focus="radio turn on radio_7"]');
    await page.waitForTimeout(1500);
    assert.equal(await page.locator('.station-row:has-text("Blues")').count(), 1);
    assert.equal(await page.getByText("From mods that are off").count(), 0);
    // Its songs can't go into a station of the player's.
    await page.evaluate(() => radio.go("songs"));
    await settle();
    assert.equal(await page.locator('.radio-chip:has-text("Metal")').count(), 0);
  },
  "pause pressed twice at once": async () => {
    await open("radiostation");
    // The first drawing after the press is still to come, so both go to the same button.
    await page.evaluate(() => { const b = document.querySelector('[data-focus="radio pause"]'); b.click(); b.click(); });
    await page.waitForTimeout(400);
    assert.equal((await data()).plays.paused, false);
    assert.equal(await page.locator('[data-focus="radio pause"]').getAttribute("aria-label"), "Pause in the game");
  },
  "2,000 songs stay quick": async () => {
    await open("radiomany");
    await click(on("Winter"));
    const time = await page.evaluate(async () => { const a = performance.now(); radio.draw(); await null; document.body.offsetHeight; return performance.now() - a; });
    console.log(`        drawn in ${Math.round(time)} ms`);
    assert(time < 250);
    // Whoever has scrolled stays there when the page is drawn anew, wherever the keyboard is.
    await page.locator(on("Loud")).focus();
    const place = await page.evaluate(async () => {
      const box = document.querySelector(".radio-body");
      box.scrollTop = 12000;
      radio.draw();
      await new Promise((r) => setTimeout(r, 200));
      return box.scrollTop;
    });
    assert.equal(place, 12000, "the list jumped");
  },
  "every state": async () => {
    for (const state of ["radio", "radiofirst", "radiogone", "radiogame", "radiostation", "radiobetween", "radioother", "radiomission", "radiofifteen", "radiomods"])
      for (const [name, size] of [["", [1180, 740]], ["-small", [860, 560]]]) {
        await open(state, size);
        await picture(state + name);
        const wide = await page.evaluate(() => { const b = document.querySelector(".radio-body"); return b.scrollWidth - b.clientWidth; });
        assert(wide <= 0, `${state}${name} is ${wide} px too wide`);
        if (state !== "radiofirst" && name) { await click(on("Winter")); await picture(`${state}-open${name}`); }
      }
  },
};

for (const [name, attempt] of Object.entries(tries).filter(([name]) => name.includes(only))) {
  try {
    await attempt();
    passed++;
    console.log(`ok      ${name}`);
  } catch (e) {
    failed++;
    console.log(`FAILED  ${name}: ${String(e.message).split("\n").slice(0, 5).join(" | ")}`);
    await picture(`failed-${failed}`);
  }
}
console.log(`${passed} passed, ${failed} failed`);
await browser.close();
process.exit(failed ? 1 : 0);
