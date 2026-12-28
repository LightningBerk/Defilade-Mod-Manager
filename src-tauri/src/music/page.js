// Prototype of the songs on the page of Defilade - Radio. Plain on purpose: it shows that every
// part works, and the design comes from the artboards.
document.addEventListener("DOMContentLoaded", () => {
  const now = { of: "", all: null, list: "", problem: "", adding: null, said: [], undo: null };
  const player = new Audio();
  let playing = "";
  let address = "";

  const entry = () => currentEntry();
  const has = () => openTab === "pages" && pages.page?.tabs[pages.tab]?.parts.some((p) => p.type === "music");
  const tell = (what) => invoke("music_do", { key: keyOf(entry()), what });
  const clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

  async function read(first = false) {
    const of = JSON.stringify(pages.at);
    try {
      const all = await invoke("music", { key: keyOf(entry()), first });
      if (of !== JSON.stringify(pages.at)) return;
      Object.assign(now, { of, all, problem: "" });
    } catch (e) {
      Object.assign(now, { of, problem: String(e) });
    }
    draw();
  }
  async function change(what, undo = null) {
    try {
      const back = await tell(what);
      now.problem = "";
      now.undo = undo?.(back) ?? null;
      await read();
      return back;
    } catch (e) {
      now.problem = String(e);
      draw();
    }
  }

  // ---- Listening ----

  async function listen(song) {
    player.pause();
    if (playing === song.id) return void ((playing = ""), draw());
    playing = song.id;
    draw();
    try {
      const plain = song.file.endsWith(".ogg") && !player.canPlayType('audio/ogg; codecs="vorbis"');
      const bytes = await invoke("music_listen", { key: keyOf(entry()), song: song.id, plain });
      if (playing !== song.id) return; // Another one was pressed since.
      URL.revokeObjectURL(address);
      const kind = song.file.endsWith(".mp3") ? "audio/mpeg" : song.file.endsWith(".ogg") && !plain ? "audio/ogg" : "audio/wav";
      player.src = address = URL.createObjectURL(new Blob([bytes], { type: kind }));
      player.volume = Math.min(1, 10 ** (song.gain / 20) / 2);
      await player.play();
    } catch (e) {
      playing = "";
      now.problem = String(e);
      draw();
    }
  }
  player.ontimeupdate = () => {
    const place = document.getElementById("music-place");
    if (place) place.textContent = `${clock(player.currentTime)} of ${clock(player.duration || 0)}`;
    document.querySelectorAll(".music-shape i").forEach((bar, i, all) => bar.classList.toggle("on", i / all.length < player.currentTime / player.duration));
  };
  player.onended = () => ((playing = ""), draw());

  // ---- Adding ----

  async function add(paths) {
    if (!paths?.length || now.adding) return;
    const key = keyOf(entry());
    now.adding = { done: 0, of: 0 };
    now.said = [];
    draw();
    try {
      const all = await invoke("music_add", { key, paths });
      now.said = all.filter((a) => a.why);
      if (now.list) await tell({ do: "put", list: now.list, songs: all.map((a) => a.id).filter(Boolean), before: null });
      now.problem = "";
    } catch (e) {
      now.problem = String(e);
    }
    now.adding = null;
    read();
  }
  window.__TAURI__.event.listen("music-added", ({ payload }) => {
    if (now.adding) Object.assign(now.adding, payload);
    draw();
  });
  // Files that are dropped while this page is open are songs. A mod's archive still is a mod.
  window.dropSongs = ({ type, paths }) => {
    if (!has() || paths?.some((p) => /\.(zip|7z|rar)$/i.test(p))) return false;
    $("drop").hidden = type !== "enter" || !paths?.length;
    $("drop-text").textContent = "Drop to add songs";
    if (type === "drop") add(paths);
    return true;
  };

  // ---- Drawing ----

  function draw() {
    const box = document.getElementById("music");
    if (box) keepFocus(() => box.replaceChildren(...body()));
  }
  const press = (id, text, action, more) => button(`music ${id}`, more ?? "", action, text);

  function body() {
    const { all, problem, adding, said } = now;
    const out = [];
    if (problem) out.push(el("div", "alert", icon("warn"), el("span", "", problem)));
    if (!all) return out;
    const songs = new Map(all.songs.map((s) => [s.id, s]));
    out.push(el("div", "buttons wrap",
      press("add", "Add songs", async () => add(await invoke("music_choose", { folder: false }))),
      press("folder", "Add a folder", async () => add(await invoke("music_choose", { folder: true }))),
      press("new", "New playlist", async () => (now.list = (await change({ do: "new_list", name: "New playlist", songs: [] })) ?? now.list, draw())),
      press("paste", "Paste a playlist", async () => (now.list = (await change({ do: "paste", text: await navigator.clipboard.readText() })) ?? now.list, draw()))));
    if (adding) out.push(el("p", "", `${adding.done} of ${adding.of || "…"} `, press("stop", "Stop", () => invoke("music_stop"), "link")));
    if (said.length) out.push(el("ul", "page-list", ...said.map((a) => el("li", "", `${a.name}: ${a.why}`))));
    if (now.undo) out.push(el("p", "", now.undo.text, " ", press("undo", "Undo", () => change(now.undo.what), "link")));
    if (all.state) out.push(el("p", "page-text note", `In the game now: ${songs.get(all.state.playing)?.title ?? "nothing"}`));

    const chosen = all.playlists.find((p) => p.id === now.list);
    out.push(el("div", "buttons wrap", press("list all", "All songs", () => ((now.list = ""), draw()), chosen ? "link" : ""),
      ...all.playlists.map((p) => press(`list ${p.id}`, `${p.dial.toFixed(1)} ${p.name}`, () => ((now.list = p.id), draw()), p === chosen ? "" : "link"))));
    if (chosen && !chosen.of_the_mod) out.push(el("div", "buttons wrap",
      press("share", "Copy as text", async () => navigator.clipboard.writeText(await tell({ do: "share", list: chosen.id }))),
      press("drop list", "Remove playlist", () => change({ do: "remove_list", list: chosen.id }, (kept) => ({ text: `Removed ${chosen.name}.`, what: { do: "put_back_list", kept } })))));

    const wanted = new Map((chosen?.wanted ?? []).map((w) => [w.id, w]));
    const rows = chosen ? chosen.songs.map((id) => songs.get(id) ?? wanted.get(id)).filter(Boolean) : all.songs;
    out.push(el("div", "page-table", el("table", "", el("tbody", "", ...rows.map((s) => row(s, chosen, all))))));

    const song = songs.get(playing);
    if (song) {
      const shape = el("span", "music-shape", ...[...song.shape].map((c) => {
        const bar = el("i");
        bar.style.height = `${2 + (c.charCodeAt(0) - 65)}px`;
        return bar;
      }));
      shape.onclick = (e) => {
        const at = shape.getBoundingClientRect();
        player.currentTime = ((e.clientX - at.left) / at.width) * player.duration;
      };
      const place = el("span", "", "");
      place.id = "music-place";
      out.push(el("p", "", `${song.title} `, shape, place));
    }
    out.push(el("h3", "page-title", "Auto"), ...[["menu", "Main menu"], ["before", "Before the first shots"], ["battle", "In the battle"], ["end", "After the battle"]].map(([id, name]) => {
      const pick = el("select");
      pick.id = `music-auto-${id}`;
      pick.append(...all.playlists.map((p) => new Option(p.name, p.id)));
      pick.value = all.moments[id]?.playlist ?? "ambience";
      pick.onchange = () => change({ do: "moment", moment: id, list: pick.value });
      return el("label", "setting", el("span", "", name), pick);
    }));
    if (all.removed.length) out.push(el("h3", "page-title", "Removed"), ...all.removed.map((s) =>
      el("p", "", s.title, " ", press(`back ${s.id}`, "Put back", () => change({ do: "put_back", song: s.id }), "link"))));
    return out;
  }

  function row(song, list, all) {
    const missing = song.file === undefined || song.gone;
    const tr = el("tr", "",
      el("td", "", !missing && press(`play ${song.id}`, playing === song.id ? "Stop" : "Listen", () => listen(song), "link")),
      el("td", "", song.title, missing && el("small", "", song.gone ? " Its file is gone" : " You don't have it")),
      el("td", "", song.artist), el("td", "number", clock(song.seconds)),
      el("td", "end", !song.of_the_mod && !list && press(`remove ${song.id}`, "Remove", () => change({ do: "remove", songs: [song.id] }, () => ({ text: `Removed ${song.title}.`, what: { do: "put_back", song: song.id } })), "link"),
        list && !list.of_the_mod && press(`take ${song.id}`, "Take out", () => change({ do: "take", list: list.id, songs: [song.id] }, () => ({ text: `Took out ${song.title}.`, what: { do: "put", list: list.id, songs: [song.id], before: list.songs[list.songs.indexOf(song.id) + 1] ?? null } })), "link")));
    if (list && !list.of_the_mod) {
      tr.draggable = true;
      tr.ondragstart = (e) => e.dataTransfer.setData("text/plain", song.id);
      tr.ondragover = (e) => e.preventDefault();
      tr.ondrop = (e) => {
        e.preventDefault();
        change({ do: "put", list: list.id, songs: [e.dataTransfer.getData("text/plain")], before: song.id });
      };
    }
    return tr;
  }

  const before = drawPart;
  window.drawPart = (of, part, ...more) => {
    if (part.type !== "music") return before(of, part, ...more);
    const box = el("div");
    box.id = "music";
    const isNew = now.of !== JSON.stringify(pages.at);
    if (isNew) Object.assign(now, { all: null, list: "", said: [], undo: null });
    setTimeout(() => (isNew ? read(true) : draw()));
    return box;
  };
  const style = new CSSStyleSheet();
  style.replaceSync(".music-shape{display:inline-flex;align-items:end;gap:1px;height:28px;cursor:pointer;margin:0 8px}.music-shape i{width:1px;background:var(--muted,#888)}.music-shape i.on{background:var(--accent,#fff)}");
  document.adoptedStyleSheets = [...document.adoptedStyleSheets, style];
  // The mod changes playlists too, and says what is playing.
  setInterval(() => {
    if (has() && now.all && !now.adding && document.visibilityState === "visible" && !occupied()) read();
  }, 1000);
});
