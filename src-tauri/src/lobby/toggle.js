// dmm-lobby-mods-not-for-release
//
// The switch "Allow Multiplayer Mods" under Options. Not in `ui`, because everything there goes
// into the programs for players. A development build adds this to the page itself.
addEventListener("DOMContentLoaded", async () => {
  const before = document.getElementById("choose")?.previousElementSibling?.previousElementSibling;
  if (!before) return; // The picture shown while the game starts.
  const { invoke } = window.__TAURI__.core;
  const make = (tag, props, ...children) => {
    const node = Object.assign(document.createElement(tag), props);
    node.append(...children);
    return node;
  };
  const box = make("input", { type: "checkbox", id: "lobby-mods" });
  const note = make("small", { textContent: "Adds Modded Multiplayer to Defilade's main menu, where you find and host lobbies with mods. In a match where everyone agreed, mods that hold back online run as in single player. Everyone is asked in the game's lobby. Two copies on this PC count as agreed. Counts from the next Play. If you host, turn your mods on before you open the lobby: some only start with the game, and a lobby closes if you leave it while nobody else is in it." });
  // Which of the player's own unfinished mods nobody else hears of. Read when it is opened, because mods come and go.
  const list = make("div", {});
  const keep = make("details", {},
    make("summary", { textContent: "Mods I'm building, only for me" }),
    make("p", { textContent: "Nobody in a lobby is told that these run, and nobody votes on them. They run whatever others answer, so use this only for your own mods that run on your PC alone. The change counts at once, except in a match that has begun." }),
    list,
  );
  keep.ontoggle = async () => {
    if (!keep.open) return;
    try {
      const mods = await invoke("private_mods");
      list.replaceChildren(...mods.map(([id, name, on]) => {
        const one = make("input", { type: "checkbox", checked: on });
        const wrong = make("small", {});
        one.onchange = async () => {
          try {
            await invoke("set_private_mod", { id, on: one.checked });
            wrong.textContent = "";
          } catch (e) {
            one.checked = !one.checked;
            wrong.textContent = String(e);
          }
        };
        return make("label", { className: "switch" }, one, make("span", {}, name, wrong));
      }));
      if (!mods.length) list.textContent = "No mods are on.";
    } catch (e) {
      list.textContent = String(e);
    }
  };
  before.before(
    make("h2", { textContent: "Development build" }),
    make("p", { textContent: "Not for players. Don't share this version." }),
    make("label", { className: "switch" }, box, make("span", {}, "Allow Multiplayer Mods", note)),
    keep,
  );
  box.onchange = async () => {
    try {
      await invoke("set_multiplayer_mods", { on: box.checked });
    } catch (e) {
      box.checked = !box.checked;
      note.textContent = String(e);
    }
  };
  box.checked = await invoke("multiplayer_mods");
});
