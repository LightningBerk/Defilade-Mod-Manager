//! Looks through a sound file and gets it ready for the game.

use crate::{
    loudness::Meter,
    qoa::{self, Encoder},
    Result,
};
use image::{codecs::png::PngEncoder, imageops::FilterType, ImageReader, Limits};
use sha2::{Digest, Sha256};
use std::io::Cursor;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::time::{Duration, Instant};
use std::{fs, thread};
use symphonia::core::{
    codecs::audio::{
        well_known::{CODEC_ID_MP3, CODEC_ID_VORBIS},
        AudioDecoderOptions,
    },
    common::Limit,
    errors::Error,
    formats::{probe::Hint, FormatOptions, FormatReader, TrackType},
    io::MediaSourceStream,
    meta::{MetadataOptions, MetadataRevision, StandardTag, StandardVisualKey},
};

/// The endings that are worth a look. What is in the file decides.
pub const ENDINGS: [&str; 11] = [
    "qoa", "mp3", "ogg", "oga", "wav", "flac", "m4a", "mp4", "aac", "aif", "aiff",
];
pub const MOST_BYTES: u64 = 400 * 1024 * 1024;
/// What the game has to read in one go.
pub const MOST_KEPT: usize = 100 * 1024 * 1024;
const MOST_SECONDS: f64 = 60.0 * 60.0;
const LEAST_SECONDS: f64 = 1.0;
const MOST_TIME: Duration = Duration::from_secs(90);
const MOST_PICTURE: usize = 16 * 1024 * 1024;
const COVER: u32 = 256;
const MOST_TITLE: usize = 120;

#[derive(Debug, Default)]
pub struct Taken {
    pub id: String,
    /// The size of the file it was made from.
    pub given: u64,
    /// `mp3`, `ogg` or `qoa`: what the game gets.
    pub kind: &'static str,
    pub data: Vec<u8>,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub seconds: f64,
    pub gain: f64,
    /// How loud it is from beginning to end, as `SHAPE` letters from A (silent) to Z.
    pub shape: String,
    /// A small PNG of our own making.
    pub cover: Option<Vec<u8>>,
}

/// Reads one file on a thread of its own, so that neither a fault in a decoder nor a file made
/// to keep it busy can hold up whoever waits.
pub fn from_file(path: &Path, stop: &Arc<AtomicBool>) -> Result<Taken> {
    let ending = path.extension().unwrap_or_default().to_string_lossy();
    let ending = ending.to_lowercase();
    if !ENDINGS.contains(&ending.as_str()) {
        return Err(match ending.as_str() {
            "opus" | "wma" | "webm" => {
                format!("The radio can't read .{ending}. A free converter can turn it into .mp3.")
            }
            _ => "This isn't a kind of song that can be added.".into(),
        });
    }
    let about = fs::metadata(path).map_err(|_| "This file can't be opened.")?;
    if !about.is_file() || about.len() == 0 {
        return Err("This file is empty.".into());
    }
    if about.len() > MOST_BYTES {
        return Err("This file is too large. Songs can have up to 400 MB.".into());
    }
    let bytes = fs::read(path).map_err(|_| "This file can't be opened.")?;
    let given_up = Arc::new(AtomicBool::new(false));
    let (send, receive) = mpsc::channel();
    let (theirs, ours) = (stop.clone(), given_up.clone());
    let folder = path.parent().map(Path::to_owned);
    thread::Builder::new()
        .name("song".into())
        .spawn(move || {
            let halted = || theirs.load(Ordering::Relaxed) || ours.load(Ordering::Relaxed);
            let taken = from_bytes(bytes, &ending, &halted).map(|mut taken| {
                taken.cover = taken.cover.or_else(|| cover_beside(&folder?));
                taken
            });
            let _ = send.send(taken);
        })
        .map_err(|e| e.to_string())?;
    let from = Instant::now();
    let mut taken = loop {
        match receive.recv_timeout(Duration::from_millis(100)) {
            Ok(taken) => break taken?,
            // The thread is gone without an answer: a fault in a decoder.
            Err(mpsc::RecvTimeoutError::Disconnected) => return Err(DAMAGED.into()),
            Err(_) if stop.load(Ordering::Relaxed) => return Err(STOPPED.into()),
            Err(_) if from.elapsed() > MOST_TIME => {
                given_up.store(true, Ordering::Relaxed);
                return Err("This file takes too long to read.".into());
            }
            Err(_) => {}
        }
    };
    if taken.title.is_empty() {
        let name = path.file_stem().unwrap_or_default().to_string_lossy();
        taken.title = one_line(&name.replace('_', " "), MOST_TITLE);
    }
    Ok(taken)
}

