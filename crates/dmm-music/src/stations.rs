//! Playlists as stations: places on the dial, the four lines of Auto, stations from friends,
//! and what plays in the running game.

use crate::{
    share::{self, Line},
    store::*,
    take_in::{self, one_line},
    Result,
};
use serde::Serialize;
use serde_json::{json, Map, Value};
use std::collections::HashMap;
use std::fs;
use std::time::UNIX_EPOCH;

pub const AMBIENCE: &str = "ambience";
pub const AUTO: &str = "auto";
/// The lines of Auto, in the order in which they come in a match.
pub const LINES: [&str; 4] = ["menu", "before", "battle", "end"];
/// What is older than this comes from a game that is closed by now.
const FRESH: u64 = 15;
/// Clocks of files and programs can differ by a little.
const AHEAD: f64 = 5.0;
/// Removed stations that are shown, the newest first.
const MOST_REMOVED: usize = 100;
/// A station of another mod is called `<mod>/<name>`.
const MOST_ID: usize = 200;

/// A pasted station before it is added.
#[derive(Debug, Serialize)]
pub struct Pasted {
    pub name: String,
    /// Where the friend has it, 0 if the text doesn't say.
    pub dial: f64,
    pub songs: Vec<PastedSong>,
}

#[derive(Debug, Serialize)]
pub struct PastedSong {
    #[serde(flatten)]
    pub line: Line,
    /// The same song among the player's own.
    pub have: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct Removed {
    /// What `put_back_list` needs.
    pub kept: String,
    pub name: String,
    pub songs: usize,
}

/// What the radio in the running game says. It comes from a file that every mod can write to.
#[derive(Debug, Default, PartialEq, Serialize)]
pub struct Playing {
    pub song: String,
    /// Only for a song that isn't in the library, such as a mission's.
    pub title: String,
    pub station: String,
    /// Where it is tuned to: `auto`, a station, or nothing between two of them.
    pub tuned: String,
    pub dial: f64,
    pub moment: String,
    pub paused: bool,
    pub at: f64,
    pub length: f64,
    /// The name of a station that isn't one of ours: another mod or a mission brought it, and it
    /// stands on the dial only in the game.
    pub other: String,
    /// The mission that steers the radio.
    pub mission: String,
    /// Files that it couldn't play, and why.
    pub problems: Vec<(String, String)>,
}

/// Where the needle stood when the game was closed.
#[derive(Debug, PartialEq, Serialize)]
pub struct Parked {
    pub tuned: String,
    pub dial: f64,
}

fn text(json: &Map<String, Value>, name: &str, most: usize) -> String {
    one_line(
        json.get(name).and_then(Value::as_str).unwrap_or_default(),
        most,
    )
}

fn number(json: &Map<String, Value>, name: &str) -> f64 {
    let number = json.get(name).and_then(Value::as_f64);
    number.filter(|n| n.is_finite()).unwrap_or(0.0).max(0.0)
}

impl Store {
    /// Puts a station on another place. If one is there already, both change places with
    /// `swap`, and otherwise nothing happens.
    pub fn move_list(&self, id: &str, dial: f64, swap: bool) -> Result<()> {
        let _turn = turn();
        self.list_file(id)?;
        let to = halves(dial);
        if !DIAL.contains(&to) || TAKEN.contains(&to) {
            return Err(format!("{dial:.1} isn't free on the dial."));
        }
        let all = self.playlists()?;
        let from = all.iter().find(|p| p.id == id);
        let from = from.ok_or("This station is no longer there.")?.dial;
        let there = all.iter().find(|p| p.id != id && halves(p.dial) == to);
        match there {
            Some(other) if !swap || other.of_the_mod => {
                return Err(format!("{} is on {dial:.1}.", other.name))
            }
            Some(other) => self.step(&other.id, &Step::Dial(from))?,
            None if self.kept().into_iter().any(|d| halves(d) == to) && halves(from) != to => {
                return Err(format!("{dial:.1} is kept for a station from a mod."));
            }
            None => {}
        }
        self.step(id, &Step::Dial(to as f64 / 2.0))
    }

