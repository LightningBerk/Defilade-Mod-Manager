// The stations of Defilade - Radio: the dial, Auto's four lines, making and ordering stations,
// sharing them as text, and what plays in the running game. The settings are in settings.js.
//
// A playlist is a station. Only Auto follows the match. The blue needle shows what plays and
// nothing else, so looking at a station never moves it.
document.addEventListener("DOMContentLoaded", () => {
  const LOW = 30;
  const HIGH = 87.5;
  const AMBIENCE = "ambience";
  const GAME = 52.1; // The game's own radio. Nothing of ours stands close to it.
  const NOT_FREE = [51.5, 52, 52.5];
  const LINES = [
    { id: "menu", name: "Main menu", about: "Until a match starts", icon: "music-menu" },
    { id: "before", name: "Before the first shots", about: "While you build and move out", icon: "music-moon" },
    { id: "battle", name: "In the battle", about: "Until the match ends", icon: "music-fight" },
    { id: "end", name: "After the battle", about: "Won or lost", icon: "music-flag" },
  ];
  const MOST_ROWS = 100; // In lists to choose from. A search finds the others.
  const MOST_LETTERS = 2000; // Of a Discord message.

  // What is open besides the station itself. All that is typed or dragged is kept here, so that
  // nothing is lost when the page is drawn anew.
  const here = {
    page: "", // "new", "friend" or "share". Nothing for the stations themselves.
    of: null, // The station it was opened for.
    menu: "", // Which small menu is open: "more".
    naming: null, // The name while it is typed.
    adding: false, // In a small window, the songs to add lie over the station.
    from: "own", // Whose songs are offered: "own" or "ambience".
    find: "",
    findStation: "",
    clash: null, // { station, dial, other }: dropped where another one is.
    removed: false,
    fresh: null, // The new station: { name, dial, songs, find }
    friend: null, // { text, read, why, name, dial, chosen: { line: id } }
    text: null, // What is shared: { of, text, copied }
  };
  let held = null; // What the mouse holds: { kind, ... }

  const press = (id, className, action, ...inside) => button(`radio ${id}`, className, action, ...inside);
  const small = (id, name, label, action) => iconButton(`radio ${id}`, name, label, action);
  const at = (dial) => dial.toFixed(1);
  const halves = (dial) => Math.round(dial * 2) / 2;

  // What a mission plays isn't on the dial. The radio comes back to its place afterwards.
  const heard = (playing) => Boolean(playing && !playing.mission);
  const known = () => radio.now.all?.stations ?? { all: [], removed: [], kept: [], off: [], auto: [], playing: null, parked: null };
  const byDial = () => [...known().all].sort((a, b) => a.dial - b.dial);
  const opened = () => known().all.find((s) => s.id === radio.now.station);
  const songsOf = (station) => station.songs.map(radio.songOf).filter(Boolean);
  const tell = (what, undo = null) => radio.change(what, undo && ((back) => ({ ...undo(back), command: "station_do" })), "station_do");
  const redraw = () => radio.draw();
  const later = queueMicrotask; // After a drawing that was asked for before.
  // The game answers within a second or two. Until then the page shows what was asked for.
  const ASKED_MS = 3000;
  let wish = { what: "", station: "", end: 0 };
  const waitsFor = (what) => Date.now() < wish.end && wish.what === what;
  function asked(what, more = {}) {
    wish = { what, station: "", ...more, end: Date.now() + ASKED_MS };
    setTimeout(() => radio.draw(), ASKED_MS + 50);
    radio.draw(); // Whoever presses again right away means the opposite, so the button has to say it by then.
    return tell({ do: "ask", what, song: "", station: "", ...more });
  }
  const isPaused = (playing) => waitsFor("pause") || (playing.paused && !waitsFor("resume"));

  function show(page, of = null) {
    Object.assign(here, { page, of, menu: "", naming: null, clash: null, adding: false, find: "" });
  }
  function openStation(id) {
    show("");
    radio.go("stations", id);
    later(() => {
      document.querySelector(".station-dial")?.scrollIntoView({ block: "nearest" });
      // What was pressed is gone, and with the keyboard one would begin again at the top of the window.
      if (document.activeElement === document.body) document.querySelector('[data-focus="radio to all"]')?.focus({ preventScroll: true });
    });
  }

  // ---- Places on the dial ----

  const whoIsOn = (dial, but = "") => known().all.find((s) => s.id !== but && s.dial === dial);
  const isFree = (dial, but = "") => dial >= LOW && dial <= HIGH && !NOT_FREE.includes(dial) && !whoIsOn(dial, but) && !known().kept.includes(dial); // The last are for stations of mods.

  // The next free place in one direction, or null at the end of the dial.
  function freeFrom(dial, step, but = "") {
    for (let d = halves(dial) + step; d >= LOW && d <= HIGH; d += step) if (isFree(d, but)) return d;
    return null;
  }
  function closestFree(dial, but = "") {
    const wanted = Math.min(HIGH, Math.max(LOW, halves(dial)));
    if (isFree(wanted, but)) return wanted;
    const up = freeFrom(wanted, 0.5, but);
    const down = freeFrom(wanted, -0.5, but);
    if (up == null || down == null) return up ?? down;
    return up - wanted <= wanted - down ? up : down;
  }
  // For a new station: the middle of the widest gap between the ones that are there.
  function roomiest() {
    const from = 43;
    const to = 64;
    const marks = [from, ...byDial().map((s) => s.dial).filter((d) => d > from && d < to), GAME, to].sort((a, b) => a - b);
    let best = [0, from];
    marks.slice(1).forEach((m, i) => {
      if (m - marks[i] > best[0]) best = [m - marks[i], (m + marks[i]) / 2];
    });
    return closestFree(best[1]);
  }

  function moveTo(station, dial) {
    if (dial === station.dial) return;
    const other = whoIsOn(dial, station.id);
    if (other) {
      here.clash = { station: station.id, dial, other: other.id };
      return redraw();
    }
    const back = station.dial;
    tell({ do: "move", station: station.id, dial, swap: false }, () => ({
      text: `${station.name} is on ${at(dial)} now.`,
      what: { do: "move", station: station.id, dial: back, swap: false },
    }));
  }

  // ---- The dial ----

  // `sign` is the station that is looked at or made: { id, name, dial }.
  function drawDial(sign, onDrag = null) {
    const { all, playing, parked } = known();
    const marks = byDial().filter((s) => s.id !== sign?.id);
    const dials = [...marks.map((s) => s.dial), ...(sign ? [sign.dial] : []), ...(playing?.dial ? [playing.dial] : [])];
    const low = Math.max(LOW, Math.min(43, Math.floor(Math.min(...dials)) - 1));
    const high = Math.min(HIGH, Math.max(64, Math.ceil(Math.max(...dials)) + 1));

    const auto = playing?.tuned === "auto" || (!playing && parked?.tuned === "auto");
    const line = LINES.find((l) => l.id === playing?.moment);
    const autoButton = press("dial auto", `dial-auto${auto ? " on" : ""}`, () => openStation(""),
      el("b", "", "Auto"), el("span", "", playing?.tuned === "auto" && line && heard(playing) ? line.name : "Follows the match"), auto && el("i", heard(playing) ? "needle" : "needle parked"));
    autoButton.title = "What Auto plays in each part of a match";
    const scale = el("div", "dial-scale");
    Object.assign(scale.dataset, { low, high });
    const box = el("div", "station-dial", !radio.autoIsOff() && autoButton, scale);
    box.setAttribute("role", "group");
    box.setAttribute("aria-label", "The dial with your stations");

    const put = (node, x) => ((node.style.left = `${x}px`), scale.append(node), node);
    let laid = 0;
    const lay = () => {
      const width = (laid = scale.clientWidth);
      if (!width) return;
      const x = (dial) => 8 + ((dial - low) / (high - low)) * (width - 16);
      const step = x(low + 1) - x(low);
      const focused = scale.contains(document.activeElement) ? document.activeElement.dataset.focus : "";
      scale.replaceChildren(el("div", "dial-line"));
      const numbers = step >= 18 ? 2 : step >= 5 ? 5 : 10;
      for (let d = Math.ceil(low * 2) / 2; d <= high; d += 0.5) {
        if (d % 1 && step < 12) continue;
        put(el("i", d % 1 ? "tick half" : "tick"), x(d));
        if (d % numbers === 0) put(el("span", "dial-number", String(d)), x(d));
      }

      // Names stand where there is room, the ones that matter most first.
      const wide = (text, bold = true) => measure(text, bold) + 14;
      const room = [];
      const fits = (from, to) => from >= -20 && to <= width + 20 && room.every(([a, b]) => to <= a || from >= b);
      if (sign) room.push([x(sign.dial) - 5, x(sign.dial) + 5]);
      const near = sign ? [marks.findLast((s) => s.dial < sign.dial), marks.find((s) => s.dial > sign.dial)] : [];
      const first = (s) => (s.id === playing?.station && playing.tuned !== "auto" ? 0 : near.includes(s) ? 1 : 2);
      const named = new Map(); // And how far each name stands beside its mark.
      for (const s of [...marks].sort((a, b) => first(a) - first(b))) {
        const half = Math.max(wide(s.name), 40) / 2;
        // The neighbours of what is looked at may move aside a little.
        const aside = near.includes(s) ? Array.from({ length: Math.ceil((half - 8) / 6) }, (_, i) => (i + 1) * 6 * (s.dial < sign.dial ? -1 : 1)) : [];
        const by = [0, ...aside].find((by) => fits(x(s.dial) - half + by, x(s.dial) + half + by));
        if (by == null) continue;
        room.push([x(s.dial) - half + by, x(s.dial) + half + by]);
        named.set(s.id, by);
      }
      const game = [x(GAME) - 42, x(GAME) + 42];
      if (GAME > low && GAME < high) {
        const node = put(el("div", "dial-game"), x(GAME));
        node.title = "Defilade's own radio. Your stations can't stand here";
        if (fits(...game)) node.append(el("span", "", "Game radio"), el("small", "", "52.1"));
      }

      for (const s of marks) {
        const away = held?.kind === "station" && held.id === s.id && held.moved;
        const name = named.has(s.id);
        const node = put(press(`dial ${s.id}`, `dial-station${name ? "" : " quiet"}${away ? " away" : ""}`, () => openStation(s.id), name && el("b", "", s.name), name && el("small", "", at(s.dial))), x(s.dial));
        node.title = name ? "" : `${s.name}, ${at(s.dial)}`;
        node.style.setProperty("--shift", `${named.get(s.id) ?? 0}px`);
        node.setAttribute("aria-label", `${s.name}, ${at(s.dial)}, ${count(s.songs.length, "song")}`);
        if (!s.of_the_mod) node.onpointerdown = (e) => holdStation(e, s, scale, low, high);
      }
      if (sign) {
        const node = put(el("div", `dial-sign${onDrag || sign.free ? " free" : ""}`, el("div", "", el("b", "", sign.name), el("small", "", at(sign.dial)))), x(sign.dial));
        // The sign stays inside, its mark stays on the place.
        const half = Math.max(wide(sign.name) + 10, 64) / 2;
        const shift = Math.max(-10 - (x(sign.dial) - half), 0) + Math.min(width + 10 - (x(sign.dial) + half), 0);
        node.style.setProperty("--shift", `${shift}px`);
        if (onDrag) node.onpointerdown = (e) => holdNew(e, scale, low, high, onDrag);
        else if (sign.free) node.onpointerdown = (e) => holdStation(e, sign, scale, low, high);
      }
      const needle = playing ? (playing.tuned === "auto" ? 0 : playing.dial || all.find((s) => s.id === playing.station)?.dial) : parked?.tuned !== "auto" && parked?.dial;
      if (needle) put(el("i", heard(playing) ? "needle" : "needle parked"), x(needle)).title = heard(playing) ? "This plays now" : playing ? "The radio comes back to this" : "The radio was left here";
      if (held?.moved && ["station", "new"].includes(held.kind)) {
        const node = put(el("div", `dial-held${held.taken ? " taken" : ""}`, el("b", "", held.name), el("small", "", at(held.dial))), x(held.dial));
        node.setAttribute("aria-hidden", "true");
      }
      if (focused) scale.querySelector(`[data-focus="${CSS.escape(focused)}"]`)?.focus({ preventScroll: true });
    };
    // Not once more in the same width, or somebody presses on what has just been replaced.
    new ResizeObserver(() => scale.clientWidth !== laid && lay()).observe(scale);
    box.lay = lay;
    return box;
  }

  const pen = document.createElement("canvas").getContext("2d");
  function measure(text, bold) {
    pen.font = `${bold ? 600 : 400} 13px ${getComputedStyle(document.body).fontFamily}`;
    return pen.measureText(text).width;
  }
  const layDial = (radio.layDial = () => document.querySelector(".station-dial")?.lay());

  // Holding something. Nothing is drawn anew meanwhile, and the window hears the mouse everywhere.
  function hold(start, what, moved, done) {
    if (start.button !== 0 || held) return;
    held = { ...what, moved: false };
    const [x, y] = [start.clientX, start.clientY];
    const move = (e) => {
      if (!held.moved && Math.hypot(e.clientX - x, e.clientY - y) < 5) return;
      if (!held.moved) document.body.classList.add("dragging");
      held.moved = radio.hold = true;
      e.preventDefault();
      moved(e);
    };
    const end = (keep) => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", up);
      window.removeEventListener("pointercancel", cancel);
      window.removeEventListener("keydown", key, true);
      document.body.classList.remove("dragging");
      const was = held;
      held = null;
      if (!was.moved) return;
      radio.hold = false;
      // The click that follows belongs to the dragging.
      window.addEventListener("click", swallow, { capture: true, once: true });
      setTimeout(() => window.removeEventListener("click", swallow, true));
      done(keep ? was : null);
    };
    const swallow = (e) => e.stopPropagation();
    const up = () => end(true);
    const cancel = () => end(false);
    const key = (e) => {
      if (e.key !== "Escape") return;
      e.stopPropagation();
      e.preventDefault();
      end(false);
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", up);
    window.addEventListener("pointercancel", cancel);
    window.addEventListener("keydown", key, true);
  }

  function dialUnder(e, scale, low, high) {
    const area = scale.getBoundingClientRect();
    const dial = halves(low + ((e.clientX - area.left - 8) / (area.width - 16)) * (high - low));
    return Math.min(high, Math.max(low, dial));
  }

  function holdStation(e, station, scale, low, high) {
    hold(e, { kind: "station", id: station.id, name: station.name, dial: station.dial }, (move) => {
      const dial = dialUnder(move, scale, low, high);
      held.dial = NOT_FREE.includes(dial) || dial === GAME || (!whoIsOn(dial) && !isFree(dial)) ? closestFree(dial, station.id) : dial;
      held.taken = Boolean(whoIsOn(held.dial, station.id));
      layDial();
    }, (was) => {
      layDial();
      const now = known().all.find((s) => s.id === station.id);
      if (!was || !now) return;
      // Ambience stays where it is.
      const other = whoIsOn(was.dial, station.id);
      moveTo(now, other?.of_the_mod ? closestFree(was.dial, station.id) : was.dial);
    });
  }
  function holdNew(e, scale, low, high, onDrag) {
    hold(e, { kind: "making" }, (move) => {
      onDrag(closestFree(dialUnder(move, scale, low, high)));
      layDial();
    }, redraw);
  }

  function clashQuestion() {
    const { station: id, dial, other: otherId } = here.clash;
    const station = known().all.find((s) => s.id === id);
    const other = known().all.find((s) => s.id === otherId);
    if (!station || !other || other.dial !== dial) return void (here.clash = null);
    const beside = closestFree(dial, id);
    const close = () => ((here.clash = null), redraw());
    const choice = (name, className, title, text, action) => press(name, className, () => {
      here.clash = null;
      action();
    }, el("b", "", title), text && el("small", "", text));
    const box = el("div", "station-ask",
      el("h3", "", `${other.name} is on ${at(dial)}`), el("p", "muted", "Two stations can't share a place."),
      choice("swap", "primary", "Change places", `${other.name} goes to ${at(station.dial)}`, () => tell({ do: "move", station: id, dial, swap: true }, () => ({
        text: `${station.name} and ${other.name} changed places.`,
        what: { do: "move", station: id, dial: station.dial, swap: true },
      }))),
      beside != null && choice("beside", "", "Put it beside", `${station.name} goes to ${at(beside)}, which is free`, () => moveTo(station, beside)),
      press("leave", "bare", close, `Leave it at ${at(station.dial)}`));
    box.setAttribute("role", "dialog");
    box.setAttribute("aria-label", `${other.name} is on ${at(dial)}`);
    // In braces: a handler that gives back false swallows the key, also Tab and Enter.
    box.onkeydown = (e) => { if (e.key === "Escape") (e.stopPropagation(), close()); };
    if (!box.contains(document.activeElement)) requestAnimationFrame(() => box.isConnected && !box.contains(document.activeElement) && box.querySelector("button").focus());
    return el("div", "station-over", box);
  }

  // ---- Small parts ----

  function mosaic(station, size) {
    const songs = songsOf(station).slice(0, 4);
    const box = el("span", "station-mosaic");
    box.style.width = box.style.height = `${size}px`;
    if (!songs.length) box.append(icon("music-note"));
    else if (songs.length < 4) box.append(radio.cover(songs[0], size));
    else box.append(...songs.map((s) => radio.cover(s, size / 2)));
    return box;
  }
  const lengthOf = (station) => {
    if (!station.songs.length) return "No songs yet";
    const songs = songsOf(station);
    const known = !station.from || songs.every((s) => s.seconds); // Another mod doesn't have to say how long its songs are.
    return `${count(station.songs.length, "song")}${known ? `, ${radio.length(songs)}` : ""}`;
  };
  function fromMod(station) {
    const node = el("small", "station-from", "From a mod");
    node.title = `${station.from} brings this station`;
    return node;
  }
  const linesWith = (id) => (radio.autoIsOff() ? [] : LINES.filter((_, i) => known().auto[i] === id));
  // For a button that shows only its sign where there is little room.
  const nameFor = (node, name) => (node.setAttribute("aria-label", name), (node.title ||= name), node);
  const alert = (kind, ...inside) => el("div", `alert ${kind}`, icon(kind === "info" ? "info" : "warn"), el("span", "", ...inside));

  // A field whose text is kept in `here`, because it is drawn anew while somebody types.
  function field(id, value, label, onInput, more = {}) {
    const input = el(more.tall ? "textarea" : "input");
    input.id = `station-${id}`;
    input.dataset.focus = `radio ${id}`;
    input.value = value;
    input.maxLength = more.most ?? 60;
    input.autocomplete = "off";
    input.spellcheck = false;
    if (label) input.setAttribute("aria-label", label);
    if (more.placeholder) input.placeholder = more.placeholder;
    input.dataset.live = "yes";
    // Letters that are put together from several keys must not be disturbed.
    input.oninput = (e) => !e.isComposing && onInput(input.value);
    input.oncompositionend = () => onInput(input.value);
    return input;
  }
  function finder(id, value, text, onInput) {
    const input = field(id, value, text, onInput, { placeholder: text });
    input.type = "search";
    return el("label", "station-find", icon("search"), input);
  }
  // A field is a new one after each drawing, so the cursor goes back to where it was.
  function keepCursor() {
    const was = document.activeElement;
    if (!was?.dataset.live || !was.id) return;
    const [from, to] = [was.selectionStart, was.selectionEnd];
    later(() => {
      const now = document.getElementById(was.id);
      if (now && now !== was && document.activeElement === now) now.setSelectionRange(from, to);
    });
  }

  const tuneTo = (station) => asked("tune", { station });
  // Closed, it counts for the next start.
  function tuneButton(station, node) {
    const { playing, parked } = known();
    if (playing ? playing.tuned === station : parked?.tuned === station)
      return el("span", `station-playing${heard(playing) ? "" : " later"}`, icon("music-radio"), heard(playing) ? "Playing" : playing ? "Plays after the mission" : radio.isOff() ? "The radio starts here once it is on" : "The radio starts here next time");
    if (playing && waitsFor("tune") && wish.station === station) return el("span", "station-playing later", icon("music-radio"), "Tuning in");
    if (!playing) node.title = `${node.getAttribute("aria-label") ? `${node.getAttribute("aria-label")}. ` : ""}It plays when you start Defilade`;
    return node;
  }

  // ---- All stations, with Auto ----

  function overview() {
    const { playing, removed } = known();
    const out = [drawDial(null)];
    if (playing?.problems.length) out.push(alert("", `The radio couldn't play ${playing.problems.slice(0, 3).map(([file]) => file).join(", ")}${playing.problems.length > 3 ? ` and ${playing.problems.length - 3} more` : ""}. It goes on with the next song.`));
    const lost = radio.ownSongs().filter((s) => s.gone || s.damaged).length;
    if (lost) out.push(el("p", "alert", icon("warn"), el("span", "", `${count(lost, "song")} can't play.`), button("radio lost songs", "link", () => radio.go("songs"), "See All songs")));
    if (playing?.mission) out.push(el("p", "station-mission", icon("music-radio"), el("span", "", el("b", "", playing.mission), " plays its own music right now. After it, your radio goes on where it was.")));
    out.push(autoPart(playing), stationList());
    if (known().off.length) out.push(offPart(known().off));
    if (removed.length) out.push(removedPart(removed));
    return out;
  }

  function autoPart(playing) {
    if (radio.autoIsOff()) {
      return el("p", "station-mission", icon("music-radio"), el("span", "", el("b", "", "Auto is off."), " The radio stays on the station you choose."), button("radio auto settings", "link", () => radio.go("settings"), "Change it in Settings"));
    }
    const onAir = heard(playing) && playing.tuned === "auto";
    const tune = tuneButton("auto", press("tune auto", "", () => tuneTo("auto"), icon("music-radio"), "Tune in"));
    return el("section", "", el("div", "station-title", el("div", "", el("h3", "", "Auto follows the match"), el("p", "muted", "Pick a station for each part. Every other station just keeps playing until you turn the dial.")), tune),
      el("div", "station-box", ...LINES.map((line, i) => autoLine(line, known().auto[i], onAir && playing.moment === line.id ? playing : null))));
  }

  function autoLine(line, id, playing) {
    const station = known().all.find((s) => s.id === id);
    const pick = el("select");
    pick.dataset.focus = `radio line ${line.id}`;
    pick.append(...byDial().map((s) => new Option(`${s.name}  ${at(s.dial)}`, s.id)), new Option("Silence", ""));
    pick.value = id;
    pick.setAttribute("aria-label", `${line.name}: station`);
    pick.onchange = () => {
      const name = known().all.find((s) => s.id === pick.value)?.name ?? "Silence";
      tell({ do: "line", line: line.id, station: pick.value }, () => ({ text: `${line.name}: ${name}.`, what: { do: "line", line: line.id, station: id } }));
    };
    const made = station?.of_the_mod ? songsOf(station).filter((s) => s.moment === line.id).length : 0;
    const about = !station ? "Nothing plays then" : !station.songs.length ? "It has no songs yet, so nothing plays"
      : made ? `${made} of its ${station.songs.length} songs, made for this` : count(station.songs.length, "song");
    const song = playing && radio.songOf(playing.song);
    return el("div", `station-line in-${line.id}${playing ? " on" : ""}`, icon(line.icon),
      el("div", "station-name", el("b", "", line.name), el("small", "", line.about)),
      el("label", "station-pick", station ? mosaic(station, 24) : icon("music-quiet"), pick),
      el("span", `muted${station && !station.songs.length ? " warn" : ""}`, about),
      playing && el("b", "station-now", song?.title ?? playing.title));
  }

  function inAuto(line) {
    const node = el("span", `in-${line.id}`, icon(line.icon), el("em", "", line.name));
    node.title = `Auto plays it: ${line.name}`;
    return node;
  }

  function stationList() {
    const all = byDial();
    const words = here.findStation.trim().toLowerCase();
    const shown = all.filter((s) => s.name.toLowerCase().includes(words) || at(s.dial).startsWith(words));
    const { playing } = known();
    const row = (s) => {
      const node = el("li", `station-row${heard(playing) && playing.tuned === s.id ? " on" : ""}`,
        press(`open ${s.id}`, "row", () => openStation(s.id), el("b", "number", at(s.dial)), mosaic(s, 30), el("span", "station-name", el("b", "", s.name), s.from && fromMod(s)), el("small", "muted", lengthOf(s)),
          el("span", `station-in${linesWith(s.id).length > 2 ? " short" : ""}`, ...linesWith(s.id).map(inAuto))),
        tuneButton(s.id, small(`tune ${s.id}`, "play", `Tune in to ${s.name}`, () => tuneTo(s.id))));
      node.dataset.station = s.id;
      return node;
    };
    return el("section", "", el("div", "station-title", el("h3", "", "All stations, from left to right"),
      all.length > 6 && finder("find station", here.findStation, "Find a station", (text) => ((here.findStation = text), redraw()))),
    shown.length ? el("ul", "station-box", ...shown.map(row)) : el("p", "muted", "No station has that name."),
    all.every((s) => s.of_the_mod) && el("div", "station-empty", el("p", "", "Make a station of your own songs, and it gets a place on the dial."), press("first station", "", startNew, icon("music-radio"), "New station")));
  }

  // Somebody who has just added such a mod would look for it here, and new mods start switched off.
  function offPart(off) {
    return el("section", "", el("h3", "", "From mods that are off"), el("ul", "station-box", ...off.map(([id, name, dial]) => el("li", "station-gone", el("b", "", name), el("small", "muted", dial ? at(dial) : ""),
      press(`turn on ${id}`, "link", () => setMany(view.mods.filter((m) => m.id === id), true), "Turn on")))));
  }

  function removedPart(removed) {
    const title = press("removed", "link", () => ((here.removed = !here.removed), redraw()), here.removed ? "Hide removed stations" : `Removed stations (${removed.length})`);
    title.setAttribute("aria-expanded", here.removed);
    return el("section", "", title, here.removed && el("ul", "station-box", ...removed.map((r) => el("li", "station-gone", el("b", "", r.name), el("small", "muted", count(r.songs, "song")),
      press(`back ${r.kept}`, "link", () => tell({ do: "put_back", kept: r.kept }), "Put back")))));
  }

  // ---- One station ----

  function stationPage(station) {
    const { playing } = known();
    const mine = !station.of_the_mod;
    const inside = el("div", "station-inside", el("div", "station-head", ...headOf(station, mine)));
    if (!station.songs.length) {
      inside.append(el("div", "station-empty", el("p", "", "No songs yet. Add some from your library, or straight from this PC."),
        press("add here", "primary", (e) => radio.askToAdd(e.currentTarget, { station: station.id }), icon("add"), "Add songs from this PC")));
    } else inside.append(songList(station, mine, playing));
    return [drawDial({ ...station, free: mine }), mine ? el("div", "station-columns", inside, addPanel(station)) : inside];
  }

  function headOf(station, mine) {
    const name = here.naming == null ? el("h3", "", station.name) : nameField(station);
    const place = !mine ? el("span", "", at(station.dial)) : el("span", "station-step",
      stepButton("down", station, -0.5), el("b", "number", at(station.dial)), stepButton("up", station, 0.5));
    const wanted = station.wanted.length;
    const more = press("more", "bare", () => ((here.menu = here.menu ? "" : "more"), redraw()), icon("music-more"));
    more.setAttribute("aria-label", "More");
    more.title = "More";
    more.setAttribute("aria-expanded", here.menu === "more");
    const menuPart = el("span", "station-more", more, here.menu === "more" && moreMenu(station));
    menuPart.onkeydown = (e) => { // Also while the button itself still has the focus.
      if (e.key !== "Escape" || !here.menu) return;
      e.stopPropagation();
      here.menu = "";
      more.focus();
      redraw();
    };
    const shuffle = press("shuffle", station.shuffle ? "on" : "", () => tell({ do: "shuffle", station: station.id, on: !station.shuffle }), icon("music-shuffle"), el("span", "", "Shuffle"));
    nameFor(shuffle, "Shuffle").setAttribute("aria-pressed", station.shuffle);
    shuffle.title = station.shuffle ? "Shuffle is on" : "Shuffle";
    return [
      small("to all", "music-left", "All stations", () => openStation("")),
      el("div", "station-name", el("div", "", name, mine && here.naming == null && small("rename", "pen", "Change the name", () => {
        here.naming = station.name;
        redraw();
        later(() => document.getElementById("station-name")?.select());
      })), el("p", "muted", place, el("span", "", lengthOf(station)), wanted > 0 && el("span", "warn", `${count(wanted, "song")} missing`), station.from && el("span", "", `From the mod ${station.from}, so it can't be changed here`))),
      mine && press("songs to add", "station-small-only", () => ((here.adding = !here.adding), redraw()), icon(here.adding ? "close" : "add"), here.adding ? "Done" : "Add songs"),
      tuneButton(station.id, press("tune", "", () => tuneTo(station.id), icon("music-radio"), el("span", "", "Tune in"))),
      mine && shuffle,
      mine && nameFor(press("share", "", () => share(station), icon("music-share"), el("span", "", "Share")), "Share"),
      mine ? menuPart : !station.from && press("copy", "", () => copy(station), icon("copy"), "Copy as your own"),
    ];
  }

  function stepButton(name, station, step) {
    const to = freeFrom(station.dial, step, station.id);
    const node = small(`place ${name}`, step < 0 ? "music-left" : "music-right", step < 0 ? "Further left on the dial" : "Further right on the dial", () => moveTo(station, to));
    node.disabled = to == null;
    if (to != null) node.title += `, to ${at(to)}`;
    return node;
  }

  function nameField(station) {
    const input = field("name", here.naming, "Name of the station", (text) => (here.naming = text));
    const done = (keep) => {
      if (here.naming == null) return;
      const name = here.naming.trim();
      here.naming = null;
      if (!keep || !name || name === station.name) return redraw();
      tell({ do: "name", station: station.id, name }, () => ({ text: `${station.name} is called ${name} now.`, what: { do: "name", station: station.id, name: station.name } }));
    };
    input.onkeydown = (e) => {
      if (e.key === "Enter") done(true);
      if (e.key === "Escape") (e.stopPropagation(), done(false));
    };
    input.onblur = () => input.isConnected && document.hasFocus() && setTimeout(() => document.activeElement?.id !== "station-name" && done(true));
    return input;
  }

  function moreMenu(station) {
    const item = (id, name, text, action) => press(id, "row", () => ((here.menu = ""), action()), icon(name), el("span", "", text));
    const often = [["all", "Start again after the last song"], ["one", "Repeat one song"], ["off", "Stop after the last song"]].map(([how, text]) => {
      const node = press(`repeat ${how}`, "row", () => ((here.menu = ""), tell({ do: "repeat", station: station.id, how })), icon(station.repeat === how ? "tick" : "music-none"), el("span", "", text));
      node.setAttribute("aria-pressed", station.repeat === how);
      return node;
    });
    const menu = el("div", "station-menu", ...often, el("hr"),
      item("copy", "copy", "Make a copy", () => copy(station)),
      item("folder here", "folder", "Add a folder of songs", () => radio.addFolder({ station: station.id })),
      item("remove", "bin", "Take it off the dial", () => remove(station)));
    return menu;
  }
  // A click anywhere else closes it.
  window.addEventListener("pointerdown", (e) => {
    if (!here.menu || e.target.closest?.(".station-more")) return;
    here.menu = "";
    setTimeout(redraw);
  });

  async function copy(station) {
    const names = new Set(known().all.map((s) => s.name));
    let name = station.of_the_mod ? `My ${station.name}` : `${station.name} 2`;
    for (let n = 2; names.has(name); n++) name = `${station.of_the_mod ? `My ${station.name}` : station.name} ${n}`;
    const id = await tell({ do: "new", name, dial: closestFree(station.dial), songs: station.songs });
    if (id) openStation(id);
  }

  async function remove(station) {
    const lines = linesWith(station.id);
    const kept = await tell({ do: "remove", station: station.id }, (kept) => ({
      text: `${station.name} is off the dial.${lines.length ? ` Auto plays Ambience ${named(lines.map((l) => lowerFirst(l.name)))} now.` : ""} Its songs are still in your library.`,
      what: { do: "put_back", kept },
    }));
    if (kept) openStation("");
  }

  // ---- The songs of a station, and their order ----

  function songList(station, mine, playing) {
    const wanted = new Map(station.wanted.map((w) => [w.id, w]));
    const list = el("ol", "station-songs");
    const playable = songsOf(station).filter((s) => !s.gone && !s.damaged).map((s) => s.id);
    const rows = station.songs.map((id, i) => {
      const song = radio.songOf(id);
      const about = song ?? wanted.get(id) ?? { title: "A song that is gone", artist: "", seconds: 0 };
      const plays = playing?.song === id && playing.station === station.id;
      const no = !song ? "You don't have this song" : song.gone ? "Its file is gone" : song.damaged ? "Its file is damaged" : song.skip ? "Never plays" : "";
      const row = el("li", `station-song${plays ? " on" : ""}${no ? " off" : ""}${held?.kind === "song" && held.moved && held.id === id ? " dragged" : ""}`,
        mine && grip(station, id, i, about.title),
        el("span", "number", plays ? icon("music-radio") : String(i + 1)),
        song ? heardOn(radio.cover(song, 30), song, playable) : el("span", "station-hole", icon("music-note")),
        song && !station.from ? press(`song ${id}`, "row", () => radio.openSong(id), el("b", "", about.title), el("small", "muted", about.artist)) : el("span", "row", el("b", "", about.title), el("small", "muted", about.artist)),
        no && el("small", "warn", no),
        !song && press(`choose ${id}`, "", () => chooseFor(station, id), icon("folder"), "Choose the file"),
        song?.moment && el("small", `station-made in-${song.moment}`, LINES.find((l) => l.id === song.moment)?.name),
        el("span", "number", about.seconds ? radio.clock(about.seconds) : ""),
        mine && small(`take ${id}`, "close", `Take ${about.title} out of this station`, () => take(station, id, about.title)));
      row.dataset.song = id;
      return row;
    });
    list.append(...rows);
    if (station.wanted.length) list.append(el("li", "station-note muted", "The radio skips a missing song and keeps its place. When you add a file with that title and length, it falls into place by itself."));
    return list;
  }

  const coverOf = (id) => (radio.songs().has(id) ? radio.cover(radio.songs().get(id), 30) : el("span", "station-hole", icon("music-note")));
  function heardOn(cover, song, ids) {
    if (song.gone || song.damaged) return cover;
    cover.append(radio.listenButton(song, ids));
    if (radio.heard() === song.id) cover.classList.add("heard");
    return cover;
  }

  const after = (station, id) => station.songs[station.songs.indexOf(id) + 1] ?? null;

  function take(station, id, title) {
    const before = after(station, id);
    tell({ do: "take", station: station.id, songs: [id] }, () => ({ text: `${title} is out of ${station.name}.`, what: { do: "put", station: station.id, songs: [id], before } }));
  }

  function putSong(station, id, before, title) {
    if (id === before || (station.songs.includes(id) && after(station, id) === before)) return;
    if (!station.songs.includes(id)) {
      return tell({ do: "put", station: station.id, songs: [id], before }, () => ({ text: `${title} is in ${station.name}.`, what: { do: "take", station: station.id, songs: [id] } }));
    }
    const back = after(station, id);
    return tell({ do: "put", station: station.id, songs: [id], before }, () => ({ text: `Moved ${title}.`, what: { do: "put", station: station.id, songs: [id], before: back } }));
  }

  function grip(station, id, i, title) {
    const node = press(`grip ${id}`, "bare grip", () => {}, icon("grip"));
    node.setAttribute("aria-label", `Move ${title}, now number ${i + 1}. Arrow up and down move it`);
    node.title = "Drag it, or press the arrow keys";
    node.onpointerdown = (e) => holdSong(e, station.id, id, title);
    node.onkeydown = (e) => {
      const now = known().all.find((s) => s.id === station.id);
      if (!["ArrowUp", "ArrowDown"].includes(e.key) || !now) return;
      e.preventDefault();
      const from = now.songs.indexOf(id);
      if (e.key === "ArrowUp" && from > 0) putSong(now, id, now.songs[from - 1], title);
      if (e.key === "ArrowDown" && from < now.songs.length - 1) putSong(now, id, now.songs[from + 2] ?? null, title);
    };
    return node;
  }

  // Shows where the song would go, and scrolls at the edges.
  function holdSong(e, stationId, id, title) {
    const picture = el("div", "station-lift", coverOf(id), el("b", "", title));
    const clear = () => document.querySelectorAll(".station-song.here, .station-songs.end").forEach((n) => n.classList.remove("here", "end"));
    let mouse = null;
    let turning = 0;
    const look = () => {
      const list = document.querySelector(".station-songs, .station-empty");
      clear();
      held.before = undefined;
      if (!list || !mouse) return;
      const area = list.getBoundingClientRect();
      if (mouse.x < area.left || mouse.x > area.right) return;
      const row = [...list.querySelectorAll(".station-song")].find((r) => {
        const box = r.getBoundingClientRect();
        return mouse.y < box.top + box.height / 2;
      });
      held.before = row?.dataset.song ?? null;
      (row ?? list).classList.add(row ? "here" : "end");
    };
    const turn = () => {
      if (held?.kind !== "song") return;
      turning = requestAnimationFrame(turn);
      const list = document.querySelector(".station-songs");
      const box = list && scrollerOf(list);
      if (!box || !mouse) return;
      const area = box.getBoundingClientRect();
      const by = mouse.y < area.top + 40 ? -8 : mouse.y > area.bottom - 40 ? 8 : 0;
      if (by && mouse.x > area.left && mouse.x < area.right) (box.scrollTop += by), look();
    };
    hold(e, { kind: "song", id }, (move) => {
      if (!picture.isConnected) document.body.append(picture), turn();
      mouse = { x: move.clientX, y: move.clientY };
      picture.style.transform = `translate(${mouse.x + 10}px, ${mouse.y - 16}px)`;
      look();
    }, (was) => {
      cancelAnimationFrame(turning);
      picture.remove();
      clear();
      const station = known().all.find((s) => s.id === stationId);
      if (was && was.before !== undefined && station) putSong(station, id, was.before, title);
      else redraw();
    });
  }
  function scrollerOf(node) {
    for (let n = node; n && n !== document.body; n = n.parentElement) if (n.scrollHeight > n.clientHeight + 1 && ["auto", "scroll"].includes(getComputedStyle(n).overflowY)) return n;
    return null;
  }

  // One file from this PC for one song. Its id, or nothing.
  async function oneFile() {
    const paths = await invoke("music_choose", { folder: false });
    if (!paths.length) return "";
    const { files: [added] } = await invoke("music_add", { key: radio.key(), paths: paths.slice(0, 1), to: {} });
    if (!added?.id) throw added?.why ?? "This file couldn't be added.";
    return added.id;
  }
  async function chooseFor(station, wanted) {
    try {
      const song = await oneFile();
      if (song) await tell({ do: "found", station: station.id, wanted, song });
    } catch (e) {
      radio.failed(e);
    }
  }

  // ---- Songs to add ----

  function addPanel(station) {
    const inside = new Set(station.songs);
    const words = here.find.trim().toLowerCase();
    const theirs = here.from === "ambience";
    const all = [...radio.songs().values()].filter((s) => Boolean(s.of_the_mod) === theirs);
    const rest = all.filter((s) => !inside.has(s.id) && `${s.title} ${s.artist}`.toLowerCase().includes(words));
    const whose = (id, text) => {
      const node = press(`from ${id}`, here.from === id ? "on" : "", () => ((here.from = id), redraw()), text);
      node.setAttribute("aria-pressed", here.from === id);
      return node;
    };
    const row = (s) => {
      const move = press(`hold ${s.id}`, "bare grip", () => {}, icon("grip"));
      move.tabIndex = -1; // With the keyboard, the plus does the same.
      move.setAttribute("aria-hidden", "true");
      const node = el("li", "", move, radio.cover(s, 30), el("span", "row", el("b", "", s.title), el("small", "muted", [s.artist, radio.clock(s.seconds)].filter(Boolean).join(", "))),
        small(`add ${s.id}`, "add", `Add ${s.title}`, () => putSong(station, s.id, null, s.title)));
      node.onpointerdown = (e) => !e.target.closest("button:not(.grip)") && holdSong(e, station.id, s.id, s.title);
      return node;
    };
    const nothing = !all.length ? (theirs ? "Radio's own songs aren't there." : "You haven't added any songs yet.") : words ? "No song has that in its name." : "All of them are in this station.";
    return el("aside", `station-add${here.adding ? " open" : ""}`,
      el("div", "station-title", el("h3", "", "Add songs"), el("span", "station-switch", whose("own", "Yours"), whose("ambience", "Ambience"))),
      finder("find", here.find, "Find a song", (text) => ((here.find = text), redraw())),
      rest.length ? el("ul", "", ...rest.slice(0, MOST_ROWS).map(row), rest.length > MOST_ROWS && el("li", "muted", `And ${rest.length - MOST_ROWS} more. Type a part of the name to find them.`)) : el("p", "muted", nothing),
      press("from pc", "", (e) => radio.askToAdd(e.currentTarget, { station: station.id }), icon("folder"), "Add songs from this PC"));
  }

  // ---- A new station ----

  function startNew() {
    here.fresh = { name: "", dial: roomiest(), songs: new Set(), find: "" };
    show("new");
    radio.go("stations", "");
    later(() => {
      document.querySelector(".radio-body").scrollTop = 0; // Or the dial is cut off, if the page before was long.
      document.getElementById("station-new-name")?.focus({ preventScroll: true });
    });
  }

  const pageHead = (title, back, ...buttons) => el("div", "station-head", small("page back", "music-left", "Back", back), el("h3", "station-name", title), ...buttons);

  function placeRow(now, dial, text) {
    const turn = (name, step) => {
      const to = freeFrom(dial, step);
      const node = small(`new ${name}`, step < 0 ? "music-left" : "music-right", step < 0 ? "Further left" : "Further right", () => ((now.dial = to), redraw()));
      node.disabled = to == null;
      return node;
    };
    return el("div", "", el("h4", "", "Place on the dial"), el("div", "station-step", turn("down", -0.5), el("b", "number", at(dial)), turn("up", 0.5), el("span", "muted", text)));
  }

  function newPage() {
    const now = here.fresh;
    if (!isFree(now.dial)) now.dial = closestFree(now.dial); // Somebody may have taken it meanwhile, in the game.
    const words = now.find.trim().toLowerCase();
    const songs = [...radio.songs().values()].sort((a, b) => Boolean(a.of_the_mod) - Boolean(b.of_the_mod));
    const shown = songs.filter((s) => `${s.title} ${s.artist}`.toLowerCase().includes(words));
    const chosen = songs.filter((s) => now.songs.has(s.id));
    const name = now.name.trim() || "New station";
    const sign = { id: "", name, dial: now.dial };
    const make = press("make", "primary", async () => {
      const id = await tell({ do: "new", name, dial: now.dial, songs: [...now.songs] });
      if (id) openStation(id);
    }, "Put it on the dial");
    const input = field("new-name", now.name, "", (text) => ((now.name = text), redraw()), { placeholder: "New station" });
    input.onkeydown = (e) => { if (e.key === "Enter") make.click(); }; // Returning false would swallow the letter.
    const row = (s) => {
      const tick = el("input");
      tick.type = "checkbox";
      tick.checked = now.songs.has(s.id);
      tick.dataset.focus = `radio tick ${s.id}`;
      tick.onchange = () => ((tick.checked ? now.songs.add(s.id) : now.songs.delete(s.id)), redraw());
      return el("li", "", el("label", `station-tick${tick.checked ? " on" : ""}`, tick, radio.cover(s, 30), el("span", "row", el("b", "", s.title), el("small", "muted", s.artist)),
        el("small", "muted", s.of_the_mod ? "Ambience" : "Your songs"), el("span", "number", radio.clock(s.seconds))));
    };
    return [
      pageHead("New station", () => openStation(""), press("friend", "", startFriend, icon("paste"), "From a friend"), press("cancel", "", () => openStation(""), "Cancel"), make),
      drawDial(sign, (dial) => {
        if (dial != null) sign.dial = now.dial = dial;
      }),
      el("div", "station-form", el("label", "", el("h4", "", "Name"), input), placeRow(now, now.dial, "This place is free. You can drag the sign on the dial, too.")),
      el("section", "", el("div", "station-title", el("h4", "", chosen.length ? `Songs, ${chosen.length} chosen, ${radio.length(chosen)}` : "Songs. You can also add them later"),
        !chosen.length && press("new from pc", "", (e) => radio.askToAdd(e.currentTarget, { new: true, name: now.name.trim(), dial: now.dial }), icon("folder"), "Add songs from this PC"),
        songs.length > 6 && finder("new-find", now.find, "Find a song", (text) => ((now.find = text), redraw()))),
      shown.length ? el("ul", "station-box", ...shown.slice(0, MOST_ROWS).map(row), shown.length > MOST_ROWS && el("li", "station-note muted", `And ${shown.length - MOST_ROWS} more. Type a part of the name to find them.`)) : el("p", "muted", songs.length ? "No song has that in its name." : "Your library is still empty. Make the station first, then add songs to it.")),
    ];
  }

  // ---- From a friend ----

  function startFriend() {
    here.friend = { text: "", read: null, why: "", dial: 0, wish: 0, chosen: {} };
    show("friend");
    radio.go("stations", "");
    later(() => document.getElementById("station-friend-text")?.focus());
  }

  let reading = 0;
  async function readText(text) {
    const now = here.friend;
    const turn = ++reading;
    Object.assign(now, { text, chosen: {}, why: "" });
    if (!text.trim()) now.read = null;
    else {
      try {
        const read = await invoke("station_paste", { key: radio.key(), text });
        if (turn !== reading) return;
        Object.assign(now, { read, wish: halves(read.dial), dial: read.dial ? closestFree(read.dial) : roomiest() });
      } catch (e) {
        if (turn !== reading) return;
        Object.assign(now, { read: null, why: String(e) });
      }
    }
    if (here.friend === now) redraw();
  }

  function friendPage() {
    const now = here.friend;
    const { read } = now;
    const add = press("put friend", "primary", async () => {
      const id = await tell({ do: "paste", text: now.text, name: read.name, dial: now.dial, chosen: now.chosen });
      if (id) openStation(id);
    }, "Put it on the dial");
    add.disabled = !read;
    const paste = press("paste", "", async () => {
      try {
        const text = await navigator.clipboard.readText();
        document.getElementById("station-friend-text").focus();
        readText(text.slice(0, 40000));
      } catch {
        say("The clipboard couldn't be read. Click into the field and press Ctrl+V.", true);
      }
    }, icon("paste"), "Paste");
    const input = field("friend-text", now.text, "Text from your friend", readText, { tall: true, most: 40000, placeholder: "Winter road, a station for Defilade - Radio\nPlace on the dial: 49.5\n\n1. Title | Artist | 4:36" });
    const left = el("div", "station-friend", el("div", "station-title", el("h4", "", "Paste the text here"), paste), input, now.why && el("p", "warn", now.why));
    if (read) {
      if (!isFree(now.dial)) now.dial = closestFree(now.dial);
      const other = now.wish && whoIsOn(now.wish);
      left.append(placeRow(now, now.dial, ""), el("p", "muted", !now.wish ? "The text names no place, so it goes where there is room."
        : now.dial === now.wish ? "Your friend has it there, too." : other ? `${at(now.wish)}, your friend's place, is where you have ${other.name}.` : `Your friend has it on ${at(now.wish)}.`));
    }
    const have = read?.songs.filter((s, i) => s.have || now.chosen[i]).length;
    const row = (s, i) => {
      const id = now.chosen[i] ?? s.have;
      const song = id && radio.songs().get(id);
      return el("li", `station-song${id ? "" : " off"}`, song ? radio.cover(song, 30) : el("span", "station-hole", icon("music-note")),
        el("span", "row", el("b", "", s.title), el("small", "muted", s.artist)), el("span", "number", s.seconds ? radio.clock(s.seconds) : ""),
        id ? el("span", "station-have", icon("tick"), now.chosen[i] ? "Chosen" : "You have it") : press(`choose line ${i}`, "", async () => {
          try {
            const file = await oneFile();
            if (file) now.chosen[i] = file;
            await radio.read();
          } catch (e) {
            radio.failed(e);
          }
          redraw();
        }, icon("folder"), "Choose the file"));
    };
    const right = !read ? el("div", "station-empty", el("p", "", "Your friend opens a station, chooses Share, and sends you the text. Paste it, and the station shows up here."))
      : el("div", "", el("div", "station-title", el("h3", "", read.name || "From a friend"), el("span", "muted", `${count(read.songs.length, "song")}. You have ${have === read.songs.length ? "all" : have || "none"} of them.`)),
        el("ul", "station-box", ...read.songs.map(row)),
        have < read.songs.length && el("p", "muted", "The radio skips a missing song and keeps its place. Whenever you add a file with that title and length, it falls into place by itself."));
    return [pageHead("A station from a friend", startNew, press("cancel", "", () => openStation(""), "Cancel"), add), el("div", "station-two", left, right)];
  }

  // ---- Sharing ----

  async function share(station) {
    show("share", station.id);
    here.text = null;
    try {
      const text = await invoke("station_do", { key: radio.key(), what: { do: "share", station: station.id } });
      here.text = { of: station.id, text, copied: false };
    } catch (e) {
      radio.failed(e);
      show("");
    }
    redraw();
    later(() => document.querySelector('[data-focus="radio copy text"]')?.focus());
  }

  function sharePage(station) {
    const now = here.text;
    const back = () => openStation(station.id);
    if (now?.of !== station.id) return [pageHead(`Share ${station.name}`, back)];
    const letters = [...now.text].length;
    const does = (name, text) => el("li", "", icon(name), el("span", "", text));
    const copyText = press("copy text", "primary", async () => {
      try {
        await navigator.clipboard.writeText(now.text);
        now.copied = true;
        redraw();
      } catch {
        say("The clipboard couldn't be used. Mark the text and press Ctrl+C.", true);
      }
    }, icon(now.copied ? "tick" : "copy"), now.copied ? "Copied" : "Copy the text");
    return [pageHead(`Share ${station.name}`, back, copyText), el("div", "station-two share",
      el("div", "", el("h4", "", "Your friend gets this text"), el("pre", "station-text", now.text)),
      el("div", "", el("h4", "", "What goes along"), el("ul", "station-does", does("tick", "The name and the place on the dial"), does("tick", `Titles, artists and lengths of ${count(station.songs.length, "song")}`)),
        el("h4", "", "What stays with you"), el("ul", "station-does", does("close", "The songs themselves. Your friend needs their own files. The radio finds those they have already.")),
        el("h4", "", letters <= MOST_LETTERS ? "Fits into one Discord message" : "Too long for one Discord message"),
        el("p", "muted", `${letters.toLocaleString()} of ${MOST_LETTERS.toLocaleString()} letters. ${letters <= MOST_LETTERS ? "It can go into any chat or mail, too." : "Send it as a text file, or by mail."}`)))];
  }

  // ---- What plays in the game ----

  function playingBar() {
    const { playing } = known();
    if (!playing) return null;
    const song = radio.songOf(playing.song);
    const station = known().all.find((s) => s.id === playing.station);
    const line = LINES.find((l) => l.id === playing.moment);
    const title = song?.title || playing.title || (playing.song || (playing.other && playing.length) ? "A song" : playing.tuned || playing.other ? "Nothing plays" : "Static");
    const where = playing.mission ? `Steered by ${playing.mission}`
      : playing.tuned === "auto" ? `Auto${line ? `, ${lowerFirst(line.name)}` : ""}${station ? `: ${station.name}` : ""}`
      : playing.other ? `${at(playing.dial)}, ${playing.other}, only in the game`
      : station ? `${at(station.dial)}, ${station.name}` : `${at(playing.dial)}, between two stations`;
    const paused = isPaused(playing);
    const toggle = press("pause", "radio-play", () => asked(isPaused(known().playing ?? playing) ? "resume" : "pause"), icon(paused ? "play" : "music-pause"));
    toggle.setAttribute("aria-label", paused ? "Go on in the game" : "Pause in the game");
    toggle.title = toggle.getAttribute("aria-label");
    const next = small("next", "music-next", "Next song in the game", () => asked("next"));
    toggle.disabled = next.disabled = Boolean(playing.mission) || !playing.length;
    const place = el("i");
    place.style.width = `${playing.length ? Math.min(100, (playing.at / playing.length) * 100) : 0}%`;
    return el("div", "radio-bar station-bar", song ? radio.cover(song, 42) : el("span", "station-hole", icon("music-note")),
      el("div", "station-name", el("b", "", title), el("small", "muted", where)), toggle, next,
      ...(playing.length ? [el("span", "number", radio.clock(playing.at)), el("span", "station-place", place), el("span", "number", radio.clock(playing.length))] : []));
  }

  // ---- The tabs ----

  function stationsPage() {
    keepCursor();
    const station = opened();
    if (here.page === "new") return newPage();
    if (here.page === "friend") return friendPage();
    const shared = here.page === "share" && known().all.find((s) => s.id === here.of);
    if (shared) return sharePage(shared);
    here.page = "";
    const out = station ? stationPage(station) : overview();
    const question = here.clash && clashQuestion();
    if (question) out.push(question);
    return out;
  }

  radio.tab("stations", {
    title: "Stations",
    draw: stationsPage,
    about: () => count(known().all.length, "station"),
    tools: () => (here.page ? [] : [press("new station", "", startNew, icon("music-radio"), "New station")]),
  });
  /** Auto's four lines, each with its station. */
  radio.autoLines = () => LINES.map((line, i) => ({ ...line, station: known().all.find((s) => s.id === known().auto[i]) }));
  /** Where they are chosen. */
  radio.showAuto = () => {
    openStation("");
    later(() => {
      const first = document.querySelector(".station-pick select");
      first?.closest("section").scrollIntoView({ block: "nearest" });
      first?.focus();
    });
  };
  radio.playing = playingBar;

  // Every second only the foot is drawn. What plays shows on the dial and in the lists as well.
  const playsNow = () => {
    const p = known().playing;
    return p && JSON.stringify([p.song, p.title, p.station, p.tuned, p.dial, p.moment, p.other, p.mission, p.problems]);
  };
  const { read } = radio;
  let shown = null;
  radio.read = async (first) => {
    await read(first);
    if (playsNow() === shown) return;
    shown = playsNow();
    radio.draw();
  };

  // Files that are carried over the dial, a station in the list, or an open station.
  radio.dropAt = ({ x, y }) => {
    if (radio.now.tab !== "stations") return null;
    const under = document.elementFromPoint(x, y);
    const on = (s) => s && !s.of_the_mod && { to: { station: s.id }, text: `Let go to put them on ${at(s.dial)}, ${s.name}` };
    const scale = document.querySelector(".dial-scale");
    if (scale && under?.closest(".station-dial") && !under.closest(".dial-auto")) {
      const { low, high } = scale.dataset;
      const dial = dialUnder({ clientX: x }, scale, Number(low), Number(high));
      const there = on(whoIsOn(dial));
      if (there) return there;
      const free = closestFree(dial);
      return free != null && { to: { new: true, dial: free, name: "" }, text: `Let go to make a new station of them on ${at(free)}` };
    }
    const row = under?.closest("[data-station]");
    const open = under?.closest(".radio-body") && !here.page && opened();
    return on(row ? known().all.find((s) => s.id === row.dataset.station) : open) || null;
  };

  const symbols = {
    radio: '<path d="M4 9h16v11H4zM7 9L17 3"/><circle cx="9" cy="14.500" r="2.500"/><path d="M14.500 13h3M14.500 16h3"/>',
    note: '<path d="M9 18V6l10-2v12"/><circle cx="6.500" cy="18" r="2.500"/><circle cx="16.500" cy="16" r="2.500"/>',
    more: '<path stroke-width="2.600" d="M5 12v.1M12 12v.1M19 12v.1"/>',
    shuffle: '<path d="M3 7h4l10 10h4M3 17h4l3-3M14 10l3-3h4M18 4l3 3-3 3M18 14l3 3-3 3"/>',
    share: '<path d="M12 15V4M8 7l4-4 4 4M5 12v8h14v-8"/>',
    pause: '<path stroke="none" fill="currentColor" d="M6 4h4v16H6zM14 4h4v16h-4z"/>',
    next: '<path fill="currentColor" d="M5 5l10 7-10 7z"/><path d="M19 5v14"/>',
    left: '<path d="M15 6l-6 6 6 6"/>',
    right: '<path d="M9 6l6 6-6 6"/>',
    quiet: '<path d="M4 9v6h4l5 4V5L8 9zM17 10l4 4M21 10l-4 4"/>',
    back: '<path d="M4 9h10a5 5 0 010 10H8M8 5L4 9l4 4"/>',
    none: "",
    menu: '<path d="M4 5h16v14H4zM8 10h8M8 14h5"/>',
    moon: '<path d="M19 14.500A8 8 0 019.500 5a7.500 7.500 0 109.500 9.500z"/>',
    fight: '<circle cx="12" cy="12" r="6.500"/><path d="M12 2.500v6M12 15.500v6M2.500 12h6M15.500 12h6"/>',
    flag: '<path d="M6 21V4h12l-3 4 3 4H6"/>',
  };
  // Drawn here and never from a mod, so this may be markup.
  document.querySelector("body > svg[hidden]").insertAdjacentHTML("beforeend", Object.entries(symbols).map(([name, inside]) => `<symbol id="i-music-${name}" viewBox="0 0 24 24">${inside}</symbol>`).join(""));
});
