// Listening to a song in the window itself, also while the game is closed.
document.addEventListener("DOMContentLoaded", () => {
  const player = new Audio();
  const { now } = radio;
  let id = "";
  let then = []; // What can be heard after it.
  let address = "";
  let loading = false;
  let bar = null;

  /** Presses play or pause for a song. `ids` is the list it is in, for the button Next. */
  radio.listen = async (song, ids = []) => {
    if (song === id && !loading) return void (player.paused ? player.play() : player.pause());
    player.pause();
    [id, then, loading, bar] = [song, ids, true, null];
    radio.draw();
    try {
      const { file, gain } = now.songs.get(song);
      const plain = file.endsWith(".ogg") && !player.canPlayType('audio/ogg; codecs="vorbis"');
      const bytes = await invoke("music_listen", { key: radio.key(), song, plain });
      if (id !== song) return; // Another one was pressed since.
      URL.revokeObjectURL(address);
      const kind = file.endsWith(".mp3") ? "audio/mpeg" : file.endsWith(".ogg") && !plain ? "audio/ogg" : "audio/wav";
      player.src = address = URL.createObjectURL(new Blob([bytes], { type: kind }));
      // As loud as the others, with room for what has to be raised.
      player.volume = Math.min(1, 10 ** (gain / 20) / 2);
      loading = false;
      await player.play();
    } catch (e) {
      if (id !== song) return;
      radio.quiet();
      if (e?.name !== "AbortError") radio.failed(e?.name ? "This song can't be played here. It may still play in the game." : e);
    }
  };
  radio.quiet = () => {
    player.pause();
    player.removeAttribute("src");
    URL.revokeObjectURL(address);
    [id, loading, bar] = ["", false, null];
    radio.draw();
  };
  /** The song that is heard here now, or nothing. */
  radio.heard = () => (id && !player.paused ? id : "");
  /** Goes to a part of the song, from 0 to 1. */
  radio.jump = (part) => {
    if (player.duration) player.currentTime = part * player.duration;
  };
  const next = () => then[then.indexOf(id) + 1];

  player.onplay = player.onpause = () => ((bar = null), radio.draw());
  player.onended = () => (next() ? radio.listen(next(), then) : radio.quiet());
  player.ontimeupdate = () => bar?.tick();

  /** The play button for a row or a panel. */
  radio.listenButton = (song, ids, words = false) => {
    const on = radio.heard() === song.id;
    const press = () => radio.listen(song.id, ids);
    if (words) return button(`listen ${song.id}`, "", press, icon(on ? "pause" : "play"), on ? "Pause" : "Listen");
    return iconButton(`listen ${song.id}`, on ? "pause" : "play", on ? `Pause ${song.title}` : `Listen to ${song.title}`, press);
  };

  radio.listening = () => {
    const song = now.songs.get(id);
    if (!song) return null;
    if (bar) return bar;
    const place = el("span", "radio-time", "0:00");
    const slider = el("input");
    Object.assign(slider, { type: "range", min: 0, max: 1000, value: 0 });
    slider.setAttribute("aria-label", "Place in the song");
    slider.dataset.focus = "radio place";
    let sliding = false;
    slider.oninput = () => {
      sliding = true;
      place.textContent = radio.clock((slider.value / 1000) * (player.duration || song.seconds));
      slider.style.setProperty("--at", `${slider.value / 10}%`);
    };
    slider.onchange = () => ((sliding = false), radio.jump(slider.value / 1000));
    const after = next();
    const skip = iconButton("radio next", "next", "Next song", () => radio.listen(next(), then));
    skip.disabled = !after;
    const on = !player.paused || loading;
    const play = iconButton("radio pause", on ? "pause" : "play", on ? "Pause" : "Go on", () => (loading ? radio.quiet() : radio.listen(id, then)));
    play.classList.add("radio-play");
    bar = el("div", "radio-bar", radio.cover(song, 42),
      el("span", "radio-names", el("b", "", song.title), el("small", "", loading ? "Loading…" : "Only you hear this, here in the window")),
      play, skip, place, slider, el("span", "radio-time", radio.clock(song.seconds)),
      iconButton("radio quiet", "close", "Stop listening", radio.quiet));
    bar.tick = () => {
      if (sliding) return;
      const part = player.duration ? player.currentTime / player.duration : 0;
      place.textContent = radio.clock(player.currentTime);
      slider.value = part * 1000;
      slider.style.setProperty("--at", `${part * 100}%`);
      document.querySelectorAll("#radio .radio-shape").forEach((s) => s.at?.(part));
    };
    bar.tick();
    return bar;
  };

  /** How loud a song is from beginning to end. A click goes there. */
  radio.shape = (song) => {
    const bars = [...song.shape].filter((_, i, all) => all.length <= 100 || i % 2 === 0).map((c) => {
      const bar = el("i");
      bar.style.height = `${8 + (c.charCodeAt(0) - 65) * 3.68}%`;
      return bar;
    });
    const shape = el("div", "radio-shape", ...bars);
    shape.setAttribute("aria-hidden", "true");
    shape.at = (part) => bars.forEach((b, i) => b.classList.toggle("on", id === song.id && i / bars.length < part));
    shape.onclick = async (e) => {
      const { left, width } = shape.getBoundingClientRect();
      const part = (e.clientX - left) / width;
      if (id !== song.id) await radio.listen(song.id);
      radio.jump(part);
    };
    return shape;
  };
});