    /// What a pasted text would give, without changing anything.
    pub fn look_at_text(&self, text: &str) -> Result<Pasted> {
        let shared = share::read(text);
        if shared.lines.is_empty() {
            return Err("There is no station in this text. Copy all of what your friend sent, with the lines that begin with a number.".into());
        }
        let own = self.songs()?;
        let songs = shared.lines.into_iter().map(|line| PastedSong {
            have: share::find(&line, &own).map(|s| s.id.clone()),
            line,
        });
        Ok(Pasted {
            name: shared.name,
            dial: shared.dial,
            songs: songs.collect(),
        })
    }

    /// Makes a station of a shared text. Songs that aren't here keep their place in it.
    /// `chosen` has those that the player picked for a line.
    pub fn paste(
        &self,
        text: &str,
        name: &str,
        dial: f64,
        chosen: &HashMap<usize, String>,
    ) -> Result<String> {
        let _turn = turn();
        let pasted = self.look_at_text(text)?;
        let mut wanted = Map::new();
        let mut ids = Vec::new();
        for (i, song) in pasted.songs.iter().enumerate() {
            let line = &song.line;
            let have = chosen.get(&i).filter(|id| is_id(id)).or(song.have.as_ref());
            ids.push(have.cloned().unwrap_or_else(|| {
                let about = format!("{}\n{}\n{}", line.title, line.artist, line.seconds);
                let id = format!("wanted-{}", &take_in::id_of(about.as_bytes())[..8]);
                let about =
                    json!({ "title": line.title, "artist": line.artist, "seconds": line.seconds });
                wanted.insert(id.clone(), about);
                id
            }));
        }
        let names = [name, &pasted.name, "From a friend"];
        let name = names.into_iter().find(|n| !n.trim().is_empty());
        self.new_list_with(name.unwrap_or_default(), dial, &ids, wanted)
    }

