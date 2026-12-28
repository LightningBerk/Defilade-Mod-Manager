//! Prototype of the page for Defilade - Radio: what the window asks of `dmm_music` about songs.
//! Stations are in `stations.rs`.

pub mod stations;

use crate::game;
use dmm_core::{game::Game, mods, order::Key, pages, Result};
use dmm_music::{
    guests::Guest,
    stations::Playing,
    store::{Added, Song, Step, Store},
    take_in,
};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::{
    atomic::AtomicBool, atomic::AtomicUsize, atomic::Ordering, Arc, Mutex, MutexGuard,
};
use tauri::{ipc::Response, plugin::TauriPlugin, AppHandle, Emitter, Runtime, State};
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_opener::OpenerExt;

/// How deep and how many files a folder is looked through for songs.
const DEEP: usize = 6;
const MOST_FILES: usize = 5000;

#[derive(Default)]
pub struct Adding {
    stop: Mutex<Arc<AtomicBool>>,
    /// One at a time, so that no two changes read the same library.
    turn: Mutex<()>,
}

impl Adding {
    /// Waits for whatever is being added. `music_stop` sets what comes second.
    fn begin(&self) -> (MutexGuard<'_, ()>, Arc<AtomicBool>) {
        let turn = self.turn.lock().unwrap_or_else(|e| e.into_inner());
        let stop = Arc::new(AtomicBool::new(false));
        *self.stop.lock().unwrap_or_else(|e| e.into_inner()) = stop.clone();
        (turn, stop)
    }
}

pub fn page<R: Runtime>() -> TauriPlugin<R> {
    tauri::plugin::Builder::new("music")
        .js_init_script(script())
        .build()
}

/// Everything of the page in one, because a plugin can bring one script. `page.js` says what is where.
fn script() -> String {
    let style = concat!(
        include_str!("music/style.css"),
        include_str!("music/stations.css"),
        include_str!("music/settings.css")
    );
    let style = serde_json::to_string(style).expect("a text");
    format!(
        "window.radioStyle = {style};\n{}",
        concat!(
            include_str!("music/art.js"),
            include_str!("music/page.js"),
            include_str!("music/listen.js"),
            include_str!("music/stations.js"),
            include_str!("music/settings.js"),
            include_str!("music/songs.js"),
            include_str!("music/adding.js"),
        )
    )
}

/// Songs can be sorted while the mod is off too, and its page says that it is. New mods are off, so
/// many see it like that first.
pub fn switched_off(game: &Game) -> Vec<pages::Entry> {
    let off = mods::list(game).into_iter().filter(|m| !m.enabled);
    off.filter(|m| pages::has(&mods::path_of(game, m)))
        .map(|m| Key::of(&m))
        .filter(|key| pages::read(game, key, false).is_ok_and(|p| has_music(&p)))
        .map(|key| pages::Entry {
            key,
            page: true,
            settings: Vec::new(),
        })
        .collect()
}

fn has_music(page: &pages::Page) -> bool {
    let mut parts = page.tabs.iter().flat_map(|t| &t.parts);
    parts.any(|p| matches!(p, pages::Part::Music {}))
}

/// The folder for the mod whose page this is. Only for one that asks for songs on its page.
pub fn store(game: &Game, key: &Key) -> Result<Store> {
    if !has_music(&pages::read(game, key, false)?) {
        return Err("This mod's page has no songs.".into());
    }
    let all = mods::list(game);
    let found = all.iter().find(|m| Key::of(m) == *key);
    let found = found.ok_or("This mod is gone.")?;
    let plain = |c: char| c.is_ascii_alphanumeric() || c == '_' || c == '-';
    if found.id.is_empty() || !found.id.chars().all(plain) {
        return Err("The id of this mod can't be the name of a folder.".into());
    }
    let user_data = game.loader_config.as_deref().and_then(Path::parent);
    let user_data = user_data.filter(|d| d.is_dir());
    let user_data = user_data.ok_or("Start Defilade once, so that its user folder is there.")?;
    // A file that can't be read is named under its own mod. Of two copies, the one that is on counts.
    let mut others: Vec<_> = all.iter().filter(|m| m.id != found.id).collect();
    others.sort_by_key(|m| !m.enabled);
    let mut known = HashSet::new();
    let others = others.into_iter();
    let others = others.filter(|m| m.id.chars().all(plain) && known.insert(&m.id));
    let guests = others.filter_map(|m| {
        let dir = mods::path_of(game, m);
        Some(Guest {
            station: dmm_core::stations::read(&dir).ok()??,
            id: m.id.clone(),
            name: m.name.clone(),
            is_on: m.enabled,
            dir,
        })
    });
    let store = Store::new(user_data, &found.id, &mods::path_of(game, found));
    Ok(store.with_guests(guests.collect()))
}

