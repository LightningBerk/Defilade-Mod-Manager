//! The folder with a player's songs and playlists. What lies in it, and who may write which
//! file, is in the hand-over with the mod (docs/music-page-prototype.md).
//!
//! The mod in the running game changes playlists too. So every change here is a small step on
//! what the file holds right now, and never a whole list as somebody saw it a while ago.

use crate::{
    guests::{self, Guest},
    share,
    take_in::{self, one_line, Taken},
    Result,
};
use serde::Serialize;
use serde_json::{json, Map, Value};
use std::cell::Cell;
use std::collections::HashSet;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::{atomic::AtomicBool, atomic::AtomicU32, atomic::Ordering, Arc};
use std::sync::{Mutex, MutexGuard, OnceLock};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

pub const MOST_SONGS: usize = 2000;
const FULL: &str = "The radio is full. It holds up to 2,000 songs.";
pub const MOST_LISTS: usize = 100;
const MOST_JSON: u64 = 4 * 1024 * 1024;
const MOST_NAME: usize = 60;
const LIBRARY: &str = "library.json";
pub(crate) const MOMENTS: &str = "moments.json";
/// The dial, in halves: 30.0 to 87.5.
pub(crate) const DIAL: std::ops::RangeInclusive<i64> = 60..=175;
/// 45.0 belongs to Ambience, and 52.1 with some room around it to the game's own radio.
pub(crate) const TAKEN: [i64; 4] = [90, 103, 104, 105];

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Song {
    pub id: String,
    pub file: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub seconds: f64,
    pub gain: f64,
    pub shape: String,
    pub cover: bool,
    /// Stays in all lists and never plays.
    pub skip: bool,
    /// The line of Auto that it was made for. Only songs of the mod have one.
    pub moment: String,
    /// It came with a mod and can't be changed.
    pub of_the_mod: bool,
    /// The name of that mod, if it isn't Radio itself.
    pub from: String,
    /// Its file is no longer there.
    pub gone: bool,
    /// Its file was changed since, and can't be played.
    pub damaged: bool,
    /// When it was added, in seconds since 1970. 0 if nobody noted it.
    pub added: u64,
    /// Made as loud as the others. If not, `measured` is the gain that would do it.
    pub even: bool,
    pub measured: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Playlist {
    pub id: String,
    pub name: String,
    pub about: String,
    pub songs: Vec<String>,
    pub shuffle: bool,
    pub repeat: String,
    pub place: f64,
    /// Its frequency, never the same as another one's.
    pub dial: f64,
    /// Songs from a shared list that aren't here yet.
    pub wanted: Vec<Wanted>,
    pub of_the_mod: bool,
    /// The name of the other mod that brings it.
    pub from: String,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Wanted {
    pub id: String,
    pub title: String,
    pub artist: String,
    pub seconds: f64,
}

/// One small change to a playlist. A song is in a list once, so its id says where it is, also
/// after somebody else moved it.
#[derive(Debug, Clone)]
pub enum Step {
    Name(String),
    About(String),
    Shuffle(bool),
    Repeat(String),
    Place(f64),
    Dial(f64),
    /// A song that was wanted is there now.
    Found(String, String),
    /// Puts songs in front of another one, or at the end. Those that are in the list move.
    Put(Vec<String>, Option<String>),
    Take(Vec<String>),
}

#[derive(Debug, Serialize)]
pub struct Added {
    pub name: String,
    pub id: Option<String>,
    /// Why it wasn't added, or that it was there before.
    pub why: Option<String>,
}

/// Held while something is read, changed and written, by one thread at a time in this program.
/// Who holds it may ask for it again, so every change here can use the others.
pub(crate) struct Turn(Option<MutexGuard<'static, ()>>);

static TURN: Mutex<()> = Mutex::new(());
thread_local!(static HELD: Cell<u32> = const { Cell::new(0) });

pub(crate) fn turn() -> Turn {
    let first = HELD.get() == 0;
    // A panic in between leaves whole files, so there is nothing to fear from it.
    let guard = first.then(|| TURN.lock().unwrap_or_else(|e| e.into_inner()));
    HELD.set(HELD.get() + 1);
    Turn(guard)
}

impl Drop for Turn {
    fn drop(&mut self) {
        HELD.set(HELD.get() - 1);
        self.0.take();
    }
}

pub struct Store {
    pub(crate) dir: PathBuf,
    /// The songs that come with the mod.
    own: PathBuf,
    /// Mods that bring a station.
    guests: Vec<Guest>,
    /// Read once for each `Store`, which lives as long as one question of the window.
    seen: OnceLock<Vec<(Playlist, Vec<Song>)>>,
}

impl Store {
    /// `user_data` is the game's folder for the player, `mod_dir` where the mod lies. The id
    /// has to be checked as a name before.
    pub fn new(user_data: &Path, id: &str, mod_dir: &Path) -> Self {
        Store {
            dir: user_data.join("mod_music").join(id),
            own: mod_dir.join("ambience"),
            guests: Vec::new(),
            seen: OnceLock::new(),
        }
    }

    pub fn with_guests(self, guests: Vec<Guest>) -> Self {
        Store { guests, ..self }
    }

    fn guests(&self) -> &[(Playlist, Vec<Song>)] {
        self.seen.get_or_init(|| {
            let on = self.guests.iter().filter(|g| g.is_on);
            let mut all: Vec<_> = on.filter_map(guests::read).collect();
            all.sort_by(|(a, _), (b, _)| a.id.cmp(&b.id));
            all
        })
    }

    /// Places that stations of other mods wish for, also while such a mod is off. No station of the
    /// player's gets a new place there, so nothing has to move when the mod is on.
    pub fn kept(&self) -> Vec<f64> {
        let wishes = self.guests.iter().filter_map(guests::read);
        wishes.map(|(s, _)| s.dial).filter(|d| *d > 0.0).collect()
    }

    /// Stations whose mod is switched off: its id, the station's name and its wished place.
    pub fn switched_off(&self) -> Vec<(String, String, f64)> {
        let off = self.guests.iter().filter(|g| !g.is_on);
        let off = off.filter_map(|g| Some((g.id.clone(), guests::read(g)?.0)));
        off.map(|(id, s)| (id, s.name, s.dial)).collect()
    }

    /// The songs of stations that other mods bring. They aren't in `songs`, because no station of
    /// the player's can have them.
    pub fn guest_songs(&self) -> Vec<Song> {
        let all = self.guests().iter().flat_map(|(_, songs)| songs);
        all.cloned().collect()
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    // ---- Songs ----

    fn library(&self) -> Result<Map<String, Value>> {
        let file = self.dir.join(LIBRARY);
        match read_json(&file)? {
            Some(json) => Ok(json),
            None => Ok(start()),
        }
    }

    /// Puts a library that can't be read aside and goes back to its copy. The songs are
    /// all still there, and `adopt` finds those that the copy doesn't know.
    pub fn mend(&self) -> Result<bool> {
        let _turn = turn();
        let file = self.dir.join(LIBRARY);
        if read_json(&file).is_ok() {
            return Ok(false);
        }
        let aside = free(&self.dir, "library.damaged.json");
        rename(&file, self.dir.join(aside)).map_err(said)?;
        let before = read_json(&self.dir.join("library.copy.json"));
        let json = before.ok().flatten().unwrap_or_else(start);
        write_json(&file, json).map(|()| true)
    }

    fn change_library<T>(&self, change: impl FnOnce(&mut Map<String, Value>) -> T) -> Result<T> {
        let _turn = turn();
        let file = self.dir.join(LIBRARY);
        let mut json = self.library()?;
        let before = json.clone();
        let out = change(&mut json);
        if json != before {
            // The copy second, so that at any moment one of the two is whole.
            write_json(&file, json.clone())?;
            write_json(&self.dir.join("library.copy.json"), json)?;
        }
        Ok(out)
    }

    /// The mod's songs, then the player's.
    pub fn songs(&self) -> Result<Vec<Song>> {
        let theirs = read_json(&self.own.join(LIBRARY)).ok().flatten();
        let mut all = songs_in(&theirs.unwrap_or_default(), &self.own, true);
        all.extend(songs_in(&self.library()?, &self.dir.join("songs"), false));
        let moments = read_json(&self.dir.join(MOMENTS)).ok().flatten();
        let moments = moments.unwrap_or_default();
        for song in &mut all {
            song.skip = entries(&moments, "skip").iter().any(|s| *s == *song.id);
        }
        Ok(all)
    }

    /// Where a song's sound or cover lies, only for what is in a library. For listening here.
    pub fn file_of(&self, id: &str, cover: bool) -> Option<PathBuf> {
        if id.contains('/') {
            let is_it =
                |g: &&Guest| guests::read(g).is_some_and(|(p, _)| p.songs.iter().any(|s| s == id));
            let guest = self.guests.iter().filter(|g| g.is_on).find(is_it);
            let guest = guest.filter(|_| !cover)?;
            return guests::file_of(guest, id);
        }
        let song = self.songs().ok()?.into_iter().find(|s| s.id == id)?;
        let dir = match song.of_the_mod {
            true => &self.own,
            false => &self.dir,
        };
        let path = match (cover, song.of_the_mod) {
            (true, _) => dir.join("covers").join(format!("{id}.png")),
            (false, true) => dir.join(song.file),
            (false, false) => dir.join("songs").join(song.file),
        };
        is_file(&path).then_some(path)
    }

    /// Adds files, several at a time. `tell` hears of each one as it is done, with its place in `files`.
    pub fn add(
        &self,
        files: &[PathBuf],
        stop: &Arc<AtomicBool>,
        tell: &(dyn Fn(usize, &Added) + Sync),
    ) -> Result<Vec<Added>> {
        self.library()?; // Not one song is copied if it couldn't be noted.
        fs::create_dir_all(self.dir.join("songs")).map_err(said)?;
        let next = AtomicU32::new(0);
        let full = AtomicBool::new(false);
        let cores = std::thread::available_parallelism().map_or(1, usize::from);
        let (send, receive) = std::sync::mpsc::sync_channel::<(usize, Result<Taken>)>(1);
        let mut out = Vec::new();
        std::thread::scope(|s| {
            // Half of the cores, because the player may be in a battle.
            for _ in 0..(cores / 2).clamp(1, 4) {
                let (send, next, full) = (send.clone(), &next, &full);
                s.spawn(move || loop {
                    let i = next.fetch_add(1, Ordering::Relaxed) as usize;
                    let Some(file) = files.get(i).filter(|_| !stop.load(Ordering::Relaxed)) else {
                        break;
                    };
                    // Reading a thousand more would only take minutes.
                    let taken = match full.load(Ordering::Relaxed) {
                        true => Err(FULL.into()),
                        false => take_in::from_file(file, stop),
                    };
                    if send.send((i, taken)).is_err() {
                        break;
                    }
                });
            }
            drop(send);
            for (i, taken) in receive {
                let name = files[i].file_name().unwrap_or_default().to_string_lossy();
                let stem = files[i].file_stem().unwrap_or_default().to_string_lossy();
                let name = one_line(&name, 120);
                let done = taken.and_then(|t| self.keep(t, &stem));
                full.fetch_or(done.as_ref().is_err_and(|e| e == FULL), Ordering::Relaxed);
                let added = match done {
                    Ok((id, new)) => Added {
                        name,
                        id: Some(id),
                        why: (!new).then(|| "You have this song already.".into()),
                    },
                    Err(why) => Added {
                        name,
                        id: None,
                        why: Some(why),
                    },
                };
                tell(i, &added);
                out.push((i, added));
            }
        });
        self.fill_wanted()?;
        out.sort_by_key(|(i, _)| *i);
        Ok(out.into_iter().map(|(_, a)| a).collect())
    }

    /// The id, and whether it is new.
    fn keep(&self, taken: Taken, stem: &str) -> Result<(String, bool)> {
        let _turn = turn();
        let known = self.library()?;
        if entries(&known, "removed")
            .iter()
            .any(|s| s["id"] == *taken.id)
        {
            self.put_back(&taken.id)?;
            return Ok((taken.id, true));
        }
        if let Some(song) = songs_in(&known, &self.dir.join("songs"), false)
            .iter()
            .find(|s| s.id == taken.id)
        {
            if !song.gone && !song.damaged {
                return Ok((taken.id, false));
            }
            // Its file was lost or damaged, and here it is again.
            write(&self.dir.join("songs").join(&song.file), &taken.data)?;
            self.change_song(&taken.id, |s| {
                s["size"] = taken.data.len().into();
                s["damaged"] = false.into();
            })?;
            return Ok((taken.id, true));
        }
        if entries(&known, "songs").len() >= MOST_SONGS {
            return Err(FULL.into());
        }
        let songs = self.dir.join("songs");
        let file = free(&songs, &format!("{}.{}", fit_name(stem), taken.kind));
        write(&songs.join(&file), &taken.data)?;
        self.note(taken, file)
    }

    fn note(&self, taken: Taken, file: String) -> Result<(String, bool)> {
        let _turn = turn();
        let cover = taken.cover.is_some_and(|c| {
            let covers = self.dir.join("covers");
            fs::create_dir_all(&covers).is_ok()
                && write(&covers.join(format!("{}.png", taken.id)), &c).is_ok()
        });
        let song = json!({
            "id": taken.id, "file": file, "kind": taken.kind, "title": taken.title,
            "artist": taken.artist, "album": taken.album, "seconds": taken.seconds,
            "gain": taken.gain, "shape": taken.shape, "cover": cover, "added": now(),
            // Of the file here, and of the one it was made from.
            "size": size_of(&self.dir.join("songs").join(&file)), "given": taken.given,
        });
        self.change_library(|l| list_mut(l, "songs").push(song))?;
        Ok((taken.id, true))
    }

    /// Takes in what the player put into the folder by hand.
    pub fn adopt(&self, stop: &Arc<AtomicBool>) -> Result<Vec<Added>> {
        let songs = self.dir.join("songs");
        let known = self.library()?;
        let all = entries(&known, "songs")
            .iter()
            .chain(entries(&known, "removed"));
        let noted: HashSet<String> = all
            .filter_map(|s| Some(s["file"].as_str()?.to_lowercase()))
            .collect();
        self.look_again(stop)?;
        let mut out = Vec::new();
        for entry in fs::read_dir(&songs)
            .into_iter()
            .flatten()
            .flatten()
            .take(MOST_SONGS * 2)
        {
            let name = entry.file_name().to_string_lossy().into_owned();
            let unfinished = name.ends_with(".part");
            if noted.contains(&name.to_lowercase())
                || unfinished
                || !is_file(&entry.path())
                || !fits(&name)
            {
                continue;
            }
            let path = entry.path();
            let done = take_in::from_file(&path, stop).and_then(|taken| {
                let ours = name.to_lowercase().ends_with(&format!(".{}", taken.kind));
                let new = songs_in(&known, &songs, false)
                    .iter()
                    .all(|s| s.id != taken.id);
                if ours && new {
                    return self.note(taken, name.clone());
                }
                let stem = path
                    .file_stem()
                    .unwrap_or_default()
                    .to_string_lossy()
                    .into_owned();
                let kept = self.keep(taken, &stem)?;
                self.put_away(&path, "")?; // The one it was made from.
                Ok(kept)
            });
            let (id, why) = match done {
                Ok((id, _)) => (Some(id), None),
                Err(why) => (None, Some(why)),
            };
            out.push(Added {
                name: one_line(&name, 120),
                id,
                why,
            });
        }
        Ok(out)
    }

    /// Moves a file to the removed ones.
    pub(crate) fn put_away(&self, path: &Path, under: &str) -> Result<String> {
        let removed = self.dir.join("removed").join(under);
        fs::create_dir_all(&removed).map_err(said)?;
        let name = free(
            &removed,
            &path.file_name().unwrap_or_default().to_string_lossy(),
        );
        rename(path, removed.join(&name)).map_err(said)?;
        Ok(name)
    }

    /// Looks through the songs whose files have another size than they should.
    fn look_again(&self, stop: &Arc<AtomicBool>) -> Result<()> {
        let songs = self.dir.join("songs");
        let known = self.library()?;
        for song in entries(&known, "songs") {
            let (Some(id), Some(file)) = (song["id"].as_str(), song["file"].as_str()) else {
                continue;
            };
            if !is_id(id) || !fits(file) || !is_file(&songs.join(file)) {
                continue;
            }
            let path = songs.join(file);
            let size = size_of(&path);
            if song["size"].as_f64() == Some(size as f64) {
                continue;
            }
            if song["size"].is_null() {
                // From before anybody noted sizes.
                self.change_song(id, |s| s["size"] = size.into())?;
                continue;
            }
            let taken = take_in::from_file(&path, stop);
            // Neither says anything about the song.
            if stop.load(Ordering::Relaxed) || fs::File::open(&path).is_err() {
                continue;
            }
            let _turn = turn();
            let Ok(taken) = taken else {
                self.change_song(id, |s| {
                    s["size"] = size.into();
                    s["damaged"] = true.into();
                })?;
                continue;
            };
            let mut name = file.to_string();
            if song["kind"] == taken.kind {
                write(&path, &taken.data)?;
            } else {
                let stem = file.rsplit_once('.').map_or(file, |(stem, _)| stem);
                name = free(&songs, &format!("{stem}.{}", taken.kind));
                write(&songs.join(&name), &taken.data)?;
                self.put_away(&path, "")?;
            }
            // The player's titles stay, and so does the id that the playlists know.
            self.change_song(id, |s| {
                let gain = if s["even"] == false {
                    "measured"
                } else {
                    "gain"
                };
                s[gain] = taken.gain.into();
                s["file"] = name.into();
                s["kind"] = taken.kind.into();
                s["seconds"] = taken.seconds.into();
                s["shape"] = taken.shape.into();
                s["size"] = taken.data.len().into();
                s["damaged"] = false.into();
            })?;
        }
        Ok(())
    }

    fn lost(&self) -> Result<Vec<Song>> {
        let all = songs_in(&self.library()?, &self.dir.join("songs"), false);
        Ok(all.into_iter().filter(|s| s.gone || s.damaged).collect())
    }

    /// Another file for a song whose own is lost or damaged. If it is a different one, it takes
    /// the old one's place everywhere, under the names that the player knows. Gives back its id.
    pub fn replace(&self, id: &str, path: &Path, stop: &Arc<AtomicBool>) -> Result<String> {
        let taken = take_in::from_file(path, stop)?;
        let _turn = turn();
        let mut lost = self.lost()?.into_iter();
        let old = lost.find(|s| s.id == id);
        let old = old.ok_or("This song isn't missing any more.")?;
        let stem = path.file_stem().unwrap_or_default().to_string_lossy();
        let (new, is_new) = self.keep(taken, &stem)?;
        if new == id {
            return Ok(new);
        }
        if is_new {
            self.change_song(&new, |s| {
                s["title"] = old.title.into();
                s["artist"] = old.artist.into();
                s["added"] = old.added.into();
            })?;
        }
        for list in self.playlists()?.iter().filter(|p| !p.of_the_mod) {
            if list.songs.iter().any(|s| s == id) {
                self.step(&list.id, &Step::Found(id.into(), new.clone()))?;
            }
        }
        let moments = read_json(&self.dir.join(MOMENTS))?.unwrap_or_default();
        if entries(&moments, "skip").iter().any(|s| s == id) {
            self.set_skip(id, false)?;
            self.set_skip(&new, true)?;
        }
        self.change_library(|l| list_mut(l, "songs").retain(|s| s["id"] != *id))?;
        let file = self.dir.join("songs").join(&old.file);
        if is_file(&file) {
            self.put_away(&file, "")?;
        }
        let _ = fs::remove_file(self.dir.join("covers").join(format!("{id}.png")));
        Ok(new)
    }

    /// Looks among these files for the songs that are lost or damaged, and adds nothing else.
    /// Gives back how many it found.
    pub fn find_lost(&self, files: &[PathBuf], stop: &Arc<AtomicBool>) -> Result<usize> {
        let mut lost: HashSet<String> = self.lost()?.into_iter().map(|s| s.id).collect();
        let all = lost.len();
        let library = self.library()?;
        let sizes = entries(&library, "songs").iter();
        let sizes: Option<HashSet<u64>> = sizes
            .filter(|s| s["id"].as_str().is_some_and(|id| lost.contains(id)))
            .map(|s| s["given"].as_u64())
            .collect();
        for file in files {
            if lost.is_empty() || stop.load(Ordering::Relaxed) {
                break;
            }
            // A whole music collection would take minutes to read, sizes take a moment. Not every
            // song has one noted.
            let size = fs::metadata(file).map_or(0, |m| m.len());
            let fitting = sizes.as_ref().is_none_or(|all| all.contains(&size));
            if !fitting || size == 0 || size > take_in::MOST_BYTES {
                continue;
            }
            let id = fs::read(file).map(|bytes| take_in::id_of(&bytes));
            if !id.is_ok_and(|id| lost.contains(&id)) {
                continue;
            }
            if let Ok(taken) = take_in::from_file(file, stop) {
                lost.remove(&self.keep(taken, "Song")?.0);
            }
        }
        Ok(all - lost.len())
    }

    /// Whether a song is made as loud as the others. The mod only ever sees the gain.
    pub fn set_even(&self, id: &str, even: bool) -> Result<()> {
        self.change_song(id, |s| {
            if even == (s["even"] != false) {
                return;
            }
            if even {
                s["gain"] = s["measured"].take();
                let song = s.as_object_mut();
                song.map(|s| (s.shift_remove("even"), s.shift_remove("measured")));
            } else {
                s["measured"] = s["gain"].take();
                s["gain"] = 0.into();
                s["even"] = false.into();
            }
        })
    }

    /// They can be put back until the player empties what was removed. Playlists keep their
    /// place in them.
    pub fn remove(&self, ids: &[String]) -> Result<()> {
        let _turn = turn();
        let removed = self.dir.join("removed");
        let songs = self.dir.join("songs");
        let mut moves: Vec<(PathBuf, String)> = Vec::new();
        self.change_library(|l| {
            let (mut gone, stay): (Vec<Value>, Vec<Value>) = std::mem::take(list_mut(l, "songs"))
                .into_iter()
                .partition(|s| ids.iter().any(|i| s["id"] == **i));
            for song in &mut gone {
                let file = song["file"].as_str().unwrap_or_default();
                if !fits(file) || !is_file(&songs.join(file)) {
                    continue;
                }
                let from = songs.join(file);
                let is_free = |n: &str| moves.iter().all(|(_, m)| !m.eq_ignore_ascii_case(n));
                let name = free_but(&removed, file, is_free);
                song["kept_as"] = name.clone().into();
                moves.push((from, name));
            }
            *list_mut(l, "songs") = stay;
            list_mut(l, "removed").extend(gone);
        })?;
        // Only now, so that a power cut in between leaves nothing in the library without a file.
        // One that doesn't move is still found where it was.
        fs::create_dir_all(&removed).map_err(said)?;
        for (from, name) in moves {
            let _ = rename(from, removed.join(name));
        }
        Ok(())
    }

    pub fn removed(&self) -> Result<Vec<Song>> {
        let mut json = Map::new();
        json.insert(
            "songs".into(),
            entries(&self.library()?, "removed").to_vec().into(),
        );
        let mut all = songs_in(&json, &self.dir.join("songs"), false);
        for song in &mut all {
            // By its id, because an entry that makes no sense was left out.
            let raw = entries(&json, "songs").iter().find(|r| r["id"] == *song.id);
            let kept = raw.and_then(|r| r["kept_as"].as_str()).filter(|k| fits(k));
            song.gone =
                song.gone && !kept.is_some_and(|k| is_file(&self.dir.join("removed").join(k)));
        }
        Ok(all)
    }

    pub fn put_back(&self, id: &str) -> Result<()> {
        self.put_back_all(&[id.into()]).map(|_| ())
    }

    /// Gives back how many it were. An error only if there was none.
    pub fn put_back_all(&self, ids: &[String]) -> Result<usize> {
        let _turn = turn();
        let library = self.library()?;
        let songs = self.dir.join("songs");
        fs::create_dir_all(&songs).map_err(said)?;
        let mut why = "This song isn't among the removed ones any more.";
        let mut back = Vec::new();
        let room = MOST_SONGS.saturating_sub(entries(&library, "songs").len());
        for song in entries(&library, "removed") {
            if !ids.iter().any(|id| song["id"] == **id) {
                continue;
            }
            if back.len() >= room {
                why = FULL; // One more would be in the file, and nobody would see it.
                break;
            }
            let mut song = song.clone();
            let own = song["file"].as_str().filter(|f| fits(f));
            if let Some(kept) = song["kept_as"].as_str().filter(|k| fits(k)) {
                let from = self.dir.join("removed").join(kept);
                let file = own.unwrap_or(kept);
                if is_file(&from) {
                    let file = free(&songs, file);
                    if rename(from, songs.join(&file)).is_err() {
                        why = "The file of this song can't be moved.";
                        continue;
                    }
                    song["file"] = file.into();
                } else if !is_file(&songs.join(file)) {
                    why = "The file of this song is gone.";
                    continue;
                }
            }
            song.as_object_mut().map(|s| s.shift_remove("kept_as"));
            back.push(song);
        }
        if back.is_empty() {
            return Err(why.into());
        }
        self.change_library(|l| {
            list_mut(l, "removed").retain(|s| back.iter().all(|b| b["id"] != s["id"]));
            list_mut(l, "songs").extend(back.iter().cloned());
        })?;
        Ok(back.len())
    }

    /// Deletes what was removed, for good. The only place that deletes a song.
    pub fn empty_removed(&self) -> Result<()> {
        let _turn = turn();
        let gone = self.change_library(|l| std::mem::take(list_mut(l, "removed")))?;
        let removed = self.dir.join("removed");
        // The game had these open, so they couldn't move. Left in `songs`, they would come back as
        // new ones. Looked up before the folder goes, because a song that did move may since have
        // been put there again by hand, and that file is the player's.
        let stuck = |s: &&Value| {
            let kept = s["kept_as"].as_str().filter(|k| fits(k));
            kept.is_some_and(|k| !is_file(&removed.join(k)))
        };
        let stuck: Vec<&Value> = gone.iter().filter(stuck).collect();
        // `remove_dir_all` doesn't follow links.
        if removed.symlink_metadata().is_ok_and(|m| m.is_dir()) {
            fs::remove_dir_all(&removed).map_err(said)?;
        }
        let ids: Vec<String> = gone
            .iter()
            .filter_map(|s| Some(s["id"].as_str()?.into()))
            .collect();
        let library = self.library()?;
        let used = |f: &str| entries(&library, "songs").iter().any(|s| s["file"] == *f);
        for song in stuck {
            let file = song["file"].as_str().filter(|f| fits(f) && !used(f));
            let Some(path) = file.map(|f| self.dir.join("songs").join(f)) else {
                continue;
            };
            if is_file(&path) && song["size"].as_u64() == Some(size_of(&path)) {
                let _ = fs::remove_file(path);
            }
        }
        for id in ids.iter().filter(|id| fits(id)) {
            let _ = fs::remove_file(self.dir.join("covers").join(format!("{id}.png")));
        }
        for list in self
            .playlists()?
            .iter()
            .filter(|p| p.songs.iter().any(|s| ids.contains(s)))
        {
            self.step(&list.id, &Step::Take(ids.clone()))?;
        }
        Ok(())
    }

    /// What the player calls it. The file stays as it is.
    pub fn retitle(&self, id: &str, title: &str, artist: &str) -> Result<()> {
        let title = one_line(title, 120);
        if title.is_empty() {
            return Err("A song needs a title.".into());
        }
        self.change_song(id, |s| {
            s["title"] = title.into();
            s["artist"] = one_line(artist, 120).into();
        })
    }

    /// Also for the songs of the mod. Kept beside the moments, where the mod may write too.
    pub fn set_skip(&self, id: &str, skip: bool) -> Result<()> {
        self.change_moments(|json| {
            let all = list_mut(json, "skip");
            all.retain(|s| s != id);
            if skip {
                all.push(id.into());
            }
        })
    }

    fn change_song(&self, id: &str, change: impl FnOnce(&mut Value)) -> Result<()> {
        let found = self.change_library(|l| {
            let song = list_mut(l, "songs").iter_mut().find(|s| s["id"] == *id);
            song.map(change).is_some()
        })?;
        found
            .then_some(())
            .ok_or_else(|| "This song is no longer there.".into())
    }

    // ---- Playlists ----

    pub(crate) fn list_file(&self, id: &str) -> Result<PathBuf> {
        let good = (1..=32).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_hexdigit());
        good.then(|| self.dir.join("playlists").join(format!("{id}.json")))
            .ok_or_else(|| "This station came with the mod. Make a copy to change it.".into())
    }

    /// Radio's own, those of other mods, then the player's. One that can't be read is left out here
    /// and left alone.
    /// Songs that were removed keep their place in the file for when they come back, but don't show.
    pub fn playlists(&self) -> Result<Vec<Playlist>> {
        let theirs = read_json(&self.own.join(LIBRARY))
            .ok()
            .flatten()
            .unwrap_or_default();
        let own_songs = self.library().ok();
        let known: Option<HashSet<&str>> = own_songs.as_ref().map(|own| {
            let all = entries(own, "songs")
                .iter()
                .chain(entries(&theirs, "songs"));
            all.filter_map(|s| s["id"].as_str()).collect()
        });
        let theirs = theirs.get("playlist").and_then(Value::as_object);
        let mut out: Vec<_> = theirs.and_then(|p| playlist(p, None)).into_iter().collect();
        let mut own = Vec::new();
        for entry in fs::read_dir(self.dir.join("playlists"))
            .into_iter()
            .flatten()
            .flatten()
            .take(MOST_LISTS * 4)
        {
            let name = entry.file_name().to_string_lossy().into_owned();
            let Some(id) = name
                .strip_suffix(".json")
                .filter(|id| self.list_file(id).is_ok())
            else {
                continue;
            };
            let json = read_json(&entry.path()).ok().flatten();
            own.extend(json.and_then(|j| playlist(&j, Some(id))));
        }
        own.sort_by(|a, b| a.place.total_cmp(&b.place).then_with(|| a.id.cmp(&b.id)));
        own.truncate(MOST_LISTS);
        // The mod does the same, so both show the same without asking or writing anything.
        let mut taken: HashSet<i64> = TAKEN.into();
        for list in &mut own {
            list.dial = free_dial(list.dial, &mut taken);
            if let Some(known) = &known {
                let wanted = &list.wanted;
                let shows = |id: &str| known.contains(id) || wanted.iter().any(|w| w.id == id);
                list.songs.retain(|id| shows(id));
            }
        }
        // Those of other mods come after the player's, which never move because of one. First each that
        // finds its place free, then the others above theirs.
        let guests = self.guests().iter().map(|(station, _)| station.clone());
        let finds_it = |g: &Playlist| g.dial > 0.0 && taken.insert(halves(g.dial));
        let (mut guests, mut late): (Vec<_>, Vec<_>) = guests.partition(finds_it);
        for guest in &mut late {
            guest.dial = free_dial(guest.dial, &mut taken);
        }
        out.append(&mut guests);
        out.append(&mut late);
        out.append(&mut own);
        Ok(out)
    }

    /// `dial` is the frequency it would like, 0 for any.
    pub fn new_list(&self, name: &str, dial: f64, songs: &[String]) -> Result<String> {
        self.new_list_with(name, dial, songs, Map::new())
    }

    /// `wanted` has what is known about songs that aren't here.
    pub(crate) fn new_list_with(
        &self,
        name: &str,
        dial: f64,
        songs: &[String],
        wanted: Map<String, Value>,
    ) -> Result<String> {
        let _turn = turn();
        let all = self.playlists()?;
        if all.iter().filter(|p| !p.of_the_mod).count() >= MOST_LISTS {
            return Err(format!("There can be up to {MOST_LISTS} stations."));
        }
        let place = all.iter().map(|p| p.place).fold(0.0, f64::max) + 1.0;
        let mut taken: HashSet<i64> = TAKEN.into();
        taken.extend(all.iter().map(|p| halves(p.dial)));
        taken.extend(self.kept().into_iter().map(halves));
        let wish = if DIAL.contains(&halves(dial)) {
            dial
        } else {
            roomiest(&taken)
        };
        let dial = free_dial(wish, &mut taken);
        // Time and a counter are enough: only this PC makes ids for this folder.
        static COUNT: AtomicU32 = AtomicU32::new(0);
        let seed = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let id = loop {
            let n = COUNT.fetch_add(1, Ordering::Relaxed);
            let id = take_in::id_of(format!("{seed} {n} {}", std::process::id()).as_bytes())[..8]
                .to_string();
            if !self.list_file(&id)?.exists() {
                break id;
            }
        };
        let mut json = json!({
            "format": 1, "number": 0, "id": id, "place": place, "dial": dial, "name": "", "about": "",
            "songs": [], "shuffle": false, "repeat": "all",
        });
        let list = json.as_object_mut().expect("written above");
        apply(list, &Step::Name(name.into()))?;
        apply(list, &Step::Put(songs.to_vec(), None))?;
        if !wanted.is_empty() {
            list.insert("wanted".into(), wanted.into());
        }
        write_json(&self.list_file(&id)?, std::mem::take(list))?;
        Ok(id)
    }

    /// Puts new songs where a shared list was waiting for them.
    fn fill_wanted(&self) -> Result<()> {
        let own = self.songs()?;
        for list in self.playlists()? {
            for w in &list.wanted {
                let line = share::Line {
                    title: w.title.clone(),
                    artist: w.artist.clone(),
                    seconds: w.seconds,
                };
                if let Some(song) = share::find(&line, &own) {
                    self.step(&list.id, &Step::Found(w.id.clone(), song.id.clone()))?;
                }
            }
        }
        Ok(())
    }

    /// Does one step on what the file holds at this moment.
    pub fn step(&self, id: &str, step: &Step) -> Result<()> {
        let _turn = turn();
        let file = self.list_file(id)?;
        let mut json = read_json(&file)?.ok_or("This station is no longer there.")?;
        let before = json.clone();
        apply(&mut json, step)?;
        if json == before {
            return Ok(());
        }
        write_json(&file, json)
    }

    /// Gives back what `put_back_list` needs.
    pub fn remove_list(&self, id: &str) -> Result<String> {
        let _turn = turn();
        let file = self.list_file(id)?;
        if !is_file(&file) {
            return Err("This station is no longer there.".into());
        }
        // So that the last one comes first among the removed ones. One that can't be read just moves.
        if let Ok(Some(mut json)) = read_json(&file) {
            json.insert("removed_at".into(), now().into());
            write_json(&file, json)?;
        }
        self.put_away(&file, "playlists")
    }

    pub fn put_back_list(&self, kept: &str) -> Result<()> {
        let _turn = turn();
        let id = kept
            .split('.')
            .next()
            .unwrap_or_default()
            .split(' ')
            .next()
            .unwrap_or_default();
        let to = self.list_file(id)?;
        if !fits(kept) || to.exists() {
            return Err("This station is there already.".into());
        }
        let from = self.dir.join("removed").join("playlists").join(kept);
        rename(from, to).map_err(|_| "The file of this station is gone.".into())
    }

    pub(crate) fn change_moments(
        &self,
        change: impl FnOnce(&mut Map<String, Value>),
    ) -> Result<()> {
        let _turn = turn();
        let file = self.dir.join(MOMENTS);
        let mut json = read_json(&file)?.unwrap_or_else(|| {
            let new = json!({ "format": 1, "number": 0, "moments": {}, "skip": [] });
            new.as_object().cloned().unwrap_or_default()
        });
        let before = json.clone();
        change(&mut json);
        match json == before {
            true => Ok(()),
            false => write_json(&file, json),
        }
    }
}

fn apply(list: &mut Map<String, Value>, step: &Step) -> Result<()> {
    let ids = |v: &[Value]| -> Vec<String> {
        v.iter()
            .filter_map(|s| s.as_str().map(String::from))
            .collect()
    };
    match step {
        Step::Name(name) => {
            let name = one_line(name, MOST_NAME);
            if name.is_empty() {
                return Err("A station needs a name.".into());
            }
            list.insert("name".into(), name.into());
        }
        Step::About(about) => drop(list.insert("about".into(), one_line(about, 200).into())),
        Step::Shuffle(on) => drop(list.insert("shuffle".into(), (*on).into())),
        Step::Repeat(how) if ["all", "one", "off"].contains(&how.as_str()) => {
            list.insert("repeat".into(), how.as_str().into());
        }
        Step::Repeat(_) => return Err("There is no such way to repeat.".into()),
        Step::Place(place) => drop(list.insert("place".into(), (*place).into())),
        Step::Dial(dial) => drop(list.insert("dial".into(), (*dial).into())),
        Step::Found(old, new) => {
            map_mut(list, "wanted").shift_remove(old);
            let songs = list_mut(list, "songs");
            let there = songs.iter().any(|s| s == new);
            match songs.iter().position(|s| s == old) {
                Some(at) if there => drop(songs.remove(at)),
                Some(at) => songs[at] = new.as_str().into(),
                None => {}
            }
        }
        Step::Put(new, before) => {
            let mut songs = ids(entries(list, "songs"));
            let mut seen = HashSet::new();
            let new: Vec<_> = new
                .iter()
                .filter(|s| seen.insert(s.as_str()))
                .cloned()
                .collect();
            // In front of itself, or of one that moves along: the next that stays counts.
            let from = before
                .as_ref()
                .and_then(|b| songs.iter().position(|s| s == b));
            let next = from.and_then(|at| songs[at..].iter().find(|s| !new.contains(s)).cloned());
            songs.retain(|s| !new.contains(s));
            let at = next
                .and_then(|n| songs.iter().position(|s| *s == n))
                .unwrap_or(songs.len());
            songs.splice(at..at, new);
            if songs.len() > MOST_SONGS {
                return Err(format!("A station can have up to {MOST_SONGS} songs."));
            }
            list.insert("songs".into(), songs.into());
        }
        Step::Take(gone) => list_mut(list, "songs").retain(|s| gone.iter().all(|g| s != g)),
    }
    Ok(())
}

fn start() -> Map<String, Value> {
    let new = json!({ "format": 1, "number": 0, "songs": [], "removed": [] });
    new.as_object().cloned().unwrap_or_default()
}

fn songs_in(json: &Map<String, Value>, dir: &Path, of_the_mod: bool) -> Vec<Song> {
    let song = |s: &Value| {
        let text = |name: &str, most| one_line(s[name].as_str().unwrap_or_default(), most);
        let number = |name: &str| s[name].as_f64().filter(|n| n.is_finite()).unwrap_or(0.0);
        let id = text("id", 64);
        let file = s["file"].as_str().unwrap_or_default().to_string();
        if !is_id(&id) || !fits(&file) {
            return None;
        }
        Some(Song {
            gone: !is_file(&dir.join(&file)),
            title: Some(text("title", 120))
                .filter(|t| !t.is_empty())
                .unwrap_or(file.clone()),
            artist: text("artist", 120),
            album: text("album", 120),
            seconds: number("seconds").max(0.0),
            gain: number("gain").clamp(-24.0, 12.0),
            shape: text("shape", 200),
            cover: s["cover"] == true,
            skip: false,
            moment: if of_the_mod {
                text("moment", 8)
            } else {
                String::new()
            },
            damaged: s["damaged"] == true,
            added: number("added").max(0.0) as u64,
            even: s["even"] != false,
            from: String::new(),
            measured: match s["even"] == false {
                true => number("measured").clamp(-24.0, 12.0),
                false => number("gain").clamp(-24.0, 12.0),
            },
            id,
            file,
            of_the_mod,
        })
    };
    entries(json, "songs")
        .iter()
        .take(MOST_SONGS)
        .filter_map(song)
        .collect()
}

/// `id` is null for the mod's own.
fn playlist(json: &Map<String, Value>, id: Option<&str>) -> Option<Playlist> {
    let text = |name: &str, most| {
        one_line(
            json.get(name).and_then(Value::as_str).unwrap_or_default(),
            most,
        )
    };
    let own = text("id", 32);
    let name = text("name", MOST_NAME);
    let is_on = |name: &str| json.get(name) == Some(&Value::Bool(true));
    let map = |name: &str| {
        json.get(name)
            .and_then(Value::as_object)
            .into_iter()
            .flatten()
            .take(MOST_SONGS)
    };
    let mut seen = HashSet::new();
    let songs = entries(json, "songs").iter().filter_map(Value::as_str);
    let songs = songs
        .filter(|s| is_id(s) && seen.insert(s.to_string()))
        .take(MOST_SONGS);
    Some(Playlist {
        id: id.map_or(own, String::from),
        name: if name.is_empty() {
            "Without a name".into()
        } else {
            name
        },
        about: text("about", 200),
        songs: songs.map(String::from).collect(),
        shuffle: is_on("shuffle"),
        repeat: Some(text("repeat", 8))
            .filter(|r| r == "one" || r == "off")
            .unwrap_or("all".into()),
        place: json
            .get("place")
            .and_then(Value::as_f64)
            .filter(|p| p.is_finite())
            .unwrap_or(0.0),
        dial: json.get("dial").and_then(Value::as_f64).unwrap_or(0.0),
        wanted: map("wanted")
            .filter(|(k, _)| is_id(k))
            .map(|(k, v)| Wanted {
                id: k.clone(),
                title: one_line(v["title"].as_str().unwrap_or_default(), 120),
                artist: one_line(v["artist"].as_str().unwrap_or_default(), 120),
                seconds: v["seconds"].as_f64().unwrap_or(0.0),
            })
            .collect(),
        of_the_mod: id.is_none(),
        from: String::new(),
    })
    .filter(|p| is_id(&p.id))
}

pub(crate) fn halves(dial: f64) -> i64 {
    (dial * 2.0).round() as i64
}

/// The frequency itself, or the next free one above it. There are more than playlists.
pub(crate) fn free_dial(wanted: f64, taken: &mut HashSet<i64>) -> f64 {
    let first = Some(halves(wanted))
        .filter(|d| DIAL.contains(d))
        .unwrap_or(*DIAL.start());
    let up = (first..=*DIAL.end()).chain(DIAL);
    let dial = up.into_iter().find(|d| !taken.contains(d)).unwrap_or(first);
    taken.insert(dial);
    dial as f64 / 2.0
}

/// The middle of the widest gap in the part of the dial that a new page shows, so that a new
/// station is found with a short turn and its name has room.
fn roomiest(taken: &HashSet<i64>) -> f64 {
    let (from, to) = (86, 128);
    let mut marks: Vec<i64> = (from..=to)
        .filter(|d| [from, to].contains(d) || taken.contains(d))
        .collect();
    marks.dedup();
    let widest = marks.windows(2).rev().max_by_key(|w| w[1] - w[0]);
    widest.map_or(0.0, |w| ((w[0] + w[1]) / 2) as f64 / 2.0)
}

pub(crate) fn is_id(id: &str) -> bool {
    (1..=64).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}

/// A plain name that stays in the folder it is looked for in. Asked before anything touches the
/// disk, because on Windows only looking for `\\server\file` signs in there.
pub(crate) fn fits(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 255
        && !name.starts_with('.')
        && !name.ends_with(['.', ' '])
        && !name.contains(['/', '\\', ':', '*', '?', '"', '<', '>', '|'])
        && !name.chars().any(char::is_control)
        && !is_reserved(name)
}

fn is_reserved(name: &str) -> bool {
    let stem = name
        .split('.')
        .next()
        .unwrap_or_default()
        .trim_end()
        .to_ascii_uppercase();
    let numbered = |s: &str| matches!(s.strip_prefix("COM").or(s.strip_prefix("LPT")), Some(n) if n.chars().count() == 1);
    ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"].contains(&stem.as_str()) || numbered(&stem)
}

/// The nearest name that every system takes.
fn fit_name(stem: &str) -> String {
    let bad = |c: char| c.is_control() || "/\\:*?\"<>|".contains(c);
    let name: String = stem.chars().map(|c| if bad(c) { '_' } else { c }).collect();
    let name = one_line(&name, 60);
    let name = name.trim_matches(['.', ' ']).to_string();
    match name.is_empty() || is_reserved(&name) {
        true => format!("Song {name}").trim_end().into(),
        false => name,
    }
}

/// "Song (2).mp3" if there is a "Song.mp3".
fn free(dir: &Path, name: &str) -> String {
    free_but(dir, name, |_| true)
}

/// The same, and `also` has to agree.
fn free_but(dir: &Path, name: &str, also: impl Fn(&str) -> bool) -> String {
    let (stem, ending) = name.rsplit_once('.').unwrap_or((name, ""));
    let names = (2..).map(|n| format!("{stem} ({n}).{ending}"));
    let mut names = std::iter::once(name.to_string()).chain(names);
    names
        .find(|n| also(n) && dir.join(n).symlink_metadata().is_err())
        .unwrap_or_default()
}

fn size_of(path: &Path) -> u64 {
    path.symlink_metadata().map_or(0, |m| m.len())
}

pub(crate) fn is_file(path: &Path) -> bool {
    path.symlink_metadata().is_ok_and(|m| m.is_file())
}

pub(crate) fn entries<'a>(json: &'a Map<String, Value>, name: &str) -> &'a [Value] {
    json.get(name)
        .and_then(Value::as_array)
        .map_or(&[], Vec::as_slice)
}

pub(crate) fn list_mut<'a>(json: &'a mut Map<String, Value>, name: &str) -> &'a mut Vec<Value> {
    let place = json.entry(name).or_insert_with(|| json!([]));
    if !place.is_array() {
        *place = json!([]);
    }
    place.as_array_mut().expect("made one above")
}

