// Serves the window with made-up data: npm run preview, then open the address it prints.
import { createServer } from "node:http";
import { readdir, readFile } from "node:fs/promises";

const here = (path) => new URL(path, import.meta.url);
const FILES = {
  "/": ["../ui/index.html", "text/html"],
  "/style.css": ["../ui/style.css", "text/css"],
  "/main.js": ["../ui/main.js", "text/javascript"],
  "/developer.js": ["../ui/developer.js", "text/javascript"],
  "/snapshots.js": ["../ui/snapshots.js", "text/javascript"],
  "/clashes.js": ["../ui/clashes.js", "text/javascript"],
  "/tags.js": ["../ui/tags.js", "text/javascript"],
  "/missing.js": ["../ui/missing.js", "text/javascript"],
  "/scenarios.js": ["../ui/scenarios.js", "text/javascript"],
  "/pages.js": ["../ui/pages.js", "text/javascript"],
  "/sheets.js": ["../ui/sheets.js", "text/javascript"],
  "/sheets.css": ["../ui/sheets.css", "text/css"],
  "/data.js": ["../ui/data.js", "text/javascript"],
  "/splash.html": ["../ui/splash.html", "text/html"],
  "/splash.css": ["../ui/splash.css", "text/css"],
  "/splash.js": ["../ui/splash.js", "text/javascript"],
  // Added by the program itself, see src-tauri/src/lobby.
  "/lobby-back.js": ["../src-tauri/src/lobby/back.js", "text/javascript"],
  "/lobby-toggle.js": ["../src-tauri/src/lobby/toggle.js", "text/javascript"],
  "/lobby-way.js": ["../src-tauri/src/lobby/way.js", "text/javascript"],
  // The page of Defilade - Radio, see src-tauri/src/music.rs.
  "/radio/art.js": ["../src-tauri/src/music/art.js", "text/javascript"],
  "/radio/page.js": ["../src-tauri/src/music/page.js", "text/javascript"],
  "/radio/listen.js": ["../src-tauri/src/music/listen.js", "text/javascript"],
  "/radio/stations.js": ["../src-tauri/src/music/stations.js", "text/javascript"],
  "/radio/settings.js": ["../src-tauri/src/music/settings.js", "text/javascript"],
  "/radio/songs.js": ["../src-tauri/src/music/songs.js", "text/javascript"],
  "/radio/adding.js": ["../src-tauri/src/music/adding.js", "text/javascript"],
  "/radio/made-up.js": ["music/made-up.js", "text/javascript"],
  "/fake-backend.js": ["fake-backend.js", "text/javascript"],
};
for (const name of await readdir(here("../ui/splash"))) FILES[`/splash/${name}`] = [`../ui/splash/${name}`, "image/webp"];
for (const name of await readdir(here("../src-tauri/src/music/looks"))) FILES[`/radio/looks/${name}`] = [`../src-tauri/src/music/looks/${name}`, "image/webp"];
const { app } = JSON.parse(await readFile(here("../src-tauri/tauri.conf.json")));

createServer(async (req, res) => {
  const path = new URL(req.url, "http://localhost").pathname;
  if (path === "/radio/style.js") {
    const styles = await Promise.all(["style.css", "stations.css", "settings.css"].map((n) => readFile(here(`../src-tauri/src/music/${n}`), "utf8")));
    return res.writeHead(200, { "content-type": "text/javascript; charset=utf-8" }).end(`window.radioStyle = ${JSON.stringify(styles.join(""))};`);
  }
  const file = FILES[new URL(req.url, "http://localhost").pathname];
  if (!file) return res.writeHead(404).end();
  let body = await readFile(here(file[0]));
  // The switch and the link are only there in the states about lobbies.
  const more = /[?&]state=(lobby|agreed)/.test(req.url) ? '<script src="lobby-toggle.js"></script>\n  <script src="lobby-way.js"></script>\n  ' : "";
  const radio = /[?&]state=radio/.test(req.url) ? ["made-up", "style", "art", "page", "listen", "stations", "settings", "songs", "adding"].map((n) => `<script src="radio/${n}.js"></script>\n  `).join("") : "";
  if (file[1] === "text/html") body = String(body).replace("<script", '<script src="fake-backend.js"></script>\n  <script src="lobby-back.js"></script>\n  ' + more + radio + "<script");
  res.writeHead(200, { "content-type": `${file[1]}; charset=utf-8`, "content-security-policy": app.security.csp }).end(body);
}).listen(5178, "127.0.0.1", () => console.log("http://127.0.0.1:5178"));