#[derive(Serialize)]
struct All {
    songs: Vec<Song>,
    removed: Vec<Song>,
    stations: stations::Stations,
}

#[derive(Serialize)]
pub struct Seen {
    /// Stands for everything in `all`.
    mark: String,
    /// Nothing if the window has it already.
    all: Option<All>,
    playing: Option<Playing>,
}

/// The window asks for this every second. `seen` is the mark of what it has.
#[tauri::command(async)]
pub fn music(
    app: AppHandle,
    adding: State<Adding>,
    key: Key,
    first: bool,
    seen: String,
) -> Result<Seen> {
    let store = store(&game(&app)?, &key)?;
    // Not while songs are being added: those would look like files that nobody knows.
    if let (true, Ok(_turn)) = (first, adding.turn.try_lock()) {
        store.mend()?;
        store.adopt(&Arc::default())?;
    }
    let mut all = All {
        songs: store.songs()?,
        removed: store.removed()?,
        stations: stations::read(&store)?,
    };
    let playing = all.stations.playing.take();
    let text = serde_json::to_vec(&all).map_err(|e| e.to_string())?;
    let mark = take_in::id_of(&text);
    let is_new = mark != seen;
    Ok(Seen {
        mark,
        all: is_new.then_some(all),
        playing,
    })
}

/// Every file in there that could be a song. Links aren't followed, so nothing goes in circles.
fn songs_in(path: &Path, deep: usize, out: &mut Vec<PathBuf>) {
    if out.len() >= MOST_FILES {
        return;
    }
    let ending = path.extension().unwrap_or_default().to_string_lossy();
    let is_song = take_in::ENDINGS.contains(&ending.to_lowercase().as_str());
    if path.is_file() {
        // What was dropped by itself gets an answer in any case.
        if deep == 0 || is_song {
            out.push(path.into());
        }
    } else if deep < DEEP {
        let inside = std::fs::read_dir(path).into_iter().flatten().flatten();
        let mut inside: Vec<_> = inside
            .filter(|e| e.file_type().is_ok_and(|t| !t.is_symlink()))
            .map(|e| e.path())
            .collect();
        inside.sort();
        inside.iter().for_each(|p| songs_in(p, deep + 1, out));
    }
}

/// Where added songs go besides the library.
#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct To {
    /// A station that is there.
    station: String,
    /// Or a new one, made with the first song that comes in. Without a name it gets the one of the
    /// folder that was added.
    new: bool,
    name: String,
    dial: f64,
}

#[derive(Clone, Serialize)]
struct Progress<'a> {
    done: usize,
    of: usize,
    /// What the files are called. Only the first time.
    #[serde(skip_serializing_if = "Option::is_none")]
    names: Option<Vec<String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    last: Option<(usize, &'a Added)>,
}

#[derive(Serialize)]
pub struct AllAdded {
    files: Vec<Added>,
    /// The station they went to.
    station: String,
    /// Why they went to none, although they should have.
    problem: Option<String>,
}

/// Puts songs on a station as they come in, in the order of the files.
struct Sorter {
    to: To,
    /// What came in, by its place. The outer one is empty as long as nobody knows.
    came: Vec<Option<Option<String>>>,
    next: usize,
    problem: Option<String>,
}

impl Sorter {
    fn hear(&mut self, store: &Store, i: usize, added: &Added) {
        self.came[i] = Some(added.id.clone());
        let known = self.came[self.next..].iter().map_while(Option::as_ref);
        let ready: Vec<Option<String>> = known.cloned().collect();
        self.next += ready.len();
        self.put(store, ready.into_iter().flatten().collect());
    }

