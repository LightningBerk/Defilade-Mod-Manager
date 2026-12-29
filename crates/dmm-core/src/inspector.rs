//! The mod inspector: a page inside the game that shows the installed mods, and a page for each.
//!
//! A helper mod of ours draws it. `play` puts it in place and the guard takes it out again, as
//! with Load now. What the game can't know about a mod (a newer version, tags, clashes, the check
//! of its files) lies beside it in a file that the window writes once the game is starting. The
//! page only tells: whatever mods write into that file changes nothing but what is shown.

use crate::{
    check::{self, Trusted},
    conflicts::{self, Clash, Level, Winner},
    ctx,
    game::Game,
    install::HELPERS,
    keys,
    leftovers::Helper,
    mods::{self, read_json, Mod},
    nexus::{Found, Trouble},
    online,
    order::Key,
    script::{self, Act, Touch},
    settings::{self, Kind},
    tags,
    text::{one_line, paragraphs},
    unpack::holds,
    write_json, Result,
};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};

/// Also its id. `install` refuses a mod that calls itself this.
pub(crate) const FOLDER: &str = "dmm_inspector";
const SCRIPTS: [(&str, &str); 5] = [
    ("main.gd", include_str!("../inspector/main.gd")),
    ("look.gd", include_str!("../inspector/look.gd")),
    ("mods.gd", include_str!("../inspector/mods.gd")),
    ("list.gd", include_str!("../inspector/list.gd")),
    ("page.gd", include_str!("../inspector/page.gd")),
];
const FACTS: &str = "facts.json";
/// What this app writes and the helper reads have to agree.
const RULES: u32 = 1;
/// More than anyone has installed.
const MAX_MODS: usize = 300;
const MAX_LINES: usize = 40;
const MAX_NAMES: usize = 80;
/// Named for one part of the game. The rest is only counted.
const MAX_WHAT: usize = 4;

fn folder(game: &Game) -> Option<PathBuf> {
    Some(game.mod_roots.first()?.join(FOLDER))
}

fn manifest() -> Value {
    json!({
        "id": FOLDER,
        "name": "Mod inspector",
        "version": "1",
        "author": "Defilade Mod Management",
        "description": "Shows your mods inside the game, with a page for each. Only here while you play with Defilade Mod Management.",
        "priority": -1_400_000,
        "entry": "main.gd",
        (mods::BATTLE_PROCESS): "works",
    })
}

pub(crate) fn helper() -> Helper {
    Helper {
        folder: FOLDER,
        manifest: manifest(),
        scripts: SCRIPTS.into(),
        data: |name| name == FACTS,
    }
}

/// True only for exactly what we wrote. Anything else with this name has to stay visible.
pub(crate) fn is_ours(dir: &Path) -> bool {
    let known = |e: fs::DirEntry| {
        let name = e.file_name().to_string_lossy().into_owned();
        let name = name.strip_suffix(".tmp").unwrap_or(&name);
        ["mod.json", FACTS].contains(&name) || SCRIPTS.iter().any(|(s, _)| *s == name)
    };
    let same =
        |(name, text): &(&str, &str)| fs::read_to_string(dir.join(name)).is_ok_and(|s| s == *text);
    dir.file_name().is_some_and(|n| n == FOLDER)
        && fs::read_dir(dir).is_ok_and(|mut d| d.all(|e| e.is_ok_and(known)))
        && SCRIPTS.iter().all(same)
        && read_json(&dir.join("mod.json"))
            .is_ok_and(|m| crate::leftovers::same_manifest(&m, &manifest()))
}

/// Unlike Load now it stays off if the player switched it off in the F9 menu.
pub fn prepare(game: &Game) -> Result<()> {
    let what = "Could not set up the mod inspector";
    clean(game);
    let dir = folder(game).ok_or("No mod folder found")?;
    if dir.exists() {
        // From another version of the app, or not ours at all. Either way it is kept.
        mods::retire(&game.mod_roots[0], &dir)?;
    }
    ctx(fs::create_dir_all(&dir), what)?;
    // Without a mod.json the folder does nothing yet.
    for (name, text) in SCRIPTS {
        ctx(fs::write(dir.join(name), text), what)?;
    }
    write_json(&dir.join("mod.json"), &manifest(), what)
}

