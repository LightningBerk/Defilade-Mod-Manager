//! Short tags that tell players how a mod is limited: in online matches, and in solo battles.
//!
//! They inform and never stop anybody. What the author says in `mod.json` counts first. Where
//! nobody has said anything, the tag says so, because not finding a limit proves nothing.
//! A mod with scenarios for The Scenario Box, or a station for Defilade - Radio, has a tag that
//! says so.
//! What an agreed lobby can do about a limit is added outside of this file.

use crate::{
    game::{Build, Game},
    mods::{self, read_json, Mod},
    online::{Answer, Record, Why},
    order::Key,
    scenarios::Addon,
    settings::{self, BattleProcess},
    stations::{self, Station},
};
use serde::Serialize;
use serde_json::Value;
use std::sync::Arc;

/// In a mod's `mod.json`: who needs the mod in an online match, `visual`, `host`, `everyone` or
/// `never`.
const ONLINE: &str = "lobby_mods";
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum About {
    /// It brings scenarios for The Scenario Box.
    Addon,
    /// It brings a station for Defilade - Radio.
    Station,
    Online,
    Battle,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Tag {
    pub about: About,
    pub label: &'static str,
    pub text: String,
    /// What can be done about the limit.
    pub more: Option<More>,
    /// False if nobody has said it, or it couldn't be found out.
    pub sure: bool,
    /// Shown beside the mod's name, not only in its details.
    pub listed: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct More {
    pub title: &'static str,
    pub text: &'static str,
    /// The limit can be lifted.
    pub open: bool,
}

#[derive(Debug, Serialize)]
pub struct Tagged {
    #[serde(flatten)]
    pub key: Key,
    pub tags: Vec<Tag>,
}

/// `found` is what `online::all` knows about the installed mods.
pub fn all(game: &Game, found: &[(Mod, Arc<Record>)]) -> Vec<Tagged> {
    let battles = Battles::read(game);
    let loads = found.iter().filter(|(m, _)| m.problem.is_none());
    let tagged = loads.map(|(m, record)| {
        let dir = mods::path_of(game, m);
        let manifest = read_json(&dir.join("mod.json")).unwrap_or_default();
        let mut tags: Vec<_> = m.addon.iter().map(addon).collect();
        // One that Radio can't use brings nothing.
        tags.extend(stations::station(&dir).ok().flatten().map(station));
        tags.push(online(&manifest, record));
        tags.extend(battles.as_ref().map(|b| b.tag(&m.id, &manifest)));
        let key = Key::of(m);
        Tagged { key, tags }
    });
    tagged.collect()
}

fn addon(addon: &Addon) -> Tag {
    let what = match addon.scenarios {
        1 => "a scenario".into(),
        n => format!("{n} scenarios"),
    };
    Tag {
        about: About::Addon,
        label: "Scenario Box addon",
        text: format!("Adds {what} to The Scenario Box, which it needs. In the game, they are under Scenarios."),
        more: None,
        sure: true,
        listed: true,
    }
}

fn station(station: Station) -> Tag {
    let songs = match station.songs {
        1 => "one song".into(),
        n => format!("{n} songs"),
    };
    let what = match station.name.as_str() {
        "" => format!("a station with {songs}"),
        name => format!("the station \"{name}\" with {songs}"),
    };
    Tag {
        about: About::Station,
        label: "Radio station",
        text: format!("Adds {what} to Defilade - Radio, which it needs. In the game, it has a place of its own on the dial."),
        more: None,
        sure: true,
        listed: true,
    }
}

fn online(manifest: &Value, record: &Record) -> Tag {
    let tag = |label, text: &str, sure, listed| Tag {
        about: About::Online,
        label,
        text: text.into(),
        more: None,
        sure,
        listed,
    };
    // The same words as in the game's lobby.
    let said = match manifest[ONLINE].as_str() {
        Some("never") => {
            let text = "Its author keeps it out of online matches.";
            return tag("Not for online", text, true, true);
        }
        Some("visual") => Some((
            "Visual",
            "Only changes the picture or sound on the PC that has it.",
        )),
        Some("host") => Some((
            "Host only",
            "Online, only the PC that hosts the match needs it.",
        )),
        Some("everyone") => Some((
            "Needed by everyone",
            "Online, it works only if every player has the same version.",
        )),
        _ => None,
    };
    let asks = record.answer == Answer::Asks;
    match said {
        Some((label, text)) if asks => {
            let text = format!("{text} It also checks whether a match is online, so all or part of it may switch off there.");
            tag(label, &text, true, true)
        }
        Some((label, text)) => tag(label, text, true, true),
        // Scripts don't tell how much of itself a mod holds back.
        None if asks => tag(
            "Limited online",
            "This mod checks whether a match is online. Mods do that to switch off all or part of themselves there, so it may do less than in single player.",
            true,
            true,
        ),
        None if record.answer == Answer::CantTell => {
            let text = format!("The manager can't tell whether this mod holds back in online matches, because {}.", unread(record));
            tag(UNKNOWN, &text, false, true)
        }
        // Not a word that sounds like a promise: a mod without the question may well break there.
        None => tag(
            UNKNOWN,
            "Its author hasn't said how it behaves in online matches, and the manager found no sign that it holds back there. That doesn't mean it works online.",
            false,
            false,
        ),
    }
}

const UNKNOWN: &str = "Online: not known";

fn unread(record: &Record) -> String {
    let Some(first) = record.unread.first() else {
        return "its scripts ask in a way the manager can't follow".into();
    };
    let more = match record.unread.len() - 1 {
        0 => String::new(),
        n => format!(", and {n} more"),
    };
    let why = match first.why {
        Why::Packed => "is packed",
        Why::Program => "is a program file",
        Why::TooLarge => "is too large",
        Why::Unreadable => "can't be read",
    };
    format!(
        "it can't look inside all of its files: {} {why}{more}",
        first.file
    )
}

/// What decides whether a solo battle gets a process of its own, as DefiladeSE 1.3.0 does it.
struct Battles {
    said: settings::Battles,
    /// One mod can keep every solo battle in one process.
    each_counts: bool,
}

impl Battles {
    /// Nothing before DefiladeSE 1.3.0, which always uses one process with mods.
    fn read(game: &Game) -> Option<Battles> {
        let said = settings::Battles::read(game)?;
        // Defilade itself always uses one process on Mac.
        let each_counts = said.choice == BattleProcess::Auto && game.build != Build::Mac;
        Some(Battles { said, each_counts })
    }

    fn tag(&self, id: &str, manifest: &Value) -> Tag {
        let chosen = self.said.chosen(id);
        let author = mods::both(&manifest[mods::BATTLE_PROCESS]);
        let works = chosen.or(author).unwrap_or(false);
        let text = match (chosen, author) {
            (Some(true), _) => "You chose in DefiladeSE's F9 menu that this mod may run while a solo battle has a process of its own.",
            (Some(false), _) => "You chose one process for this mod in DefiladeSE's F9 menu. While it is on, all your solo battles run that way, and big ones can run less smoothly.",
            (None, Some(true)) => "Its author says it also works when Defilade runs a solo battle in a process of its own, which makes big battles smoother.",
            (None, Some(false)) => "While this mod is on, all your solo battles run in one process, because its author says it needs that. Big battles can run less smoothly.",
            (None, None) => "While this mod is on, all your solo battles run in one process, because its author hasn't said whether it works with two. Big battles can run less smoothly.",
        };
        let text = match self.each_counts {
            true => text,
            // The player's choice for all battles, or the system, decides.
            false if works => "It may run while a solo battle has a process of its own. For now that makes no difference, because your solo battles don't depend on the mods you use.",
            false => "It counts as a mod for solo battles in one process. For now that makes no difference, because your solo battles don't depend on the mods you use.",
        };
        let more = More {
            title: "You can override this",
            text: "In DefiladeSE's F9 menu, under Mods & Settings, set the mod's Battle Process to Two Processes. Parts of the mod may then not work.",
            open: true,
        };
        Tag {
            about: About::Battle,
            label: if works {
                "Two processes"
            } else {
                "One process"
            },
            text: text.into(),
            more: (!works && self.each_counts).then_some(more),
            sure: chosen.or(author).is_some(),
            listed: !works && self.each_counts,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        mods::tests::{add, game},
        online, write_json,
    };
    use serde_json::json;
    use std::fs;

    const ASKS: &str = "extends Node\nvar _api\nfunc _mod_init(api):\n\t_api = api\nfunc _process(_d):\n\tif _api.is_online_mp():\n\t\treturn\n";

    fn put(g: &Game, id: &str, script: &str, says: Value) {
        let dir = g.mod_roots[0].join(id);
        add(&g.mod_roots[0], id, "");
        fs::write(dir.join("main.gd"), script).unwrap();
        let mut manifest = read_json(&dir.join("mod.json")).unwrap();
        for (key, value) in says.as_object().unwrap() {
            manifest[key] = value.clone();
        }
        write_json(&dir.join("mod.json"), &manifest, "x").unwrap();
    }

    fn tag(g: &Game, id: &str, about: About) -> Option<Tag> {
        let all = all(g, &online::all(g));
        let mine = all.into_iter().find(|t| t.key.entry == id).unwrap();
        mine.tags.into_iter().find(|t| t.about == about)
    }

    fn extender(g: &Game, version: &str) {
        let core = g.mod_roots[0].join("DefiladeSE/core");
        fs::create_dir_all(&core).unwrap();
        let text = format!("const SE_VERSION := \"{version}\"\n");
        fs::write(core.join("DefiladeSE.gd"), text).unwrap();
    }

    #[test]
    fn says_how_a_mod_is_limited_online() {
        let t = tempfile::tempdir().unwrap();
        let g = game(t.path());
        let quiet = "extends Node\n";
        put(&g, "asks", ASKS, json!({}));
        put(&g, "quiet", quiet, json!({}));
        put(&g, "never", quiet, json!({ONLINE: "never"}));
        put(&g, "host", ASKS, json!({ONLINE: "host"}));
        put(&g, "odd", quiet, json!({ONLINE: 7}));
        put(&g, "packed", quiet, json!({"packs": ["x.pck"]}));
        fs::write(g.mod_roots[0].join("packed/x.pck"), "GDPC\0\0").unwrap();
        let is = |id| {
            let t = tag(&g, id, About::Online).unwrap();
            (t.label, t.sure, t.listed)
        };
        assert_eq!(is("asks"), ("Limited online", true, true));
        assert_eq!(is("never"), ("Not for online", true, true));
        assert_eq!(is("host"), ("Host only", true, true));
        for id in ["quiet", "odd"] {
            assert_eq!(is(id), (UNKNOWN, false, false));
        }
        assert_eq!(is("packed"), (UNKNOWN, false, true));
        let text = |id| tag(&g, id, About::Online).unwrap().text;
        assert!(text("host").contains("may switch off"));
        assert!(text("packed").contains("x.pck is packed"));
    }

    #[test]
    fn names_the_station_that_a_mod_brings() {
        let t = tempfile::tempdir().unwrap();
        let g = game(t.path());
        put(&g, "plain", "", json!({}));
        put(&g, "road", "", json!({}));
        let file = g.mod_roots[0].join("road/radio_station.json");
        let text = |says: Value| {
            fs::write(&file, says.to_string()).unwrap();
            tag(&g, "road", About::Station).map(|t| t.text)
        };
        let songs = json!(["a.ogg", { "file": "b.ogg" }]);
        let good = text(json!({"format": 1, "name": "Winter\nroad", "songs": songs})).unwrap();
        assert!(good.starts_with("Adds the station \"Winter road\" with 2 songs to"));
        let unnamed = text(json!({"format": 1, "songs": ["a.ogg"]})).unwrap();
        assert!(unnamed.starts_with("Adds a station with one song to"));
        for bad in [
            json!({"format": 2, "songs": songs}),
            json!({"songs": songs}),
            json!({"format": 1, "songs": []}),
            json!({"format": 1, "songs": vec!["a.ogg"; 101]}),
            json!([]),
        ] {
            assert_eq!(text(bad), None);
        }
        fs::write(&file, " ".repeat(256 * 1024 + 1)).unwrap();
        assert!(tag(&g, "road", About::Station).is_none());
        assert!(tag(&g, "plain", About::Station).is_none());
    }

    #[test]
    fn says_which_mods_keep_battles_in_one_process() {
        let t = tempfile::tempdir().unwrap();
        let mut g = game(t.path());
        let config = t.path().join("defiladese_config.json");
        g.loader_config = Some(config.clone());
        put(&g, "silent", "", json!({}));
        put(&g, "works", "", json!({"battle_process": " Works "}));
        put(&g, "one", "", json!({"battle_process": "one"}));
        let of = |g: &Game, id| {
            tag(g, id, About::Battle).map(|t| (t.label, t.sure, t.listed, t.more.is_some()))
        };
        let is = |id| of(&g, id);
        // Older versions have no such choice.
        assert_eq!(is("silent"), None);
        extender(&g, "1.2.1");
        assert_eq!(is("silent"), None);

        extender(&g, "1.3.0");
        assert_eq!(is("silent"), Some(("One process", false, true, true)));
        assert_eq!(is("one"), Some(("One process", true, true, true)));
        assert_eq!(is("works"), Some(("Two processes", true, false, false)));

        // The player's own choice wins.
        let mine = json!({"battle_process": "auto", "battle_process_mods": {"silent": "works", "works": "one"}});
        write_json(&config, &mine, "x").unwrap();
        assert_eq!(is("silent"), Some(("Two processes", true, false, false)));
        assert_eq!(is("works"), Some(("One process", true, true, true)));

        // No mod holds anything back if the player decided for all battles.
        for all in [
            json!({"battle_process": "two"}),
            json!({"battle_process": "one"}),
            json!({"single_process_sp": false}),
        ] {
            write_json(&config, &all, "x").unwrap();
            assert_eq!(is("silent"), Some(("One process", false, false, false)));
        }

        fs::remove_file(&config).unwrap();
        g.build = Build::Mac;
        assert_eq!(of(&g, "silent"), Some(("One process", false, false, false)));
    }
}
