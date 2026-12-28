// Tries the stations of the Radio page in the manager's real window, with real files (Linux, with
// webkit2gtk-driver, xvfb, openbox and ffmpeg). The songs are made up noise.
//   cargo build -p defilade-mod-manager --features music
//   node dev/music/stations-window.mjs target/debug/defilade-mod-manager
import { spawn, spawnSync } from "node:child_process";
import * as fs from "node:fs";
import { join, resolve } from "node:path";

const program = resolve(process.argv[2]);
const work = fs.mkdtempSync("/tmp/radio-stations-");
const steam = join(work, "home/.local/share/Steam/steamapps");
const game = join(steam, "common/Defilade");
const user = join(steam, "compatdata/5246700/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Defilade");
const mod = join(game, "mods/defilade_radio");
const radioDir = join(user, "mod_music/defilade_radio");
const put = (file, what) => fs.writeFileSync(file, typeof what === "string" ? what : JSON.stringify(what));
const read = (file) => JSON.parse(fs.readFileSync(join(radioDir, file), "utf8"));

for (const dir of [join(mod, "ambience"), user, join(work, "conf"), join(work, "songs")]) fs.mkdirSync(dir, { recursive: true });
for (const file of ["Defilade.exe", "Defilade.pck", "libsentry.windows.release.x86_64.dll"]) put(join(game, file), "");
put(join(mod, "mod.json"), { id: "defilade_radio", name: "Defilade - Radio", version: "0.1.0" });
put(join(mod, "main.gd"), "extends Node\n");
put(join(mod, "manager_page.json"), { format: 1, title: "Defilade - Radio", tabs: [{ title: "Music", parts: [{ type: "music" }] }] });
put(join(work, "conf/settings.json"), { game_dir: game, check_updates: false });
const noise = (file, title, pitch) => spawnSync("ffmpeg", ["-loglevel", "error", "-f", "lavfi", "-i", `sine=f=${pitch}:d=20`, "-metadata", `title=${title}`, "-metadata", "artist=Nobody", file]);
noise(join(mod, "ambience/low.mp3"), "Low sun", 200);
put(join(mod, "ambience/library.json"), { format: 1, number: 1, songs: [{ id: "ambience-low", file: "low.mp3", kind: "mp3", title: "Low sun", artist: "", album: "", seconds: 20, gain: 0, shape: "ACF", moment: "menu" }], playlist: { id: "ambience", name: "Ambience", dial: 45, songs: ["ambience-low"] } });
["One", "Two", "Three", "Four"].forEach((title, i) => noise(join(work, `songs/${title}.mp3`), title, 300 + i * 90));

const env = { ...process.env, HOME: join(work, "home"), DMM_CONFIG_DIR: join(work, "conf"), TAURI_AUTOMATION: "true", TAURI_WEBVIEW_AUTOMATION: "true", DISPLAY: ":78" };
const port = 4566;
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const started = [spawn("Xvfb", [":78", "-screen", "0", "1200x800x24"], { stdio: "ignore" })];
await wait(600);
started.push(spawn("openbox", [], { env, stdio: "ignore" }), spawn("WebKitWebDriver", [`--port=${port}`], { env, stdio: "ignore" }));
await wait(700);

let session = "", passed = 0, failed = 0;
async function ask(path, body, method = body === undefined ? "GET" : "POST") {
  const answer = await fetch(`http://127.0.0.1:${port}/session${session && `/${session}`}${path}`, { method, body: body && JSON.stringify(body), signal: AbortSignal.timeout(15000) });
  const { value } = await answer.json();
  if (value?.error) throw Error(value.message);
  return value;
}
const run = (script, ...args) => ask("/execute/sync", { script, args });
async function until(what, seconds = 6) {
  for (const end = Date.now() + seconds * 1000; ; await wait(100)) {
    const good = await Promise.resolve().then(what).catch(() => null);
    if (good || Date.now() > end) return good;
  }
}
const check = (name, good, more = "") => { good ? passed++ : failed++; console.log(`${good ? "ok      " : "FAILED  "}${name}${more === "" ? "" : `  [${more}]`}`); };
const says = (text) => until(() => run("return document.getElementById('radio').innerText.includes(arguments[0])", text));
const press = async (what) => {
  const node = await until(() => run("return document.querySelector(arguments[0])?.checkVisibility() ? document.querySelector(arguments[0]) : null", what), 4);
  if (!node) return check(`there is ${what}`, false);
  await ask(`/element/${Object.values(node)[0]}/click`, {});
  await wait(150);
};
const typed = (text) => ask("/actions", { actions: [{ type: "key", id: "keys", actions: [...text].flatMap((value) => [{ type: "keyDown", value }, { type: "keyUp", value }]) }] });
const middle = (what) => run("const n=document.querySelector(arguments[0]);n.scrollIntoView({block:'nearest'});const b=n.getBoundingClientRect();return [b.x+b.width/2,b.y+b.height/2].map(Math.round)", what);
async function drag([x, y], [toX, toY]) {
  const move = (a, b) => ({ type: "pointerMove", duration: 60, x: a, y: b });
  await ask("/actions", { actions: [{ type: "pointer", id: "mouse", parameters: { pointerType: "mouse" }, actions: [move(x, y), { type: "pointerDown", button: 0 }, move(x + 9, y), move(toX, toY), move(toX, toY), { type: "pointerUp", button: 0 }] }] });
  await wait(250);
}
const picture = async (name) => fs.writeFileSync(join(work, `${name}.png`), Buffer.from(await ask("/screenshot"), "base64"));
const files = () => fs.readdirSync(join(radioDir, "playlists")).filter((f) => f.endsWith(".json")).map((f) => read(`playlists/${f}`));