    fn put(&mut self, store: &Store, ids: Vec<String>) {
        if ids.is_empty() || self.problem.is_some() {
            return;
        }
        let done = if !self.to.station.is_empty() {
            store.step(&self.to.station, &Step::Put(ids, None))
        } else if self.to.new {
            let new = store.new_list(&self.to.name, self.to.dial, &ids);
            new.map(|id| self.to.station = id)
        } else {
            Ok(())
        };
        self.problem = done.err();
    }
}

#[tauri::command(async)]
pub fn music_add(
    app: AppHandle,
    adding: State<Adding>,
    key: Key,
    paths: Vec<PathBuf>,
    mut to: To,
) -> Result<AllAdded> {
    let store = store(&game(&app)?, &key)?;
    let (_turn, stop) = adding.begin();
    let mut files = Vec::new();
    paths.iter().for_each(|p| songs_in(p, 0, &mut files));
    if files.is_empty() {
        return Err("There are no songs in there.".into());
    }
    let name_of = |p: &Path| {
        p.file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .into_owned()
    };
    if let ([folder], true) = (&paths[..], to.name.is_empty()) {
        if folder.is_dir() {
            to.name = take_in::one_line(&name_of(folder), 60);
        }
    }
    if to.name.is_empty() {
        to.name = "My songs".into();
    }
    let of = files.len();
    let names = files.iter().map(|f| take_in::one_line(&name_of(f), 120));
    let begin = Progress {
        done: 0,
        of,
        names: Some(names.collect()),
        last: None,
    };
    let _ = app.emit("music-added", begin);
    let sorter = Mutex::new(Sorter {
        to,
        came: vec![None; of],
        next: 0,
        problem: None,
    });
    let done = AtomicUsize::new(0);
    let files = store.add(&files, &stop, &|i, added| {
        let mut sorter = sorter.lock().unwrap_or_else(|e| e.into_inner());
        sorter.hear(&store, i, added);
        let done = done.fetch_add(1, Ordering::Relaxed) + 1;
        let progress = Progress {
            done,
            of,
            names: None,
            last: Some((i, added)),
        };
        let _ = app.emit("music-added", progress);
    })?;
    let mut sorter = sorter.into_inner().unwrap_or_else(|e| e.into_inner());
    // After Stop, some may have come in behind one that never did.
    let rest = sorter.came.split_off(sorter.next);
    sorter.put(&store, rest.into_iter().flatten().flatten().collect());
    Ok(AllAdded {
        files,
        station: sorter.to.station,
        problem: sorter.problem,
    })
}

/// Another file for a song whose own is lost or damaged. Gives back the song's id, which is a new
/// one for a different file.
#[tauri::command(async)]
pub fn music_replace(
    app: AppHandle,
    adding: State<Adding>,
    key: Key,
    song: String,
    path: PathBuf,
) -> Result<String> {
    let store = store(&game(&app)?, &key)?;
    let (_turn, stop) = adding.begin();
    store.replace(&song, &path, &stop)
}

/// Looks in there for songs that are lost or damaged. Gives back how many it found.
#[tauri::command(async)]
pub fn music_find(
    app: AppHandle,
    adding: State<Adding>,
    key: Key,
    paths: Vec<PathBuf>,
) -> Result<usize> {
    let store = store(&game(&app)?, &key)?;
    let (_turn, stop) = adding.begin();
    let mut files = Vec::new();
    paths.iter().for_each(|p| songs_in(p, 0, &mut files));
    store.find_lost(&files, &stop)
}

#[tauri::command]
pub fn music_stop(adding: State<Adding>) {
    let stop = adding.stop.lock().unwrap_or_else(|e| e.into_inner());
    stop.store(true, Ordering::Relaxed);
}

#[tauri::command(async)]
pub fn music_choose(app: AppHandle, folder: bool) -> Result<Vec<PathBuf>> {
    let picker = app.dialog().file();
    let picker = match dirs::audio_dir().filter(|d| d.is_dir()) {
        Some(dir) => picker.set_directory(dir),
        None => picker,
    };
    let picked = match folder {
        true => picker
            .set_title("Choose a folder with songs")
            .blocking_pick_folder()
            .map(|f| vec![f]),
        false => picker
            .set_title("Choose songs")
            .add_filter("Songs", &take_in::ENDINGS)
            .blocking_pick_files(),
    };
    let paths = picked.into_iter().flatten().map(|f| f.into_path());
    paths.map(|p| p.map_err(|e| e.to_string())).collect()
}

