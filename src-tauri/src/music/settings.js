// The settings of Defilade - Radio. They are the mod's own, the same as under F9 in the game, only
// drawn so that one sees what they do. What this file doesn't know, or can't read, gets a plain row.
document.addEventListener("DOMContentLoaded", () => {
  const SIZE_OF_SCREEN = [0.195, 0.332]; // How much of the game's picture the open radio takes at 100 %.
  const WAIT_MS = 250; // Arrow keys on a slider come quickly, and each one would go to the game.
  const KNOWN = { auto: "bool", volume: "float", voices: "float", sounds: "float", missions: "choice", size: "float", key: "choice", plain: "bool", slips: "bool", calm: "bool" };
  const MISSIONS = {
    "Ask me": "You choose as the mission starts",
    "Always let them": "The mission picks the music until it ends",
    "Keep mine": "Your music goes on. You still hear the mission's voices and sounds",
  };

  let look = "open"; // Which of the two pictures is shown: "open" or "hidden".
  const pictures = new Map(); // Their addresses, once they are read.

  // ---- Values ----

  const all = () => currentEntry()?.settings ?? [];
  const isNumber = (kind) => kind === "float" || kind === "int";
  const fits = (s) => {
    const kind = KNOWN[s.key];
    if (kind === "bool") return s.kind === "bool" && typeof s.value === "boolean";
    if (kind === "choice") return s.kind === "choice" && s.options.includes(s.value) && (s.key !== "missions" || s.options.every((o) => o in MISSIONS));
    return kind === "float" && isNumber(s.kind) && Number.isFinite(s.value) && s.min != null && s.max > s.min;
  };
  const find = (key) => all().find((s) => s.key === key && fits(s));

  // What was chosen here counts on the page before the game has answered.
  const sending = new Map(); // key: { value, timer, busy }
  const valueOf = (s) => (sending.has(s.key) ? sending.get(s.key).value : s.value);
  const isOn = (key, otherwise) => {
    const s = find(key);
    return s ? valueOf(s) : otherwise;
  };
  /** Whether the player switched Auto off. A radio that can't do that has it on. */
  radio.autoIsOff = () => !isOn("auto", true);

  function put(s, value, wait = 0) {
    const entry = currentEntry();
    const one = sending.get(s.key) ?? {};
    one.value = value;
    sending.set(s.key, one);
    clearTimeout(one.timer);
    one.timer = setTimeout(() => send(entry, s, one), wait);
    radio.draw();
  }
  async function send(entry, s, one) {
    if (one.busy) return; // It looks for a newer value when it is done.
    one.busy = true;
    let told;
    try {
      while (told !== one.value) {
        told = one.value;
        await invoke("change_setting", { key: keyOf(entry), setting: s.key, value: told });
      }
      say("");
      changed(entry, s, one.value); // So that it can be undone.
      settingsChanged();
    } catch (e) {
      say(String(e), true);
    }
    await loadPages();
    one.busy = false;
    if (told !== one.value) return send(entry, s, one); // Pressed again while the page was read.
    clearTimeout(one.timer);
    sending.delete(s.key);
    radio.draw();
  }

  const isLocked = () => view.running && !view.live;
  // Its place is kept, so that nothing moves when it comes.
  function back(s) {
    const entry = currentEntry();
    const undo = pages.before.has(settingName(entry, s.key));
    const to = undo ? pages.before.get(settingName(entry, s.key)) : s.default;
    const node = iconButton(`radio back ${s.key}`, "music-back", `${undo ? "Undo" : "Default"}: ${s.label}, ${settingText(to)}`, async (e) => {
      e.preventDefault(); // It can stand inside a label.
      await putBackSetting(entry, s, undo);
    });
    node.classList.add("set-back");
    if (!(undo || s.changed) || sending.has(s.key)) node.classList.add("unseen-place"), (node.disabled = true);
    else node.disabled = isLocked();
    return node;
  }

  // ---- Controls ----

  function tick(key, label, about = "") {
    const s = find(key);
    if (!s) return null;
    const input = el("input");
    input.type = "checkbox";
    input.checked = valueOf(s);
    input.disabled = isLocked();
    input.dataset.focus = `radio set ${key}`;
    input.onchange = () => {
      look = key === "slips" ? "hidden" : key === "plain" ? "open" : look;
      put(s, input.checked);
    };
    return el("label", "set-line", input, el("span", "", el("b", "", label), about && el("small", "", about)), back(s));
  }

  function slider(s, label, unit = "", whileMoving = null) {
    const input = el("input");
    const value = valueOf(s);
    input.type = "range";
    input.min = s.min;
    input.max = s.max;
    input.step = s.step && Number.isInteger((value - s.min) / s.step) ? s.step : 1; // The wheel in the game sets others, too.
    input.value = value;
    input.disabled = isLocked();
    input.dataset.focus = `radio set ${s.key}`;
    input.setAttribute("aria-label", label);
    const number = el("span", "number set-number");
    const show = () => {
      input.style.setProperty("--at", `${((input.valueAsNumber - s.min) / (s.max - s.min)) * 100}%`);
      number.textContent = `${Math.round(input.valueAsNumber)}${unit}`;
      input.setAttribute("aria-valuetext", number.textContent);
      whileMoving?.(input.valueAsNumber);
    };
    input.oninput = show;
    input.onchange = () => put(s, input.valueAsNumber, WAIT_MS);
    show();
    return [input, number];
  }

  function loud(key, label, about) {
    const s = find(key);
    return s && el("div", "set-loud", el("div", "", el("b", "", label), el("small", "", about)), ...slider(s, label), back(s));
  }

  const box = (className, ...inside) => (inside.some(Boolean) ? el("section", `station-box set-box ${className}`, ...inside) : null);
  const heading = (text, ...more) => el("h3", "", text, ...more);

  // ---- The groups ----

  function autoBox() {
    const s = find("auto");
    if (!s) return null;
    const on = valueOf(s);
    const input = el("input", "set-switch");
    input.type = "checkbox";
    input.setAttribute("role", "switch");
    input.checked = on;
    input.disabled = isLocked();
    input.dataset.focus = "radio set auto";
    input.onchange = () => ((look = "open"), put(s, input.checked));
    const head = el("label", "set-auto", input,
      el("span", "", el("h3", "", "Auto changes the music with the match"),
        el("small", "", on ? "Turn the knob all the way left to use it. Any other station just plays on." : "The radio stays on the station you choose. Your four stations for Auto are kept.")),
      el("b", "", on ? "On" : "Off"));
    if (!on) return box("set-wide", head);
    const parts = el("ol", "set-parts", ...radio.autoLines().map(({ id, name, about, icon: sign, station }) =>
      el("li", `in-${id}`, el("b", "", icon(sign), name), el("small", "", about), el("span", "", station?.name ?? "Silence"))));
    return box("set-wide", head, parts, el("p", "muted", "Each part comes once, in this order. ", button("radio choose auto", "link", radio.showAuto, "Choose the stations")));
  }

  function missionBox() {
    const s = find("missions");
    if (!s) return null;
    const list = el("div", "", ...s.options.map((option) => {
      const input = el("input");
      input.type = "radio";
      input.name = "radio-missions";
      input.checked = valueOf(s) === option;
      input.disabled = isLocked();
      input.dataset.focus = `radio set missions ${option}`;
      input.onchange = () => put(s, option);
      return el("label", "set-option", input, el("span", "", el("b", "", option), el("small", "", MISSIONS[option])));
    }));
    list.setAttribute("role", "radiogroup");
    list.setAttribute("aria-label", "Missions with their own music");
    return box("", heading("Missions with their own music", back(s)), list);
  }

  function sizeLine() {
    const s = find("size");
    if (!s) return null;
    const tin = el("i");
    const screen = el("span", "set-screen", tin);
    screen.title = "How much of the game's picture the open radio takes";
    return el("div", "set-line set-size", el("b", "", "Size"), ...slider(s, "Size of the radio", "%", (percent) => {
      tin.style.width = `${SIZE_OF_SCREEN[0] * percent}%`;
      tin.style.height = `${SIZE_OF_SCREEN[1] * percent}%`;
    }), screen, back(s));
  }

  const cap = (text) => el("kbd", "", text);
  function keyLines() {
    const s = find("key");
    const key = s ? valueOf(s) : "J";
    const choice = s && el("div", "station-switch", ...s.options.map((option) => {
      const node = button(`radio set key ${option}`, option === key ? "on" : "", () => put(s, option), option);
      node.setAttribute("aria-pressed", option === key);
      node.disabled = isLocked();
      return node;
    }));
    choice?.setAttribute("role", "group");
    choice?.setAttribute("aria-label", "Key for the radio");
    const does = (text, ...caps) => el("li", "", el("span", "", ...caps), text);
    return [
      choice && el("div", "set-line", el("span", "", el("b", "", "Key for the radio")), choice, back(s)),
      el("ul", "set-keys",
        does("Show or hide it", cap(key)),
        does("Other station", cap(key), "+", cap("←"), cap("→")),
        does("Volume", cap(key), "+", cap("↑"), cap("↓")),
        does("Next song", cap("Shift"), "+", cap(key))),
    ];
  }

  // ---- The picture beside it ----

  function pictureOf(name) {
    if (!pictures.has(name)) {
      pictures.set(name, "");
      invoke("music_look", { name }).then((bytes) => {
        pictures.set(name, URL.createObjectURL(new Blob([bytes], { type: "image/webp" })));
        radio.draw();
      }, () => {}); // The settings work without it.
    }
    return pictures.get(name);
  }

  function stage() {
    const isOpen = look === "open";
    const off = radio.autoIsOff();
    const slips = isOn("slips", true);
    const image = el("img");
    const address = pictureOf(`${isOpen ? (off ? "off" : "auto") : slips ? "slip" : "hidden"}${isOn("plain", false) ? "-plain" : ""}`);
    image.hidden = !address;
    if (address) image.src = address;
    const words = isOpen ? (off ? "AUTO is gone from the dial. Everything else stays." : "AUTO is at the left end of the dial.")
      : slips ? "Only its handle looks out. A new song shows its name for a moment." : "Only its handle looks out. New songs come without a word.";
    image.alt = words;
    const key = isOn("key", "J");
    const other = address && key !== "J" && el("span", "set-other-key", key === "Insert" ? "Ins" : key); // The pictures were made with J.
    const show = (which, text) => {
      const node = button(`radio look ${which}`, look === which ? "on" : "", () => ((look = which), radio.draw()), text);
      node.setAttribute("aria-pressed", look === which);
      return node;
    };
    return el("aside", "station-box set-stage",
      el("div", `set-ground ${look}`, el("div", "", image, other)),
      el("div", "set-about", el("div", "", el("b", "", "In the game"), el("div", "station-switch", show("open", "Open"), show("hidden", "Hidden"))), el("p", "muted", words)),
      el("p", "muted set-about", whenItCounts()));
  }

  const whenItCounts = () => isListening() ? "Every change counts at once, also while you play. Nobody else in a match hears or sees any of it."
    : "Saved at once, for the next time you play. Nobody else in a match hears or sees any of it.";

  // ---- The page ----

  function draw() {
    const entry = currentEntry();
    if (!entry?.settings.length) return [el("p", "muted radio-text", "The settings of the radio can't be read. Add the mod again from its download.")];
    const others = entry.settings.filter((s) => !(s.key in KNOWN) || !fits(s));
    const foot = pageFoot(entry, pageOf(entry));
    foot.firstChild.append(" Your songs and stations stay as they are, whatever you change here.");
    return [el("div", "set-page",
      el("div", "set-groups",
        isLocked() && el("p", "alert", icon("info"), el("span", "", "Defilade wasn't started with Play, so nothing can be changed from here right now. Press F9 in the game instead, or close it first.")),
        autoBox(),
        box("", heading("How loud"), loud("volume", "Your music", "In the game"), loud("voices", "Mission voices", "What people say"), loud("sounds", "Mission sounds", "Rain, engines")),
        missionBox(),
        box("set-wide", heading("The radio on the screen"), el("div", "set-two",
          el("div", "", sizeLine(), tick("plain", "Printed letters instead of handwriting"), tick("slips", "Name new songs while it is hidden"), tick("calm", "Less motion", "Nothing on the radio slides or flickers")),
          el("div", "", ...keyLines()))),
        others.length > 0 && box("set-wide", heading("More"), settingsPart(entry, others)),
        el("div", "set-wide", foot)),
      stage())];
  }

  // Songs and stations may be unreadable, the settings aren't among them.
  radio.tab("settings", { title: "Settings", draw, always: true });
});
