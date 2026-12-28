//! Looks through sound files and says what would become of them, in a release build:
//! `cargo run --release -p dmm-music --example try_songs -- <file>...`
use std::sync::{atomic::AtomicBool, Arc};

fn main() {
    let stop = Arc::new(AtomicBool::new(false));
    for path in std::env::args_os().skip(1) {
        let from = std::time::Instant::now();
        let found = dmm_music::take_in::from_file(path.as_ref(), &stop);
        let name = std::path::Path::new(&path).file_name().unwrap_or_default();
        print!(
            "{:<22} {:>5} ms  ",
            name.to_string_lossy(),
            from.elapsed().as_millis()
        );
        match found {
            Ok(t) => println!(
                "{} {:>5} KB {:>6}s {:>5} dB  \"{}\" by \"{}\" on \"{}\" cover {:?}",
                t.kind,
                t.data.len() / 1024,
                t.seconds,
                t.gain,
                t.title,
                t.artist,
                t.album,
                t.cover.map(|c| c.len())
            ),
            Err(why) => println!("no: {why}"),
        }
    }
}
