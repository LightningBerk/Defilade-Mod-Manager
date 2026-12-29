// Tries the stations of the Radio page in the manager's real window, with real files (Linux, with
// webkit2gtk-driver, xvfb, openbox and ffmpeg). The songs are made up noise.
//   cargo build -p defilade-mod-manager --features music
//   node dev/music/stations-window.mjs target/debug/defilade-mod-manager
import * as fs from "node:fs";
import { join } from "node:path";
import { work, game, user, mod, radioDir, put, read, noise, wait, ask, run, until, check, says, press, typed, middle, drag, picture, openWindow, finish } from "./real-window.mjs";

noise(join(mod, "ambience/low.mp3"), "Low sun", 200);
put(join(mod, "ambience/library.json"), { format: 1, number: 1, songs: [{ id: "ambience-low", file: "low.mp3", kind: "mp3", title: "Low sun", artist: "", album: "", seconds: 20, gain: 0, shape: "ACF", moment: "menu" }], playlist: { id: "ambience", name: "Ambience", dial: 45, songs: ["ambience-low"] } });
["One", "Two", "Three", "Four"].forEach((title, i) => noise(join(work, `songs/${title}.mp3`), title, 300 + i * 90));

// Two mods with a station: one is on, one was just added and is off.
for (const [folder, name, dial] of [["mods/rock", "Rock", 60], ["mods_disabled/metal", "Metal", 66.5]]) {
  const dir = join(game, folder);
  fs.mkdirSync(join(dir, "songs"), { recursive: true });
  put(join(dir, "mod.json"), { id: name.toLowerCase(), name: `${name} for Radio`, version: "0.1.0", author: "Nobody", requires: ["defilade_radio"] });
  noise(join(dir, "songs/one.ogg"), "One", 500);
  put(join(dir, "radio_station.json"), { format: 1, name, dial, songs: [{ file: "songs/one.ogg", title: `${name} one`, seconds: 20 }, "songs/lost.ogg"] });
}

const stationsNow = () => fs.readdirSync(join(radioDir, "playlists")).filter((f) => f.endsWith(".json")).map((f) => read(`playlists/${f}`));

try {
  await openWindow();
  check("the dial shows Ambience", await until(() => run("return Boolean(document.querySelector('.dial-station'))"), 8));
  const dialled = () => run("return [...document.querySelectorAll('.dial-station')].map((n) => n.getAttribute('aria-label')).join('; ')");
  check("a station of another mod, too", (await dialled()).includes("Rock, 60.0, 2 songs"), await dialled());
  await press('[data-focus="radio turn on metal"]');
  check("one that was off is turned on from here", await until(async () => (await dialled()).includes("Metal, 66.5"), 8), await dialled());
  check("its folder went to the mods that load", fs.existsSync(join(game, "mods/metal/mod.json")));
  await press('.dial-station[aria-label^="Metal"]');
  await wait(200);
  check("a file that isn't there is named", await says("Its file is gone"));
  await picture("other-mod");
  await run("radio.go('stations', '')");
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
  const made = await until(() => stationsNow().find((s) => s.name === "Night road"));
  check("the station is a file", made?.songs.length === 3, JSON.stringify(made));

  const rows = () => run("return [...document.querySelectorAll('.station-song')].map((n) => n.dataset.song)");
  const [first, , third] = await rows();
  const [x, y] = await middle(`.station-song[data-song="${third}"]`);
  await drag(await middle(`.station-song[data-song="${first}"] .grip`), [x, y + 14]);
  check("a song is dragged to the end", await until(() => stationsNow().find((s) => s.name === "Night road").songs.at(-1) === first), (await rows()).join(" "));
  await picture("station");
  await press('[data-focus="radio undo"]');
  check("undo", await until(() => stationsNow().find((s) => s.name === "Night road").songs[0] === first));

  await run("radio.go('stations', '')");
  await wait(150);
  const mark = '.dial-station[aria-label^="Night"]';
  const [mx, my] = await middle(mark);
  await drag([mx, my], [mx + 60, my]);
  const moved = stationsNow().find((s) => s.name === "Night road").dial;
  check("dragged on the dial", moved > made.dial, `${made.dial} to ${moved}`);
  const lines = '[data-focus="radio line battle"]';
  await run("const s=document.querySelector(arguments[0]);s.value=arguments[1];s.dispatchEvent(new Event('change',{bubbles:true}))", lines, made.id);
  check("Auto's line is written", await until(() => JSON.stringify(read("moments.json")).includes(made.id)), fs.readFileSync(join(radioDir, "moments.json"), "utf8").replace(/\s+/g, " "));

  await press(mark);
  await press('[data-focus="radio tune"]');
  check("tuned in for the next start", (await says("The radio starts here next time")) && read("ask.json").playlist === made.id, fs.readFileSync(join(radioDir, "ask.json"), "utf8").replace(/\s+/g, " "));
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
  const theirs = await until(() => stationsNow().find((s) => s.name === "From Mara"));
  check("their station beside mine", theirs?.songs.length === 4 && theirs.dial !== moved, `${theirs?.dial}`);

  // The system's window for choosing a file can't be pressed here, so this sends what the page does after it.
  await run("window.answer='';invoke('station_do',{key:radio.key(),what:{do:'paste',text:arguments[0],name:'By hand',dial:0,chosen:{3:arguments[1]}}}).then((id)=>window.answer=id,(e)=>window.answer='no: '+e)", `${text}\n4. Not there | Nobody | 3:00`, "ambience-low");
  const answer = await until(() => run("return window.answer"));
  check("a file chosen by hand for a friend's song", stationsNow().find((s) => s.id === answer)?.songs[3] === "ambience-low", answer);

  const file = join(radioDir, "playlists", `${made.id}.json`);
  put(`${file}.new`, { ...JSON.parse(fs.readFileSync(file, "utf8")), name: "Named in the game", number: 99 });
  fs.renameSync(`${file}.new`, file);
  check("a change from the game shows up", await until(() => run("return Boolean(document.querySelector('.dial-station[aria-label^=\"Named in\"]'))"), 4));
  check("no line sticks out", await run("const b=document.querySelector('.radio-body');return b.scrollWidth<=b.clientWidth"));
} catch (e) {
  check(`stopped: ${e.message}`, false);
  await picture("stopped").catch(() => {});
} finally {
  await finish();
}