const DAMAGED: &str = "This file is damaged or isn't a song. Get it again from where you have it.";
const STOPPED: &str = "Stopped.";

fn from_bytes(bytes: Vec<u8>, ending: &str, halted: &dyn Fn() -> bool) -> Result<Taken> {
    let bytes: Arc<[u8]> = bytes.into();
    let mut taken = Taken {
        id: id_of(&bytes),
        given: bytes.len() as u64,
        ..Taken::default()
    };
    if bytes.starts_with(b"qoaf") {
        return from_qoa(&bytes, taken, halted);
    }
    let mut hint = Hint::new();
    hint.with_extension(ending);
    let limits = MetadataOptions::default()
        .limit_tag_bytes(Limit::Maximum(64 * 1024))
        .limit_visual_bytes(Limit::Maximum(MOST_PICTURE));
    let source = MediaSourceStream::new(Box::new(Cursor::new(bytes.clone())), Default::default());
    let mut format = symphonia::default::get_probe()
        .probe(&hint, source, FormatOptions::default(), limits)
        .map_err(|_| DAMAGED)?;
    let track = format.default_track(TrackType::Audio).ok_or(DAMAGED)?;
    let id = track.id;
    let params = track.codec_params.as_ref().and_then(|p| p.audio());
    let params = params.ok_or(DAMAGED)?;
    let as_it_is = match params.codec {
        CODEC_ID_MP3 => Some("mp3"),
        // Vorbis in anything but an .ogg isn't one for the game.
        CODEC_ID_VORBIS if bytes.starts_with(b"OggS") => Some("ogg"),
        _ => None,
    };
    let mut decoder = symphonia::default::get_codecs()
        .make_audio_decoder(params, &AudioDecoderOptions::default())
        .map_err(|_| "The radio can't read this file. The shop it came from may have locked it.")?;
    let (mut meter, mut encoder) = (None, None);
    let (mut shape, mut frames) = ((0, 0), 0u64);
    let (mut good, mut bad) = (0u32, 0u32);
    // An .mp3 without what stands around its pieces: titles, pictures, and whatever else.
    let mut bare: Vec<u8> = vec![];
    let mut samples: Vec<f32> = vec![];
    loop {
        if halted() {
            return Err(STOPPED.into());
        }
        let packet = match format.next_packet() {
            Ok(Some(packet)) => packet,
            Ok(None) => break,
            // Many real files end in the middle of a piece.
            Err(_) if good > 0 => break,
            Err(_) => return Err(DAMAGED.into()),
        };
        if packet.track_id != id {
            continue;
        }
        let sound = match decoder.decode(&packet) {
            Ok(sound) => sound,
            Err(Error::DecodeError(_) | Error::IoError(_)) => {
                bad += 1;
                continue;
            }
            Err(_) => return Err(DAMAGED.into()),
        };
        good += 1;
        if as_it_is == Some("mp3") {
            bare.extend_from_slice(&packet.data);
        }
        let spec = sound.spec();
        let now = (spec.rate(), spec.channels().count());
        if frames == 0 {
            shape = now;
            if !(8_000..=192_000).contains(&now.0) || !(1..=8).contains(&now.1) {
                return Err(DAMAGED.into());
            }
        } else if now != shape {
            // Such as one song behind another in the same file. The game can't change over.
            return Err(
                "This file changes its kind of sound in the middle. Save it again as .mp3 or .ogg."
                    .into(),
            );
        }
        sound.copy_to_vec_interleaved(&mut samples);
        frames += sound.frames() as u64;
        if frames as f64 / f64::from(shape.0) > MOST_SECONDS {
            return Err("This is longer than an hour. Cut it into songs first.".into());
        }
        let channels = shape.1.min(2);
        if shape.1 > 2 {
            samples = to_two(&samples, shape.1);
        }
        // A hostile file can hold numbers that aren't any.
        for s in &mut samples {
            *s = if s.is_finite() {
                s.clamp(-1.0, 1.0)
            } else {
                0.0
            };
        }
        meter
            .get_or_insert_with(|| Meter::new(shape.0, channels))
            .hear(&samples);
        if as_it_is.is_none() {
            let whole = samples.iter().map(|s| (s * 32767.0).round() as i16);
            encoder
                .get_or_insert_with(|| Encoder::new(shape.0, channels))
                .add(whole);
        }
    }
    taken.seconds = frames as f64 / f64::from(shape.0.max(1));
    if bad > good / 10 {
        return Err(DAMAGED.into());
    }
    if taken.seconds < LEAST_SECONDS {
        return Err("This is shorter than a second.".into());
    }
    taken.seconds = (taken.seconds * 10.0).round() / 10.0;
    if let Some(meter) = meter {
        (taken.gain, taken.shape) = (meter.gain(), meter.shape());
    }
    read_about(&mut *format, &mut taken);
    (taken.kind, taken.data) = match (as_it_is, encoder) {
        (Some(_), _) if shape.1 > 2 => {
            return Err("The game can only play songs in stereo or mono.".into())
        }
        (Some("mp3"), _) => ("mp3", bare),
        (Some(kind), _) => (kind, bytes.to_vec()),
        (None, Some(encoder)) => ("qoa", encoder.finish()),
        _ => return Err(DAMAGED.into()),
    };
    if taken.data.len() > MOST_KEPT {
        return Err("This is too long for this kind of file. Save it as .mp3 or .ogg.".into());
    }
    Ok(taken)
}

