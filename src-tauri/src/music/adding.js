// Adding songs: choosing files, dropping them, what comes of each, and the desk for sorting them.
document.addEventListener("DOMContentLoaded", () => {
  const { now } = radio;
  // What is being added, or was added last.
  let work = null;
  let desk = null;

  // ---- Adding ----

  /** Adds files and folders. `to` is { station }, { new: true, name, dial }, { sort: true } or
   *  nothing, which means a first station if there is none yet. */
  radio.add = async (paths, to = null) => {
    if (paths === null) {
      try {
        paths = await invoke("music_choose", { folder: false });
      } catch (e) {
        return radio.failed(e);
      }
    }
    if (!paths?.length) return;
    if (work?.busy) return say("Songs are being added already. Add these when that is done.");
    const key = radio.key();
    if (!to && !radio.ownStations().length) to = { new: true };
    const mine = (work = { busy: true, done: 0, of: 0, names: [], came: [], station: to?.station ?? "", problem: "" });
    now.problem = "";
    radio.offerUndo(null);
    if (now.panel === "song") now.song = "";
    radio.openPanel("adding");
    const { sort, ...place } = to ?? {};
    const before = new Set(now.songs.keys());
    try {
      const all = await invoke("music_add", { key, paths, to: place });
      Object.assign(mine, { station: all.station, problem: all.problem ?? "" });
      mine.names = all.files.map((f) => f.name);
      mine.came = all.files;
      const fresh = [...new Set(all.files.map((f) => f.id).filter((id) => id && !before.has(id)))];
      mine.fresh = fresh;
      if (fresh.length) {
        const isNew = all.station && !to?.station;
        radio.offerUndo({ text: `Added ${count(fresh.length, "song")}.`, run: async () => {
          if (isNew) await radio.change({ do: "remove", station: all.station }, null, "station_do");
          await radio.change({ do: "remove", songs: fresh });
        } });
      }
      mine.busy = false;
      radio.draw(); // Also when nothing new came of it.
      await radio.read();
      const on = now.stations.get(mine.station);
      if (on && now.undo && fresh.length) now.undo.text = `Added ${count(fresh.length, "song")} to ${radio.dial(on)} ${on.name}.`, radio.draw();
      if (sort && fresh.length) radio.sortDesk(fresh);
      else if (mine.station && now.stations.has(mine.station) && now.tab === "stations") radio.go("stations", mine.station);
      // Nothing to look at when everything went well.
      if (!needLook().length && !mine.came.some(isFull) && !mine.problem && now.panel === "adding") radio.closePanel();
    } catch (e) {
      mine.busy = false;
      if (now.panel === "adding") now.panel = "";
      radio.failed(e);
    }
  };
  radio.addFolder = async (to = null) => {
    try {
      const paths = await invoke("music_choose", { folder: true });
      if (paths.length) radio.add(paths, to);
    } catch (e) {
      radio.failed(e);
    }
  };
  radio.adding = () => Boolean(work?.busy);

  /** For a page without any songs of one's own. */
  radio.firstSongs = () => el("div", "radio-first", icon("note"),
    el("span", "radio-names", el("b", "", "Add your own songs"), el("small", "", "Drop files or a folder here: .mp3, .ogg, .wav, .flac, .m4a or .aiff from your PC. Not from Spotify or YouTube.")),
    button("first songs", "primary", () => radio.add(null), "Choose songs"), button("first folder", "", () => radio.addFolder(), "Choose a folder"));

  // Files or a folder: the window for choosing can't offer both at once.
  const choice = el("div", "menu radio-choice");
  choice.hidden = true;
  document.body.append(choice);
  const closeChoice = () => (choice.hidden = true);
  /** The small menu below a button "Add songs". */
  radio.askToAdd = (at, to = null) => {
    if (!choice.hidden) return closeChoice();
    const back = () => (at.isConnected ? at : document.querySelector(`[data-focus="${CSS.escape(at.dataset.focus)}"]`))?.focus(); // It may have been drawn anew.
    const item = (id, sign, name, press) => button(id, "", () => (closeChoice(), back(), press()), icon(sign), name);
    choice.replaceChildren(item("radio files", "note", "Choose songs", () => radio.add(null, to)), item("radio folder", "folder", "Choose a folder", () => radio.addFolder(to)),
      el("p", "muted", "Or drop them on this page: .mp3, .ogg, .wav, .flac, .m4a or .aiff. Not from Spotify or YouTube. Songs are copied, and your own files stay where they are."));
    choice.hidden = false;
    const { left, right, bottom } = at.getBoundingClientRect();
    const x = Math.min(left, innerWidth - choice.offsetWidth - 8);
    choice.style.left = `${Math.max(8, right < innerWidth ? x : innerWidth - choice.offsetWidth - 8)}px`;
    choice.style.top = `${Math.min(bottom + 4, innerHeight - choice.offsetHeight - 8)}px`;
    choice.querySelector("button").focus();
    choice.onkeydown = (e) => {
      if (e.key !== "Escape") return;
      e.stopPropagation();
      closeChoice();
      back();
    };
  };
  document.addEventListener("pointerdown", (e) => !choice.contains(e.target) && !e.target.closest('[data-focus="radio add"]') && closeChoice());

  window.__TAURI__.event.listen("music-added", ({ payload: { done, of, names, last } }) => {
    if (!work?.busy) return;
    Object.assign(work, { done, of });
    if (names) work.names = names;
    if (last) work.came[last[0]] = last[1];
    drawSoon();
    // The list fills while they come in.
    if (last?.[1].id) readSoon();
  });
  // Small songs come in fifty times a second. Drawn each time, the window stood still for 20 seconds.
  let drawing = 0;
  const drawSoon = () => (drawing ||= setTimeout(() => ((drawing = 0), radio.draw()), 200));
  let reading = 0;
  const readSoon = () => (reading ||= setTimeout(() => ((reading = 0), radio.read()), 400));

  // ---- What came of it ----

  const knew = (a) => a?.id && a.why;
  const isFull = (a) => a && !a.id && a.why?.startsWith("The radio is full.");
  const needLook = () => (work?.came ?? []).filter((a) => a && !a.id && a.why !== "Stopped." && !isFull(a));
  const MOST = 200; // Rows of a kind, so that a huge folder doesn't slow the window down.

  radio.panel("adding", () => {
    if (!work) return null;
    const { busy, done, of, names, came, problem } = work;
    const good = came.filter((a) => a?.id && !a.why).length;
    const failed = needLook();
    const known = came.filter(knew);
    const left = came.filter(isFull);
    const part = (title, all, make) => all.length ? [el("h4", "", title), ...all.slice(0, MOST).map(make), all.length > MOST && el("p", "muted radio-more", `and ${all.length - MOST} more`)] : [];
    const line = (sign, name, text, kind = "") => el("div", `radio-file ${kind}`, el("span", "radio-file-sign", icon(sign)), el("span", "radio-names", el("b", "", name), el("small", "", text)));
    const next = [];
    if (busy) for (let i = 0; i < names.length && next.length < 12; i++) if (!came[i]) next.push(names[i]);
    const bar = el("progress");
    Object.assign(bar, { max: of || 1, value: done });
    bar.setAttribute("aria-label", "Files read");
    return el("div", "radio-panel radio-work",
      el("div", "radio-panel-head", el("div", "radio-names", el("h3", "", !busy ? (good ? `${count(good, "new song is", "new songs are")} in` : "No new songs") : of ? `${done} of ${count(of, "file is", "files are")} in` : "Looking for songs…"), el("small", "", "Songs are copied. Your own files stay where they are.")),
        busy ? button("radio stop", "link", (e) => ((e.currentTarget.disabled = true), invoke("music_stop")), "Stop") : iconButton("radio work close", "close", "Close", radio.closePanel)),
      busy && bar,
      left.length > 0 && el("div", "alert", icon("warn"), el("span", "", `${left[0].why} ${count(left.length, "file")} stayed out. Remove songs that you don't need, then add ${left.length === 1 ? "it" : "them"} again.`)),
      problem && el("div", "alert", icon("warn"), el("span", "", `They are among all songs, but on no station: ${problem}`)),
      el("div", "radio-files",
        ...part(`${failed.length} ${failed.length === 1 ? "needs" : "need"} a look`, failed, (a) => line("warn", a.name, a.why, "warn")),
        ...part("You have these already", known, (a) => {
          const song = now.songs.get(a.id);
          return line("tick", a.name, song && song.title !== a.name.replace(/\.\w+$/, "") ? `You already have this song as ${song.title}.` : "You already have this song.");
        }),
        ...part("Still to come", next, (name, i) => line("note", name, i < 2 && done + i < of ? "Reading it" : "Waiting")),
        of - done > next.length && next.length > 0 && el("p", "muted radio-more", `and ${of - done - next.length} more`)));
  });

  // ---- Dropping ----

  const drop = el("div", "radio-drop");
  drop.hidden = true;
  document.body.append(drop);
  const isMod = (paths) => paths?.some((p) => /\.(zip|7z|rar)$/i.test(p));
  let carried = false;
  let target = null;
  const later = el("div", "radio-drop-later", el("b", "", "Hear them first"), el("span", "", "Let go here, then choose a station for each song."));
  const finish = () => {
    carried = false;
    target = null;
    drop.hidden = true;
    radio.dropping?.(null);
  };
  /** Hears of every file that is carried over the window. True if it is for this page. */
  window.dropSongs = ({ type, paths, position }) => {
    if (type === "enter") carried = radio.isShown() && !occupied() && Boolean(paths?.length) && !isMod(paths);
    if (!carried && !(type === "drop" && radio.isShown() && !occupied() && paths?.length && !isMod(paths))) return false;
    if (type === "leave") return finish(), true;
    // Positions are in real pixels.
    const at = position ? { x: position.x / devicePixelRatio, y: position.y / devicePixelRatio } : null;
    if (at || !target) target = placeAt(at);
    if (type !== "drop") {
      const { left, top, width, height } = $("page").getBoundingClientRect();
      Object.assign(drop.style, { left: `${left}px`, top: `${top}px`, width: `${width}px`, height: `${height}px` });
      drop.replaceChildren(el("p", "", target.text), ...(radio.ownStations().length ? [later] : []));
      later.classList.toggle("on", Boolean(target.to?.sort));
      drop.hidden = false;
      return true;
    }
    const { to } = target;
    finish();
    radio.add(paths, to);
    return true;
  };
  // A tab can say more exactly where, see `drop` in `radio.tab`.
  function placeAt(at) {
    if (at && later.isConnected && !drop.hidden && at.y >= later.getBoundingClientRect().top) return { to: { sort: true }, text: "Let go to hear them first" };
    const own = at && radio.dropAt?.(at);
    if (own) return own;
    const station = now.stations.get(now.station);
    if (station && !station.of_the_mod) return { to: { station: station.id }, text: `Let go to put them on ${radio.dial(station)} ${station.name}` };
    if (!radio.ownStations().length) return { to: { new: true }, text: "Let go, and they become your first station" };
    return { to: null, text: "Let go to add them to your songs" };
  }

  // ---- Which station is this song for? ----

  /** One new song after the other, each with a press for its station. */
  radio.sortDesk = (ids) => {
    desk = { ids, at: 0, done: [] };
    draw();
    if (!sheet.open) sheet.showModal();
    hear();
  };
  const sheet = el("dialog", "radio-desk");
  sheet.setAttribute("aria-label", "Sort new songs");
  document.body.append(sheet);
  let middle = true;
  const song = () => now.songs.get(desk?.ids[desk.at]);
  async function hear() {
    const s = song();
    if (!s || radio.heard() === s.id) return;
    await radio.listen(s.id);
    if (middle && song()?.id === s.id) radio.jump(0.4);
  }
  async function put(station) {
    const s = song();
    if (!s || desk.busy) return;
    const at = desk;
    at.busy = true;
    const old = now.stations.get(station)?.songs.includes(s.id);
    const went = station && !old ? await radio.putOn([s.id], station) : station;
    at.busy = false;
    if (desk !== at) return; // Closed meanwhile.
    if (station && !went) return draw();
    desk.done.push({ at: desk.at, song: s.id, station: old ? "" : went, isNew: station === "new" });
    desk.at++;
    if (!song()) return close();
    draw();
    hear();
  }
  async function back() {
    const at = desk;
    const last = at.done.pop();
    if (!last) return;
    if (last.isNew && last.station) await radio.change({ do: "remove", station: last.station }, null, "station_do");
    else if (last.station) await radio.change({ do: "take", station: last.station, songs: [last.song] }, null, "station_do");
    if (desk !== at) return;
    desk.at = last.at;
    draw();
    hear();
  }
  function close() {
    const sorted = desk?.done.filter((d) => d.station).length ?? 0;
    desk = null;
    sheet.close();
    radio.quiet();
    radio.offerUndo(null);
    if (sorted) say(`${count(sorted, "song is", "songs are")} on a station now.`);
    radio.draw();
  }
  sheet.oncancel = (e) => (e.preventDefault(), close());
  sheet.onkeydown = (e) => {
    if (e.ctrlKey || e.metaKey || e.altKey || !desk) return;
    const station = radio.ownStations()[Number(e.key) - 1];
    const key = e.key.toLowerCase();
    if (/^[1-9]$/.test(e.key) && station) put(station.id);
    else if (key === "n") put("new");
    else if (key === "l") put("");
    else if (key === "u" || e.key === "Backspace") back();
    else if (e.key === " " && !e.target.closest("button, input")) radio.listen(song().id);
    else return;
    e.preventDefault();
  };
  function draw() {
    const s = song();
    if (!s) return;
    const { ids, at, done } = desk;
    const left = ids.slice(at + 1, at + 4).map((id) => now.songs.get(id)).filter(Boolean);
    const bar = el("progress");
    Object.assign(bar, { max: ids.length, value: at });
    const start = el("input");
    Object.assign(start, { type: "checkbox", checked: middle, onchange: () => (middle = start.checked) });
    const card = (key, press, ...what) => button(`desk ${key}`, "radio-card", press, ...what, el("kbd", "", key));
    keepFocus(() => sheet.replaceChildren(
      el("div", "radio-panel-head", el("h2", "", "Which station is this song for?"), el("small", "muted", `${at} of ${ids.length} sorted`), el("span", "gap"), button("desk finish", "", close, "Finish later")),
      bar,
      el("div", "radio-desk-song", radio.cover(s, 132), el("div", "", el("h3", "", s.title), el("p", "muted", [s.artist, radio.clock(s.seconds)].filter(Boolean).join(", ")), radio.shape(s),
        el("div", "radio-tools", radio.listenButton(s, [], true), el("label", "radio-tick", start, el("span", "", "Start each song in the middle"))))),
      el("div", "radio-cards", ...radio.ownStations().map((x, i) => card(i < 9 ? String(i + 1) : "", () => put(x.id), el("span", "muted number", radio.dial(x)), el("b", "", x.name), el("small", "muted", count(x.songs.length, "song")))),
        card("N", () => put("new"), icon("add"), el("b", "", "A new station"))),
      el("div", "radio-panel-foot", button("desk later", "", () => put(""), "Later", el("kbd", "", "L")), button("desk undo", "", back, "Back", el("kbd", "", "U")), el("span", "gap"),
        left.length > 0 && el("small", "muted", "Next"), ...left.map((x) => radio.cover(x, 32)))));
    sheet.querySelector('[data-focus="desk undo"]').disabled = !done.length;
  }
  radio.redrawDesk = () => desk && sheet.open && draw();
});
