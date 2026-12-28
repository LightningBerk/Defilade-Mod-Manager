//! A station as text for Discord: titles, artists and lengths, never the songs themselves and
//! never where they lie on the PC.

use crate::{
    store::{Playlist, Song},
    take_in::one_line,
};
use serde::Serialize;

const MOST_TEXT: usize = 400_000;
const MOST_LINES: usize = 2000;
/// Another recording of the same length counts as the same song within this many seconds.
const NEAR: f64 = 3.0;
/// People keep old messages, so whatever a published version wrote has to stay readable.
const AFTER_NAME: &str = ", a station for Defilade - Radio";
const BEFORE_DIAL: &str = "Place on the dial:";
const HOW: &str =
    "To add it: Mod pages, Defilade - Radio, New station, From a friend, and paste this text.";

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Line {
    pub title: String,
    pub artist: String,
    /// 0 if nobody knows.
    pub seconds: f64,
}

#[derive(Debug, Default, PartialEq)]
pub struct Shared {
    pub name: String,
    /// 0 if there is none.
    pub dial: f64,
    pub lines: Vec<Line>,
}

/// Songs that aren't here (any more) are left out, unless the list still waits for them.
pub fn text(list: &Playlist, own: &[Song]) -> String {
    // These two would end a column or the block that keeps Discord from eating * and _.
    let plain = |t: &str| t.replace('|', "/").replace('`', "'");
    let line = |id: &String| {
        let song = own.iter().find(|s| s.id == *id);
        let wanted = list.wanted.iter().find(|w| w.id == *id);
        let (title, artist, seconds) = match (song, wanted) {
            (Some(s), _) => (&s.title, &s.artist, s.seconds),
            (None, Some(w)) => (&w.title, &w.artist, w.seconds),
            _ => return None,
        };
        let whole = seconds.round() as u64;
        let artist = match artist.is_empty() {
            true => String::new(),
            false => format!(" | {}", plain(artist)),
        };
        let (minutes, rest) = (whole / 60, whole % 60);
        Some(format!("{}{artist} | {minutes}:{rest:02}\n", plain(title)))
    };
    let lines = list.songs.iter().filter_map(line).enumerate();
    let lines: String = lines.map(|(n, l)| format!("{}. {l}", n + 1)).collect();
    let (name, dial) = (plain(&list.name), list.dial);
    format!("{name}{AFTER_NAME}\n{BEFORE_DIAL} {dial:.1}\n```\n{lines}```\n{HOW}")
}

/// What was pasted. Lines that aren't songs are passed over.
pub fn read(text: &str) -> Shared {
    let text = match text.char_indices().nth(MOST_TEXT) {
        Some((at, _)) => &text[..at],
        None => text,
    };
    // Whoever quotes a message puts a > in front of each line.
    let plain = |l: &str| one_line(l.trim_start_matches(['>', ' ', '\t']), 400);
    let mut out = Shared::default();
    let mut first = String::new();
    let mut named = false;
    for line in text.lines().map(plain).filter(|l| !l.is_empty()) {
        if let Some(song) = song(&line) {
            if out.lines.len() < MOST_LINES {
                out.lines.push(song);
            }
        } else if let Some(name) = line.strip_suffix(AFTER_NAME).filter(|_| !named) {
            out.name = name.trim().into();
            named = true;
        } else if let Some(dial) = line.strip_prefix(BEFORE_DIAL) {
            let dial = dial.trim().parse::<f64>().ok();
            out.dial = dial.filter(|d| d.is_finite()).unwrap_or(0.0);
        } else if first.is_empty() && out.lines.is_empty() && !line.starts_with("```") {
            first = line;
        }
    }
    // Somebody typed the list themselves.
    if !named {
        out.name = one_line(&first, 60);
    }
    out
}

/// `3. Title | Artist | 4:07`, or without the artist.
fn song(line: &str) -> Option<Line> {
    let (number, rest) = line.split_once(". ")?;
    number.parse::<u32>().ok()?;
    let parts: Vec<&str> = rest.split('|').map(str::trim).collect();
    let (title, artist, length) = match parts[..] {
        [title, length] => (title, "", length),
        [title, artist, length] => (title, artist, length),
        _ => return None,
    };
    let (minutes, seconds) = length.split_once(':')?;
    let minutes = f64::from(minutes.parse::<u16>().ok()?);
    let seconds = f64::from(seconds.parse::<u16>().ok()?);
    let title = one_line(title, 120);
    (!title.is_empty()).then(|| Line {
        title,
        artist: one_line(artist, 120),
        seconds: minutes * 60.0 + seconds,
    })
}

/// The same song among one's own: the same title and artist, and about as long.
pub fn find<'a>(line: &Line, own: &'a [Song]) -> Option<&'a Song> {
    let same = |a: &str, b: &str| {
        let bare = |t: &str| -> String {
            t.chars()
                .filter(|c| c.is_alphanumeric())
                .flat_map(char::to_lowercase)
                .collect()
        };
        // A title may have no letters at all.
        a.trim() == b.trim() || bare(a) == bare(b) && !bare(a).is_empty()
    };
    let fits = |s: &&Song| {
        let long = line.seconds == 0.0 || (line.seconds - s.seconds).abs() <= NEAR;
        let artist = s.artist.is_empty() || line.artist.is_empty() || same(&s.artist, &line.artist);
        long && artist && same(&s.title, &line.title)
    };
    // One with the same artist comes before one without any.
    let mut all: Vec<_> = own.iter().filter(fits).collect();
    all.sort_by_key(|s| !same(&s.artist, &line.artist));
    all.first().copied()
}