/// It does no harm if it stays, so a failure doesn't matter.
pub(crate) fn clean(game: &Game) {
    if let Some(dir) = folder(game).filter(|d| is_ours(d)) {
        let _ = fs::remove_dir_all(dir);
    }
}

/// Whether the game that is running or starting has the helper.
pub fn is_there(game: &Game) -> bool {
    folder(game).is_some_and(|d| is_ours(&d))
}

/// Whether the helper has been told anything yet.
pub fn is_told(game: &Game) -> bool {
    folder(game).is_some_and(|d| d.join(FACTS).is_file())
}

/// What Nexus Mods said, and when, in seconds since 1970.
#[derive(Clone, Copy)]
pub struct Asked<'a> {
    pub found: &'a [Found],
    pub at: u64,
}

/// Tells the helper what the game can't know by itself. Reads the files of all mods, so it takes a
/// moment and must not hold up Play.
pub fn tell(game: &Game, trusted: &Trusted, asked: Option<Asked>, now: u64) -> Result<()> {
    let dir = folder(game).filter(|d| is_ours(d));
    let dir = dir.ok_or("The mod inspector isn't there")?;
    let facts = facts(game, trusted, asked, now);
    // The game can have closed meanwhile, and then the folder is gone.
    write_json(&dir.join(FACTS), &facts, "Could not tell the mod inspector")
}

fn facts(game: &Game, trusted: &Trusted, asked: Option<Asked>, now: u64) -> Value {
    let all = mods::list(game);
    let shown = |id: &str| all.iter().any(|m| m.id == id);
    let helpers = HELPERS.iter().filter(|id| !shown(id));
    let tagged = tags::all(game, &online::all(game));
    let report = conflicts::find(game);
    let mut used: BTreeMap<String, BTreeSet<&str>> = BTreeMap::new();
    let moves = keys::active(game);
    for m in &moves {
        used.entry(m.to.clone()).or_default().insert(&m.mod_name);
    }
    let mut out = vec![];
    for m in all.iter().take(MAX_MODS) {
        let key = Key::of(m);
        let dir = mods::path_of(game, m);
        let files = settings::scripts(&dir);
        // The same as for the clashes: a file that isn't there counts as not there.
        let touches = script::touches(&files, &|name| holds(&dir, name));
        let pressed = touches.iter().filter_map(|t| t.target.strip_prefix("key "));
        for key in pressed.filter(|_| m.enabled) {
            used.entry(key.into()).or_default().insert(&m.name);
        }
        let findings = check::folder(&dir);
        let clashes = report.clashes.iter();
        let clashes = once_each(clashes.filter_map(|c| clash(c, &key, &all)));
        let tags = tagged.iter().find(|t| t.key == key);
        let packed = conflicts::has_packs(&dir);
        out.push(json!({
            "id": m.id,
            "folder": m.entry,
            "active_folder": m.active_folder,
            "on": m.enabled,
            "name": one_line(&m.name, 100),
            "version": one_line(&m.version, 40),
            "author": one_line(&m.author, 80),
            "description": paragraphs(&m.description, 1000),
            "problem": m.problem,
            "page": m.source.as_ref().map(|s| s.mod_id),
            "missing": m.missing.iter().take(MAX_LINES).collect::<Vec<_>>(),
            "changes": changes(&touches),
            "names": names(&touches),
            "packed": packed,
            "scripts": files.len(),
            "tags": tags.map(|t| &t.tags),
            "clashes": clashes.iter().take(MAX_LINES).collect::<Vec<_>>(),
            "check": {
                "found": findings,
                "accepted": trusted.covers(&m.id, &findings),
            },
            "update": update(m, &key, asked),
            "settings": settings(game, &key),
        }));
    }
    json!({
        "rules": RULES,
        "at": now,
        "helpers": helpers.collect::<Vec<_>>(),
        "keys": used,
        "mods": out,
    })
}

