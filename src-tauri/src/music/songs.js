// The tab "All songs", the panel for one song, and removed songs.
document.addEventListener("DOMContentLoaded", () => {
  const { now } = radio;
  const SORTS = { newest: "Newest first", title: "Title", artist: "Artist", length: "Length" };
  const NONE = "none"; // The songs that are on no station.
  let sort = "newest";
  let show = "songs"; // Or "removed".

  const isLost = (s) => s.gone || s.damaged;
  const byText = (what) => (a, b) => a[what].localeCompare(b[what], undefined, { numeric: true, sensitivity: "base" });
  const ORDERS = {
    newest: (a, b) => b.added - a.added || byText("title")(a, b),
    title: byText("title"),
    // Those without an artist last.
    artist: (a, b) => !a.artist - !b.artist || byText("artist")(a, b) || byText("title")(a, b),
    length: (a, b) => a.seconds - b.seconds,
  };
  const dateOf = (seconds) => {
    const day = new Date(seconds * 1000);
    const year = day.getFullYear() === new Date().getFullYear() ? undefined : "numeric";
    return day.toLocaleDateString(undefined, { month: "short", day: "numeric", year });
  };

  // This one stays, so that nothing gets lost while somebody types.
  const find = el("input");
  Object.assign(find, { type: "search", placeholder: "Find a song or artist", oninput: () => radio.draw() });
  find.setAttribute("aria-label", "Find a song or artist");
  find.dataset.live = "yes";
  find.dataset.focus = "radio find";
  const search = el("label", "radio-find", icon("search"), find);
  const order = el("select");
  order.setAttribute("aria-label", "Sort by");
  order.dataset.focus = "radio sort";
  order.append(...Object.entries(SORTS).map(([id, name]) => new Option(name, id)));
  order.onchange = () => ((sort = order.value), radio.draw());

  const words = () => find.value.trim().toLowerCase();
  const matches = (song) => words().split(/\s+/).every((w) => `${song.title}\n${song.artist}\n${song.album}`.toLowerCase().includes(w));

  function shown() {
    const all = [...now.songs.values()].filter((s) => (!now.station || (now.station === NONE ? !radio.stationsOf(s.id).length && !s.of_the_mod : now.stations.get(now.station)?.songs.includes(s.id))) && matches(s));
    all.sort(ORDERS[sort]);
    const lost = all.filter(isLost);
    if (!lost.length) return all;
    const rest = all.filter((s) => !isLost(s));
    return [{ heading: `${count(lost.length, "song")} can't play` }, ...lost, ...(rest.length ? [{ heading: "Everything else" }, ...rest] : [])];
  }

  radio.tab("songs", {
    title: "All songs",
    about: () => (show === "removed" ? count(now.all.removed.length, "removed song") : count(now.songs.size, "song")),
    draw: () => (show === "removed" ? removedOnes() : everything()),
  });

  // ---- The list ----

  function everything() {
    if (now.station && now.station !== NONE && !now.stations.has(now.station)) now.station = "";
    const own = radio.ownSongs();
    const items = shown();
    const list = radio.list("songs", items, {
      label: "Songs",
      shown: now.panel === "song" ? now.song : "",
      open: (s) => radio.openSong(s.id),
      listen: (s) => !isLost(s) && radio.listen(s.id, playable(items)),
      remove,
      chose: () => radio.draw(),
      draw: (s) => row(s, items),
    });
    const chosen = [...list.chosen];
    const loose = own.filter((s) => !radio.stationsOf(s.id).length && !isLost(s));
    const top = el("div", "radio-tools", button("radio add", "", (e) => radio.askToAdd(e.currentTarget), icon("add"), "Add songs"), search, order);
    return [top, chips(own, loose), chosen.length ? chosenBar(chosen, list) : tell(own, loose),
      el("div", "radio-heads", el("span", "", "Song"), el("span", "c-stations", "Station"), el("span", "c-added", "Added"), el("span", "c-length", "Length")),
      items.length ? list.box : el("p", "muted radio-wait", words() ? `Nothing here is called "${find.value.trim()}".` : now.station === NONE ? "Every song is on a station." : "There are no songs on this station yet."),
      (own.length > 0 || now.all.removed.length > 0) && el("div", "radio-below",
        now.all.removed.length > 0 && button("radio removed", "link", () => ((show = "removed"), radio.closePanel()), count(now.all.removed.length, "removed song")),
        el("span", "gap"), button("radio songs folder", "link", () => invoke("music_show", { key: radio.key() }).catch(radio.failed), "Open the songs folder"))];
  }
  const playable = (items) => items.filter((s) => s.id && !isLost(s)).map((s) => s.id);

  let chipsAt = 0;
  function chips(own, loose) {
    const chip = (id, number, ...name) => {
      const node = button(`radio chip ${id}`, "radio-chip", () => ((now.station = id), radio.draw()), ...name, el("small", "", number));
      node.setAttribute("aria-pressed", id === now.station);
      return node;
    };
    const stations = [...now.stations.values()].filter((s) => !s.from).sort((a, b) => a.dial - b.dial);
    const box = el("div", "radio-chips", chip("", now.songs.size, "All"),
      ...stations.map((s) => chip(s.id, s.songs.filter((x) => now.songs.has(x)).length, el("span", "muted", radio.dial(s)), el("span", "", s.name))),
      (loose.length > 0 || now.station === NONE) && chip(NONE, loose.length, "On no station"));
    box.setAttribute("role", "group");
    box.setAttribute("aria-label", "Show only");
    // Without a bar to pull, a mouse's wheel is the only way to the last stations.
    box.addEventListener("wheel", (e) => {
      if (e.deltaX || e.ctrlKey || box.scrollWidth <= box.clientWidth) return;
      e.preventDefault();
      box.scrollLeft += e.deltaMode ? e.deltaY * 30 : e.deltaY;
    }, { passive: false });
    // Every drawing makes the row anew, and it stays where it was.
    box.addEventListener("scroll", () => (chipsAt = box.scrollLeft));
    queueMicrotask(() => (box.scrollLeft = chipsAt));
    return box;
  }

  // One line at a time: what doesn't play at all goes first.
  function tell(own, loose) {
    const lost = own.filter(isLost).length;
    if (lost) return el("div", "alert radio-tell", icon("warn"),
      el("span", "", el("b", "", `${count(lost, "song")} can't play. `), `Drop the same ${lost === 1 ? "file" : "files"} here again, and ${lost === 1 ? "it is" : "they are"} back on ${lost === 1 ? "its station" : "their stations"}.`),
      button("radio look", "", lookInFolder, "Look in a folder"));
    if (!own.length) return el("div", "alert info radio-tell", icon("note"),
      el("span", "", el("b", "", "Add your own songs. "), "Drop files or folders here: .mp3, .ogg, .wav, .flac, .m4a or .aiff from your PC. Not from Spotify or YouTube."));
    if (loose.length && now.station !== NONE) return el("div", "alert info radio-tell", icon("note"),
      el("span", "", el("b", "", `${count(loose.length, "of your songs is", "of your songs are")} on no station yet`), `, so ${loose.length === 1 ? "it doesn't" : "they don't"} play.`),
      button("radio sort them", "primary", () => radio.sortDesk(loose.map((s) => s.id)), loose.length === 1 ? "Choose one" : "Sort them"));
    return null;
  }

  function where(song) {
    const on = radio.stationsOf(song.id);
    if (!on.length) return el("span", "c-stations muted", "On no station, doesn't play");
    const best = on.find((s) => s.id === now.station) ?? on[0];
    return el("span", "c-stations", el("span", "muted number", radio.dial(best)), el("span", "radio-cut", best.name),
      on.length > 1 && el("span", "muted", `and ${on.length - 1} more`));
  }
  function row(song, items) {
    const lost = isLost(song);
    const node = radio.row(song,
      lost ? el("span", "c-stations warn", song.gone ? "The file is gone" : "The file is damaged") : song.skip ? el("span", "c-stations muted", "Skipped") : where(song),
      lost ? button(`find ${song.id}`, "c-find", () => findFile(song), "Find file")
        : el("span", "c-added muted", song.added ? dateOf(song.added) : ""),
      el("span", "c-length muted", radio.clock(song.seconds)));
    if (!lost) node.firstChild.append(radio.listenButton(song, playable(items)));
    node.classList.toggle("lost", lost);
    node.classList.toggle("heard", radio.heard() === song.id);
    return node;
  }

  // ---- Several at once ----

  function stationPicker(id, label, ids) {
    const pick = el("select");
    pick.dataset.focus = id;
    pick.setAttribute("aria-label", label);
    pick.append(new Option(label, ""), ...radio.ownStations().map((s) => new Option(`${radio.dial(s)} ${s.name}`, s.id)), new Option("A new station", "new"));
    pick.onchange = () => pick.value && radio.putOn(ids, pick.value);
    return pick;
  }
  /** Puts songs on a station, or on a new one ("new"), and offers to undo it. */
  radio.putOn = async (ids, station) => {
    if (station === "new") {
      const made = await radio.change({ do: "new", name: "My songs", dial: 0, songs: ids }, (id) => ({ text: `Made a station with ${count(ids.length, "song")}.`, what: { do: "remove", station: id }, command: "station_do" }), "station_do");
      return made;
    }
    const to = now.stations.get(station);
    const fresh = ids.filter((id) => !to.songs.includes(id));
    if (!fresh.length) return void (radio.offerUndo(null), say(ids.length === 1 ? `This song is on ${to.name} already.` : `These songs are on ${to.name} already.`));
    await radio.change({ do: "put", station, songs: fresh, before: null }, () => ({ text: `Put ${count(fresh.length, "song")} on ${radio.dial(to)} ${to.name}.`, what: { do: "take", station, songs: fresh }, command: "station_do" }), "station_do");
    return station;
  };
  function chosenBar(ids, list) {
    const own = ids.filter((id) => !now.songs.get(id)?.of_the_mod);
    return el("div", "alert info radio-tell", el("span", "", `${count(ids.length, "song")} chosen, ${radio.length(ids.map((id) => now.songs.get(id)))}`),
      stationPicker("radio put", "Put on a station", ids),
      own.length > 0 && button("radio remove", "", () => remove(own), "Remove"),
      iconButton("radio unchoose", "close", "Choose none", () => list.choose([])));
  }

  async function remove(ids) {
    const own = ids.filter((id) => now.songs.has(id) && !now.songs.get(id).of_the_mod);
    if (!own.length) return say("The songs that came with Radio can't be removed. You can skip them.");
    if (own.includes(radio.heard())) radio.quiet();
    const name = own.length === 1 ? now.songs.get(own[0]).title : count(own.length, "song");
    await radio.change({ do: "remove", songs: own }, () => ({ text: `Removed ${name}.`, what: { do: "put_back", songs: own } }));
  }

  // ---- Songs that can't play ----

  async function findFile(song) {
    try {
      const [path] = await invoke("music_choose", { folder: false });
      if (!path) return;
      const id = await invoke("music_replace", { key: radio.key(), song: song.id, path });
      now.problem = "";
      if (now.song === song.id) now.song = id;
      radio.offerUndo(null);
      say(id === song.id ? `${song.title} is back.` : `${song.title} plays from the new file now.`);
      await radio.read();
    } catch (e) {
      radio.failed(e);
    }
  }
  async function lookInFolder() {
    try {
      const paths = await invoke("music_choose", { folder: true });
      if (!paths.length) return;
      say("Looking for your songs…");
      const found = await invoke("music_find", { key: radio.key(), paths });
      say(found ? `${count(found, "song is", "songs are")} back.` : "None of your missing songs are in there.");
      await radio.read();
    } catch (e) {
      say("");
      radio.failed(e);
    }
  }

  // ---- One song ----

  radio.panel("song", () => {
    const song = now.songs.get(now.song);
    if (!song) return null;
    const lost = isLost(song);
    const field = (name, label) => {
      const input = el("input");
      input.value = input.defaultValue = song[name];
      input.maxLength = 120;
      input.disabled = song.of_the_mod;
      input.dataset.focus = `radio ${name}`;
      input.onchange = () => {
        const next = { title: song.title, artist: song.artist, [name]: input.value.trim() };
        input.defaultValue = input.value; // Done with it, so it may be drawn anew.
        if (!next.title) return radio.draw();
        const old = { title: song.title, artist: song.artist };
        if (next.title !== old.title || next.artist !== old.artist) radio.change({ do: "retitle", song: song.id, ...next }, () => ({ text: `Changed ${old.title}.`, what: { do: "retitle", song: song.id, ...old } }));
      };
      input.onkeydown = (e) => {
        if (e.key === "Enter") input.blur();
        if (e.key === "Escape") input.value = input.defaultValue;
      };
      return el("label", "radio-field", el("span", "", label), input);
    };
    const tick = (id, on, disabled, change, ...label) => {
      const box = el("input");
      Object.assign(box, { type: "checkbox", checked: on, disabled, onchange: () => change(box.checked) });
      box.dataset.focus = `radio tick ${id}`;
      return el("label", "radio-tick", box, el("span", "", ...label));
    };
    const stations = [...now.stations.values()].sort((a, b) => a.dial - b.dial).filter((s) => !s.of_the_mod || s.songs.includes(song.id));
    const louder = !song.even ? "Off: it plays as loud as it was made." : song.gain > 0.5 ? "It was quieter than most, so it's raised." : song.gain < -0.5 ? "It was louder than most, so it's lowered." : "It is as it was made.";
    return el("div", "radio-panel",
      el("div", "radio-panel-head", radio.cover(song, 72), el("div", "radio-names", el("h3", "", song.title), el("small", "", [song.artist, radio.clock(song.seconds)].filter(Boolean).join(", "))),
        iconButton("radio song close", "close", "Close", radio.closePanel)),
      lost ? el("div", "alert", icon("warn"), el("span", "", song.gone ? "The file is gone." : "The file is damaged."), button("radio find file", "", () => findFile(song), "Find file"))
        : el("div", "radio-hear", radio.listenButton(song, playable(shown()), true), radio.shape(song)),
      field("title", "Title"), field("artist", "Artist"),
      el("fieldset", "", el("legend", "", "On these stations"), ...stations.map((s) => tick(s.id, s.songs.includes(song.id), s.of_the_mod, (on) =>
        on ? radio.putOn([song.id], s.id) : radio.change({ do: "take", station: s.id, songs: [song.id] }, () => ({ text: `Took ${song.title} off ${s.name}.`, what: { do: "put", station: s.id, songs: [song.id], before: s.songs[s.songs.indexOf(song.id) + 1] ?? null }, command: "station_do" }), "station_do"),
        el("span", "muted number", radio.dial(s)), " ", s.name)),
        button("radio on new", "link", () => radio.putOn([song.id], "new"), "On a new station")),
      el("div", "radio-ticks",
        !song.of_the_mod && tick("even", song.even, false, (on) => radio.change({ do: "even", song: song.id, on }), "As loud as the others", el("small", "", louder)),
        tick("skip", song.skip, false, (on) => radio.change({ do: "skip", song: song.id, on }), "Skip this song", el("small", "", "It stays here but never plays by itself."))),
      !song.of_the_mod && el("div", "radio-panel-foot", !song.gone && button("radio show", "link", () => invoke("music_show", { key: radio.key(), song: song.id }).catch(radio.failed), "Show the file"),
        el("span", "gap"), button("radio remove one", "", () => remove([song.id]), icon("bin"), "Remove")));
  });

  // ---- Removed ones ----

  function removedOnes() {
    const { removed } = now.all;
    if (!removed.length) {
      show = "songs";
      radio.draw();
    }
    const items = [...removed].reverse();
    const back = (ids) => radio.change({ do: "put_back", songs: ids }, () => null);
    const list = radio.list("removed", items, {
      label: "Removed songs",
      chose: () => radio.draw(),
      draw: (s) => radio.row(s, el("span", "c-length muted", radio.clock(s.seconds)), s.gone ? el("span", "c-back muted", "The file is gone") : button(`back ${s.id}`, "c-back", () => back([s.id]), "Put back")),
    });
    const chosen = [...list.chosen];
    return [el("div", "radio-tools", button("radio all songs", "", () => ((show = "songs"), radio.draw()), "Back to all songs"), el("span", "gap"),
      button("radio back all", "", () => back(chosen.length ? chosen : items.filter((s) => !s.gone).map((s) => s.id)), chosen.length ? `Put ${chosen.length} back` : "Put all back"),
      button("radio empty", "", async () => {
        if (await ask(`Delete ${count(removed.length, "removed song")} for good? Your own files, from which you added them, stay where they are.`, "Delete")) radio.change({ do: "empty_removed" });
      }, "Delete for good")),
      el("p", "muted radio-tell", "Songs you took out wait here until you delete them. Put one back, and it is on its stations again."), list.box];
  }
});
