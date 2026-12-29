//! What a mod says about the mods it needs: their names, their pages on Nexus Mods and the oldest
//! versions that work. `docs/needed-mods.md` describes it for the people who make mods, so what
//! works here has to keep working. DefiladeSE ignores all of it.
//!
//! It comes from a stranger. So a link only gives a page number for Defilade, a name is only
//! used for a mod that isn't installed, and nothing here keeps a mod from being turned on.

use crate::{manager::version, mods::Mod, share::read_page, text::one_line};
use serde::Serialize;
use serde_json::Value;

/// In `mod.json`: `"needed_mods": {"<id>": {"name": …, "page": …, "version": …}}`. Which mods are
/// needed is still up to `depends` and `requires`.
pub(crate) const NEEDED: &str = "needed_mods";
const MAX_TEXT: usize = 100;
const MAX_PAGE: u32 = 9_999_999;

/// A mod that another one needs.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize)]
pub struct Want {
    pub id: String,
    /// Empty if the mod doesn't say.
    pub name: String,
    /// Its number on Nexus Mods. It can be the wrong mod.
    pub page: Option<u32>,
    /// The oldest one that works. Empty if the mod doesn't say, or in a way that can't be compared.
    pub version: String,
    /// The installed copy is older than that.
    pub older: bool,
}

/// `json` is the whole `mod.json`.
pub(crate) fn read(json: &Value, id: &str) -> Want {
    let about = &json[NEEDED][id];
    let text = |key: &str| one_line(about[key].as_str().unwrap_or_default(), MAX_TEXT);
    Want {
        id: id.into(),
        name: text("name"),
        page: page(&about["page"]),
        version: Some(text("version"))
            .filter(|v| version(v).is_some())
            .unwrap_or_default(),
        older: false,
    }
}

/// A number, or a link to the page. Godot writes whole numbers as `3.0`.
pub(crate) fn page(said: &Value) -> Option<u32> {
    let page = match said {
        Value::String(s) => {
            let s = s.split('?').next()?.trim().trim_end_matches('/');
            s.parse().ok().or_else(|| read_page(s))?
        }
        n => n.as_f64().filter(|n| n.fract() == 0.0)? as u32,
    };
    (1..=MAX_PAGE).contains(&page).then_some(page)
}

/// Only if both can be compared.
pub(crate) fn is_older(own: &str, wanted: &str) -> bool {
    matches!((version(own), version(wanted)), (Some(own), Some(wanted)) if own < wanted)
}

/// Compares what the mods need with the copies that are here. The one that is on counts.
pub(crate) fn compare(mods: &mut [Mod]) {
    let mut here: Vec<(String, String, bool)> = Vec::new();
    for m in mods.iter().filter(|m| m.problem.is_none()) {
        match here.iter_mut().find(|(id, ..)| *id == m.id) {
            Some(known) if known.2 || !m.enabled => {}
            Some(known) => *known = (m.id.clone(), m.version.clone(), true),
            None => here.push((m.id.clone(), m.version.clone(), m.enabled)),
        }
    }
    for m in mods {
        for w in &mut m.wants {
            let own = here.iter().find(|(id, ..)| *id == w.id);
            w.older = own.is_some_and(|(_, own, _)| is_older(own, &w.version));
            // The editor of The Scenario Box writes pages into another file.
            let pages = m.addon.as_ref().map(|a| &a.pages);
            w.page = w.page.or_else(|| pages?.get(&w.id).copied());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mods::{list, tests::game};
    use serde_json::json;
    use std::{fs, path::Path};

    fn put(root: &Path, json: Value) {
        let dir = root.join(json["id"].as_str().unwrap());
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("mod.json"), json.to_string()).unwrap();
    }

    #[test]
    fn takes_only_a_page_number() {
        for (said, page_is) in [
            (json!(12), Some(12)),
            (json!(12.0), Some(12)),
            (json!("12"), Some(12)),
            (
                json!("https://www.nexusmods.com/defilade/mods/12"),
                Some(12),
            ),
            (
                json!("https://www.nexusmods.com/defilade/mods/12/?tab=files"),
                Some(12),
            ),
            (json!("https://evil.example/defilade/mods/12"), None),
            (json!("https://www.nexusmods.com/skyrim/mods/12"), None),
            (json!("file:///C:/x.exe"), None),
            (json!(0), None),
            (json!(-4), None),
            (json!(1.5), None),
            (json!(1e99), None),
            (json!([12]), None),
            (Value::Null, None),
        ] {
            assert_eq!(page(&said), page_is, "{said}");
        }
    }

    #[test]
    fn reads_what_a_mod_says_and_copes_with_nonsense() {
        let json = json!({"needed_mods": {
            "a": {"name": "Good\u{202e}\nmod", "page": 7, "version": "1.2"},
            "b": {"name": 5, "page": {}, "version": "newest"},
            "c": "x",
        }});
        let a = read(&json, "a");
        assert_eq!(
            (&*a.name, a.page, &*a.version),
            ("Good mod", Some(7), "1.2")
        );
        for id in ["b", "c", "d"] {
            let nothing = Want {
                id: id.into(),
                ..Default::default()
            };
            assert_eq!(read(&json, id), nothing);
        }
        for odd in [json!({"needed_mods": [1]}), json!({"needed_mods": "a"})] {
            assert_eq!(read(&odd, "a").page, None);
        }
    }

    #[test]
    fn the_guide_shows_what_works() {
        let guide = include_str!("../../../docs/needed-mods.md");
        let (_, rest) = guide.split_once("```json").unwrap();
        let json: Value = serde_json::from_str(rest.split_once("```").unwrap().0).unwrap();
        let want = read(&json, json["requires"][0].as_str().unwrap());
        assert_eq!((want.page, &*want.version), (Some(123), "0.2.0"));
        assert_eq!(want.name, "The other mod");
    }

    #[test]
    fn notices_a_needed_mod_that_is_too_old() {
        let t = tempfile::tempdir().unwrap();
        let g = game(t.path());
        let root = &g.mod_roots[0];
        let needs = |id: &str, version: &str| {
            let needed = json!({"base": {"version": version}});
            json!({"id": id, "requires": ["base", "defiladese"], "needed_mods": needed})
        };
        for (id, version) in [("a", "0.9"), ("b", "0.10.0"), ("c", "0.10.1"), ("d", "?")] {
            put(root, needs(id, version));
        }
        let older = || -> Vec<bool> {
            let all = list(&g);
            let four = all.iter().filter(|m| m.id != "base");
            // DefiladeSE itself is no mod to look for.
            four.map(|m| (m.wants.len(), m.needs.len(), m.wants[0].older))
                .map(|(wants, needs, older)| {
                    assert_eq!((wants, needs), (1, 1));
                    older
                })
                .collect()
        };
        assert_eq!(older(), [false; 4], "it isn't here at all");
        put(root, json!({"id": "base", "version": "0.10.0"}));
        assert_eq!(older(), [false, false, true, false]);
        // A newer copy that is off doesn't help.
        let off = crate::mods::disabled_dir(root);
        put(&off, json!({"id": "base", "version": "1.0"}));
        assert_eq!(older(), [false, false, true, false]);
        fs::remove_dir_all(root.join("base")).unwrap();
        assert_eq!(older(), [false; 4]);
        // It only advises.
        assert!(list(&g)
            .iter()
            .filter(|m| m.id != "base")
            .all(|m| m.enabled));
    }
}
