//! A playlist as text for Discord: titles, artists and lengths, never the songs themselves and
//! never where they lie on the PC.

use crate::{
    store::{Playlist, Song},
    take_in::one_line,
};

const MOST_TEXT: usize = 400_000;
const MOST_LINES: usize = 2000;
/// Another recording of the same length counts as the same song within this many seconds.
const NEAR: f64 = 3.0;

#[derive(Debug, Default, PartialEq)]
pub struct Line {
    pub title: String,
    pub artist: String,
    pub seconds: f64,
    /// The beginning of it is enough. Empty if nobody knows.
    pub id: String,
    /// "often", "rarely" or nothing.
    pub often: String,
}

/// Songs that aren't here (any more) are left out, unless the list still waits for them.
pub fn text(list: &Playlist, own: &[Song]) -> String {
    // These two would end a column or the block that keeps Discord from eating * and _.
    let plain = |t: &str| t.replace('|', "/").replace('`', "'");
    let line = |id: &String| {
        let song = own.iter().find(|s| s.id == *id);
        let wanted = list.wanted.iter().find(|w| w.id == *id);
        let (title, artist, seconds, short) = match (song, wanted) {
            (Some(s), _) if s.of_the_mod => (&s.title, &s.artist, s.seconds, s.id.as_str()),
            (Some(s), _) => (&s.title, &s.artist, s.seconds, &s.id[..s.id.len().min(8)]),
            (None, Some(w)) => (&w.title, &w.artist, w.seconds, "?"),
            _ => return None,
        };
        let whole = seconds.round() as u64;
        let often = list.often.get(id).and_then(|o| o.as_str());
        let often = often.map(|o| format!(" | {o}")).unwrap_or_default();
        let (title, artist, minutes, rest) = (plain(title), plain(artist), whole / 60, whole % 60);
        Some(format!(
            "{title} | {artist} | {minutes}:{rest:02} | {short}{often}\n"
        ))
    };
    let lines = list.songs.iter().filter_map(line).enumerate();
    let lines: String = lines.map(|(n, l)| format!("{}. {l}", n + 1)).collect();
    format!("{:.1} {}\n```\n{lines}```", list.dial, plain(&list.name))
}

/// The name, the frequency (0 if there is none) and the lines of whatever was pasted. Lines
/// that aren't songs are passed over.
pub fn read(text: &str) -> (String, f64, Vec<Line>) {
    let text = match text.char_indices().nth(MOST_TEXT) {
        Some((at, _)) => &text[..at],
        None => text,
    };
    let song = |line: &str| {
        let (number, rest) = line.trim().split_once(". ")?;
        number.parse::<u32>().ok()?;
        // Whoever has no artist leaves two spaces, which some programs shorten to one.
        let parts: Vec<&str> = rest.split('|').map(str::trim).collect();
        let (title, artist, length, id, often) = match parts[..] {
            [title, artist, length, id] => (title, artist, length, id, ""),
            [title, artist, length, id, often] => (title, artist, length, id, often),
            _ => return None,
        };
        let (minutes, seconds) = length.split_once(':')?;
        let minutes = minutes.parse::<u16>().ok()?;
        let seconds = seconds.parse::<u16>().ok()?;
        Some(Line {
            title: one_line(title, 120),
            artist: one_line(artist, 120),
            seconds: f64::from(minutes) * 60.0 + f64::from(seconds),
            id: one_line(id, 64),
            often: Some(often)
                .filter(|o| ["often", "rarely"].contains(o))
                .unwrap_or_default()
                .into(),
        })
    };
    let lines: Vec<Line> = text.lines().filter_map(song).take(MOST_LINES).collect();
    let first = text
        .lines()
        .map(|l| one_line(l, 80))
        .find(|l| !l.is_empty());
    let name = first
        .filter(|l| song(l).is_none() && !l.starts_with("```"))
        .unwrap_or_default();
    let dial = name
        .split_once(' ')
        .and_then(|(d, rest)| Some((d.parse::<f64>().ok()?, rest)));
    match dial.filter(|(d, _)| (30.0..=87.5).contains(d)) {
        Some((dial, rest)) => (rest.into(), dial, lines),
        None => (name, 0.0, lines),
    }
}

/// The same song among one's own: the same file, or the same title, artist and length.
pub fn find<'a>(line: &Line, own: &'a [Song]) -> Option<&'a Song> {
    let same = |a: &str, b: &str| {
        let bare = |t: &str| -> String {
            t.chars()
                .filter(|c| c.is_alphanumeric())
                .flat_map(char::to_lowercase)
                .collect()
        };
        bare(a) == bare(b) && !bare(a).is_empty()
    };
    let by_id = |s: &&Song| line.id.len() >= 8 && s.id.starts_with(&line.id);
    own.iter().find(by_id).or_else(|| {
        own.iter().find(|s| {
            let long = line.seconds == 0.0 || (line.seconds - s.seconds).abs() <= NEAR;
            let artist =
                s.artist.is_empty() || line.artist.is_empty() || same(&s.artist, &line.artist);
            long && artist && same(&s.title, &line.title)
        })
    })
}