fn update(m: &Mod, key: &Key, asked: Option<Asked>) -> Value {
    let say = |state: &str, version: &str| json!({"state": state, "version": version, "at": asked.map(|a| a.at)});
    if m.source.is_none() {
        return say("no_page", "");
    }
    let Some(all) = asked else {
        return say("not_asked", "");
    };
    let Some(details) = all.found.iter().find(|f| f.key == *key).map(|f| &f.details) else {
        return say("unknown", "");
    };
    match (&details.trouble, &details.update) {
        (Some(Trouble::Staff), _) => say("staff", ""),
        (Some(Trouble::Review), _) => say("review", ""),
        (Some(Trouble::Quarantined), _) => say("quarantined", ""),
        (Some(Trouble::Gone), _) => say("gone", ""),
        (None, _) if details.held.is_some() => say("held", ""),
        (None, Some(u)) => say("newer", &one_line(&u.version, 40)),
        (None, None) => say("none", ""),
    }
}

/// For mods that aren't running, so that the page can show what is saved. The running ones tell
/// it themselves.
fn settings(game: &Game, key: &Key) -> Vec<Value> {
    let all = settings::list(game, key).unwrap_or_default().into_iter();
    let all = all.filter(|s| !s.guessed && s.kind != Kind::Action);
    let short = |v: &Value| match v {
        Value::String(s) => json!(one_line(s, 200)),
        Value::Bool(_) | Value::Number(_) => v.clone(),
        _ => Value::Null,
    };
    all.take(MAX_LINES * 2)
        .map(|s| {
            json!({
                "key": s.key,
                "label": one_line(&s.label, 100),
                // What is typed into such a field isn't passed on.
                "value": if s.asks_password { Value::Null } else { short(&s.value) },
                "asks_password": s.asks_password,
            })
        })
        .collect()
}

/// What this mod has to know about a clash, or nothing if it isn't part of it. The words are those of
/// the window (`ui/clashes.js`).
fn clash(c: &Clash, key: &Key, all: &[Mod]) -> Option<Value> {
    let me = c.parts.iter().position(|p| p.key == *key)?;
    let [first, second] = [&c.parts[0].name, &c.parts[1].name].map(|n| one_line(n, 60));
    let other = &c.parts[1 - me];
    let id = all.iter().find(|m| Key::of(m) == other.key).map(|m| &m.id);
    let (wins, loses) = match c.winner {
        Winner::Second => (&second, &first),
        _ => (&first, &second),
    };
    let text = if c.what.first().is_some_and(|w| w.starts_with("key ")) {
        format!("{first} and {second} both use it, and only {wins} gets it.")
    } else if c.level == Level::Merge {
        format!("{first} and {second} each replace this script, but different parts of it. The game only keeps one, so something in the other can stop working.")
    } else if c.level == Level::Choose {
        format!(
            "{first} and {second} both replace this script, so only one of them can fully work."
        )
    } else if c.winner == Winner::Unclear {
        format!("{first} and {second} both set this. Which one counts depends on the match.")
    } else if c.order_decides {
        format!("{first} and {second} both set this. {wins} most likely has the last word, because it loads later.")
    } else {
        format!("{first} and {second} both set this. {wins} most likely has the last word, because it keeps setting it and {loses} doesn't.")
    };
    Some(json!({
        "with": id,
        "name": one_line(&other.name, 100),
        // Two mods that set the same value are often fine, so those don't count as a warning.
        "loud": c.level != Level::Order,
        "what": what_of(&c.what),
        "text": text,
    }))
}

/// Different values can have the same plain name, such as the health of two kinds of vehicles. For a
/// player that is one clash, and nothing in it may say the opposite of the rest.
fn once_each(all: impl Iterator<Item = Value>) -> Vec<Value> {
    let mut out: Vec<Value> = vec![];
    for c in all {
        let same = |o: &&mut Value| {
            ["with", "name", "loud", "what"]
                .iter()
                .all(|k| o[k] == c[k])
        };
        match out.iter_mut().find(same) {
            None => out.push(c),
            Some(o) if o["text"] == c["text"] => {}
            Some(o) => {
                o["text"] = json!("Both set several values of this kind. Which mod has the last word differs from one to the next.");
            }
        }
    }
    out
}

