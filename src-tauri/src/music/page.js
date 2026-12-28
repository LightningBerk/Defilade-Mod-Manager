// The page of Defilade - Radio: head, tabs, side panel and foot, and how it reads and changes
// what it shows. It only exists in builds with the feature `music`, and builds on ui/pages.js.
//
// The other files hang themselves on `window.radio`:
//   songs.js     the tab "All songs", one song, removed songs
//   adding.js    adding files, and where dropped ones go
//   listen.js    listening here in the window
//   stations.js  the tabs "Stations" and "Settings"
document.addEventListener("DOMContentLoaded", () => {
  const LOOK_AGAIN_MS = 1000;
  const UNDO_MS = 30000;
  const ROW = 44; // As in style.css.

  const ORDER = ["stations", "songs", "settings"];
  const tabs = new Map();
  const panels = new Map();
  const start = () => ({
    of: "", // Whose page it is.
    all: null, // What the command `music` gave last.
    mark: "", // So that the program only sends it again when something changed.
    songs: new Map(),
    theirs: new Map(), // Songs of stations that other mods bring. They stay there.
    stations: new Map(),
    on: new Map(), // The stations of each song.
    tab: "stations",
    station: "", // The one that is open, nothing for all of them.
    panel: "", // What is open at the side.
    song: "", // The song in the panel "song".
    problem: "",
    undo: null,
  });
  const now = start();
  const radio = (window.radio = { now, hold: false, playing: () => null, listening: () => null });

  const root = el("div");
  root.id = "radio";
  const head = el("div", "radio-head");
  const alert = el("div", "radio-alert");
  const body = el("div", "radio-body");
  const side = el("aside", "radio-side");
  const note = el("div", "radio-note");
  const foot = el("div", "radio-foot");
  note.setAttribute("role", "status");
  root.append(head, alert, el("div", "radio-middle", body, side), note, foot);

  // ---- For the other files ----

  /** `about` is a line beside the title, `tools` buttons beside the tabs, `side` a panel at the right. */
  radio.tab = (name, parts) => tabs.set(name, parts);
  /** Something that opens at the side over whatever the tab has there. */
  radio.panel = (name, draw) => panels.set(name, draw);
  radio.openPanel = (name) => ((now.panel = name), radio.draw());
  radio.closePanel = () => ((now.panel = now.song = ""), radio.draw());
  radio.openSong = (id) => ((now.song = id), radio.openPanel("song"));
  radio.go = (tab, station = "") => {
    Object.assign(now, { tab, station, panel: now.panel === "song" ? "" : now.panel });
    radio.draw();
  };
  radio.key = () => keyOf(currentEntry());
  radio.songs = () => now.songs;
  /** Also one that only stands on another mod's station. */
  radio.songOf = (id) => now.songs.get(id) ?? now.theirs.get(id);
  radio.stations = () => now.stations;
  radio.stationsOf = (id) => now.on.get(id) ?? [];
  /** The player's own ones, along the dial. */
  radio.ownStations = () => [...now.stations.values()].filter((s) => !s.of_the_mod).sort((a, b) => a.dial - b.dial);
  radio.ownSongs = () => [...now.songs.values()].filter((s) => !s.of_the_mod);
  radio.dial = (station) => station.dial.toFixed(1);
  radio.clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;
  radio.length = (songs) => {
    const minutes = Math.round(songs.reduce((sum, s) => sum + s.seconds, 0) / 60);
    return minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} h ${minutes % 60} min`;
  };
  radio.failed = (e) => ((now.problem = String(e)), radio.draw());

  /** One small change. Gives what the program answered, or undefined if it failed.
   *  `undo` makes `{ text, what, command }` of the answer, or `{ text, run }` for more than one step. */
  radio.change = async (what, undo = null, command = "music_do") => {
    try {
      const back = await invoke(command, { key: radio.key(), what });
      now.problem = "";
      radio.offerUndo(undo?.(back) ?? null);
      await radio.read();
      return back;
    } catch (e) {
      radio.failed(e);
    }
  };
  let undoEnds = 0;
  radio.offerUndo = (undo) => {
    now.undo = undo;
    clearTimeout(undoEnds);
    if (undo) undoEnds = setTimeout(() => ((now.undo = null), radio.draw()), UNDO_MS);
  };

  // ---- Reading ----

  let reads = 0;
  let underWay = 0; // Asking again meanwhile would drop the answer, and a slow PC would never show one.
  radio.read = async (first = false) => {
    const turn = ++reads;
    const of = now.of;
    underWay++;
    try {
      const { mark, all, playing } = await invoke("music", { key: radio.key(), first, seen: now.mark });
      if (turn !== reads || of !== now.of) return; // Asked again since.
      now.mark = mark;
      if (all) takeOver(all);
      const same = !all && JSON.stringify(playing) === JSON.stringify(now.all.stations.playing);
      now.all.stations.playing = playing;
      if (first) now.problem = "";
      if (!same) radio.draw(!all);
    } catch (e) {
      if (turn === reads && of === now.of && now.problem !== String(e)) radio.failed(e);
    } finally {
      underWay--;
    }
  };
  function takeOver(all) {
    now.all = all;
    now.songs = new Map(all.songs.map((s) => [s.id, s]));
    now.theirs = new Map(all.stations.songs.map((s) => [s.id, s]));
    now.stations = new Map(all.stations.all.map((s) => [s.id, s]));
    now.on = new Map();
    for (const station of [...all.stations.all].sort((a, b) => a.dial - b.dial)) {
      for (const id of station.songs) now.on.set(id, [...(now.on.get(id) ?? []), station]);
    }
    if (now.tab === "stations" && !now.stations.has(now.station)) now.station = ""; // In "All songs" it can stand for those on no station.
    if (now.panel === "song" && !now.songs.has(now.song)) now.panel = now.song = "";
  }
  const isShown = () => openTab === "pages" && root.isConnected && document.visibilityState === "visible";
  radio.isShown = isShown;
  // The radio in the game changes stations too, and says what is playing.
  setInterval(() => {
    if (isShown() && now.of && !radio.hold && !occupied() && !underWay) radio.read();
  }, LOOK_AGAIN_MS);

  // ---- Drawing ----

  // Several asks in a row are one drawing. `footOnly` is for what the game plays, every second.
  let waiting = "";
  radio.draw = (footOnly = false) => {
    if (!waiting) queueMicrotask(draw);
    waiting = footOnly && waiting !== "all" ? "foot" : "all";
  };
  let pressed = false;
  const release = () => {
    const owed = pressed && waiting;
    if (owed) waiting = "";
    pressed = false;
    if (owed) setTimeout(() => radio.draw(owed === "foot"));
  };
  root.addEventListener("pointerdown", () => (pressed = true), true);
  window.addEventListener("click", release, true); // Before the button hears it, which may ask for a drawing.
  window.addEventListener("pointerup", () => setTimeout(release));
  for (const end of ["pointercancel", "blur"]) window.addEventListener(end, release);
  function draw() {
    const all = waiting === "all";
    if (pressed) return; // A button that is replaced while the mouse is down on it hears no click.
    waiting = "";
    if (radio.hold) return; // Whoever holds it draws again afterwards.
    const near = all && nearFocus();
    const onDial = all && document.activeElement.closest(".station-dial");
    const scrolled = body.scrollTop;
    keepFocus(() => {
      if (all) {
        const tab = tabs.get(now.tab);
        fill(head, headOf(tab));
        fill(alert, alertOf());
        fill(body, now.all || tab.always ? tab.draw() : now.problem ? [] : [el("p", "muted radio-wait", "Reading your songs…")]);
        const panel = now.all && (panels.get(now.panel)?.() ?? tab.side?.());
        fill(side, panel ? [panel] : []);
        root.classList.toggle("with-side", Boolean(panel));
        fill(note, noteOf());
      }
      const bar = now.all && (radio.listening() ?? radio.playing());
      fill(foot, bar ? [bar] : []);
      if (onDial) radio.layDial(); // Its stations have to stand there to get the focus back. Measuring takes time, so only then.
    });
    if (near) near();
    if (all) body.scrollTop = scrolled; // What gets the focus back may be far up, such as a station on the dial.
    if (all) radio.redrawDesk?.();
  }
  // Where the keyboard goes on when what had the focus is gone. Otherwise it would begin at the top
  // of the window again after every station that is opened, and every song that is taken out.
  const AFTER = { name: "rename", repeat: "more", copy: "more", folder: "more" };
  let lastStation = "";
  function nearFocus() {
    if (now.station) lastStation = now.station;
    const was = document.activeElement;
    const view = () => `${now.tab} ${now.station}`;
    const same = view() === drawnView;
    drawnView = view();
    if (!root.contains(was)) return null;
    const names = [...root.querySelectorAll("[data-focus]")].map((n) => n.dataset.focus);
    const at = names.indexOf(was.dataset.focus);
    const find = (name) => root.querySelector(`[data-focus="${CSS.escape(name)}"]:enabled`);
    return () => {
      if (document.activeElement !== document.body) return;
      const kind = was.dataset.focus?.split(" ")[1];
      const alike = (n) => n.startsWith(`radio ${kind} `);
      const next = same && at >= 0 ? [`radio ${AFTER[kind]}`, ...names.slice(at + 1).filter(alike), ...names.slice(0, at).reverse().filter(alike)] : [`radio open ${lastStation}`];
      const heading = body.querySelector(":is(.station-head, .station-title) h3");
      if (heading) heading.tabIndex = -1;
      for (const name of next) {
        const node = find(name);
        if (node) return node.focus({ preventScroll: true });
      }
      heading?.focus({ preventScroll: true });
    };
  }
  let drawnView = "";
  // What somebody is typing stays, and so does everything that is the same node as before.
  function fill(box, nodes) {
    nodes = nodes.flat().filter(Boolean);
    box.hidden = !nodes.length;
    if (nodes.length === box.childNodes.length && nodes.every((n, i) => n === box.childNodes[i])) return;
    const typing = document.activeElement;
    if (box.contains(typing) && typing.matches("input:not([type=checkbox], [type=range]), textarea") && typing.value !== typing.defaultValue && !typing.dataset.live) return;
    const scroll = box.scrollTop;
    // What stays isn't taken out for a moment either, or it would lose its place and the focus.
    for (const old of [...box.childNodes]) if (!nodes.includes(old)) old.remove();
    nodes.forEach((node, i) => box.childNodes[i] !== node && box.insertBefore(node, box.childNodes[i] ?? null));
    box.scrollTop = scroll;
  }
  root.addEventListener("focusout", (e) => e.target.matches("input, textarea") && setTimeout(() => e.target.isConnected && radio.draw())); // Not for a field that a drawing has just replaced.

  /** Whether the mod is switched off. Everything here works all the same. */
  radio.isOff = () => pageOf(currentEntry() ?? {})?.enabled === false;
  async function turnOn() {
    const { root: place, entry } = pages.at;
    await setAllEnabled([pageOf(currentEntry())], true);
    const mod = view.mods.find((m) => m.root === place && m.entry === entry); // It moved, so its key is another one.
    if (!mod) return;
    pages.at = keyOf(mod);
    loadPages();
  }
  function alertOf() {
    if (now.problem) return [el("div", "alert", icon("warn"), el("span", "", now.problem), iconButton("radio problem", "close", "Close", () => ((now.problem = ""), radio.draw())))];
    return [
      radio.isOff() && el("div", "alert radio-off", icon("info"), el("span", "", el("b", "", "The radio is off. "), "Turn it on, and it plays the next time you press Play."), button("radio turn on", "primary", turnOn, "Turn it on")),
      now.all && now.tab === "stations" && !radio.adding() && ![...now.songs.values()].some((s) => !s.of_the_mod) && radio.firstSongs(),
    ].filter(Boolean);
  }

  function headOf(tab) {
    const nav = el("div", "page-tabs", ...ORDER.filter((n) => tabs.has(n)).map((name) => {
      const node = button(`radio tab ${name}`, "", () => radio.go(name), tabs.get(name).title);
      node.setAttribute("role", "tab");
      node.setAttribute("aria-selected", name === now.tab);
      node.tabIndex = name === now.tab ? 0 : -1;
      return node;
    }));
    nav.setAttribute("role", "tablist");
    nav.onkeydown = arrows;
    const about = now.all && tab.about?.();
    return [el("h2", "", pages.page?.title || "Defilade - Radio"), about && el("small", "muted", about), el("span", "gap"),
      ...((now.all && tab.tools?.()) || []), nav];
  }

  function noteOf() {
    const { undo } = now;
    if (!undo) return [];
    return [el("span", "", undo.text),
      button("radio undo", "link", () => (undo.run ? undo.run() : radio.change(undo.what, null, undo.command)), "Undo"),
      iconButton("radio undo close", "close", "Close", () => (radio.offerUndo(null), radio.draw()))];
  }

  // ---- Parts for every tab ----

  const covers = new Map(); // Addresses of pictures, the newest last.
  const MOST_COVERS = 300;
  /** The cover of a song, or a drawn picture that is always the same for it. */
  radio.cover = (song, size) => {
    const box = el("span", "radio-cover");
    box.style.width = box.style.height = `${size}px`;
    if (!song.cover) return box.append(radioArt.pictureOf(song.title)), box;
    const show = (address) => {
      const image = el("img");
      image.alt = "";
      image.src = address;
      box.replaceChildren(image);
    };
    const known = covers.get(song.id);
    if (typeof known === "string") return show(known), box;
    const loading = known ?? invoke("music_cover", { key: radio.key(), song: song.id }).then((bytes) => {
      const address = URL.createObjectURL(new Blob([bytes], { type: "image/png" }));
      covers.set(song.id, address);
      for (const [id, old] of covers) {
        if (covers.size <= MOST_COVERS) break;
        if (typeof old === "string") covers.delete(id), URL.revokeObjectURL(old);
      }
      return address;
    });
    covers.set(song.id, loading);
    loading.then(show, () => {
      covers.delete(song.id);
      box.replaceChildren(radioArt.pictureOf(song.title));
    });
    return box;
  };

  /** Cover, title and artist, as in every list. `more` are the cells behind it. */
  radio.row = (song, ...more) => el("div", "radio-song", radio.cover(song, 32),
    el("span", "radio-names", el("b", "", song.title), el("small", "", song.artist || (song.of_the_mod ? "Ambience" : ""))), ...more);

  /** A list that stays quick with thousands of rows, because only those in view exist. Call it
   *  again with the same `id` for new items: place, chosen ones and focus stay.
   *  items: [{ id, … }], a heading has `heading` instead of an id
   *  draw(item): the row. open(item): click or Enter. listen(item): Space or a double click.
   *  remove(ids): Delete. grab(event, item): the mouse goes down on a row. */
  const lists = new Map();
  radio.list = (id, items, options) => {
    if (!lists.has(id)) lists.set(id, makeList(id));
    const list = lists.get(id);
    list.show(items, options);
    return list;
  };
  function makeList(id) {
    const long = el("div", "radio-long");
    const box = el("div", "radio-list", long);
    box.tabIndex = 0;
    box.dataset.focus = `radio list ${id}`;
    box.setAttribute("role", "listbox");
    box.setAttribute("aria-multiselectable", "true");
    const list = { box, items: [], chosen: new Set(), at: "", from: "" };
    let options = {};
    let rows = new Map();
    const ids = () => list.items.filter((i) => i.id).map((i) => i.id);
    list.show = (items, more) => {
      list.items = items;
      options = more;
      box.setAttribute("aria-label", more.label ?? "Songs");
      const there = new Set(ids());
      for (const i of list.chosen) if (!there.has(i)) list.chosen.delete(i);
      if (!there.has(list.at)) list.at = "";
      long.style.height = `${items.length * ROW}px`;
      rows = new Map();
      long.replaceChildren();
      list.fit();
    };
    // Rows above and below the view as well, so that nothing is empty while it moves.
    list.fit = () => {
      const from = Math.max(0, Math.floor(box.scrollTop / ROW) - 8);
      const to = Math.min(list.items.length, Math.ceil((box.scrollTop + (box.clientHeight || 600)) / ROW) + 8);
      for (const [i, row] of rows) if (i < from || i >= to) row.remove(), rows.delete(i);
      for (let i = from; i < to; i++) {
        if (rows.has(i)) continue;
        const item = list.items[i];
        const row = item.heading ? el("div", "radio-heading", item.heading) : options.draw(item);
        row.classList.add("radio-row");
        row.style.top = `${i * ROW}px`;
        if (item.id) {
          row.id = `radio-${id}-${item.id}`;
          row.dataset.id = item.id;
          row.setAttribute("role", "option");
          row.setAttribute("aria-setsize", list.items.length);
          row.setAttribute("aria-posinset", i + 1);
        }
        rows.set(i, row);
        long.append(row);
      }
      mark();
    };
    function mark() {
      for (const row of rows.values()) {
        if (!row.dataset.id) continue;
        const chosen = list.chosen.has(row.dataset.id);
        row.classList.toggle("on", chosen || (!list.chosen.size && row.dataset.id === options.shown));
        row.classList.toggle("at", row.dataset.id === list.at);
        row.setAttribute("aria-selected", chosen);
      }
      if (list.at) box.setAttribute("aria-activedescendant", `radio-${id}-${list.at}`);
      else box.removeAttribute("aria-activedescendant");
    }
    list.choose = (all) => {
      list.chosen = new Set(all);
      mark();
      options.chose?.(list.chosen);
    };
    list.reveal = (item) => {
      const i = list.items.findIndex((x) => x.id === item);
      if (i < 0) return;
      if (i * ROW < box.scrollTop) box.scrollTop = i * ROW;
      else if ((i + 1) * ROW > box.scrollTop + box.clientHeight) box.scrollTop = (i + 1) * ROW - box.clientHeight;
    };
    const itemOf = (e) => list.items.find((i) => i.id && i.id === e.target.closest("[data-id]")?.dataset.id);
    const upTo = (to) => {
      const all = ids();
      const a = Math.max(0, all.indexOf(list.from || list.at));
      const b = all.indexOf(to);
      return all.slice(Math.min(a, b), Math.max(a, b) + 1);
    };
    box.onscroll = list.fit;
    new ResizeObserver(list.fit).observe(box);
    box.onclick = (e) => {
      const item = itemOf(e);
      if (!item || e.target.closest("button, input, select, a")) return;
      if (e.shiftKey) list.choose(upTo(item.id));
      else if (e.ctrlKey || e.metaKey) {
        const next = new Set(list.chosen.size ? list.chosen : options.shown ? [options.shown] : []);
        if (!next.delete(item.id)) next.add(item.id);
        list.from = item.id;
        list.choose(next);
      } else {
        list.from = item.id;
        list.choose([]);
      }
      list.at = item.id;
      mark();
      if (!e.shiftKey && !e.ctrlKey && !e.metaKey) options.open?.(item);
    };
    box.ondblclick = (e) => {
      const item = itemOf(e);
      if (item && !e.target.closest("button, input, select, a")) options.listen?.(item);
    };
    box.onpointerdown = (e) => {
      const item = itemOf(e);
      if (item && e.button === 0 && !e.target.closest("button, input, select, a")) options.grab?.(e, item);
    };
    box.onkeydown = (e) => {
      if (e.target !== box) return;
      const all = ids();
      if (!all.length) return;
      const i = all.indexOf(list.at);
      const page = Math.max(1, Math.floor(box.clientHeight / ROW) - 1);
      const to = { ArrowDown: i + 1, ArrowUp: i < 0 ? 0 : i - 1, PageDown: i + page, PageUp: i - page, Home: 0, End: all.length - 1 }[e.key];
      const item = list.items.find((x) => x.id === list.at);
      if (to !== undefined && !e.altKey) {
        const next = all[Math.min(all.length - 1, Math.max(0, to))];
        if (e.shiftKey) list.from ||= list.at || next;
        list.at = next;
        if (e.shiftKey) list.choose(upTo(next));
        else list.from = next;
        list.reveal(next);
        list.fit();
      } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "a") list.choose(all);
      else if (e.key === "Escape" && list.chosen.size) list.choose([]);
      else if (e.key === "Enter" && item) options.open?.(item);
      else if (e.key === " " && item) options.listen?.(item);
      else if (e.key === "Delete" && options.remove && (list.chosen.size || item)) options.remove(list.chosen.size ? all.filter((x) => list.chosen.has(x)) : [item.id]);
      else return;
      e.preventDefault();
      e.stopPropagation();
    };
    return list;
  }

  // ---- In the window ----

  // A page with a part for music is ours as a whole. The rest of the window hears nothing of it.
  const others = pageBody;
  window.pageBody = (problem) => {
    const entry = currentEntry();
    const ours = entry && pages.page?.tabs.some((t) => t.parts.some((p) => p.type === "music"));
    $("page").classList.toggle("radio", Boolean(ours));
    if (!ours) return others(problem);
    const of = placeOf(entry);
    const isNew = now.of !== of;
    if (isNew) Object.assign(now, start(), { of });
    radio.draw();
    return [{ kind: "radio", of, make: () => (isNew ? radio.read(true) : radio.draw(), root) }];
  };
  const search = foundSettings;
  window.foundSettings = (words) => ($("page").classList.remove("radio"), search(words));

  const style = new CSSStyleSheet();
  style.replaceSync(window.radioStyle);
  document.adoptedStyleSheets = [...document.adoptedStyleSheets, style];
});
