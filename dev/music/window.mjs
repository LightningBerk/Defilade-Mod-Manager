// Tries the songs of the Radio page in the manager's real window, with real files. See real-window.mjs
// for what it needs. Sounds are made up noise.
//   cargo build -p defilade-mod-manager --features music
//   node dev/music/window.mjs <the built program>
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import { join } from "node:path";
import { work, mod, radioDir as L, put, wait, ask, run, until, check as ok, picture as pic, openWindow, finish } from "./real-window.mjs";

const songs = join(work, "songs");
fs.mkdirSync(join(songs, "deep"));
const noise = (file, seconds = 300) => {
  const made = spawnSync("ffmpeg", [
    "-loglevel",
    "error",
    "-f",
    "lavfi",
    "-i",
    `anoisesrc=d=${seconds}:c=pink:a=0.2:r=44100`,
    "-ac",
    "2",
    "-metadata",
    "title=Night_Drive",
    "-metadata",
    "artist=Nobody",
    ...(file.endsWith(".ogg") ? ["-c:a", "libvorbis"] : []),
    file,
  ]);
  if (made.status !== 0) throw Error(`ffmpeg: ${made.error ?? made.stderr}`);
};
for (const file of ["a.mp3", "b.ogg", "deep/c.flac"]) noise(join(songs, file));
put(join(songs, "s.txt"), "no song");
fs.writeFileSync(join(songs, "p_random.mp3"), Buffer.from(Array.from({ length: 50000 }, () => Math.random() * 256)));
noise(join(mod, "ambience/low.mp3"));
put(join(mod, "ambience/library.json"), {
  format: 1,
  number: 1,
  songs: [{ id: "ambience-low-sun", file: "low.mp3", kind: "mp3", title: "Low sun", artist: "", album: "", seconds: 300, gain: 0, shape: "ACFKM" }],
  playlist: { id: "ambience", name: "Ambience", dial: 45, songs: ["ambience-low-sun"] },
});

const later = (script, ...args) => ask("/execute/async", { script: `const done=arguments[arguments.length-1];(async()=>{${script}})().then(done,e=>done("ERR "+e))`, args });
const text = () => run("return document.getElementById('radio')?.innerText??''");
const says = (what, seconds = 5) => until(async () => (await text()).includes(what), seconds);
const rows = () => run("return [...document.querySelectorAll('#radio .radio-row[data-id]')].map(r=>[r.dataset.id,r.querySelector('b').innerText])");
/** A real click on a button with this text or this name. */
async function press(what) {
  const find =
    "return [...document.querySelectorAll('#radio button, .radio-choice button, dialog[open] button')].find(b=>(b.innerText.trim()===arguments[0]||b.dataset.focus===arguments[0])&&b.checkVisibility()&&!b.disabled)??null";
  for (let n = 0; ; n++) {
    const node = await until(() => run(find, what), 12);
    if (!node) return ok(`button ${what}`, false, (await text()).slice(0, 200).replace(/\n/g, " | "));
    try {
      return await ask(`/element/${Object.values(node)[0]}/click`, {});
    } catch (e) {
      if (n > 3 || !/not found|stale/i.test(e.message)) throw e; // The page was drawn anew in between.
    }
  }
}

try {
  await openWindow();
  await press("All songs");
  ok("the page shows Ambience", await says("Low sun"), (await text()).slice(0, 150).replace(/\n/g, " | "));
  // As a drop does it, with paths. The folder becomes the first station.
  const t0 = Date.now();
  await run("dropSongs({type:'drop',paths:[arguments[0]]})", songs);
  ok("three songs come in", await until(async () => (await rows()).length === 4, 20), ((Date.now() - t0) / 1000).toFixed(1) + " s");
  ok("a bad file is named", await says("p_random.mp3"), (await text()).split("\n").find((l) => l.includes("damaged")) ?? "");
  await pic("added");
  console.log("        ", fs.readdirSync(L).join(" "), "|", fs.readdirSync(L + "/songs").join(", "));
  const station = () => {
    const d = L + "/playlists/";
    const f = fs.readdirSync(d)[0];
    return f && [d + f, JSON.parse(fs.readFileSync(d + f))];
  };
  ok("they are a station, called like the folder", station()?.[1].songs.length === 3 && station()[1].name === "songs", JSON.stringify(station()?.[1].name));
  await press("radio work close");
  // Listening
  for (const [id, name] of await rows()) {
    const t = Date.now();
    await press("listen " + id); // A real press, or the window may not play.

    const at = await until(() => run("return !radioPlayer.paused&&radioPlayer.time>0.3?[radioPlayer.time,radioPlayer.length]:null"), 15);
    ok("listen: " + name, !!at, at ? `${at.map((x) => x.toFixed(1)).join(" of ")} after ${Date.now() - t} ms` : (await text()).slice(0, 200));
    if (at) {
      await run("const s=document.querySelector('#radio .radio-bar input');s.value=700;s.oninput();s.onchange()");
      await wait(500);
      const p = await run("return [radioPlayer.time/radioPlayer.length,radioPlayer.paused]");
      ok("   jump", p[0] > 0.69 && p[0] < 0.75, p.join());
    }
    await press("radio quiet");
  }
  // One song
  const [first, firstName] = (await rows()).find((r) => r[0] !== "ambience-low-sun");
  const inLibrary = () => JSON.parse(fs.readFileSync(L + "/library.json"));
  await run("document.querySelector(`#radio [data-id='${arguments[0]}'] .radio-names`).click()", first);
  ok("a song opens at the side", await says("On these stations"));
  await pic("song");
  await run("const i=document.querySelector('[data-focus=\"radio title\"]');i.value='New name';i.onchange()");
  ok("its title changes", await until(() => inLibrary().songs.find((s) => s.id === first)?.title === "New name"));
  await says("Changed "); // Until then the page may still show how it was before.
  await press("Undo");
  ok("and back", await until(() => inLibrary().songs.find((s) => s.id === first)?.title === firstName));
  await run("document.querySelector('[data-focus=\"radio tick even\"]').click()");
  ok("not as loud as the others", await until(() => inLibrary().songs.find((s) => s.id === first)?.gain === 0));
  await press("Remove");
  ok("a song is removed", await until(async () => (await rows()).length === 3), (await rows()).length);
  await press("Undo");
  ok("and back, on its station", (await until(async () => (await rows()).length === 4)) && station()[1].songs.includes(first));
  // A lost file, and the same one dropped again
  const lost = inLibrary().songs[0];
  fs.rmSync(L + "/songs/" + lost.file);
  ok("a lost file is noticed", await says("The file is gone"));
  await pic("lost");
  await run("dropSongs({type:'drop',paths:[arguments[0]]})", songs);
  ok("dropped again, it is back", await until(async () => !(await text()).includes("The file is gone"), 20));
  await press("radio work close");
  // The game's side changes the list
  const [f, j] = station();
  j.name = "Changed in game";
  j.number++;
  fs.writeFileSync(f + ".x", JSON.stringify(j));
  fs.renameSync(f + ".x", f);
  let t = Date.now();
  ok("a change from the game shows up", await says("Changed in game"), Date.now() - t + " ms");
  // hostile ids
  for (const id of ["../../x", "a/b", ""]) {
    const said = await later("try{await invoke('music_listen',{key:keyOf(currentEntry()),song:arguments[0]});return 'READ'}catch(e){return String(e)}", id);
    ok(`nothing is read for ${JSON.stringify(id)}`, said !== "READ", said);
  }
  await pic("all");
} catch (e) {
  ok(`it goes through: ${e.message}`, false);
}
await finish();
