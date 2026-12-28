//! Tells the running game whether this manager is the newest one. See `dmm_core::fresh`.

use crate::{find_game, read_settings};
use dmm_core::{fresh::Watch, manager};
use std::time::Duration;
use tauri::{AppHandle, Emitter};

const VERSION: &str = env!("CARGO_PKG_VERSION");

/// For as long as this program runs, also while the window is hidden during a game.
pub fn watch(app: AppHandle) {
    std::thread::spawn(move || {
        let mut watch = Watch::default();
        loop {
            std::thread::sleep(Duration::from_secs(2));
            let settings = read_settings(&app);
            if !settings.multiplayer_mods {
                continue;
            }
            if let Some(game) = find_game(&app) {
                // It says "unsure" in the game by itself if nothing arrives there.
                let _ = watch.look(&game, VERSION, settings.check_updates, || {
                    let answer = ask();
                    // The window looked when it opened. The game sends people there for the button (way.js).
                    if let Some(answer) = answer.as_ref().ok().filter(|a| !a.newer.is_empty()) {
                        let _ = app.emit("manager-newer", answer);
                    }
                    answer
                });
            }
        }
    });
}

fn ask() -> dmm_core::Result<manager::Answer> {
    // `dev/first` runs without a connection. Versions for players have no label, and ask in any case.
    if VERSION.contains("-test") {
        if let Ok(mut newer) = std::env::var("DMM_TEST_NEWER") {
            // "@file": what is in there at the moment, so that an update can come out meanwhile.
            if let Some(file) = newer.strip_prefix('@') {
                newer = std::fs::read_to_string(file).map_err(|e| e.to_string())?;
            }
            let none = newer.is_empty();
            let answer = manager::Answer::made_up((!none).then_some(newer.as_str()));
            return answer.ok_or_else(|| "Made up: no answer".into());
        }
    }
    manager::check(VERSION)
}