pub(crate) fn map_mut<'a>(
    json: &'a mut Map<String, Value>,
    name: &str,
) -> &'a mut Map<String, Value> {
    let place = json.entry(name).or_insert_with(|| json!({}));
    if !place.is_object() {
        *place = json!({});
    }
    place.as_object_mut().expect("made one above")
}

pub(crate) fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

/// Nothing if there is no such file. An error if there is one that can't be read, so that
/// nobody writes over it.
pub(crate) fn read_json(file: &Path) -> Result<Option<Map<String, Value>>> {
    let name = file.file_name().unwrap_or_default().to_string_lossy();
    let broken = || format!("{name} in the music folder can't be read.");
    let about = match file.symlink_metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        about => about.map_err(|_| broken())?,
    };
    if !about.is_file() || about.len() > MOST_JSON {
        return Err(broken());
    }
    let bytes = fs::read(file).map_err(|_| broken())?;
    match serde_json::from_slice(&bytes) {
        Ok(Value::Object(json)) => Ok(Some(json)),
        _ => Err(broken()),
    }
}

/// Counts it up and writes it.
pub(crate) fn write_json(file: &Path, mut json: Map<String, Value>) -> Result<()> {
    let number = json.get("number").and_then(Value::as_f64).unwrap_or(0.0);
    json.insert("number".into(), (number.clamp(0.0, 1e15) as u64 + 1).into());
    let text = serde_json::to_vec_pretty(&json).map_err(|e| e.to_string())?;
    write(file, &text)
}

