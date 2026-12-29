// The manager's real window and the running Radio beside each other, on the same files: what is done in one
// has to arrive in the other. The game is the made-up one from Radio's repository. Needs what
// stations-window.mjs needs, a clone of NotInTheBand/Defilade-Radio and Godot 4.7.1.
//   node dev/music/with-radio.mjs target/debug/defilade-mod-manager <Radio's clone> <Godot>
import { spawn } from "node:child_process";
import * as fs from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { work, game, user, mod, put, read, noise, wait, run, until, check, says, press, picture, openWindow, finish } from "./real-window.mjs";

const [clone, godot] = process.argv.slice(3).map((p) => resolve(p));
const mods = dirname(mod);
fs.cpSync(join(clone, "defilade_radio"), mod, { recursive: true });
fs.cpSync(join(clone, "dev/tones/ambience"), join(mod, "ambience"), { recursive: true });
fs.mkdirSync(join(mod, "sounds"), { recursive: true });
if (!fs.existsSync(join(mod, "sounds/static.ogg"))) fs.copyFileSync(join(clone, "dev/tones/noise.ogg"), join(mod, "sounds/static.ogg"));
fs.mkdirSync(join(work, "songs/Night road"), { recursive: true });
["One", "Two", "Three", "Four"].forEach((title, i) => noise(join(work, `songs/Night road/${title}.mp3`), title, 300 + i * 90));
noise(join(work, "songs/Later.mp3"), "Later", 900);
// Another mod with a station of its own, as Radio's guide shows it.
const their = "radio_station/Example station";
fs.cpSync(join(clone, "examples/radio_station"), join(mods, "radio_station"), { recursive: true });
fs.mkdirSync(join(mods, "radio_station/music"));
["first", "second"].forEach((name, i) => noise(join(mods, `radio_station/music/${name}.wav`), name, 700 + i * 90));

// The made-up game has the player's folder where the manager looks for Defilade's.
const made = join(work, "game");
fs.cpSync(join(clone, "dev/stand_in"), made, { recursive: true });
const data = join(work, "data");
fs.mkdirSync(join(data, "godot/app_userdata"), { recursive: true });
fs.symlinkSync(user, join(data, "godot/app_userdata/Radio in a made-up game"));
const orders = join(user, "orders.txt");
let playing = null, log = "";
async function startGame() {
  put(orders, "");
  playing = spawn(godot, ["--headless", "--no-header", "--path", made, "--", join(dirname(fileURLToPath(import.meta.url)), "with-radio.gd"), "test_run", mods], { env: { ...process.env, XDG_DATA_HOME: data, XDG_CONFIG_HOME: data } });
  for (const out of [playing.stdout, playing.stderr]) out.on("data", (text) => (log += text));
}
const order = (what) => fs.appendFileSync(orders, `${what}\n`);
async function quitGame() {
  const ended = new Promise((done) => playing.once("exit", done));
  order("quit");
  await Promise.race([ended, wait(6000)]);
  playing.kill();
}

const state = () => read("state.json");
const stations = () => fs.readdirSync(join(user, "mod_music/defilade_radio/playlists")).filter((f) => f.endsWith(".json")).map((f) => read(`playlists/${f}`));
const mine = () => stations().find((s) => s.name === "Night road" || s.name === "Cold road");
const bar = () => run("return document.querySelector('.station-bar')?.innerText.replace(/\\s+/g,' ') ?? ''");
const onDial = (name) => `.dial-station[aria-label^="${name}"]`;
const later = async (name, what, seconds) => { const t = Date.now(); const good = await until(what, seconds); check(name, good, good ? `${Date.now() - t} ms` : JSON.stringify(state())); };