/// One small change. The window never sends a whole list, see `store`.
#[derive(Debug, Deserialize)]
#[serde(tag = "do", rename_all = "snake_case")]
pub enum Do {
    Remove {
        songs: Vec<String>,
    },
    PutBack {
        songs: Vec<String>,
    },
    EmptyRemoved,
    Retitle {
        song: String,
        title: String,
        artist: String,
    },
    Skip {
        song: String,
        on: bool,
    },
    /// Whether it is made as loud as the others.
    Even {
        song: String,
        on: bool,
    },
}

#[tauri::command(async)]
pub fn music_do(app: AppHandle, key: Key, what: Do) -> Result<()> {
    let s = store(&game(&app)?, &key)?;
    match what {
        Do::Remove { songs } => s.remove(&songs)?,
        Do::PutBack { songs } => drop(s.put_back_all(&songs)?),
        Do::EmptyRemoved => s.empty_removed()?,
        Do::Retitle {
            song,
            title,
            artist,
        } => s.retitle(&song, &title, &artist)?,
        Do::Skip { song, on } => s.set_skip(&song, on)?,
        Do::Even { song, on } => s.set_even(&song, on)?,
    }
    Ok(())
}

/// A song as a .wav, whatever it is. No window plays .qoa, not every Mac plays .ogg, and on Linux
/// one .mp3 in ten didn't start (tried with WebKitGTK 2.52).
#[tauri::command(async)]
pub fn music_listen(app: AppHandle, key: Key, song: String) -> Result<Response> {
    let file = store(&game(&app)?, &key)?.file_of(&song, false);
    let file = file.ok_or("The file of this song is gone.")?;
    if file.metadata().map_err(|e| e.to_string())?.len() > take_in::MOST_KEPT as u64 {
        return Err("This file is too large. Radio doesn't play it either.".into());
    }
    let bytes = std::fs::read(file).map_err(|e| e.to_string())?;
    take_in::to_wav(bytes).map(Response::new)
}

#[tauri::command(async)]
pub fn music_cover(app: AppHandle, key: Key, song: String) -> Result<Response> {
    let file = store(&game(&app)?, &key)?.file_of(&song, true);
    let bytes = file.and_then(|f| std::fs::read(f).ok());
    bytes
        .map(Response::new)
        .ok_or_else(|| "It has no cover.".into())
}

/// The radio as it looks in the game, for the page with its settings. dev/music/looks.gd makes them.
#[tauri::command]
pub fn music_look(name: String) -> Result<Response> {
    let bytes: &[u8] = match name.as_str() {
        "auto" => include_bytes!("music/looks/auto.webp"),
        "auto-plain" => include_bytes!("music/looks/auto-plain.webp"),
        "off" => include_bytes!("music/looks/off.webp"),
        "off-plain" => include_bytes!("music/looks/off-plain.webp"),
        "hidden" => include_bytes!("music/looks/hidden.webp"),
        "hidden-plain" => include_bytes!("music/looks/hidden-plain.webp"),
        "slip" => include_bytes!("music/looks/slip.webp"),
        "slip-plain" => include_bytes!("music/looks/slip-plain.webp"),
        _ => return Err("There is no such picture.".into()),
    };
    Ok(Response::new(bytes.to_vec()))
}

/// Shows the file of a song in its folder, or without a song the folder with all of them.
#[tauri::command(async)]
pub fn music_show(app: AppHandle, key: Key, song: Option<String>) -> Result<()> {
    let store = store(&game(&app)?, &key)?;
    let Some(song) = song else {
        let dir = store.dir().join("songs");
        std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
        return crate::open_folder(&app, &dir);
    };
    let file = store.file_of(&song, false);
    let file = file.ok_or("The file of this song is gone.")?;
    let shown = app.opener().reveal_item_in_dir(file);
    shown.map_err(|e| e.to_string())
}
