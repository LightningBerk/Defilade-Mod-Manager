// Small signs and pictures for the page of Defilade - Radio. Everything here is ours, so it may be
// put in as text. Styles only as attributes, because the window blocks inline ones.
document.addEventListener("DOMContentLoaded", () => {
  const SIGNS = {
    pause: '<path stroke="none" fill="currentColor" d="M6 4h4v16H6zM14 4h4v16h-4z"/>',
    next: '<path fill="currentColor" d="M5 5l10 7-10 7z"/><path d="M19 5v14"/>',
    shuffle: '<path d="M3 7h4l10 10h4M3 17h4l3-3M14 10l3-3h4M18 4l3 3-3 3M18 14l3 3-3 3"/>',
    repeat: '<path d="M4 11V9a3 3 0 013-3h13M17 3l3 3-3 3M20 13v2a3 3 0 01-3 3H4M7 21l-3-3 3-3"/>',
    volume: '<path d="M4 9v6h4l5 4V5L8 9zM16.5 9a4 4 0 010 6M19 6.5a8 8 0 010 11"/>',
    note: '<path d="M9 18V6l10-2v12"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="16.5" cy="16" r="2.5"/>',
    more: '<path stroke-width="2.6" d="M5 12v.1M12 12v.1M19 12v.1"/>',
    share: '<path d="M12 15V4M8 7l4-4 4 4M5 12v8h14v-8"/>',
    radio: '<path d="M4 9h16v11H4zM7 9L17 3"/><circle cx="9" cy="14.5" r="2.5"/><path d="M14.5 13h3M14.5 16h3"/>',
    menu: '<path d="M4 5h16v14H4zM8 10h8M8 14h5"/>',
    fight: '<circle cx="12" cy="12" r="6.5"/><path d="M12 2.5v6M12 15.5v6M2.5 12h6M15.5 12h6"/>',
    flag: '<path d="M6 21V4h12l-3 4 3 4H6"/>',
    hour: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3.5 2"/>',
  };
  const drawn = (text) => document.importNode(new DOMParser().parseFromString(text, "image/svg+xml").documentElement, true);
  const NS = 'xmlns="http://www.w3.org/2000/svg"';
  const signs = drawn(`<svg ${NS}>${Object.entries(SIGNS).map(([n, d]) => `<symbol id="i-${n}" viewBox="0 0 24 24">${d}</symbol>`).join("")}</svg>`);
  signs.setAttribute("hidden", "");
  document.body.prepend(signs);

  // For a song without a cover: always the same picture for the same song.
  function pictureOf(name) {
    let n = 7;
    for (const c of name) n = (n * 31 + c.charCodeAt(0)) % 9973;
    const h = n % 360;
    const [a, b, c, d] = [`hsl(${h} 38% 24%)`, `hsl(${h} 48% 58%)`, `hsl(${(h + 30) % 360} 55% 76%)`, `hsl(${h} 45% 13%)`];
    const back = (colour) => `<rect width="60" height="60" fill="${colour}"/>`;
    const many = (count, make) => Array.from({ length: count }, (_, i) => make(i)).join("");
    const ray = (i, more) => `${(30 + 60 * Math.cos((i * Math.PI) / 6 + more)).toFixed(1)} ${(30 + 60 * Math.sin((i * Math.PI) / 6 + more)).toFixed(1)}`;
    const art = [
      () => `${back(a)}<circle cx="30" cy="31" r="12" fill="${c}"/><path d="M0 40h60v20H0z" fill="${d}"/><path d="M22 45h16M19 50h22M25 55h10" stroke="${b}" stroke-width="1.6"/>`,
      () => back(d) + many(6, (i) => `<ellipse cx="${36 - i * 1.5}" cy="${27 + i}" rx="${(7 + i * 6.2).toFixed(1)}" ry="${6 + i * 6}" fill="none" stroke="${i % 3 === 1 ? c : b}" stroke-width="1.3" opacity="${(1 - i * 0.12).toFixed(2)}"/>`),
      () => back(a) + many(14, (i) => `<path d="M0 ${4 + i * 4}h${10 + ((i * 37 + h) % 46)}" stroke="${i % 4 ? b : c}" stroke-width="2"/>`),
      () => `${back(b)}<path d="M0 38h60v22H0z" fill="${d}"/><path d="M4 38a26 20 0 0152 0" fill="none" stroke="${a}" stroke-width="4"/><path d="M14 38V27M22 38V21M30 38V19M38 38V21M46 38V27" stroke="${a}" stroke-width="2"/>`,
      () => `${back(a)}<circle cx="44" cy="15" r="6" fill="${c}"/>${[4, 15, 25, 37, 48].map((x, i) => `<path d="M${x - 9} 60L${x} ${20 + ((i * 13 + h) % 14)}L${x + 9} 60z" fill="${i % 2 ? d : b}" opacity="${i % 2 ? 1 : 0.75}"/>`).join("")}`,
      () => `${back(c)}<path d="M8 60V33l12-10 12 10v27z" fill="${a}"/><path d="M30 60V40l10-8 12 8v20z" fill="${d}"/><path d="M17 40h6v8h-6zM39 45h5v6h-5z" fill="${c}"/>`,
      () => `${back(b)}<path d="M0 28h60v32H0z" fill="${a}"/><path d="M26 28h8l16 32H10z" fill="${d}"/><path d="M30 31v4M30 40v6M30 51v9" stroke="${c}" stroke-width="2"/>`,
      () => `${back(d)}<path d="M0 14l30 16 30-16v11L30 41 0 25z" fill="${b}"/><path d="M0 34l30 16 30-16v11L30 61 0 45z" fill="${c}"/>`,
      () => `${back(b)}${many(12, (i) => `<path d="M30 30L${ray(i, 0)}L${ray(i, 0.26)}z" fill="${a}"/>`)}<circle cx="30" cy="30" r="9" fill="${c}"/>`,
    ][n % 9]();
    return drawn(`<svg ${NS} viewBox="0 0 60 60" aria-hidden="true">${art}</svg>`);
  }

  window.radioArt = { pictureOf };
});