try {
  session = (await until(() => ask("", { capabilities: { alwaysMatch: { "webkitgtk:browserOptions": { binary: program } } } }), 15)).sessionId;
  await until(() => run("return document.getElementById('tab-pages')?.checkVisibility()"), 10);
  await run("document.getElementById('tab-pages').click()");
  check("the dial shows Ambience", await until(() => run("return Boolean(document.querySelector('.dial-station'))"), 8));
  await run("radio.add([arguments[0]])", join(work, "songs"));
  check("four songs come in", await until(() => run("return radio.ownSongs ? radio.ownSongs().length === 4 : [...radio.songs().values()].filter((s) => !s.of_the_mod).length === 4"), 20));
  await run("radio.closePanel?.(); radio.go('stations', '')");

  await press('[data-focus="radio new station"]');
  await wait(200);
  await typed("Night road");
  check("typing a name", (await run("return document.getElementById('station-new-name').value")) === "Night road");
  for (const n of [1, 2, 3]) await press(`li:nth-child(${n}) > .station-tick input`);
  await picture("new");
  await press('[data-focus="radio make"]');
  const made = await until(() => files().find((s) => s.name === "Night road"));
  check("the station is a file", made?.songs.length === 3, JSON.stringify(made));

  const rows = () => run("return [...document.querySelectorAll('.station-song')].map((n) => n.dataset.song)");
  const [first, , third] = await rows();
  const [x, y] = await middle(`.station-song[data-song="${third}"]`);
  await drag(await middle(`.station-song[data-song="${first}"] .grip`), [x, y + 14]);
  check("a song is dragged to the end", await until(() => files().find((s) => s.name === "Night road").songs.at(-1) === first), (await rows()).join(" "));
  await picture("station");
  await press('[data-focus="radio undo"]');
  check("undo", await until(() => files().find((s) => s.name === "Night road").songs[0] === first));

  await run("radio.go('stations', '')");
  await wait(150);
  const mark = '.dial-station[aria-label^="Night"]';
  const [mx, my] = await middle(mark);
  await drag([mx, my], [mx + 60, my]);
  const moved = files().find((s) => s.name === "Night road").dial;
  check("dragged on the dial", moved > made.dial, `${made.dial} to ${moved}`);
  const lines = '[data-focus="radio line battle"]';
  await run("const s=document.querySelector(arguments[0]);s.value=arguments[1];s.dispatchEvent(new Event('change',{bubbles:true}))", lines, made.id);
  check("Auto's line is written", await until(() => JSON.stringify(read("moments.json")).includes(made.id)), fs.readFileSync(join(radioDir, "moments.json"), "utf8").replace(/\s+/g, " "));

  await press(mark);
  await press('[data-focus="radio tune"]');
  check("tuned in for the next start", (await says("Plays at the next start")) && read("ask.json").playlist === made.id, fs.readFileSync(join(radioDir, "ask.json"), "utf8").replace(/\s+/g, " "));
  const state = (more) => put(join(radioDir, "state.json"), { format: 1, written: Date.now() / 1000, tuned: made.id, playlist: made.id, dial: moved, playing: first, at: 3, length: 20, moment: "battle", paused: false, problems: [], ...more });
  state({});
  check("the game says what plays", await until(() => run("return Boolean(document.querySelector('.station-bar') && document.querySelector('.station-song.on') && document.querySelector('.needle:not(.parked)'))"), 4));
  await picture("playing");
  state({ playing: "", mission: "Cold Engine", title: "<b>Engine</b> Room" });
  await run("radio.go('stations', '')");
  check("a mission steers", (await says("Cold Engine plays its own music")) && (await says("<b>Engine</b> Room")));

  await press(mark);
  await press('[data-focus="radio share"]');
  const text = await until(() => run("return document.querySelector('.station-text')?.textContent"));
  check("the text for a friend", text?.includes("Night road, a station for Defilade - Radio") && text.includes("| Nobody | 0:20"));
  await run("radio.go('stations', '')");
  await press('[title="Back"]').catch(() => {});
  await press('[data-focus="radio new station"]');
  await press('[data-focus="radio friend"]');
  await run("const t=document.getElementById('station-friend-text');t.value=arguments[0];t.oninput({})", `${text.replace("Night road", "From Mara")}\n4. Not there | Nobody | 3:00`);
  check("the page knows what is missing", await says("You have 3 of them"));
  await picture("friend");
  await press('[data-focus="radio put friend"]');
  const theirs = await until(() => files().find((s) => s.name === "From Mara"));
  check("their station beside mine", theirs?.songs.length === 4 && theirs.dial !== moved, `${theirs?.dial}`);

  const file = join(radioDir, "playlists", `${made.id}.json`);
  put(`${file}.new`, { ...JSON.parse(fs.readFileSync(file, "utf8")), name: "Named in the game", number: 99 });
  fs.renameSync(`${file}.new`, file);
  check("a change from the game shows up", await until(() => run("return Boolean(document.querySelector('.dial-station[aria-label^=\"Named in\"]'))"), 4));
  check("no line sticks out", await run("const b=document.querySelector('.radio-body');return b.scrollWidth<=b.clientWidth"));
} catch (e) {
  check(`stopped: ${e.message}`, false);
  await picture("stopped").catch(() => {});
} finally {
  if (session) await ask("", undefined, "DELETE").catch(() => {});
  started.reverse().forEach((s) => s.kill());
}
console.log(`${passed} passed, ${failed} failed. Pictures: ${work}`);
process.exit(failed ? 1 : 0);
