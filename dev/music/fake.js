// Made-up songs and stations for looking at the page of Defilade - Radio in a browser, behind
// `npm run preview`. Loaded after fake-backend.js in the states that begin with "radio":
// radio (the game runs, on Auto), radiostation (tuned to a station), radiobetween (static),
// radiomission (a mission steers), radioclosed, radiomany (15 stations), radioempty (just
// installed), radiobig (2,000 songs).
{
  const ambience = [["Lantern", "menu"], ["Map Table", "menu"], ["Nine Days of Static", "menu"], ["Until Morning", "before"], ["Tree Line", "before"], ["Three Houses", "before"], ["Vulpen Wood", "before"], ["Before the Trucks", "before"], ["Bread Run", "before"], ["Contact", "battle"], ["Sallow Bridge", "battle"], ["Danger Close", "battle"], ["Borrowed Tank", "battle"], ["Dust and Rotors", "battle"], ["Nineteen Wounded", "battle"], ["The Chapel", "end"], ["Cold Engine", "end"], ["The Road West", "end"], ["Roll Call", "end"], ["Three Minutes Late", "end"]];
  const own = [["Snow on the Relay", "Ina Voss", 276], ["Slow Water", "Marl & Tobin", 243], ["Harbour Lights Out", "Ina Voss", 231], ["Gravel", "Low Ridge", 218], ["Diesel Hymn", "Low Ridge", 247], ["Hold the Orchard", "Ferrow", 262], ["Red Lamp", "Ferrow", 199], ["Paper Harbour", "Ina Voss", 254], ["Sixteen Tons of Rain", "Ferrow", 289], ["Loud Neighbours", "Marl & Tobin", 198], ["Letters Unsent", "Ina Voss", 271], ["take 3 final FINAL", "", 187]];
  const song = (title, artist, seconds, i, more = {}) => ({ id: `${more.of_the_mod ? "a" : "s"}${i}`, file: `${title}.mp3`, title, artist, album: "", seconds, gain: 0, shape: "", cover: false, skip: false, moment: "", of_the_mod: false, gone: false, damaged: false, added: 1798300000 + i * 4000, even: true, ...more });
  const now = {
    songs: [...ambience.map(([title, moment], i) => song(title, "Ambience", 240 + ((i * 37) % 120), i, { of_the_mod: true, moment })), ...own.map(([t, a, s], i) => song(t, a, s, i))],
    removed: [], gone: [], auto: ["ambience", "winter", "ambience", "calm"], playing: null, parked: { tuned: "auto", dial: 0 },
  };
  const station = (id, name, dial, songs, more = {}) => ({ id, name, about: "", songs, shuffle: false, repeat: "all", place: 1, dial, wanted: [], of_the_mod: false, ...more });
  now.all = [station("ambience", "Ambience", 45, ambience.map((_, i) => `a${i}`), { of_the_mod: true }),
    station("winter", "Winter road", 49.5, ["s0", "s1", "s2", "s3", "a4", "s4", "s5", "s6", "a10", "a11"]),
    station("calm", "Calm evening", 57, ["s7", "s1", "s2", "s10", "a0"]), station("loud", "Loud ones", 61.5, ["s4", "s9", "s3", "w1", "a13", "a12"], { wanted: [{ id: "w1", title: "Roof of Tin", artist: "Ina Voss", seconds: 281 }] })];
  if (state === "radiomany") {
    const names = ["Old tapes", "Night watch", "Downhill", "Two trumpets", "From Mara", "Rainy days", "Only piano", "Tank weather", "Last ten minutes", "Sunday", "Not sorted yet"];
    [43, 47, 48.5, 51, 53.5, 54.5, 55.5, 58.5, 60, 62.5, 63.5].forEach((d, i) => now.all.push(station(`m${i}`, names[i], d, now.songs.slice(i, i + 4 + i).map((s) => s.id))));
  }
  if (state === "radiobig") for (let i = 12; i < 2000; i++) now.songs.push(song(`Song number ${i} with a rather long name <b>x</b>`, "Somebody & Others", 100 + (i % 300), i));
  if (state === "radioempty") Object.assign(now, { songs: now.songs.filter((s) => s.of_the_mod), all: now.all.slice(0, 1), auto: Array(4).fill("ambience") });
  const at = Date.now() - 127000;
  const plays = (more) => ({ song: "a10", title: "", station: "ambience", tuned: "auto", dial: 0, moment: "battle", paused: false, at: 0, length: 322, mission: "", problems: [], ...more });
  if (!["radioclosed", "radioempty"].includes(state)) {
    running = true;
    now.playing = plays(state === "radiostation" ? { song: "s1", station: "winter", tuned: "winter", dial: 49.5 }
      : state === "radiobetween" ? { song: "", station: "", tuned: "", dial: 55, length: 0 }
      : state === "radiomission" ? { song: "", title: "Engine Room", station: "", mission: "Cold Engine", problems: [["old demo.mp3", "damaged"]] } : {});
  }
  const byId = (id) => { const s = now.all.find((p) => p.id === id); if (!s) throw "This station is no longer there."; return s; };
  const read = (text) => {
    const songs = [...text.matchAll(/^>?\s*\d+\. (.+?)(?: \| (.+?))? \| (\d+):(\d\d)$/gm)].map(([, title, artist = "", m, s]) => ({ title, artist, seconds: m * 60 + +s, have: now.songs.find((x) => x.title === title)?.id ?? null }));
    if (!songs.length) throw "There is no station in this text. Copy all of what your friend sent, with the lines that begin with a number.";
    return { name: text.match(/^>?\s*(.+), a station for/m)?.[1] ?? "", dial: +(text.match(/dial: ([\d.]+)/)?.[1] ?? 0), songs };
  };
  let made = 0;
  const steps = {
    new: ({ name, dial, songs }) => { const id = `n${++made}`; now.all.push(station(id, name, dial, [...songs])); return id; },
    share: ({ station: id }) => { const p = byId(id); return `${p.name}, a station for Defilade - Radio\nPlace on the dial: ${p.dial.toFixed(1)}\n\`\`\`\n${p.songs.map((x, i) => { const s = now.songs.find((y) => y.id === x) ?? p.wanted.find((y) => y.id === x); return `${i + 1}. ${s.title} | ${s.artist} | ${Math.floor(s.seconds / 60)}:${String(s.seconds % 60).padStart(2, "0")}`; }).join("\n")}\n\`\`\`\nTo add it: Mod pages, Defilade - Radio, New station, From a friend, and paste this text.`; },
    paste: ({ text, name, dial, chosen }) => { const p = read(text); const wanted = []; const id = `n${++made}`; now.all.push(station(id, name || p.name, dial, p.songs.map((s, i) => chosen[i] ?? s.have ?? (wanted.push({ id: `w${id}${i}`, ...s }), `w${id}${i}`)), { wanted })); return id; },
    remove: ({ station: id }) => { const p = byId(id); now.all.splice(now.all.indexOf(p), 1); now.gone.unshift(p); now.removed.unshift({ kept: `${id}.json`, name: p.name, songs: p.songs.length }); now.auto = now.auto.map((a) => (a === id ? "ambience" : a)); return `${id}.json`; },
    put_back: ({ kept }) => { const i = now.removed.findIndex((r) => r.kept === kept); now.removed.splice(i, 1); now.all.push(...now.gone.splice(i, 1)); },
    name: ({ station: id, name }) => { byId(id).name = name; },
    shuffle: ({ station: id, on }) => { byId(id).shuffle = on; },
    repeat: ({ station: id, how }) => { byId(id).repeat = how; },
    move: ({ station: id, dial, swap }) => { const p = byId(id); const other = now.all.find((q) => q !== p && q.dial === dial); if (other && !swap) throw `${other.name} is on ${dial.toFixed(1)}.`; if (other) other.dial = p.dial; p.dial = dial; if (now.playing?.tuned === id) now.playing.dial = dial; },
    put: ({ station: id, songs, before }) => { const p = byId(id); p.songs = p.songs.filter((s) => !songs.includes(s)); p.songs.splice(before == null ? p.songs.length : p.songs.indexOf(before), 0, ...songs); },
    take: ({ station: id, songs }) => { const p = byId(id); p.songs = p.songs.filter((s) => !songs.includes(s)); },
    found: ({ station: id, wanted, song: s }) => { const p = byId(id); p.songs = p.songs.map((x) => (x === wanted ? s : x)); p.wanted = p.wanted.filter((w) => w.id !== wanted); },
    line: ({ line, station: id }) => { now.auto[["menu", "before", "battle", "end"].indexOf(line)] = id; },
    ask: ({ what, station: id }) => {
      if (what === "tune" && !now.playing) now.parked = { tuned: id, dial: id === "auto" ? 0 : byId(id).dial };
      else if (what === "tune") Object.assign(now.playing, { tuned: id, dial: id === "auto" ? 0 : byId(id).dial, station: id === "auto" ? now.auto[2] : id, song: id === "auto" ? "a10" : byId(id).songs[0] ?? "", length: 243 });
      else now.playing.paused = what === "pause";
    },
  };
  const id = "defilade_radio";
  mods.push(mod(id, "Defilade - Radio", "0.1.0", "NotInTheBand", "Your music as stations on a radio.", [number("volume", "Your music", 40, 0, 100), number("voices", "Mission voices", 80, 0, 100), number("sounds", "Mission sounds", 80, 0, 100), { ...bool("missions", "Missions with their own music", "Ask me"), kind: "choice", options: ["Ask me", "Always let them", "Keep mine"] }]));
  pageFor[id] = () => ({ title: "Defilade - Radio", text: "", live: false, left_out: false, tabs: [{ title: "", parts: [{ type: "music" }] }] });
  Object.assign(commands, {
    music: () => ({ songs: now.songs, removed: [], stations: { all: now.all, removed: now.removed, auto: now.auto, parked: now.parked, playing: now.playing && { ...now.playing, at: now.playing.length ? ((Date.now() - at) / 1000) % now.playing.length : 0 } } }),
    station_do: ({ what }) => steps[what.do](what) ?? null,
    station_paste: ({ text }) => read(text),
    music_choose: () => ["C:\\Music\\Last Ferry.mp3"],
    music_add: ({ paths }) => paths.map((p) => { const i = now.songs.length + 100; const s = song(p.split("\\").pop().replace(/\.\w+$/, ""), "Marl & Tobin", 238, i); now.songs.push(s); return { name: p, id: s.id, why: null }; }),
    music_cover: () => { throw "It has no cover."; },
  });
  window.radioFake = now;
}
