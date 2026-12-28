// The tabs "Stations" and "Settings". Number 6 fills this: for now a plain list.
document.addEventListener("DOMContentLoaded", () => {
  const { now } = radio;
  const about = () => `${count(now.stations.size, "station")}, ${count(now.songs.size, "song")}`;
  radio.tab("stations", {
    title: "Stations", about,
    draw: () => [el("div", "radio-text", ...[...now.stations.values()].map((s) =>
      el("p", "", button(`station ${s.id}`, "link", () => radio.go("songs", s.id), `${radio.dial(s)} ${s.name}`))))],
  });
});
