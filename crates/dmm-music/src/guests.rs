//! Stations that other mods bring without a script, in `radio_station.json`. They stand on the
//! dial with their songs, any line of Auto can have one, and nothing here can change them.
//!
//! Radio takes them in by itself (`guests.gd` and `api/` there). Names, ids and places have to
//! come out the same here, or a line of Auto would point to a station that the game doesn't know.

use crate::{
    store::{fits, halves, is_file, Playlist, Song, DIAL},
    take_in::one_line,
};
use serde_json::Value;
use std::path::{Path, PathBuf};

const MOST_SONGS: usize = 100;
/// Letters of a name, and how many are looked at for them.
const MOST_NAME: usize = 100;
const ENDINGS: [&str; 4] = ["ogg", "mp3", "wav", "qoa"];

/// A mod that has such a file.
#[derive(Debug, Clone)]
pub struct Guest {
    /// Checked as a name before.
    pub id: String,
    pub name: String,
    pub dir: PathBuf,
    /// Only then its station is there.
    pub is_on: bool,
    /// What its file holds.
    pub station: Value,
}

/// The station and its songs. Nothing if Radio wouldn't take it, or it belongs to a mission and
/// only stands there while that is played.
pub(crate) fn read(guest: &Guest) -> Option<(Playlist, Vec<Song>)> {
    let json = &guest.station;
    let name = plain(json["name"].as_str()?);
    if name.is_empty() || !plain(json["mission"].as_str().unwrap_or_default()).is_empty() {
        return None;
    }
    let id = format!("{}/{name}", guest.id);
    let songs = json["songs"].as_array()?.iter();
    let songs = songs.filter_map(|s| Some((s, s.as_str().or_else(|| s["file"].as_str())?)));
    let songs = songs.take(MOST_SONGS).enumerate();
    let songs: Vec<_> = songs
        .map(|(i, (about, file))| song(guest, format!("{id}/{i}"), about, file))
        .collect();
    if songs.is_empty() {
        return None;
    }
    let dial = json["dial"].as_f64().filter(|d| d.is_finite() && *d != 0.0);
    let dial = dial.map_or(0.0, |d| {
        let ends = (*DIAL.start() as f64 / 2.0, *DIAL.end() as f64 / 2.0);
        halves(d.clamp(ends.0, ends.1)) as f64 / 2.0
    });
    let station = Playlist {
        name: one_line(&name, 60),
        about: String::new(),
        songs: songs.iter().map(|s| s.id.clone()).collect(),
        shuffle: json["shuffle"] == true,
        repeat: "all".into(),
        place: 0.0,
        dial,
        wanted: Vec::new(),
        of_the_mod: true,
        from: one_line(&guest.name, 60),
        id,
    };
    Some((station, songs))
}

fn song(guest: &Guest, id: String, about: &Value, file: &str) -> Song {
    let text = |name: &str| one_line(&plain(about[name].as_str().unwrap_or_default()), 120);
    let number = |name: &str| about[name].as_f64().filter(|n| n.is_finite());
    let last = file.rsplit('/').next().unwrap_or_default();
    let stem = last.rsplit_once('.').map_or(last, |(stem, _)| stem);
    let gain = number("gain").unwrap_or(0.0).clamp(-24.0, 12.0);
    Song {
        gone: path_in(&guest.dir, file).is_none(),
        file: one_line(last, 120),
        title: Some(text("title"))
            .filter(|t| !t.is_empty())
            .unwrap_or_else(|| one_line(stem, 120)),
        artist: text("artist"),
        album: String::new(),
        seconds: number("seconds").unwrap_or(0.0).clamp(0.0, 36000.0),
        gain,
        shape: String::new(),
        cover: false,
        skip: false,
        moment: String::new(),
        of_the_mod: true,
        from: one_line(&guest.name, 60),
        damaged: false,
        added: 0,
        even: true,
        measured: gain,
        id,
    }
}

/// The file of one of its songs, which `read` numbers by their place.
pub(crate) fn file_of(guest: &Guest, id: &str) -> Option<PathBuf> {
    let at: usize = id.rsplit_once('/')?.1.parse().ok()?;
    let songs = guest.station["songs"].as_array()?.iter();
    let mut files = songs.filter_map(|s| s.as_str().or_else(|| s["file"].as_str()));
    path_in(&guest.dir, files.nth(at)?)
}

/// Where a song's file lies. Every part of the name is checked before the disk hears of it, and no
/// link is followed.
pub(crate) fn path_in(dir: &Path, file: &str) -> Option<PathBuf> {
    let ending = file.rsplit_once('.')?.1.to_ascii_lowercase();
    if file.starts_with('/') || !ENDINGS.contains(&ending.as_str()) || file.len() > 1000 {
        return None;
    }
    let mut parts = file
        .split('/')
        .filter(|p| !["", "."].contains(p))
        .peekable();
    let mut path = dir.to_path_buf();
    while let Some(part) = parts.next() {
        if !fits(part) {
            return None;
        }
        path.push(part);
        let is_there = match parts.peek() {
            Some(_) => path.symlink_metadata().is_ok_and(|m| m.is_dir()),
            None => is_file(&path),
        };
        if !is_there {
            return None;
        }
    }
    Some(path)
}

/// As `plain` in Radio's `api/options.gd`, letter by letter.
fn plain(text: &str) -> String {
    let shown = |c: &char| !matches!(*c as u32, 0..=31 | 0x7f..=0x9f | 0x200b..=0x200f | 0x2028..=0x202e | 0x2060..=0x206f | 0xfeff);
    let letters = text.chars().take(MOST_NAME * 4).filter(shown);
    let out: String = letters.take(MOST_NAME).collect();
    out.trim_matches(|c| c <= ' ').into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn no_path_leaves_the_folder_of_the_mod() {
        let dir = tempfile::tempdir().unwrap();
        let mod_dir = dir.path().join("mod");
        std::fs::create_dir_all(mod_dir.join("songs/deep")).unwrap();
        for file in ["songs/a.ogg", "songs/deep/B.MP3", "c.txt", "../out.ogg"] {
            std::fs::write(mod_dir.join(file), "x").unwrap();
        }
        for good in ["songs/a.ogg", "songs/deep/B.MP3", "./songs//a.ogg"] {
            assert!(path_in(&mod_dir, good).is_some(), "{good}");
        }
        let out = dir.path().join("out.ogg");
        let bad = [
            "../out.ogg",
            "songs/../../out.ogg",
            out.to_str().unwrap(),
            "\\\\server\\file.ogg",
            "songs\\a.ogg",
            "C:a.ogg",
            "songs/deep",
            "c.txt",
            "songs/none.ogg",
            "NUL.ogg",
            ".ogg",
            "",
        ];
        for bad in bad {
            assert_eq!(path_in(&mod_dir, bad), None, "{bad}");
        }
        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(dir.path(), mod_dir.join("way")).unwrap();
            std::os::unix::fs::symlink(&out, mod_dir.join("link.ogg")).unwrap();
            assert_eq!(path_in(&mod_dir, "way/out.ogg"), None);
            assert_eq!(path_in(&mod_dir, "link.ogg"), None);
        }
    }
}