fn what_of(targets: &[String]) -> String {
    if let Some(key) = targets.iter().find_map(|t| t.strip_prefix("key ")) {
        return format!("The {} key", one_line(key, 20));
    }
    let mut said: Vec<String> = vec![];
    for t in targets {
        let (part, what) = describe(t);
        let one = match what {
            Some(what) => format!("{part}: {what}"),
            None => part.to_string(),
        };
        if !said.contains(&one) {
            said.push(one);
        }
    }
    let more = said.len().saturating_sub(3);
    said.truncate(3);
    let said = said.join(", ");
    match more {
        0 => said,
        n => format!("{said} and {n} more"),
    }
}

/// Words in the names that mods use, and what a player would call that part of the game.
const PARTS: [(&str, &[&str]); 13] = [
    ("Soldiers", &["soldier", "soldiers"]),
    ("Helicopters", &["heli", "helicopter"]),
    ("Vehicles", &["vehicle", "vehicles", "tank", "vehiclecrew"]),
    ("Squads", &["squad", "squads"]),
    ("Drones", &["drone", "drones"]),
    (
        "Supply",
        &["supply", "logistics", "crate", "crates", "manpower"],
    ),
    ("Blood", &["blood"]),
    ("Fog of war", &["fog", "shroud"]),
    ("Camera", &["cam", "camera"]),
    ("Sound", &["sound", "audio", "radio", "voice", "music"]),
    (
        "Screens and menus",
        &["ui", "hud", "menu", "marks", "window"],
    ),
    (
        "Graphics",
        &["quality", "fx", "shader", "shadow", "smoke", "light"],
    ),
    (
        "Command and AI",
        &["ai", "command", "commander", "commandlayer"],
    ),
];
const ENGINE: &str = "Speed and engine";
const REST: &str = "Other parts of the game";
const KEYS: &str = "Keys";

const VALUES: [(&str, &str); 9] = [
    ("hp", "health"),
    ("max_hp", "most health"),
    ("spare_mags", "spare magazines"),
    ("move_speed", "speed"),
    ("ammo", "ammunition"),
    ("aim_spread", "accuracy"),
    ("time_scale", "game speed"),
    ("max_fps", "highest picture rate"),
    ("physics_ticks_per_second", "steps per second"),
];

/// Which part of the game a target belongs to, and what about it, if its name says that.
fn describe(target: &str) -> (&'static str, Option<String>) {
    let lower = target.to_lowercase();
    // A script of the game: the folders and its name, and then the value.
    let (owner, value) = match lower.strip_prefix("res://") {
        Some(path) => path.split_once(".gd").unwrap_or((path, "")),
        None => lower.rsplit_once('.').unwrap_or((&lower, "")),
    };
    let words = |text: &str| -> Vec<String> {
        let words = text.split(|c: char| !c.is_ascii_alphanumeric());
        words.filter(|w| !w.is_empty()).map(String::from).collect()
    };
    let part_in = |text: &str| {
        let words = words(text);
        let is_in = |(_, names): &&(&str, &[&str])| words.iter().any(|w| names.contains(&&**w));
        PARTS.iter().find(is_in).map(|(part, _)| *part)
    };
    let part = match owner {
        "engine" => ENGINE,
        // What it belongs to says more than what it is called.
        _ => part_in(owner).or_else(|| part_in(value)).unwrap_or(REST),
    };
    let last = value.rsplit(['.', ':']).next().unwrap_or_default();
    let known = VALUES.iter().find(|(name, _)| *name == last);
    let what = match known {
        Some((_, says)) => Some(says.to_string()),
        // Such names are for programmers and would tell a player nothing.
        None if last.len() < 4
            || last.contains(char::is_numeric)
            || last.split('_').any(|word| word.len() < 3) =>
        {
            None
        }
        None => Some(one_line(&last.replace('_', " "), 40)),
    };
    (part, what)
}

