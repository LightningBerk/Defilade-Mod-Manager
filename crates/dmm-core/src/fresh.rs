//! Whether this is the newest manager, for the helper in the game. Mods in agreed lobbies and Modded
//! Multiplayer rest without a check from the last hour that says so (the user's wish, December 2026):
//! what decides about everybody's mods should be the same and the newest at all of them. So here
//! "couldn't be checked" counts like "an update is out", unlike everywhere else in this app.
//!
//! It helps people with an honest copy. Whoever changes theirs can write anything into this file.

use crate::{game::Game, lobby, manager::Answer, write_json, Result};
use serde_json::{json, Value};
use std::{
    fs,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

/// Beside the helper's scripts. `lobby/fresh.gd` reads it.
pub(crate) const FILE: &str = "manager.json";
/// The helper leaves this when the player presses "Try again".
pub(crate) const AGAIN: &str = "again.json";
/// The same in every copy that was built from the same source, on every system.
pub const PRINT: &str = env!("DMM_SOURCE_PRINT");

const EVERY: Duration = Duration::from_secs(20 * 60);
/// After a check that got no answer.
const SOON: Duration = Duration::from_secs(2 * 60);
/// However often somebody presses the button.
const LEAST: Duration = Duration::from_secs(5);
/// After three presses. GitHub answers one address about 60 times an hour, and others may share it.
const LATER: Duration = Duration::from_secs(60);
const PRESSES: u32 = 3;
/// Looks in a row that find our files changed, before anybody hears of it: one may come while a virus
/// scanner holds a file.
const CHANGED: u32 = 3;
/// So long a check counts. `fresh.gd` has the same, in case this program is gone.
const SITES: usize = if cfg!(feature = "github") { 2 } else { 1 };
const COUNTS: Duration = Duration::from_secs(60 * 60);

/// What this program found out since it was started. Nothing of it is kept for the next time.
#[derive(Default)]
pub struct Watch {
    asked: Option<Instant>,
    failed: bool,
    /// When a check last said that nothing newer is out: for us, and for the file.
    good: Option<(Instant, u64)>,
    newer: Option<Value>,
    presses: u32,
    changed: u32,
    wrote: Value,
}

impl Watch {
    /// Every few seconds. Does nothing while the helper isn't in the game's folder. `allowed`: whether
    /// the player lets the manager look for updates.
    pub fn look(
        &mut self,
        game: &Game,
        version: &str,
        allowed: bool,
        ask: impl FnOnce() -> Result<Answer>,
    ) -> Result<()> {
        let Some(dir) = lobby::folder(game).filter(|d| d.join("mod.json").is_file()) else {
            self.wrote = Value::Null;
            return Ok(());
        };
        let again = fs::remove_file(dir.join(AGAIN)).is_ok();
        let now = Instant::now();
        if !allowed {
            // Turned on again, it is asked at once.
            *self = Watch {
                wrote: self.wrote.take(),
                ..Watch::default()
            };
        } else if self.is_due(now, again) {
            if self.good.is_none() && self.newer.is_none() {
                self.write(&dir, version, "checking")?;
            }
            self.asked = Some(now);
            self.presses = if again { self.presses + 1 } else { 0 };
            self.hear(ask());
        }
        let state = if !allowed {
            "off"
        } else if self.newer.is_some() {
            "old"
        } else if self.good.is_some_and(|(then, _)| then.elapsed() < COUNTS) {
            "ok"
        } else {
            "unsure"
        };
        let _alone = lobby::alone();
        // Gone meanwhile, because the game was closed.
        if !dir.join("mod.json").is_file() {
            return Ok(());
        }
        self.changed = if lobby::has_our_scripts(&dir) {
            0
        } else {
            self.changed + 1
        };
        let changed = self.changed >= CHANGED;
        self.write(&dir, version, if changed { "changed" } else { state })
    }

    fn is_due(&self, now: Instant, again: bool) -> bool {
        let Some(asked) = self.asked else {
            return true;
        };
        let wait = match (again, self.failed) {
            (true, _) if self.presses < PRESSES => LEAST,
            (true, _) => LATER,
            (_, true) => SOON,
            _ => EVERY,
        };
        now.duration_since(asked) >= wait
    }

    fn hear(&mut self, answer: Result<Answer>) {
        // One of the sites has to answer. GitHub sometimes doesn't, when many people share an address.
        let newer = answer.as_ref().ok().and_then(|a| a.newer.first());
        self.failed = answer.as_ref().map_or(true, |a| a.failed.len() >= SITES);
        if let Some(newer) = newer {
            self.newer = Some(json!({
                "version": newer.version.to_string(),
                "site": newer.site,
                "button": newer.can_install,
                "steps": answer.as_ref().is_ok_and(|a| a.by_hand.is_some()),
            }));
            self.good = None;
        } else if !self.failed
            && (self.newer.is_none() || answer.is_ok_and(|a| a.failed.is_empty()))
        {
            // What only one site knew stays known until that one says otherwise.
            self.newer = None;
            let time = SystemTime::now().duration_since(UNIX_EPOCH);
            self.good = Some((Instant::now(), time.map_or(0, |t| t.as_secs())));
        }
    }

    fn write(&mut self, dir: &std::path::Path, version: &str, state: &str) -> Result<()> {
        let file = dir.join(FILE);
        let now = json!({
            "format": 1,
            "state": state,
            "version": version,
            "print": PRINT,
            "checked": self.good.map_or(0, |(_, time)| time),
            "newer": self.newer,
        });
        if now == self.wrote && file.is_file() {
            return Ok(());
        }
        write_json(&file, &now, "Could not tell the game about updates")?;
        self.wrote = now;
        Ok(())
    }
}

/// For tries without a connection: says that this version is the newest, as of now.
pub fn pretend(game: &Game, version: &str) -> Result<()> {
    let answer = Answer {
        newer: vec![],
        failed: vec![],
        by_hand: None,
    };
    Watch::default().look(game, version, true, || Ok(answer))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::manager::{Newer, Site};
    use std::path::Path;

    fn state(dir: &Path) -> String {
        let file = dir.join("mods/dmm_lobby").join(FILE);
        let said: Value = serde_json::from_str(&fs::read_to_string(file).unwrap()).unwrap();
        said["state"].as_str().unwrap().to_string()
    }

    fn game(dir: &Path) -> Game {
        for name in ["Defilade.exe", "Defilade.pck"] {
            fs::write(dir.join(name), "").unwrap();
        }
        Game::at(dir).unwrap()
    }

    fn answer(newer: Option<&str>, failed: bool) -> Result<Answer> {
        let all = [
            Site::Nexus,
            #[cfg(feature = "github")]
            Site::GitHub,
        ];
        let newer = newer.map(|v| Newer {
            site: Site::Nexus,
            version: v.parse().unwrap(),
            can_install: false,
        });
        Ok(Answer {
            newer: newer.into_iter().collect(),
            failed: if failed { all.to_vec() } else { vec![] },
            by_hand: None,
        })
    }

    #[test]
    fn only_a_check_that_got_through_opens_lobbies() {
        let dir = tempfile::tempdir().unwrap();
        let game = game(dir.path());
        let mut watch = Watch::default();
        let never = || -> Result<Answer> { panic!("asked although it isn't time") };
        // Without a game nothing is asked.
        watch.look(&game, "0.6.2", true, never).unwrap();
        lobby::prepare(&game).unwrap();
        watch
            .look(&game, "0.6.2", true, || answer(None, true))
            .unwrap();
        assert_eq!(state(dir.path()), "unsure");
        watch.look(&game, "0.6.2", true, never).unwrap();
        // The button, but not as fast as somebody can press it.
        let again = dir.path().join("mods/dmm_lobby").join(AGAIN);
        fs::write(&again, "{}").unwrap();
        watch.look(&game, "0.6.2", true, never).unwrap();
        assert!(!again.exists());
        watch.asked = None;
        watch
            .look(&game, "0.6.2", true, || answer(None, false))
            .unwrap();
        assert_eq!(state(dir.path()), "ok");
        // One hiccup shuts nothing.
        watch.asked = None;
        watch
            .look(&game, "0.6.2", true, || Err("no net".into()))
            .unwrap();
        assert_eq!(state(dir.path()), "ok");
        watch.asked = None;
        watch
            .look(&game, "0.6.2", true, || answer(Some("0.6.3"), false))
            .unwrap();
        assert_eq!(state(dir.path()), "old");
        // Pulling the plug afterwards doesn't help.
        watch.asked = None;
        watch
            .look(&game, "0.6.2", true, || answer(None, true))
            .unwrap();
        assert_eq!(state(dir.path()), "old");
        // A release that was taken back doesn't lock anybody out.
        watch.asked = None;
        watch
            .look(&game, "0.6.2", true, || answer(None, false))
            .unwrap();
        assert_eq!(state(dir.path()), "ok");
        watch.look(&game, "0.6.2", false, never).unwrap();
        assert_eq!(state(dir.path()), "off");
        watch
            .look(&game, "0.6.2", true, || answer(None, false))
            .unwrap();
        assert_eq!(state(dir.path()), "ok");
    }

    #[test]
    fn notices_changed_helper_files() {
        let dir = tempfile::tempdir().unwrap();
        let game = game(dir.path());
        lobby::prepare(&game).unwrap();
        pretend(&game, "0.6.2").unwrap();
        assert_eq!(state(dir.path()), "ok");
        // Our own files there aren't a change.
        assert!(lobby::is_ours(&dir.path().join("mods/dmm_lobby")));
        // Neither is what Windows leaves in a folder that somebody looked at.
        fs::write(dir.path().join("mods/dmm_lobby/desktop.ini"), "").unwrap();
        let mut watch = Watch::default();
        let good = || answer(None, false);
        for _ in 0..4 {
            watch.look(&game, "0.6.2", true, good).unwrap();
            assert_eq!(state(dir.path()), "ok");
        }
        let script = dir.path().join("mods/dmm_lobby/consent.gd");
        fs::write(&script, fs::read_to_string(&script).unwrap() + "\n# more").unwrap();
        for said in ["ok", "ok", "changed"] {
            watch.look(&game, "0.6.2", true, good).unwrap();
            assert_eq!(state(dir.path()), said);
        }
    }

    #[test]
    fn the_print_is_short_enough_for_a_lobby() {
        assert_eq!(PRINT.len(), 16);
        assert!(PRINT.bytes().all(|b| b.is_ascii_hexdigit()));
    }
}