try {
  await openWindow();
  await until(() => run("return Boolean(document.querySelector('.dial-station'))"), 8);
  await run("radio.add([arguments[0]])", join(work, "songs/Night road"));
  check("a folder becomes a station", await until(() => mine()?.songs.length === 4, 20), JSON.stringify(mine()?.dial));
  await run("radio.closePanel(); radio.go('stations', '')");

  await run("radio.go('settings', '')");
  await wait(300);
  const settings = await run("return [...document.querySelectorAll('.set-loud, .set-option, .set-line, .set-auto')].map((n) => n.innerText.replace(/\\s+/g, ' '))");
  check("the settings can be read without the game", settings.length > 8, settings.join(" | "));
  check("each setting is one that the page knows", !(await run("return document.querySelectorAll('.set-box .page-settings').length")));
  await picture("settings");
  await run("radio.go('stations', '')");

  await startGame();
  await later("the radio starts on Auto, and the page says so", async () => state().tuned === "auto" && (await bar()).includes("Auto, main menu: Ambience"), 10);
  await picture("auto");
  await press(onDial("Night road"));
  await press('[data-focus="radio tune"]');
  await later("tune in: the game plays the new station", () => state().tuned === mine().id && mine().songs.includes(state().playing));
  await later("the page shows it", async () => (await says("Playing")) && (await bar()).includes("Night road"));
  await picture("tuned");

  const first = state().playing;
  await press('[data-focus="radio next"]');
  await later("next song", () => state().playing !== first && mine().songs.includes(state().playing));
  await press('[data-focus="radio pause"]');
  await later("pause", () => state().paused === true);
  await press('[data-focus="radio pause"]');
  await later("and on", () => state().paused === false);

  await press('[title^="Further right"]');
  await later("the station moves on the dial, and the radio with it", () => state().tuned === mine().id && Math.abs(state().dial - mine().dial) < 0.01);

  order("battle");
  await later("a battle begins: the station goes on", () => state().moment === "before" && state().tuned === mine().id);
  await run("radio.add([arguments[0]], { station: arguments[1] })", join(work, "songs/Later.mp3"), mine().id);
  check("a song is added during the battle", await until(() => mine().songs.length === 5, 15));
  await run("radio.closePanel()");
  const added = mine().songs.at(-1);
  for (let i = 0; i < 12 && state().playing !== added; i++) {
    const before = state().playing;
    await press('[data-focus="radio next"]');
    await until(() => state().playing !== before, 3);
  }
  check("and the radio plays it", state().playing === added, JSON.stringify(state().problems));
  await press(`[data-focus="radio take ${added}"]`);
  await later("taken out while it plays, the radio stays on the station", async () => mine().songs.length === 4 && state().tuned === mine().id, 4);

  await run("radio.go('stations', '')");
  await wait(200);
  await run("const s=document.querySelector('[data-focus=\"radio line before\"]');s.value=arguments[0];s.dispatchEvent(new Event('change',{bubbles:true}))", mine().id);
  await press('[data-focus="radio tune auto"]');
  await later("Auto plays the station that its line names", () => state().tuned === "auto" && mine().songs.includes(state().playing), 8);
  await picture("line");

  const choose = (station) => run("const s=document.querySelector('[data-focus=\"radio line before\"]');s.value=arguments[0];s.dispatchEvent(new Event('change',{bubbles:true}))", station);
  await choose(their);
  await later("or one of another mod", async () => state().playing.startsWith(their) && (await bar()).includes("Auto, before the first shots: Example station"), 8);
  await choose(mine().id);
  await until(() => mine().songs.includes(state().playing), 8);
  await press(onDial("Example station"));
  await press('[data-focus="radio tune"]');
  await later("tune in to another mod's station", async () => state().tuned === their && (await bar()).includes("71.5, Example station"));
  check("it stands on the same place in both", Math.abs(state().dial - 71.5) < 0.01, state().dial);
  check("and can't be changed", await says("so it can't be changed here"));
  await picture("other-mod");

  await press(onDial("Night road"));
  await press('[data-focus="radio tune"]');
  await until(() => state().tuned === mine().id);
  const id = mine().id;
  await press('[title="More"]');
  await run("[...document.querySelectorAll('.station-menu button')].find((b) => b.innerText.includes('off the dial')).click()");
  await later("off the dial while it plays: the radio doesn't stay on it", async () => !mine() && state().tuned !== id, 8);
  await later("Auto's line plays Ambience instead", () => state().playing.startsWith("ambience"), 4);
  await press('[data-focus="radio undo"]');
  check("put back", await until(() => mine()?.id === id));

  await wait(1200);
  await run("radio.go('stations', '')");
  await wait(200);
  if (state().tuned !== "auto") await press('[data-focus="radio tune auto"]');
  await until(() => state().tuned === "auto");
  await quitGame();
  await later("the game is closed, and the page says so", async () => (await bar()) === "", 20);
  await press(onDial("Night road"));
  await press('[data-focus="radio tune"]');
  check("tune in while it is closed", await says("The radio starts here next time"));
  await startGame();
  await later("the next start plays it", () => state().tuned === id && mine().songs.includes(state().playing), 10);

  // Auto switched off in the running game, as DefiladeSE passes it on, and later on the page.
  order("volume 0");
  await wait(300);
  await run("radio.go('stations', '')");
  await wait(200);
  await press('[data-focus="radio tune auto"]');
  await later("on Auto once more", () => state().tuned === "auto" && Boolean(state().playing));
  await wait(1200); // Until the song of the station before is surely gone.
  const song = state().playing;
  order("auto false");
  await later("Auto goes off: the same song on a station", () => state().tuned !== "auto" && state().playing === song);
  order("battle");
  await wait(1500);
  check("and the battle changes nothing", state().playing === song && state().tuned === state().playlist, JSON.stringify(state()));
  await quitGame();
  await until(async () => (await bar()) === "", 20);
  await run("radio.go('settings', '')");
  await wait(300);
  await press('[data-focus="radio set auto"]');
  const saved = () => JSON.parse(fs.readFileSync(join(user, "defiladese_config.json"), "utf8")).mod_settings.defilade_radio;
  check("the page saves it", await until(() => saved().auto === false), JSON.stringify(saved()));
  await picture("auto-off");
  await run("radio.go('stations', '')");
  await wait(300);
  check("no Auto on the page any more", (await says("Auto is off.")) && !(await run("return document.querySelectorAll('.dial-auto').length")));
  await startGame();
  await later("the next start has no Auto either", () => state().tuned !== "auto" && Boolean(state().playing), 10);
  await quitGame();
} catch (e) {
  check(`stopped: ${e.message}`, false);
  await picture("stopped").catch(() => {});
}
playing?.kill();
const wrong = log.split("\n").filter((l) => /ERROR|FAILED/.test(l));
check("nothing wrong in the game's log", !wrong.length, wrong.slice(0, 5).join(" | "));
await finish();
