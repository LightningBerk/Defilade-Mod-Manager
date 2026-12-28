//! Puts the mod inspector and Load now into a made-up game folder and tells it about the mods there, for
//! `dev/inspector/run.sh`. Don't use it on the real game: nothing takes the helpers out again.
//!
//! cargo run -p dmm-core --example tell_inspector -- <game folder>

use dmm_core::{check::Trusted, game::Game, inspector, live};
use std::path::Path;

fn main() {
    let dir = std::env::args().nth(1).expect("give a game folder");
    let game = Game::at(Path::new(&dir)).expect("not a Defilade folder");
    live::prepare(&game).unwrap();
    inspector::prepare(&game).unwrap();
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH);
    inspector::tell(&game, &Trusted::default(), None, now.unwrap().as_secs()).unwrap();
}
