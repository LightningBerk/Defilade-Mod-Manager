//! Writes what the game would get: `-- <file> <folder>`
use std::sync::{atomic::AtomicBool, Arc};

fn main() {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    let stop = Arc::new(AtomicBool::new(false));
    let t = dmm_music::take_in::from_file(args[0].as_ref(), &stop).unwrap();
    let to = std::path::Path::new(&args[1]).join(format!("{}.{}", t.title, t.kind));
    std::fs::write(&to, t.data).unwrap();
    println!("{} {} {}", to.display(), t.seconds, t.gain);
}
