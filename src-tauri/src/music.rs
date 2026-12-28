//! Prototype of the page for Defilade - Radio: what the window asks of `dmm_music`.

use crate::game;
use dmm_core::{game::Game, mods, order::Key, pages, Result};
use dmm_music::{
    share,
    store::{Added, Playlist, Song, Step, Store},
    take_in,
};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::path::{Path, PathBuf};
use std::sync::{atomic::AtomicBool, atomic::Ordering, Arc, Mutex};
use tauri::{ipc::Response, plugin::TauriPlugin, AppHandle, Emitter, Runtime, State};
use tauri_plugin_dialog::DialogExt;

/// How deep and how many files a folder is looked through for songs.
const DEEP: usize = 6;
const MOST_FILES: usize = 5000;

#[derive(Default)]
pub struct Adding {
    stop: Mutex<Arc<AtomicBool>>,
    /// One at a time, so that no two changes read the same library.
    turn: Mutex<()>,
}

pub fn page<R: Runtime>() -> TauriPlugin<R> {
    tauri::plugin::Builder::new("music")
        .js_init_script(include_str!("music/page.js"))
        .build()
}

/// The folder for the mod whose page this is. Only for one that asks for songs on its page.
fn store(game: &Game, key: &Key) -> Result<Store> {
    let page = pages::read(game, key, false)?;
    let asks = |p: &pages::Part| matches!(p, pages::Part::Music {});
    if !page.tabs.iter().flat_map(|t| &t.parts).any(asks) {
        return Err("This mod's page has no songs.".into());
    }
    let mut all = mods::list(game).into_iter();
    let found = all
        .find(|m| Key::of(m) == *key)
        .ok_or("This mod is gone.")?;
    let plain = |c: char| c.is_ascii_alphanumeric() || c == '_' || c == '-';
    if found.id.is_empty() || !found.id.chars().all(plain) {
        return Err("The id of this mod can't be the name of a folder.".into());
    }
    let user_data = game.loader_config.as_deref().and_then(Path::parent);
    let user_data = user_data.filter(|d| d.is_dir());
    let user_data = user_data.ok_or("Start Defilade once, so that its user folder is there.")?;
    Ok(Store::new(
        user_data,
        &found.id,
        &mods::path_of(game, &found),
    ))
}

#[derive(Serialize)]
pub struct All {
    songs: Vec<Song>,
    playlists: Vec<Playlist>,
    removed: Vec<Song>,
    moments: Map<String, Value>,
    state: Option<Map<String, Value>>,
}

