// Listening to a song in the window itself, also while the game is closed.

/** Plays a .wav from `music_listen`. No <audio>: on Linux, WebKitGTK 2.52 froze the whole window about once in
 *  a hundred times when that got another song, because it takes its player apart and waits for it. Here, one
 *  output stays for all songs. */
const radioPlayer = (window.radioPlayer = {
  paused: true,
  time: 0,
  length: 0,
  onchange() {},
  onend() {},
  ontick() {},

  /** To be called right in a press, because a window may refuse to begin with sound later. */
  wake() {
    this.output ??= new AudioContext();
    if (!this.loud) (this.loud = this.output.createGain()).connect(this.output.destination);
    this.output.resume();
  },

  load(bytes, volume) {
    this.pause();
    const head = new DataView(bytes);
    const channels = head.getUint16(22, true);
    const samples = new Int16Array(bytes, 44);
    const song = this.output.createBuffer(channels, samples.length / channels, head.getUint32(24, true));
    for (let c = 0; c < channels; c++) {
      const to = song.getChannelData(c);
      for (let i = 0, from = c; i < to.length; i++, from += channels) to[i] = samples[from] / 32768;
    }
    this.loud.gain.value = volume;
    Object.assign(this, { song, time: 0, length: song.duration });
  },

  async play() {
    if (!this.paused || !this.song) return;
    this.paused = false;
    this.onchange();
    // Without anything to play on, this waits for ever.
    const late = new Promise((_, no) => setTimeout(() => no("Nothing to hear it on was found on this PC."), 5000));
    await Promise.race([this.output.resume(), late]);
    if (!this.paused && !this.source) this.start();
  },

  start() {
    const source = this.output.createBufferSource();
    source.buffer = this.song;
    source.connect(this.loud);
    source.onended = () => source === this.source && (this.pause(), this.onend());
    source.start(0, this.time);
    Object.assign(this, { source, began: this.output.currentTime - this.time });
    this.clock = setInterval(() => ((this.time = this.at()), this.ontick()), 200);
  },

  at() {
    return this.source ? Math.min(this.length, this.output.currentTime - this.began) : this.time;
  },

  stop() {
    const { source } = this;
    this.time = this.at();
    clearInterval(this.clock);
    this.source = null;
    source?.stop();
    source?.disconnect();
  },

  pause() {
    if (this.paused) return;
    this.stop();
    this.paused = true;
    this.output.suspend();
    this.onchange();
  },

  /** Forgets the song, which can take 200 MB. */
  empty() {
    this.pause();
    this.output?.suspend();
    Object.assign(this, { song: null, time: 0, length: 0 });
  },

  jump(to) {
    const plays = Boolean(this.source);
    this.stop();
    this.time = Math.max(0, Math.min(this.length, to));
    if (plays) this.start();
    this.ontick();
  },
});

document.addEventListener("DOMContentLoaded", () => {
  const player = radioPlayer;
  const { now } = radio;
  let id = "";
  let then = []; // What can be heard after it.
  let loading = false;
  let bar = null;

  /** Presses play or pause for a song. `ids` is the list it is in, for the button Next. */
  radio.listen = async (song, ids = []) => {
    const failed = (e) => {
      if (id !== song) return;
      radio.quiet();
      radio.failed(e?.name ? "This song can't be played here. It may still play in the game." : e);
    };
    if (song === id && !loading) return void (player.paused ? player.play().catch(failed) : player.pause());
    player.empty();
    player.wake();
    [id, then, loading, bar] = [song, ids, true, null];
    radio.draw();
    try {
      const { gain } = now.songs.get(song);
      const bytes = await invoke("music_listen", { key: radio.key(), song });
      if (id !== song) return; // Another one was pressed since.
      // As loud as the others, with room for what has to be raised.
      player.load(bytes, Math.min(1, 10 ** (gain / 20) / 2));
      loading = false;
      await player.play();
    } catch (e) {
      failed(e);
    }
  };
  radio.quiet = () => {
    player.empty();
    [id, loading, bar] = ["", false, null];
    radio.draw();
  };
  // Or the song here and the radio in the game would play at once.
  document.addEventListener("click", (e) => e.target.closest("#play") && id && radio.quiet());
  /** The song that is heard here now, or nothing. */
  radio.heard = () => (id && !player.paused ? id : "");
  /** Goes to a part of the song, from 0 to 1. */
  radio.jump = (part) => player.length && player.jump(part * player.length);
  const next = () => then[then.indexOf(id) + 1];

  player.onchange = () => ((bar = null), radio.draw());
  player.onend = () => (next() ? radio.listen(next(), then) : radio.quiet());
  player.ontick = () => bar?.tick();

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
      place.textContent = radio.clock((slider.value / 1000) * (player.length || song.seconds));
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
      const part = player.length ? player.time / player.length : 0;
      place.textContent = radio.clock(player.time);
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
