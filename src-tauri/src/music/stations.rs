//! What the window asks about stations: the dial, Auto, sharing, and what plays in the game.

use super::store;
use crate::game;
use dmm_core::{order::Key, Result};
use dmm_music::{
    share,
    stations::{Parked, Pasted, Playing, Removed},
    store::{Playlist, Song, Step, Store},
};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use tauri::AppHandle;

#[derive(Serialize)]
pub struct Stations {
    /// Ambience first. The window orders them by their place on the dial.
    all: Vec<Playlist>,
    /// The songs of stations that other mods bring.
    songs: Vec<Song>,
    /// Places that only stations of other mods get.
    kept: Vec<f64>,
    /// Those whose mod is off: its id, the station's name and its wished place.
    off: Vec<(String, String, f64)>,
    removed: Vec<Removed>,
    /// The station of each line, in the order of a match. Nothing for silence.
    auto: [String; 4],
    /// Null while the game is closed.
    pub playing: Option<Playing>,
    parked: Parked,
}

/// Goes along with the songs, so that the window shows both from the same moment.
pub fn read(store: &Store) -> Result<Stations> {
    Ok(Stations {
        all: store.playlists()?,
        songs: store.guest_songs(),
        kept: store.kept(),
        off: store.switched_off(),
        removed: store.removed_lists(),
        auto: store.auto()?,
        playing: store.playing(),
        parked: store.parked(),
    })
}

/// One small change. The window never sends a whole list, because the radio in the game may
/// have changed it meanwhile.
#[derive(Debug, Deserialize)]
#[serde(tag = "do", rename_all = "snake_case")]
pub enum Do {
    New {
        name: String,
        dial: f64,
        songs: Vec<String>,
    },
    Share {
        station: String,
    },
    Paste {
        text: String,
        name: String,
        dial: f64,
        /// Songs that the player picked, by line of the text. The number comes as a text, because
        /// serde can't read numbers as names inside of such an enum.
        chosen: HashMap<String, String>,
    },
    Remove {
        station: String,
    },
    PutBack {
        kept: String,
    },
    Name {
        station: String,
        name: String,
    },
    Shuffle {
        station: String,
        on: bool,
    },
    Repeat {
        station: String,
        how: String,
    },
    Move {
        station: String,
        dial: f64,
        swap: bool,
    },
    Put {
        station: String,
        songs: Vec<String>,
        before: Option<String>,
    },
    Take {
        station: String,
        songs: Vec<String>,
    },
    /// A song that was missing in a friend's station.
    Found {
        station: String,
        wanted: String,
        song: String,
    },
    Line {
        line: String,
        station: String,
    },
    Ask {
        what: String,
        song: String,
        station: String,
    },
}

/// Gives back what the window may need: a new station's id, a text to share, or how to undo it.
#[tauri::command(async)]
pub fn station_do(app: AppHandle, key: Key, what: Do) -> Result<Option<String>> {
    let s = store(&game(&app)?, &key)?;
    let step = |station: &str, step: Step| s.step(station, &step).map(|()| None);
    match what {
        Do::New { name, dial, songs } => s.new_list(&name, dial, &songs).map(Some),
        Do::Share { station } => {
            let all = s.playlists()?;
            let station = all.iter().find(|p| p.id == station);
            let station = station.ok_or("This station is no longer there.")?;
            Ok(Some(share::text(station, &s.songs()?)))
        }
        Do::Paste {
            text,
            name,
            dial,
            chosen,
        } => {
            let chosen = chosen.into_iter();
            let chosen = chosen.filter_map(|(line, song)| Some((line.parse().ok()?, song)));
            s.paste(&text, &name, dial, &chosen.collect()).map(Some)
        }
        Do::Remove { station } => s.remove_list(&station).map(Some),
        Do::PutBack { kept } => s.put_back_list(&kept).map(|()| None),
        Do::Name { station, name } => step(&station, Step::Name(name)),
        Do::Shuffle { station, on } => step(&station, Step::Shuffle(on)),
        Do::Repeat { station, how } => step(&station, Step::Repeat(how)),
        Do::Move {
            station,
            dial,
            swap,
        } => s.move_list(&station, dial, swap).map(|()| None),
        Do::Put {
            station,
            songs,
            before,
        } => step(&station, Step::Put(songs, before)),
        Do::Take { station, songs } => step(&station, Step::Take(songs)),
        Do::Found {
            station,
            wanted,
            song,
        } => step(&station, Step::Found(wanted, song)),
        Do::Line { line, station } => s.set_line(&line, &station).map(|()| None),
        Do::Ask {
            what,
            song,
            station,
        } => s.ask(&what, &song, &station).map(|()| None),
    }
}

/// What a text from a friend would give. Changes nothing.
#[tauri::command(async)]
pub fn station_paste(app: AppHandle, key: Key, text: String) -> Result<Pasted> {
    store(&game(&app)?, &key)?.look_at_text(&text)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_what_the_window_sends() {
        let what = r#"{"do":"paste","text":"","name":"","dial":0,"chosen":{"2":"ab"}}"#;
        let Do::Paste { chosen, .. } = serde_json::from_str(what).unwrap() else {
            panic!()
        };
        assert_eq!(chosen["2"], "ab");
    }
}