#[tauri::command(async)]
pub fn music(app: AppHandle, adding: State<Adding>, key: Key, first: bool) -> Result<All> {
    let store = store(&game(&app)?, &key)?;
    // Not while songs are being added: those would look like files that nobody knows.
    if let (true, Ok(_turn)) = (first, adding.turn.try_lock()) {
        store.mend()?;
        store.adopt(&Arc::default())?;
    }
    Ok(All {
        songs: store.songs()?,
        playlists: store.playlists()?,
        removed: store.removed()?,
        moments: store.moments()?,
        state: store.state(),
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

#[derive(Clone, Serialize)]
struct Progress<'a> {
    done: usize,
    of: usize,
    last: &'a Added,
}

#[tauri::command(async)]
pub fn music_add(
    app: AppHandle,
    adding: State<Adding>,
    key: Key,
    paths: Vec<PathBuf>,
) -> Result<Vec<Added>> {
    let store = store(&game(&app)?, &key)?;
    let _turn = adding.turn.lock().unwrap_or_else(|e| e.into_inner());
    let stop = Arc::new(AtomicBool::new(false));
    *adding.stop.lock().unwrap_or_else(|e| e.into_inner()) = stop.clone();
    let mut files = Vec::new();
    paths.iter().for_each(|p| songs_in(p, 0, &mut files));
    if files.is_empty() {
        return Err("There are no songs in there.".into());
    }
    let done = std::sync::atomic::AtomicUsize::new(0);
    let of = files.len();
    store.add(&files, &stop, &|last| {
        let done = done.fetch_add(1, Ordering::Relaxed) + 1;
        let _ = app.emit("music-added", Progress { done, of, last });
    })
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
        song: String,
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
    NewList {
        name: String,
        songs: Vec<String>,
    },
    Paste {
        text: String,
    },
    Share {
        list: String,
    },
    RemoveList {
        list: String,
    },
    PutBackList {
        kept: String,
    },
    Rename {
        list: String,
        name: String,
    },
    Dial {
        list: String,
        dial: f64,
    },
    Often {
        list: String,
        song: String,
        how: String,
    },
    Put {
        list: String,
        songs: Vec<String>,
        before: Option<String>,
    },
    Take {
        list: String,
        songs: Vec<String>,
    },
    Moment {
        moment: String,
        list: Option<String>,
    },
    Ask {
        what: String,
        song: String,
        list: String,
    },
}

/// Gives back what the window may need: a new list's id, a text to share, or how to undo it.
#[tauri::command(async)]
pub fn music_do(app: AppHandle, key: Key, what: Do) -> Result<Option<String>> {
    let s = store(&game(&app)?, &key)?;
    let step = |list: &str, step: Step| s.step(list, &step);
    match what {
        Do::Remove { songs } => s.remove(&songs)?,
        Do::PutBack { song } => s.put_back(&song)?,
        Do::EmptyRemoved => s.empty_removed()?,
        Do::Retitle {
            song,
            title,
            artist,
        } => s.retitle(&song, &title, &artist)?,
        Do::Skip { song, on } => s.set_skip(&song, on)?,
        Do::NewList { name, songs } => return s.new_list(&name, 0.0, &songs).map(Some),
        Do::Paste { text } => return s.paste(&text).map(Some),
        Do::Share { list } => {
            let list = s.playlists()?.into_iter().find(|p| p.id == list);
            let list = list.ok_or("This playlist is no longer there.")?;
            return Ok(Some(share::text(&list, &s.songs()?)));
        }
        Do::RemoveList { list } => return s.remove_list(&list).map(Some),
        Do::PutBackList { kept } => s.put_back_list(&kept)?,
        Do::Rename { list, name } => step(&list, Step::Name(name))?,
        Do::Dial { list, dial } => step(&list, Step::Dial(dial))?,
        Do::Often { list, song, how } => step(&list, Step::Often(song, how))?,
        Do::Put {
            list,
            songs,
            before,
        } => step(&list, Step::Put(songs, before))?,
        Do::Take { list, songs } => step(&list, Step::Take(songs))?,
        Do::Moment { moment, list } => s.set_moment(&moment, list.as_deref())?,
        Do::Ask { what, song, list } => s.ask(&what, &song, &list)?,
    }
    Ok(None)
}

/// A song as bytes that the window can play. `plain` is for what it can't play itself: .qoa
/// nowhere, and .ogg not on every Mac.
#[tauri::command(async)]
pub fn music_listen(app: AppHandle, key: Key, song: String, plain: bool) -> Result<Response> {
    let file = store(&game(&app)?, &key)?.file_of(&song, false);
    let bytes =
        std::fs::read(file.ok_or("The file of this song is gone.")?).map_err(|e| e.to_string())?;
    Ok(Response::new(match plain || bytes.starts_with(b"qoaf") {
        true => take_in::to_wav(bytes)?,
        false => bytes,
    }))
}

#[tauri::command(async)]
pub fn music_cover(app: AppHandle, key: Key, song: String) -> Result<Response> {
    let file = store(&game(&app)?, &key)?.file_of(&song, true);
    let bytes = file.and_then(|f| std::fs::read(f).ok());
    bytes
        .map(Response::new)
        .ok_or_else(|| "It has no cover.".into())
}
