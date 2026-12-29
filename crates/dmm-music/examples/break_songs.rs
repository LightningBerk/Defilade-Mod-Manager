//! Damages sound files at random and looks whether reading them fails cleanly:
//! `cargo run --release -p dmm-music --example break_songs -- <seconds> <file>...`
//! Small files of a few seconds are best. Run it with little memory (`ulimit -v`), because a
//! file that asks for too much is what this looks for.
use std::sync::{atomic::AtomicBool, Arc};
use std::time::{Duration, Instant};

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (seconds, files) = args.split_first().expect("give seconds and files");
    let end = Instant::now() + Duration::from_secs(seconds.parse().expect("a number"));
    let files: Vec<_> = files
        .iter()
        .map(|f| (f, std::fs::read(f).unwrap()))
        .collect();
    let dir = std::env::temp_dir().join(format!("break-songs-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let mut seed = std::process::id() as u64 * 7919 + 1;
    let mut next = |most: usize| {
        seed ^= seed << 13;
        seed ^= seed >> 7;
        seed ^= seed << 17;
        (seed % most.max(1) as u64) as usize
    };
    let (mut tries, mut good, mut heard, mut slowest) = (0, 0, 0, Duration::ZERO);
    while Instant::now() < end {
        let (name, whole) = &files[next(files.len())];
        let mut bytes = whole.clone();
        // Half of the damage at the start, where files say what they are.
        let near = if next(2) == 0 {
            4096.min(bytes.len())
        } else {
            bytes.len()
        };
        for _ in 0..1 + next(12) {
            let at = next(near.min(bytes.len()));
            match next(5) {
                0 => bytes[at] = next(256) as u8,
                1 => bytes[at] = 255,
                2 => bytes[at] ^= 1 << next(8),
                3 => (at..(at + 4).min(bytes.len())).for_each(|i| bytes[i] = [0, 255][at % 2]),
                _ => {
                    let to = (at + next(2000)).min(bytes.len());
                    let part = bytes[at..to].to_vec();
                    bytes.splice(at..at, part);
                }
            }
        }
        if next(8) == 0 {
            bytes.truncate(1 + next(bytes.len()));
        }
        let ending = name.rsplit('.').next().unwrap();
        let file = dir.join(format!("broken.{ending}"));
        std::fs::write(&file, &bytes).unwrap();
        let from = Instant::now();
        let found = dmm_music::take_in::from_file(&file, &Arc::new(AtomicBool::new(false)));
        // What is kept has to be heard in the window, too, or named as damaged.
        if let Ok(song) = &found {
            heard += usize::from(dmm_music::take_in::to_wav(song.data.clone()).is_ok());
        }
        let took = from.elapsed();
        if took > slowest.max(Duration::from_millis(500)) {
            println!(
                "{took:?} for one of {name}: {:?}",
                found.as_ref().map(|t| t.seconds)
            );
            let _ = std::fs::copy(&file, format!("/tmp/slow-{tries}.{ending}"));
        }
        slowest = slowest.max(took);
        tries += 1;
        good += usize::from(found.is_ok());
    }
    let _ = std::fs::remove_dir_all(dir);
    println!("{tries} tries, {good} still a song, {heard} of them heard here, slowest {slowest:?}");
}