/// Beside its place first, so nobody ever reads half of it. The core's `files::replace` does
/// the same and more.
fn write(file: &Path, bytes: &[u8]) -> Result<()> {
    let part = file.with_file_name(format!(
        "{}.part",
        file.file_name().unwrap_or_default().to_string_lossy()
    ));
    let all = || {
        fs::create_dir_all(file.parent().unwrap_or(file))?;
        let _ = fs::remove_file(&part);
        let mut out = fs::File::create_new(&part)?;
        out.write_all(bytes)?;
        out.sync_all()?;
        drop(out);
        rename(&part, file)
    };
    all().map_err(|e| {
        let _ = fs::remove_file(&part);
        said(e)
    })
}

/// On Windows, a file that another program has open for a moment can't be replaced or moved: the
/// radio in the game while it reads, a virus scanner, a backup.
fn rename(from: impl AsRef<Path>, to: impl AsRef<Path>) -> io::Result<()> {
    // Access denied, a sharing violation and a lock violation.
    let is_held = |e: &io::Error| cfg!(windows) && matches!(e.raw_os_error(), Some(5 | 32 | 33));
    patiently(|| fs::rename(from.as_ref(), to.as_ref()), is_held)
}

/// Tries again up to four times, within half a second.
fn patiently(
    mut act: impl FnMut() -> io::Result<()>,
    is_held: impl Fn(&io::Error) -> bool,
) -> io::Result<()> {
    for wait in [30, 60, 120, 240] {
        match act() {
            Err(e) if is_held(&e) => thread::sleep(Duration::from_millis(wait)),
            done => return done,
        }
    }
    act()
}

fn said(e: io::Error) -> String {
    match e.kind() {
        io::ErrorKind::StorageFull => "The disk is full.".into(),
        _ => format!("The music folder can't be changed: {e}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn waits_for_a_file_that_is_held_for_a_moment() {
        let held = |e: &io::Error| e.kind() == io::ErrorKind::PermissionDenied;
        let run = |good_at: u32, kind: io::ErrorKind| {
            let mut tries = 0;
            let done = patiently(
                || {
                    tries += 1;
                    match tries < good_at {
                        true => Err(kind.into()),
                        false => Ok(()),
                    }
                },
                held,
            );
            (done.is_ok(), tries)
        };
        assert_eq!(run(3, io::ErrorKind::PermissionDenied), (true, 3));
        assert_eq!(run(9, io::ErrorKind::PermissionDenied), (false, 5));
        assert_eq!(run(3, io::ErrorKind::NotFound), (false, 1));
    }
}