/// What this program packed before, or another one.
fn from_qoa(bytes: &[u8], mut taken: Taken, halted: &dyn Fn() -> bool) -> Result<Taken> {
    let (mut meter, mut shape, mut count) = (None, (0, 0), 0u64);
    for frame in qoa::frames(bytes) {
        let frame = frame.ok_or(DAMAGED)?;
        if halted() {
            return Err(STOPPED.into());
        }
        let now = (frame.rate, frame.channels);
        if count == 0 {
            shape = now;
        }
        if now != shape || !(8_000..=192_000).contains(&now.0) || now.1 > 2 {
            return Err(DAMAGED.into());
        }
        count += (frame.samples.len() / now.1) as u64;
        let samples: Vec<f32> = frame
            .samples
            .iter()
            .map(|s| f32::from(*s) / 32768.0)
            .collect();
        meter
            .get_or_insert_with(|| Meter::new(now.0, now.1))
            .hear(&samples);
    }
    taken.seconds = (count as f64 / f64::from(shape.0.max(1)) * 10.0).round() / 10.0;
    if !(LEAST_SECONDS..=MOST_SECONDS).contains(&taken.seconds) || bytes.len() > MOST_KEPT {
        return Err(DAMAGED.into());
    }
    if let Some(meter) = meter {
        (taken.gain, taken.shape) = (meter.gain(), meter.shape());
    }
    (taken.kind, taken.data) = ("qoa", bytes.to_vec());
    Ok(taken)
}

/// Longer songs are only heard in mono and at half the rate. The window needs twice as much memory as this.
const LONG: usize = 10 * 60 * 44_100 * 2;

/// Any song of ours as a plain .wav, for listening in the window.
pub fn to_wav(bytes: Vec<u8>) -> Result<Vec<u8>> {
    let (mut samples, mut shape): (Vec<i16>, _) = (vec![], (0, 0));
    if bytes.starts_with(b"qoaf") {
        for frame in qoa::frames(&bytes) {
            let frame = frame.ok_or(DAMAGED)?;
            shape = (frame.rate, frame.channels);
            samples.extend(frame.samples);
        }
    } else {
        let source = MediaSourceStream::new(Box::new(Cursor::new(bytes)), Default::default());
        let probe = symphonia::default::get_probe();
        let format = probe.probe(&Hint::new(), source, Default::default(), Default::default());
        let mut format = format.map_err(|_| DAMAGED)?;
        let track = format.default_track(TrackType::Audio).ok_or(DAMAGED)?;
        let params = track
            .codec_params
            .as_ref()
            .and_then(|p| p.audio())
            .ok_or(DAMAGED)?;
        let decoder =
            symphonia::default::get_codecs().make_audio_decoder(params, &Default::default());
        let mut decoder = decoder.map_err(|_| DAMAGED)?;
        let mut part: Vec<i16> = vec![];
        while let Ok(Some(packet)) = format.next_packet() {
            if let Ok(sound) = decoder.decode(&packet) {
                shape = (sound.spec().rate(), sound.spec().channels().count());
                sound.copy_to_vec_interleaved(&mut part);
                samples.extend(&part);
            }
        }
    }
    if samples.is_empty() {
        return Err(DAMAGED.into());
    }
    if samples.len() > LONG {
        let sum = |s: &[i16]| s.iter().map(|s| i64::from(*s)).sum::<i64>() / s.len() as i64;
        samples = samples.chunks(shape.1 * 2).map(|s| sum(s) as i16).collect();
        shape = (shape.0 / 2, 1);
    }
    let (rate, channels) = (shape.0, shape.1 as u32);
    let size = samples.len() as u32 * 2;
    let mut out = Vec::with_capacity(samples.len() * 2 + 44);
    out.extend(b"RIFF");
    out.extend((size + 36).to_le_bytes());
    out.extend(b"WAVEfmt \x10\0\0\0\x01\0");
    out.extend((channels as u16).to_le_bytes());
    out.extend(rate.to_le_bytes());
    out.extend((rate * channels * 2).to_le_bytes());
    out.extend((channels as u16 * 2).to_le_bytes());
    out.extend(b"\x10\0data");
    out.extend(size.to_le_bytes());
    out.extend(samples.iter().flat_map(|s| s.to_le_bytes()));
    Ok(out)
}