/// What a mod's scripts change, by part of the game: what is worth naming, and how much more
/// there is.
fn changes(touches: &[Touch]) -> Vec<Value> {
    let mut parts: BTreeMap<&str, (BTreeSet<String>, BTreeSet<&str>)> = BTreeMap::new();
    let mut swaps = BTreeSet::new();
    for t in touches {
        if let Some(key) = t.target.strip_prefix("key ") {
            let label = match &t.act {
                Act::Key(Some(h)) if !h.label.is_empty() => format!(", {}", h.label),
                _ => String::new(),
            };
            let known = parts.entry(KEYS).or_default();
            known.0.insert(one_line(&format!("{key}{label}"), 90));
            continue;
        }
        let (part, what) = describe(&t.target);
        let known = parts.entry(part).or_default();
        match (&t.act, what) {
            (Act::Swap(_), _) => {
                swaps.insert(part);
            }
            (_, Some(what)) => {
                known.0.insert(what);
            }
            _ => {
                known.1.insert(&t.target);
            }
        }
    }
    // A mod that goes through a list of scripts seems to set each of its values in all of them. We
    // can't tell which belongs where, so those are only counted.
    let known = |what: &str| VALUES.iter().any(|(_, says)| *says == what);
    let everywhere: BTreeSet<String> = {
        let named = |what: &String| parts.values().filter(|p| p.0.contains(what)).count();
        let all = parts.values().flat_map(|p| &p.0);
        all.filter(|w| !known(w) && named(w) > 2).cloned().collect()
    };
    let mut out: Vec<_> = parts.into_iter().collect();
    // What says the most comes first, keys and the rest last.
    let place = |part: &str| {
        PARTS
            .iter()
            .position(|(p, _)| *p == part)
            .unwrap_or(match part {
                ENGINE => 50,
                REST => 60,
                _ => 70,
            })
    };
    out.sort_by_key(|(part, _)| place(part));
    let out = out.into_iter().map(|(part, (named, unnamed))| {
        let most = if part == KEYS { MAX_LINES } else { MAX_WHAT };
        let count = named.len() + unnamed.len();
        let mut named: Vec<_> = named.difference(&everywhere).collect();
        // The ones we have proper words for come first.
        named.sort_by_key(|what| !known(what));
        named.truncate(most);
        let more = count - named.len();
        json!({
            "part": part,
            "what": named,
            "more": more,
            // Puts a script of its own in place of the game's.
            "script": swaps.contains(part),
        })
    });
    out.collect()
}