    /// The stations that were taken off the dial.
    pub fn removed_lists(&self) -> Vec<Removed> {
        let dir = self.dir.join("removed").join("playlists");
        let files = fs::read_dir(dir).into_iter().flatten().flatten();
        let mut all: Vec<_> = files
            .take(MOST_LISTS * 10)
            .filter_map(|file| {
                let kept = file.file_name().to_string_lossy().into_owned();
                if !fits(&kept) || !kept.ends_with(".json") || !is_file(&file.path()) {
                    return None;
                }
                let json = read_json(&file.path()).ok()??;
                let removed = Removed {
                    kept,
                    name: text(&json, "name", 60),
                    songs: entries(&json, "songs").len(),
                };
                let moved = number(&json, "removed_at") as u64;
                Some((moved, removed))
            })
            .collect();
        all.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.kept.cmp(&b.1.kept)));
        let all = all.into_iter().map(|(_, r)| r);
        all.take(MOST_REMOVED).collect()
    }

    // ---- Auto ----

    /// The station of each line, in the order of `LINES`. Nothing for silence. A line that was
    /// never set, or whose station is gone, plays Ambience, exactly as in the mod.
    pub fn auto(&self) -> Result<[String; 4]> {
        let json = read_json(&self.dir.join(MOMENTS))?.unwrap_or_default();
        let lines = json.get("moments").and_then(Value::as_object);
        let known = self.playlists()?;
        Ok(LINES.map(|line| {
            let id = lines.and_then(|l| l.get(line)?.get("playlist")?.as_str());
            id.filter(|id| id.is_empty() || known.iter().any(|p| p.id == **id))
                .unwrap_or(AMBIENCE)
                .into()
        }))
    }

    /// `station` may be empty for silence.
    pub fn set_line(&self, line: &str, station: &str) -> Result<()> {
        let _turn = turn();
        if !LINES.contains(&line) {
            return Err("Auto has no such line.".into());
        }
        if !station.is_empty() && !self.playlists()?.iter().any(|p| p.id == station) {
            return Err("This station is no longer there.".into());
        }
        self.change_moments(|json| {
            // Whatever else is set for this line stays.
            map_mut(map_mut(json, "moments"), line).insert("playlist".into(), station.into());
        })
    }

    // ---- The running game ----

    /// Asks the radio in the running game for something.
    pub fn ask(&self, what: &str, song: &str, station: &str) -> Result<()> {
        let _turn = turn();
        if !["play", "pause", "resume", "next", "back", "tune"].contains(&what) {
            return Err("The radio can't do that.".into());
        }
        let file = self.dir.join("ask.json");
        // Nothing in there is worth keeping but the number, so a damaged one is written over.
        let mut json = read_json(&file).ok().flatten().unwrap_or_default();
        for (name, value) in [("do", what), ("song", song), ("playlist", station)] {
            json.insert(name.into(), value.into());
        }
        json.insert("at".into(), now().into());
        write_json(&file, json)
    }

    /// What the radio said last, if the game still runs. `at` is where the song is by now.
    pub fn playing(&self) -> Option<Playing> {
        let state = read_json(&self.dir.join("state.json")).ok()??;
        let age = now() as f64 - state.get("written")?.as_f64()?;
        if !(-AHEAD..=FRESH as f64).contains(&age) {
            return None;
        }
        let all = self.playlists().unwrap_or_default();
        let is_theirs = |id: &str| {
            all.iter()
                .any(|p| p.id == id || p.songs.iter().any(|s| s == id))
        };
        let id = |name: &str| {
            let id = state.get(name).and_then(Value::as_str);
            id.filter(|id| is_id(id) || is_theirs(id)).map(String::from)
        };
        let paused = state.get("paused") == Some(&Value::Bool(true));
        let length = number(&state, "length");
        let at = number(&state, "at") + if paused { 0.0 } else { age.max(0.0) };
        let problems = entries(&state, "problems").iter().take(20);
        Some(Playing {
            song: id("playing").unwrap_or_default(),
            title: text(&state, "title", 120),
            station: id("playlist").unwrap_or_default(),
            tuned: id("tuned").unwrap_or_default(),
            dial: number(&state, "dial"),
            moment: Some(text(&state, "moment", 8))
                .filter(|m| LINES.contains(&m.as_str()))
                .unwrap_or_default(),
            paused,
            at: if length > 0.0 { at.min(length) } else { at },
            length,
            other: if id("tuned").is_none() && !text(&state, "tuned", MOST_ID).is_empty() {
                Some(text(&state, "name", 60))
                    .filter(|name| !name.is_empty())
                    .unwrap_or_else(|| "Another mod's station".into())
            } else {
                String::new()
            },
            mission: text(&state, "mission", 80),
            problems: problems
                .filter_map(Value::as_object)
                .map(|p| (text(p, "file", 120), text(p, "why", 40)))
                .filter(|(file, _)| !file.is_empty())
                .collect(),
        })
    }

    /// Auto if the mod never ran. Somebody may have tuned in here since the game was closed: that
    /// counts at the next start.
    pub fn parked(&self) -> Parked {
        let file = self.dir.join("kept.json");
        let kept = read_json(&file).ok().flatten();
        let ask = read_json(&self.dir.join("ask.json")).ok().flatten();
        let written = fs::metadata(&file).and_then(|m| m.modified()).ok();
        let written = written.and_then(|t| t.duration_since(UNIX_EPOCH).ok());
        let written = written.map_or(0.0, |t| t.as_secs() as f64);
        let asked = ask.filter(|a| text(a, "do", 8) == "tune" && number(a, "at") >= written);
        if let Some(tuned) = asked.and_then(|a| Some(a.get("playlist")?.as_str()?.to_string())) {
            let all = self.playlists().unwrap_or_default();
            let station = all.iter().find(|p| p.id == tuned);
            if tuned == AUTO || station.is_some() {
                let dial = station.map_or(0.0, |p| p.dial);
                return Parked { tuned, dial };
            }
        }
        let (tuned, dial) = match kept {
            Some(kept) => (text(&kept, "tuned", MOST_ID), number(&kept, "dial")),
            None => (AUTO.into(), 0.0),
        };
        Parked { tuned, dial }
    }
}