pub fn id_of(bytes: &[u8]) -> String {
    let hash = Sha256::digest(bytes);
    hash.iter().take(8).map(|b| format!("{b:02x}")).collect()
}

/// Left and right as they are, and whatever else there is in both.
fn to_two(samples: &[f32], channels: usize) -> Vec<f32> {
    let two = |frame: &[f32]| {
        let rest: f32 = frame[2..].iter().sum::<f32>() * 0.5;
        [(frame[0] + rest) * 0.7, (frame[1] + rest) * 0.7]
    };
    samples.chunks_exact(channels).flat_map(two).collect()
}

fn read_about(format: &mut dyn FormatReader, taken: &mut Taken) {
    let mut log = format.metadata();
    while let Some(old) = log.pop() {
        read_revision(&old, taken);
    }
    if let Some(now) = log.current() {
        read_revision(now, taken);
    }
}

fn read_revision(now: &MetadataRevision, taken: &mut Taken) {
    let tracks = now.per_track.iter().map(|t| &t.metadata);
    for about in std::iter::once(&now.media).chain(tracks) {
        for tag in about.tags.iter().filter_map(|t| t.std.as_ref()) {
            let (place, text) = match tag {
                StandardTag::TrackTitle(t) => (&mut taken.title, t),
                StandardTag::Artist(t) => (&mut taken.artist, t),
                StandardTag::Album(t) => (&mut taken.album, t),
                _ => continue,
            };
            if place.is_empty() {
                *place = one_line(text, MOST_TITLE);
            }
        }
        let front = |v: &&_| {
            let v: &symphonia::core::meta::Visual = v;
            v.usage == Some(StandardVisualKey::FrontCover)
        };
        let picture = about.visuals.iter().find(front).or(about.visuals.first());
        if let (None, Some(picture)) = (&taken.cover, picture) {
            taken.cover = cover(&picture.data);
        }
    }
}

/// Many albums have their cover as a file beside the songs.
fn cover_beside(folder: &Path) -> Option<Vec<u8>> {
    let names = ["cover", "folder", "front"];
    let names = names
        .iter()
        .flat_map(|n| [format!("{n}.jpg"), format!("{n}.png")]);
    let small = |f: &PathBuf| fs::metadata(f).is_ok_and(|m| m.len() <= MOST_PICTURE as u64);
    let mut files = names.map(|n| folder.join(n)).filter(small);
    files.find_map(|f| cover(&fs::read(f).ok()?))
}

/// A small square of our own from a picture that can be anything.
pub fn cover(bytes: &[u8]) -> Option<Vec<u8>> {
    if bytes.len() > MOST_PICTURE {
        return None;
    }
    let mut reader = ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()
        .ok()?;
    let mut limits = Limits::default();
    limits.max_image_width = Some(8000);
    limits.max_image_height = Some(8000);
    limits.max_alloc = Some(256 * 1024 * 1024);
    reader.limits(limits);
    let picture = reader.decode().ok()?;
    let side = picture.width().min(picture.height());
    let (x, y) = ((picture.width() - side) / 2, (picture.height() - side) / 2);
    let size = side.min(COVER);
    // Rough first, because the good way takes long for a large picture.
    let square = picture
        .crop_imm(x, y, side, side)
        .thumbnail(size * 2, size * 2);
    let small = square
        .resize_exact(size, size, FilterType::Triangle)
        .to_rgb8();
    let mut out = vec![];
    small.write_with_encoder(PngEncoder::new(&mut out)).ok()?;
    Some(out)
}

/// One line without hidden letters. When this moves into the core, `text::one_line` does it.
pub fn one_line(text: &str, longest: usize) -> String {
    let hidden = |c: char| {
        c.is_control()
            || matches!(c, '\u{ad}' | '\u{61c}' | '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}'
                | '\u{2060}'..='\u{206f}' | '\u{feff}' | '\u{e0000}'..='\u{e007f}')
    };
    let space = |c: char| if c.is_whitespace() { ' ' } else { c };
    let text: String = text.chars().map(space).filter(|c| !hidden(*c)).collect();
    let text = text.split_whitespace().collect::<Vec<_>>().join(" ");
    let text: String = text.chars().take(longest).collect();
    text.trim_end().into()
}