fn names(touches: &[Touch]) -> Value {
    let all: BTreeSet<_> = touches.iter().map(|t| one_line(&t.target, 120)).collect();
    let more = all.len().saturating_sub(MAX_NAMES);
    json!({"some": all.into_iter().take(MAX_NAMES).collect::<Vec<_>>(), "more": more})
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mods::tests::{add, game};
    use crate::nexus::{Details, Update};

    fn write(dir: &Path, id: &str, script: &str) {
        fs::write(dir.join("mods").join(id).join("main.gd"), script).unwrap();
    }

    #[test]
    fn comes_and_goes_and_never_shows_up_as_a_mod() {
        let dir = tempfile::tempdir().unwrap();
        let g = game(dir.path());
        prepare(&g).unwrap();
        assert!(is_there(&g) && !is_told(&g) && mods::list(&g).is_empty());
        tell(&g, &Trusted::default(), None, 5).unwrap();
        assert!(is_told(&g) && is_there(&g));
        prepare(&g).unwrap();
        assert!(!is_told(&g), "a new game starts without what is old");
        // Somebody else's mod under that name stays visible and is kept.
        let ours = folder(&g).unwrap();
        fs::write(ours.join("main.gd"), "extends Node").unwrap();
        assert_eq!(mods::list(&g).len(), 1);
        assert!(tell(&g, &Trusted::default(), None, 5).is_err());
        clean(&g);
        assert!(ours.exists());
        prepare(&g).unwrap();
        assert!(is_there(&g) && mods::list(&g).is_empty());
        clean(&g);
        assert!(!ours.exists());
    }

    #[test]
    fn tells_what_the_game_cant_know() {
        let dir = tempfile::tempdir().unwrap();
        let g = game(dir.path());
        for id in ["one", "two"] {
            add(&g.mod_roots[0], id, "");
        }
        write(dir.path(), "one", "extends Node\nvar _api\nfunc _mod_init(api):\n\t_api = api\n\t_api.register_setting(\"far\", {\"type\": \"int\", \"label\": \"How far\", \"default\": 4})\n\t_api.register_hotkey(\"go\", KEY_F6, \"Goes\", _go)\nfunc _go():\n\tfor s in _api.get_soldiers():\n\t\ts.move_speed = 9.0\n\t\ts._t = 1.0\n\tOS.shell_open(\"https://example.com\")\n");
        write(dir.path(), "two", "extends Node\nfunc _mod_init(api):\n\tapi.register_hotkey(\"stop\", KEY_F6, \"Stops\", _stop)\nfunc _stop():\n\tpass\n");
        prepare(&g).unwrap();
        let key = Key::of(&mods::list(&g)[0]);
        let details = Details {
            author: "x".into(),
            version: "1".into(),
            update: Some(Update {
                version: "2.0".into(),
                published: 1,
            }),
            held: None,
            trouble: None,
        };
        let found = [Found { key, details }];
        let asked = Asked {
            found: &found,
            at: 7,
        };
        let told = facts(&g, &Trusted::default(), Some(asked), 9);
        let one = &told["mods"][0];
        assert_eq!((&one["id"], &one["on"]), (&json!("one"), &json!(true)));
        assert_eq!(one["changes"][0]["part"], "Soldiers");
        assert_eq!(one["changes"][0]["what"], json!(["speed"]));
        assert_eq!(one["changes"][1]["what"], json!(["F6, Goes"]));
        assert_eq!(one["settings"][0]["label"], "How far");
        assert_eq!(one["clashes"][0]["with"], "two");
        assert_eq!(one["clashes"][0]["what"], "The F6 key");
        assert_eq!(told["keys"]["F6"], json!(["one", "two"]));
        assert_eq!(told["mods"][1]["clashes"][0]["with"], "one");
        assert!(told["helpers"].as_array().unwrap().contains(&json!(FOLDER)));
        // Its page isn't known, whatever somebody says about it.
        assert_eq!(one["update"]["state"], "no_page");
    }

    #[test]
    fn names_only_what_belongs_there() {
        let touch = |target: &str| Touch {
            target: target.into(),
            act: Act::Set(None),
            when: script::When::Once,
            relative: false,
            needs: script::Needs::new(),
            dead: None,
            file: String::new(),
            line: 1,
        };
        let all = ["soldier", "vehicle", "drone"].map(|owner| touch(&format!("{owner}.recoil")));
        let mut all = Vec::from(all);
        all.extend(
            [
                "soldier.accent",
                "soldier.move_speed",
                "soldier.hp",
                "vehicle.hp",
            ]
            .map(touch),
        );
        let told = changes(&all);
        assert_eq!(told[0]["what"], json!(["health", "speed", "accent"]));
        assert_eq!(
            (&told[0]["more"], &told[1]["what"]),
            (&json!(1), &json!(["health"]))
        );
        assert_eq!(
            (&told[2]["more"], &told[2]["what"]),
            (&json!(1), &json!([]))
        );
    }

    #[test]
    fn one_line_for_the_same_clash() {
        let c = |what: &str, text: &str| json!({"with": "a", "name": "A", "loud": false, "what": what, "text": text});
        let all = [
            c("x", "first"),
            c("y", "first"),
            c("x", "first"),
            c("y", "second"),
        ];
        let told = once_each(all.into_iter());
        assert_eq!(told.len(), 2);
        assert_eq!(told[0]["text"], "first");
        assert!(told[1]["text"].as_str().unwrap().contains("differs"));
    }

    #[test]
    fn says_in_plain_words_what_is_changed() {
        let is = |target: &str, part: &str, what: Option<&str>| {
            assert_eq!(describe(target), (part, what.map(String::from)), "{target}");
        };
        is("soldier.hp", "Soldiers", Some("health"));
        is("soldier.drone_op.left_over", "Soldiers", Some("left over"));
        is("vehicle._t", "Vehicles", None);
        is("game.ammo_train_t", REST, None);
        is("game.fog.visible", "Fog of war", Some("visible"));
        is("Engine.time_scale", ENGINE, Some("game speed"));
        is("res://scripts/ui/some.gd", "Screens and menus", None);
        is(
            "res://scripts/ui/some.gd.width",
            "Screens and menus",
            Some("width"),
        );
        is("something", REST, None);
        is("", REST, None);
    }
}
