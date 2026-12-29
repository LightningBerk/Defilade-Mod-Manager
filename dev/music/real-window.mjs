// What the tries in the manager's real window stand on: a made-up PC with a made-up game, the window,
// and hands for it. Linux, with webkit2gtk-driver, xvfb, openbox and ffmpeg. Windows, with ffmpeg and
// Microsoft's msedgedriver in the folder that EDGEWEBDRIVER names, as on GitHub's computers.
import { spawn, spawnSync } from "node:child_process";
import * as fs from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const program = resolve(process.argv[2]);
const windows = process.platform === "win32";
const work = fs.mkdtempSync(join(tmpdir(), "radio-window-"));
const steam = join(work, "home/.local/share/Steam/steamapps");
const game = join(steam, "common/Defilade");
const roaming = join(work, "roaming");
const user = windows ? join(roaming, "Godot/app_userdata/Defilade") : join(steam, "compatdata/5246700/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Defilade");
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

const env = { ...process.env, ...(windows ? { APPDATA: roaming } : { HOME: join(work, "home") }), DMM_CONFIG_DIR: join(work, "conf"), TAURI_AUTOMATION: "true", TAURI_WEBVIEW_AUTOMATION: "true", DISPLAY: ":78" };
const port = 4566;
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const started = [];
const start = (what, args = [], more = {}) => started.push(spawn(what, args, { stdio: "ignore", ...more }));
if (windows) start(join(process.env.EDGEWEBDRIVER, "msedgedriver.exe"), [`--port=${port}`, "--disable-build-check", `--log-path=${join(work, "driver.log")}`], { env });
else {
  start("Xvfb", [":78", "-screen", "0", "1200x800x24"]);
  await wait(600);
  start("openbox", [], { env });
  start("WebKitWebDriver", [`--port=${port}`], { env });
}
const wants = windows
  ? { browserName: "webview2", "ms:edgeOptions": { debuggerAddress: "127.0.0.1:9222" } }
  : { "webkitgtk:browserOptions": { binary: program } };
await wait(700);

let session = "", passed = 0, failed = 0;
async function ask(path, body, method = body === undefined ? "GET" : "POST", seconds = 15) {
  const answer = await fetch(`http://127.0.0.1:${port}/session${session && `/${session}`}${path}`, { method, body: body && JSON.stringify(body), signal: AbortSignal.timeout(seconds * 1000) });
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
  for (let n = 0; ; n++) {
    const node = await until(() => run("return document.querySelector(arguments[0])?.checkVisibility() ? document.querySelector(arguments[0]) : null", what), 4);
    if (!node) return check(`there is ${what}`, false);
    try {
      await run("arguments[0].scrollIntoView({ block: 'center' })", node); // The driver is content with one line of it below the head of the page.
      await ask(`/element/${Object.values(node)[0]}/click`, {});
      break;
    } catch (e) {
      if (n > 3 || !/not found|stale/i.test(e.message)) throw e; // The page was drawn anew in between.
    }
  }
  await wait(150);
};
const typed = (text) => ask("/actions", { actions: [{ type: "key", id: "keys", actions: [...text].flatMap((value) => [{ type: "keyDown", value }, { type: "keyUp", value }]) }] });
const middle = (what) => run("const n=document.querySelector(arguments[0]);n.scrollIntoView({block:'nearest'});const b=n.getBoundingClientRect();return [b.x+b.width/2,b.y+b.height/2].map(Math.round)", what);
async function drag([x, y], [toX, toY]) {
  const move = (a, b) => ({ type: "pointerMove", duration: 60, x: a, y: b });
  await ask("/actions", { actions: [{ type: "pointer", id: "mouse", parameters: { pointerType: "mouse" }, actions: [move(x, y), { type: "pointerDown", button: 0 }, move(x + 9, y), move(toX, toY), move(toX, toY), { type: "pointerUp", button: 0 }] }] });
  await wait(250);
}
const pictures = process.env.PICTURES || work;
fs.mkdirSync(pictures, { recursive: true });
const picture = async (name) => fs.writeFileSync(join(pictures, `${name}.png`), Buffer.from(await ask("/screenshot"), "base64"));

// The driver can start the window itself, but then nobody hears why it didn't open. So it is started here, with a door of its own, which
// a debug build opens (main.rs), and the driver goes in there.
async function openOnWindows() {
  const told = [];
  const open = async () => (await fetch("http://127.0.0.1:9222/json", { signal: AbortSignal.timeout(2000) })).json();
  // The window of the try before can take a moment to go, and holds the door meanwhile.
  await until(() => open().then(() => false, () => true), 20);
  const own = spawn(program, [], { env: { ...env, WEBVIEW2_USER_DATA_FOLDER: join(work, "webview"), WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS: "--remote-debugging-port=9222" } });
  started.push(own);
  for (const from of [own.stdout, own.stderr]) from.on("data", (text) => told.push(text));
  own.on("exit", (code) => told.push(`it ended with ${code}\n`));
  // At first there is only an empty page.
  const pages = await until(async () => (await open()).some((p) => p.type === "page" && p.url && p.url !== "about:blank"), 60);
  if (pages) return;
  console.log(`The window can't be reached. It said: ${told.join("")}`);
  console.log(spawnSync("powershell", ["-Command", "Get-CimInstance Win32_Process | Where-Object { $_.Name -match 'defilade|webview' } | Format-List Name, CommandLine"], { encoding: "utf8" }).stdout);
}

async function openWindow() {
  if (windows) await openOnWindows();
  // Windows takes long for its first one.
  session = (await ask("", { capabilities: { alwaysMatch: wants } }, "POST", 90)).sessionId;
  const there = await until(() => run("return document.getElementById('tab-pages')?.checkVisibility()"), 30);
  if (!there) throw Error(`the window shows no tabs, only ${await run("return `${location.href} ${document.readyState}: ${document.body?.innerText.slice(0, 300)}`")}`);
  await run("document.getElementById('tab-pages').click()");
}
/** Closes everything and says how it went. */
async function finish() {
  if (session) await ask("", undefined, "DELETE").catch(() => {});
  else if (windows) console.log(fs.readFileSync(join(work, "driver.log"), "utf8").slice(-3000));
  started.reverse().forEach((s) => s.kill());
  console.log(`${passed} passed, ${failed} failed. Pictures: ${pictures}`);
  process.exit(failed ? 1 : 0);
}

export { windows, work, game, user, mod, radioDir, put, read, noise, wait, ask, run, until, check, says, press, typed, middle, drag, picture, openWindow, finish };
