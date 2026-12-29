// Made-up songs and stations for the page of Defilade - Radio in the preview (npm run preview).
// ?state=radio (a few songs), radiofirst (none yet), radionew (none yet, and the mod is off), radiooff (the mod is off), radiogone (three can't play), radiomany (2,000),
// radiogame (the game runs and plays, on Auto), radiostation (tuned to a station), radiobetween (between
// two), radioautooff (Auto is switched off), radioolder (the mod has other settings than the page expects), radioother (on a station of another mod), radiomission (a mission steers it), radiofifteen (that many stations), radiomods (mods bring seven of thirteen, and one more is off). Files that are dropped or chosen come in one after the other:
//   dragFiles("drop", ["C:/Music/x.mp3"], { x: 500, y: 300 })
{
  const state = new URLSearchParams(location.search).get("state");
  const AMBIENCE = [["Lantern", 312, "menu"], ["Map Table", 298, "menu"], ["Nine Days of Static", 341, "menu"], ["Before the Trucks", 305, "before"], ["Tree Line", 318, "before"], ["Three Houses", 287, "before"], ["Vulpen Wood", 330, "before"], ["Cold Engine", 303, "battle"], ["Contact", 296, "battle"], ["Sallow Bridge", 322, "battle"], ["Until Morning", 317, "end"], ["The Road West", 345, "end"], ["Roll Call", 302, "end"]];
  const OWN = [["Paper Harbour", "Ina Voss", 254], ["Snow on the Relay", "Ina Voss", 276], ["Slow Water", "Marl & Tobin", 243], ["Harbour Lights Out", "Ina Voss", 231], ["Gravel", "Low Ridge", 218], ["Diesel Hymn", "Low Ridge", 247], ["Hold the Orchard", "Low Ridge", 262], ["Red Lamp", "Ferrow", 225], ["Sixteen Tons of Rain", "Ferrow", 289], ["Loud Neighbours", "Marl & Tobin", 198], ["Letters Unsent", "Ina Voss", 271], ["take 3 final FINAL", "", 187]];
  const shape = (n) => Array.from({ length: 200 }, (_, i) => String.fromCharCode(65 + Math.round(12 + 9 * Math.sin(i / 9 + n) * Math.sin(i / 31) + ((i * 7 + n) % 5)))).join("");
  const today = Math.floor(Date.now() / 1000);
  const song = (id, title, artist, seconds, more = {}) => ({ id, file: `${title}.mp3`, title, artist, album: "", seconds, gain: 0, shape: shape(title.length), cover: false, skip: false, moment: "", of_the_mod: false, from: "", gone: false, damaged: false, added: today, even: true, measured: 0, ...more });
  let songs = AMBIENCE.map(([title, seconds, moment], i) => song(`ambience-${i}`, title, "", seconds, { of_the_mod: true, moment, added: 0 }));
  const own = OWN.map(([title, artist, seconds], i) => song(`own${i}`, title, artist, seconds, { added: today - i * 40000, gain: (i % 5) * 2 - 4, cover: i % 4 === 0 }));
  if (!["radiofirst", "radionew"].includes(state)) songs.push(...own);
  if (state === "radiogone") Object.assign(own[2], { gone: true }), Object.assign(own[5], { gone: true }), Object.assign(own[7], { damaged: true });
  if (state === "radiomany") for (let i = 0; i < 1980; i++) songs.push(song(`many${i}`, `${OWN[i % 12][0]} ${i}`, OWN[(i * 5) % 12][1], 120 + (i * 37) % 240, { added: today - i * 5000 }));
  const station = (id, name, dial, list, more = {}) => ({ id, name, about: "", songs: list, shuffle: true, repeat: "all", place: 0, dial, wanted: [], of_the_mod: false, from: "", ...more });
  let stations = [station("ambience", "Ambience", 45, songs.filter((s) => s.of_the_mod).map((s) => s.id), { of_the_mod: true })];
  if (!["radiofirst", "radionew"].includes(state)) stations.push(station("a1", "Winter road", 49.5, ["own1", "own2", "own3", "own4", "own5", "own6", "own7", "ambience-4"]), station("a2", "Calm evening", 57, ["own0", "own2", "own3"]), station("a3", "Loud ones", 61.5, ["own9", "own5", "w1", "own8", "own7"], { wanted: [{ id: "w1", title: "Roof of Tin", artist: "Ina Voss", seconds: 281 }] }));
  // What other mods bring, as `guests.rs` gives it.
  const theirs = [];
  if (state === "radiomods") {
    const mods = [["Oldies", 33.5, 8], ["Country", 39, 8], ["Rock", 60, 8], ["Metal", 66.5, 8], ["Synth", 73, 8], ["Hip hop", 80, 10], ["Jazz", 85.5, 10], ["Blues", 76.5, 6]];
    mods.forEach(([name, dial, number], n) => {
      const from = `${name} for Radio`;
      const ids = Array.from({ length: number }, (_, i) => `radio_${n}/${name}/${i}`);
      // One mod doesn't say how long its songs are, and one has lost a file.
      theirs.push(...ids.map((id, i) => song(id, `${name} song ${i + 1}`, i % 3 ? "" : "Nobody", n === 5 ? 0 : 170 + i * 11, { of_the_mod: true, from, shape: "", gone: n === 6 && i === 2 })));
      stations.push(station(`radio_${n}/${name}`, name, dial, ids, { of_the_mod: true, from }));
    });
    ["From Mara", "Night watch", "Downhill"].forEach((name, i) => stations.push(station(`c${i}`, name, [54.5, 63, 70][i], songs.slice(i * 3, i * 3 + 5).map((x) => x.id))));
  }
  if (state === "radiofifteen") ["Old tapes", "Night watch", "Downhill", "Two trumpets", "From Mara", "Rainy days", "Only piano", "Tank weather", "Last ten minutes", "Sunday", "Not sorted yet"].forEach((name, i) => stations.push(station(`b${i}`, name, [43, 47, 48.5, 51, 53.5, 54.5, 55.5, 58.5, 60, 62.5, 63.5][i], songs.slice(i, i * 2 + 4).map((x) => x.id))));
  if (state === "radiomany") stations[1].songs.push(...songs.filter((s, i) => i % 3 === 0 && !s.of_the_mod && !stations[1].songs.includes(s.id)).map((s) => s.id));
  let removed = [];
  const isOff = (s) => s.from && mods.some((m) => m.id === s.id.split("/")[0] && !m.active_folder);
  let removedStations = [];
  let auto = ["ambience", "ambience", "ambience", "ambience"];
  let stop = false;
  let hear = () => {};
  const at = (list, id, what) => list.find((x) => x.id === id) ?? (() => { throw `This ${what} is no longer there.`; })();
  const nextId = () => Math.random().toString(16).slice(2, 10);
  const freeDial = (wish) => {
    const taken = [45, 51.5, 52, 52.5, ...stations.map((s) => s.dial)];
    for (let d = wish || 48; d <= 87.5; d += 0.5) if (!taken.includes(d)) return d;
    return 30;
  };
  const steps = {
    remove: ({ songs: ids }) => { removed.push(...songs.filter((s) => ids.includes(s.id))); songs = songs.filter((s) => !ids.includes(s.id)); },
    put_back: ({ songs: ids }) => { songs.push(...removed.filter((s) => ids.includes(s.id))); removed = removed.filter((s) => !ids.includes(s.id)); },
    empty_removed: () => { removed = []; },
    retitle: ({ song: id, title, artist }) => Object.assign(at(songs, id, "song"), { title, artist }),
    skip: ({ song: id, on }) => { at(songs, id, "song").skip = on; },
    even: ({ song: id, on }) => { const s = at(songs, id, "song"); s.even = on; if (on) s.gain = s.measured; else [s.measured, s.gain] = [s.gain, 0]; },
  };
  const put = (id, ids, before = null) => {
    const s = at(stations, id, "station");
    if (s.of_the_mod) throw "This station came with the mod. Make a copy to change it.";
    s.songs = s.songs.filter((x) => !ids.includes(x));
    const i = before === null ? -1 : s.songs.indexOf(before);
    s.songs.splice(i < 0 ? s.songs.length : i, 0, ...ids);
  };
  const stationSteps = {
    new: ({ name, dial, songs: ids }) => { const id = nextId(); stations.push(station(id, name || "New station", freeDial(dial), [...ids])); return id; },
    share: ({ station: id }) => {
      const s = at(stations, id, "station");
      const lines = s.songs.map((x) => songs.find((y) => y.id === x) ?? s.wanted.find((y) => y.id === x)).filter(Boolean).map((x, i) => `${i + 1}. ${x.title} | ${x.artist} | ${Math.floor(x.seconds / 60)}:${String(x.seconds % 60).padStart(2, "0")}`);
      return `${s.name}, a station for Defilade - Radio\nPlace on the dial: ${s.dial.toFixed(1)}\n\`\`\`\n${lines.join("\n")}\n\`\`\`\nTo add it: Mod pages, Defilade - Radio, New station, From a friend, and paste this text.`;
    },
    paste: ({ text, name, dial, chosen }) => {
      const id = nextId();
      const all = readText(text).songs.map((s, i) => ({ ...s, id: chosen[i] ?? s.have ?? `wanted-${id}${i}` }));
      stations.push(station(id, name || "From a friend", freeDial(dial), all.map((s) => s.id), { wanted: all.filter((s) => s.id.startsWith("wanted-")) }));
      return id;
    },
    remove: ({ station: id }) => { const s = at(stations, id, "station"); stations = stations.filter((x) => x !== s); removedStations.unshift({ kept: `${id}.json`, name: s.name, songs: s.songs.length, s }); return `${id}.json`; },
    put_back: ({ kept }) => { const r = removedStations.find((x) => x.kept === kept); removedStations = removedStations.filter((x) => x !== r); stations.push(r.s); },
    name: ({ station: id, name }) => { at(stations, id, "station").name = name; },
    shuffle: ({ station: id, on }) => { at(stations, id, "station").shuffle = on; },
    repeat: ({ station: id, how }) => { at(stations, id, "station").repeat = how; },
    move: ({ station: id, dial, swap }) => {
      const other = stations.find((s) => s.dial === dial && s.id !== id);
      const s = at(stations, id, "station");
      if (other && !swap) throw `${other.name} is on ${dial.toFixed(1)}.`;
      if (other) other.dial = s.dial;
      s.dial = dial;
    },
    put: ({ station: id, songs: ids, before }) => put(id, ids, before),
    take: ({ station: id, songs: ids }) => { const s = at(stations, id, "station"); s.songs = s.songs.filter((x) => !ids.includes(x)); },
    found: ({ station: id, wanted, song: s }) => { const l = at(stations, id, "station"); l.songs = l.songs.map((x) => (x === wanted ? s : x)); l.wanted = l.wanted.filter((w) => w.id !== wanted); },
    line: ({ line, station: id }) => { auto[["menu", "before", "battle", "end"].indexOf(line)] = id; },
    ask: ({ what, station: id }) => {
      const dial = stations.find((s) => s.id === id)?.dial ?? 0;
      if (!plays) return void (what === "tune" && (parked = { tuned: id, dial }));
      if (what === "tune") Object.assign(plays, { tuned: id, dial, station: id === "auto" ? auto[2] : id, song: id === "auto" ? "ambience-9" : at(stations, id, "station").songs[0] ?? "" });
      else plays.paused = what === "pause";
    },
  };
  const readText = (text) => {
    const lines = [...text.matchAll(/^>?\s*\d+\. (.+?)(?: \| (.+?))? \| (\d+):(\d\d)$/gm)].map(([, title, artist = "", m, s]) => ({ title, artist, seconds: m * 60 + Number(s), have: songs.find((x) => x.title === title)?.id ?? null }));
    if (!lines.length) throw "There is no station in this text. Copy all of what your friend sent, with the lines that begin with a number.";
    return { name: text.match(/^>?\s*(.+), a station for/m)?.[1] ?? "", dial: Number(text.match(/dial: ([\d.]+)/)?.[1] ?? 0), songs: lines };
  };
  const began = Date.now();
  let parked = { tuned: "auto", dial: 0 };
  const plays = {
    radiogame: {}, radiostation: { song: "own2", station: "a1", tuned: "a1", dial: 49.5 }, radiobetween: { song: "", station: "", tuned: "", dial: 55, length: 0 },
    radioother: { song: "", title: "", station: "", tuned: "", other: "Desert Hits", dial: 63 },
    radiomission: { song: "", title: "Engine Room", station: "", mission: "Cold Engine", problems: [["old demo.mp3", "damaged"]] },
  }[state];
  if (plays) for (const [name, value] of Object.entries({ song: "ambience-9", title: "", station: "ambience", tuned: "auto", dial: 0, moment: "battle", paused: false, length: 322, mission: "", other: "", problems: [] })) plays[name] ??= value;
  const playing = () => plays ? { ...plays, at: plays.length && ((Date.now() - began) / 1000 + 127) % plays.length } : null;
  // A quiet tone, only so that the window has something to play here.
  const tone = () => {
    const rate = 8000, n = rate * 20, data = new DataView(new ArrayBuffer(44 + n * 2));
    [..."RIFF"].forEach((c, i) => data.setUint8(i, c.charCodeAt(0)));
    data.setUint32(4, 36 + n * 2, true);
    [..."WAVEfmt "].forEach((c, i) => data.setUint8(8 + i, c.charCodeAt(0)));
    for (const [place, size, value] of [[16, 4, 16], [20, 2, 1], [22, 2, 1], [24, 4, rate], [28, 4, rate * 2], [32, 2, 2], [34, 2, 16], [40, 4, n * 2]]) size === 4 ? data.setUint32(place, value, true) : data.setUint16(place, value, true);
    [..."data"].forEach((c, i) => data.setUint8(36 + i, c.charCodeAt(0)));
    for (let i = 0; i < n; i++) data.setInt16(44 + i * 2, Math.sin(i / 12) * 2000, true);
    return data.buffer;
  };
  // Read as a picture, because the page's rules let it fetch nothing.
  const look = async ({ name }) => {
    const image = new Image();
    image.src = `/radio/looks/${name}.webp`;
    await image.decode();
    const c = Object.assign(document.createElement("canvas"), { width: image.width, height: image.height });
    c.getContext("2d").drawImage(image, 0, 0);
    return (await new Promise((done) => c.toBlob(done))).arrayBuffer();
  };
  const picture = async (id) => {
    const c = Object.assign(document.createElement("canvas"), { width: 64, height: 64 });
    const g = c.getContext("2d");
    const hue = [...id].reduce((n, x) => n * 31 + x.charCodeAt(0), 7) % 360;
    g.fillStyle = `hsl(${hue} 40% 35%)`; g.fillRect(0, 0, 64, 64);
    g.fillStyle = `hsl(${hue + 40} 60% 70%)`; g.fillRect(12, 34, 40, 8);
    return (await new Promise((done) => c.toBlob(done))).arrayBuffer();
  };
  const wait = (ms) => new Promise((done) => setTimeout(done, ms));
  const WHY = { wma: "The radio can't read .wma. A free converter can turn it into .mp3.", txt: "This isn't a kind of song that can be added." };
  const commands = {
    music: ({ seen }) => {
      const here = (s) => ({ ...s, songs: s.songs.filter((id) => !removed.some((r) => r.id === id)) }); // As `playlists` in store.rs.
      const all = structuredClone({ songs, removed, stations: { all: stations.filter((s) => !isOff(s)).map(here), songs: theirs, kept: stations.filter((s) => s.from).map((s) => s.dial), off: stations.filter(isOff).map((s) => [s.id.split("/")[0], s.name, s.dial]), removed: removedStations.map(({ s, ...r }) => r), auto, parked } });
      const mark = JSON.stringify(all);
      return { mark, all: mark === seen ? null : all, playing: playing() };
    },
    music_do: ({ what }) => steps[what.do](what) ?? null,
    station_do: ({ what }) => stationSteps[what.do](what) ?? null,
    station_paste: ({ text }) => readText(text),
    music_choose: ({ folder }) => (folder ? ["C:/Music/New ones"] : ["C:/Music/Paper Boats.flac", "C:/Music/old_mixdown_v2.wma", "C:/Music/Gravel (1).mp3", "C:/Music/bridge take 4.mp3", "C:/Music/Kilometre Nine.ogg", "C:/Music/Tin Roof.mp3", "C:/Music/Two Rivers.mp3"]),
    music_stop: () => { stop = true; },
    music_add: async ({ paths, to }) => {
      stop = false;
      if (paths[0].endsWith("New ones")) to.name ||= "New ones", paths = ["Ash Wednesday.mp3", "Long Way Down.mp3", "Tin Roof.mp3", "Two Rivers.mp3"];
      const names = paths.map((p) => p.split("/").at(-1));
      const files = [];
      hear({ payload: { done: 0, of: names.length, names } });
      for (const [i, name] of names.entries()) {
        await wait(window.slowSongs ?? 400);
        const [, title, ending] = name.match(/^(.*)\.(\w+)$/);
        const same = songs.find((s) => name.startsWith(s.title));
        const file = { name, id: null, why: null };
        if (stop) file.why = "Stopped.";
        else if (WHY[ending] || title.includes("take 4")) file.why = WHY[ending] ?? "This file is damaged or isn't a song. Get it again from where you have it.";
        else if (songs.filter((s) => !s.of_the_mod).length >= 2000) file.why = "The radio is full. It holds up to 2,000 songs.";
        else if (same) Object.assign(file, { id: same.id, why: "You have this song already." });
        else {
          file.id = nextId();
          songs.push(song(file.id, title, "", 200 + i, { added: Math.floor(Date.now() / 1000) }));
        }
        files.push(file);
        if (file.id && to.new && !to.station) to.station = stationSteps.new({ name: to.name || "My songs", dial: to.dial, songs: [] });
        if (file.id && to.station) put(to.station, [file.id]);
        if (!stop) hear({ payload: { done: i + 1, of: names.length, last: [i, file] } });
      }
      return { files, station: to.station ?? "", problem: null };
    },
    music_replace: ({ song: id }) => (Object.assign(at(songs, id, "song"), { gone: false, damaged: false }), id),
    music_find: () => songs.filter((s) => s.gone).map((s) => (s.gone = false)).length,
    music_show: () => null,
    music_listen: tone,
    music_cover: ({ song: id }) => picture(id),
    music_look: look,
  };
  const tauri = window.__TAURI__;
  const { invoke } = tauri.core;
  tauri.core.invoke = async (name, args = {}) => {
    if (name === "change_setting") {
      window.sent.push(args.setting);
      if (window.failing[name]) throw window.failing[name];
    }
    if (!(name in commands)) return invoke(name, args);
    await wait(10);
    window.calls.push([name, args]);
    if (window.failing[name]) throw window.failing[name];
    return commands[name](structuredClone(args));
  };
  const { listen } = tauri.event;
  tauri.event.listen = (name, f) => (name === "music-added" ? Promise.resolve((hear = f)) : listen(name, f));
  // As the mod registers them, all without a word that they count at once.
  const setting = (key, label, kind, value, more = {}) => ({ ...bool(key, label, value), kind, at_once: false, ...more });
  const percent = (key, label, value, min = 0, max = 100) => setting(key, label, "float", value, { min, max, step: 5 });
  window.sent = []; // The names of settings that the page changed.
  window.settings = [
    setting("auto", "Auto changes the music with the match", "bool", true),
    percent("volume", "Your music", 40), percent("voices", "Mission voices", 100), percent("sounds", "Mission sounds", 80),
    setting("missions", "Missions with their own music", "choice", "Ask me", { options: ["Ask me", "Always let them", "Keep mine"] }),
    percent("size", "Size of the radio in %", 100, 80, 150),
    setting("slips", "While the radio is hidden, show the name of a new song", "bool", true),
    setting("calm", "Less motion", "bool", false),
    setting("plain", "Printed letters on the radio instead of handwriting", "bool", false),
    setting("key", "Key for the radio", "choice", "J", { options: ["J", "I", "O", "Insert"] }),
  ];
  if (state === "radioautooff") settings[0].value = false;
  if (state === "radioolder") settings.shift(), settings.push(setting("static", "Static between stations", "bool", true)); // Without a switch for Auto, and with one that the page doesn't know.
  mods.push(mod("defilade_radio", "Defilade - Radio", "0.1.0", "NotInTheBand", "A radio with your own songs.", settings));
  if (["radiooff", "radionew"].includes(state)) mods.at(-1).active_folder = mods.at(-1).enabled = false;
  if (state === "radiomods") mods.push({ ...mod("radio_7", "Blues for Radio", "0.1.0", "NotInTheBand", "Blues, 76.5 on the dial.", []), active_folder: false, enabled: false });
  running = Boolean(plays);
  window.madeUp = () => ({ songs, stations, auto, plays, removedStations });
  pageFor.defilade_radio = () => ({ format: 1, title: "Defilade - Radio", text: "", live: false, left_out: false, tabs: [{ title: "Music", parts: [{ type: "music" }] }] });
  document.addEventListener("DOMContentLoaded", () => setTimeout(() => {
    pages.at = { root: 0, entry: "defilade_radio", active_folder: !["radiooff", "radionew"].includes(state) };
    showTab("pages");
  }, 400));
}
