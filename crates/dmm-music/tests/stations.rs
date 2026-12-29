use dmm_music::{
    guests::Guest,
    share,
    stations::{Parked, AMBIENCE, AUTO},
    store::{Step, Store},
};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::fs;
use std::time::{SystemTime, UNIX_EPOCH};

struct Try {
    _dir: tempfile::TempDir,
    store: Store,
}

impl Try {
    fn write(&self, file: &str, json: Value) {
        let file = self.store.dir().join(file);
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(file, json.to_string()).unwrap();
    }
    fn read(&self, file: &str) -> Value {
        serde_json::from_slice(&fs::read(self.store.dir().join(file)).unwrap()).unwrap()
    }
    fn dial(&self, id: &str) -> f64 {
        let all = self.store.playlists().unwrap();
        all.iter().find(|p| p.id == id).unwrap().dial
    }
    fn songs(&self, id: &str) -> Vec<String> {
        let all = self.store.playlists().unwrap();
        all.into_iter().find(|p| p.id == id).unwrap().songs
    }
}

fn now() -> u64 {
    let now = SystemTime::now().duration_since(UNIX_EPOCH);
    now.unwrap().as_secs()
}

/// A library with these songs: id, title, artist, seconds.
fn start(songs: &[(&str, &str, &str, f64)]) -> Try {
    let dir = tempfile::tempdir().unwrap();
    let own = dir.path().join("mod/ambience");
    fs::create_dir_all(&own).unwrap();
    let library = json!({
        "songs": [{ "id": "ambience-low-sun", "file": "low.ogg", "title": "Low Sun", "artist": "Ambience", "seconds": 300, "moment": "battle" }],
        "playlist": { "id": "ambience", "name": "Ambience", "dial": 45.0, "songs": ["ambience-low-sun"] },
    });
    fs::write(own.join("library.json"), library.to_string()).unwrap();
    let store = Store::new(dir.path(), "radio", &dir.path().join("mod"));
    let t = Try { _dir: dir, store };
    let song = |(id, title, artist, seconds): &(&str, &str, &str, f64)| json!({ "id": id, "file": format!("{id}.mp3"), "title": title, "artist": artist, "seconds": seconds });
    let songs: Vec<Value> = songs.iter().map(song).collect();
    t.write("library.json", json!({ "songs": songs }));
    t
}

#[test]
fn stations_move_and_change_places() {
    let t = start(&[]);
    let s = &t.store;
    let a = s.new_list("Winter road", 49.5, &[]).unwrap();
    let b = s.new_list("Loud ones", 61.5, &[]).unwrap();
    s.move_list(&a, 60.0, false).unwrap();
    assert_eq!(t.dial(&a), 60.0);
    // Taken: nothing happens until the player says so.
    let why = s.move_list(&a, 61.5, false).unwrap_err();
    assert_eq!(why, "Loud ones is on 61.5.");
    assert_eq!((t.dial(&a), t.dial(&b)), (60.0, 61.5));
    s.move_list(&a, 61.5, true).unwrap();
    assert_eq!((t.dial(&a), t.dial(&b)), (61.5, 60.0));
    // Onto itself, onto the game's own, onto Ambience, outside, nowhere.
    s.move_list(&a, 61.5, false).unwrap();
    for dial in [52.0, 45.0, 29.5, 88.0, f64::NAN, 1e300] {
        assert!(s.move_list(&a, dial, true).is_err(), "{dial}");
    }
    assert!(s.move_list(AMBIENCE, 70.0, true).is_err());
    assert!(s.move_list("abcd", 70.0, true).is_err());
    assert_eq!((t.dial(&a), t.dial(&b)), (61.5, 60.0));
    // One that shows another place than its file says, because it was copied by hand.
    let mut twin = t.read(&format!("playlists/{a}.json"));
    twin["place"] = 9.into();
    t.write("playlists/cc.json", twin);
    assert_eq!(t.dial("cc"), 62.0);
    s.move_list("cc", 60.0, true).unwrap();
    assert_eq!((t.dial("cc"), t.dial(&b), t.dial(&a)), (60.0, 62.0, 61.5));
}

#[test]
fn auto_has_four_lines() {
    let t = start(&[]);
    let s = &t.store;
    assert_eq!(s.auto().unwrap(), [AMBIENCE; 4]);
    let id = s.new_list("Winter road", 49.5, &[]).unwrap();
    s.set_line("before", &id).unwrap();
    s.set_line("end", "").unwrap();
    s.set_skip("ambience-low-sun", true).unwrap();
    assert_eq!(s.auto().unwrap(), [AMBIENCE, &id, AMBIENCE, ""]);
    assert_eq!(s.songs().unwrap()[0].moment, "battle");
    assert!(s.set_line("quiet", &id).is_err());
    assert!(s.set_line("menu", "abcd").is_err());
    // Taken off the dial the line plays Ambience, and with the station it comes back.
    let kept = s.remove_list(&id).unwrap();
    assert_eq!(s.auto().unwrap()[1], AMBIENCE);
    assert_eq!(s.removed_lists()[0].name, "Winter road");
    s.put_back_list(&kept).unwrap();
    assert_eq!(s.auto().unwrap()[1], id);
    assert!(s.removed_lists().is_empty());
    // What the other side wrote beside it stays, and nonsense harms nothing.
    t.write(
        "moments.json",
        json!({ "moments": { "menu": { "playlist": id, "fade": 3 }, "battle": 5, "end": { "playlist": [] } }, "skip": 7, "new": 1 }),
    );
    assert_eq!(s.auto().unwrap(), [&id, AMBIENCE, AMBIENCE, AMBIENCE]);
    s.set_line("menu", "").unwrap();
    s.set_line("battle", &id).unwrap();
    let json = t.read("moments.json");
    assert_eq!(
        json["moments"]["menu"],
        json!({ "playlist": "", "fade": 3 })
    );
    assert_eq!((&json["new"], &json["skip"]), (&json!(1), &json!(7)));
    fs::write(s.dir().join("moments.json"), "{ half").unwrap();
    assert!(s.set_line("menu", &id).is_err());
}

#[test]
fn a_station_goes_to_a_friend() {
    let mine = [
        ("aaaaaaaa1", "Snow | Relay", "Ina *Voss*", 276.2),
        ("aaaaaaaa2", "take 3 final_FINAL", "", 187.0),
    ];
    let t = start(&mine);
    let ids = ["aaaaaaaa1", "ambience-low-sun", "aaaaaaaa2"].map(String::from);
    let id = t.store.new_list("Winter road", 49.5, &ids).unwrap();
    let list = t.store.playlists().unwrap().pop().unwrap();
    let text = share::text(&list, &t.store.songs().unwrap());
    let begin = "Winter road, a station for Defilade - Radio\nPlace on the dial: 49.5\n```\n1. Snow / Relay | Ina *Voss* | 4:36\n2. Low Sun | Ambience | 5:00\n3. take 3 final_FINAL | 3:07\n```\n";
    assert!(text.starts_with(begin), "{text}");

    // Back to oneself: the same songs, and the next free place.
    let none = HashMap::new();
    let again = t.store.paste(&text, "", 49.5, &none).unwrap();
    assert_eq!((t.songs(&again), t.dial(&again)), (ids.to_vec(), 50.0));

    // A friend has one of them under a slightly other name, and another version of the last.
    let theirs = [
        ("bbbbbbbb1", "snow relay", "Ina Voss", 278.0),
        ("bbbbbbbb2", "Take 3 final FINAL", "", 250.0),
        ("bbbbbbbb3", "Something else", "", 9.0),
    ];
    let u = start(&theirs);
    // With words around it, quoted, and with the ends of lines that Windows makes.
    let quoted = format!(
        "hey, try this\r\n{}\r\nhave fun!",
        text.replace('\n', "\r\n> ")
    );
    let pasted = u.store.look_at_text(&quoted).unwrap();
    assert_eq!((pasted.name.as_str(), pasted.dial), ("Winter road", 49.5));
    let have: Vec<_> = pasted.songs.iter().map(|s| s.have.as_deref()).collect();
    assert_eq!(have, [Some("bbbbbbbb1"), Some("ambience-low-sun"), None]);
    let id2 = u.store.paste(&quoted, "Mine", 57.0, &none).unwrap();
    let list = u.store.playlists().unwrap().pop().unwrap();
    assert_eq!((list.name.as_str(), list.dial), ("Mine", 57.0));
    assert_eq!(list.wanted[0].title, "take 3 final_FINAL");
    // What is still missing goes on to the next friend, too.
    let on = share::text(&list, &u.store.songs().unwrap());
    assert_eq!(share::read(&on).lines.len(), 3);
    let step = Step::Found(list.wanted[0].id.clone(), "bbbbbbbb2".into());
    u.store.step(&id2, &step).unwrap();
    assert_eq!(u.songs(&id2)[2], "bbbbbbbb2");

    // Or the player picks the song right away.
    let chosen = HashMap::from([(2, "bbbbbbbb3".to_string()), (99, "x".into())]);
    let id3 = u.store.paste(&quoted, "", 0.0, &chosen).unwrap();
    assert_eq!(u.songs(&id3)[2], "bbbbbbbb3");
    assert_ne!(id, id3);

    // Typed by hand, and nothing at all.
    let typed = u.store.look_at_text("My list\n1. Low Sun | 5:01").unwrap();
    assert_eq!((typed.name.as_str(), typed.dial), ("My list", 0.0));
    assert!(typed.songs[0].have.is_some());
    for text in ["", "hello", "1. a | b", "1. | | 3:00", "1. a | 99999:1"] {
        assert!(u.store.look_at_text(text).is_err(), "{text}");
    }
}

#[test]
fn hostile_texts_stay_small() {
    let t = start(&[]);
    let long = "x".repeat(5000);
    let mut text = format!("{long}, a station for Defilade - Radio\nPlace on the dial: 1e999\n");
    for i in 0..5000 {
        let long = &long[..if i % 2 == 0 { 150 } else { 5000 }];
        text += &format!("{i}. {i}{long}\u{202e} | {long} | 3:00\n");
    }
    let pasted = t.store.look_at_text(&text).unwrap();
    assert_eq!(pasted.dial, 0.0);
    assert!(pasted.songs.len() <= 2000);
    assert!(pasted
        .songs
        .iter()
        .all(|s| s.line.title.chars().count() <= 120));
    let id = t.store.paste(&text, "", f64::NAN, &HashMap::new()).unwrap();
    let list = t.store.playlists().unwrap().pop().unwrap();
    assert!(list.id == id && list.name.chars().count() <= 60 && list.dial == 58.0);
}

#[test]
fn hears_what_plays() {
    let t = start(&[]);
    let s = &t.store;
    assert_eq!(s.playing(), None);
    assert_eq!(
        s.parked(),
        Parked {
            tuned: AUTO.into(),
            dial: 0.0
        }
    );
    let state = |written: Value| {
        json!({ "written": written, "heard": 7, "playing": "ambience-low-sun", "playlist": "ambience", "tuned": "auto", "dial": 29.0,
        "paused": false, "at": 63.2, "length": 300.0, "moment": "battle", "problems": [{ "file": "x.mp3", "why": "damaged" }, 4] })
    };
    t.write("state.json", state(json!(now() - 4)));
    let playing = s.playing().unwrap();
    assert!((67.0..70.0).contains(&playing.at), "{}", playing.at);
    assert_eq!((&*playing.tuned, &*playing.moment), ("auto", "battle"));
    assert_eq!(playing.problems, [("x.mp3".into(), "damaged".into())]);
    // From a game that is closed, or from the future.
    for written in [
        json!(now() - 20),
        json!(now() + 60),
        json!("x"),
        Value::Null,
    ] {
        t.write("state.json", state(written));
        assert_eq!(s.playing(), None);
    }
    t.write(
        "state.json",
        json!({ "written": now(), "playing": "../x", "at": -5, "length": "a", "moment": "boo", "problems": {}, "paused": 1 }),
    );
    assert_eq!(s.playing().unwrap().at.floor(), 0.0);
    assert_eq!(s.playing().unwrap().song, "");
    assert_eq!(s.playing().unwrap().other, "");
    // Another mod's station stands only in the game.
    let theirs =
        |name| json!({ "written": now(), "tuned": "some_mod/Hits", "name": name, "dial": 63 });
    t.write("state.json", theirs("Hits"));
    let playing = s.playing().unwrap();
    assert_eq!((&*playing.other, &*playing.tuned), ("Hits", ""));
    t.write("state.json", theirs(""));
    assert_eq!(s.playing().unwrap().other, "Another mod's station");
    t.write("kept.json", json!({ "tuned": "9c1e77ab", "dial": 49.5 }));
    assert_eq!(s.parked().dial, 49.5);

    s.ask("tune", "", "9c1e77ab").unwrap();
    s.ask("next", "", "").unwrap();
    let ask = t.read("ask.json");
    assert_eq!((&ask["number"], &ask["do"]), (&json!(2), &json!("next")));
    assert!(s.ask("explode", "", "").is_err());
}

/// The same folders, with mods that bring stations: id, name, what the file says.
fn with(t: Try, mods: &[(&str, &str, Value)], is_on: bool) -> Try {
    let guests = mods.iter().map(|(id, name, station)| {
        let dir = t._dir.path().join("mods").join(id);
        fs::create_dir_all(dir.join("songs")).unwrap();
        fs::write(dir.join("songs/one.ogg"), "x").unwrap();
        let (id, name, station) = (id.to_string(), name.to_string(), station.clone());
        Guest {
            id,
            name,
            dir,
            station,
            is_on,
        }
    });
    let store = Store::new(t._dir.path(), "radio", &t._dir.path().join("mod"));
    let store = store.with_guests(guests.collect());
    Try { store, ..t }
}

#[test]
fn stations_of_other_mods_stand_beside_the_players_own() {
    let rock = json!({ "format": 1, "name": "Old Rock", "dial": 60.0, "songs": [
        { "file": "songs/one.ogg", "title": "One", "artist": "Nobody", "seconds": 200.5, "gain": -3 },
        "songs/two.ogg", 5, { "title": "No file" }, { "file": "../../mod/ambience/low.ogg" },
    ] });
    let t = start(&[("aa", "Mine", "", 100.0)]);
    let own = t.store.new_list("Loud ones", 60.0, &["aa".into()]).unwrap();
    let t = with(t, &[("rock", "Rock for Radio", rock.clone())], true);
    let all = t.store.playlists().unwrap();
    let station = all.iter().find(|p| p.id == "rock/Old Rock").unwrap();
    assert_eq!((station.dial, station.of_the_mod), (60.5, true));
    assert_eq!(station.from, "Rock for Radio");
    let songs = t.store.guest_songs();
    let short = songs
        .iter()
        .map(|s| (s.id.as_str(), s.title.as_str(), s.gone));
    let short: Vec<_> = short.collect();
    assert_eq!(
        short,
        [
            ("rock/Old Rock/0", "One", false),
            ("rock/Old Rock/1", "two", true),
            ("rock/Old Rock/2", "low", true),
        ]
    );
    assert_eq!((songs[0].seconds, songs[0].gain), (200.5, -3.0));
    assert!(t.store.songs().unwrap().iter().all(|s| s.from.is_empty()));
    // To be listened to, and only what is in the mod's folder.
    let file = |n: usize| t.store.file_of(&format!("rock/Old Rock/{n}"), false);
    assert!(file(0).unwrap().ends_with("mods/rock/songs/one.ogg"));
    assert!((1..5).all(|n| file(n).is_none()));
    assert!(t.store.file_of("rock/Old Rock/0", true).is_none());

    // The player's own never moves because of it, and nothing new comes onto its place.
    assert_eq!(t.dial(&own), 60.0);
    let new = t.store.new_list("Another", 60.0, &[]).unwrap();
    assert_eq!((t.dial("rock/Old Rock"), t.dial(&new)), (60.5, 61.0));
    t.store.move_list(&own, 58.0, false).unwrap();
    assert_eq!(t.dial("rock/Old Rock"), 60.0);
    for swap in [false, true] {
        let why = t.store.move_list(&own, 60.0, swap).unwrap_err();
        assert_eq!(why, "Old Rock is on 60.0.");
    }

    // Nothing changes it, and any line of Auto can have it.
    let id = "rock/Old Rock";
    assert!(t.store.step(id, &Step::Shuffle(true)).is_err());
    assert!(t
        .store
        .step(id, &Step::Put(vec!["aa".into()], None))
        .is_err());
    assert!(t.store.remove_list(id).is_err());
    t.store.set_line("battle", id).unwrap();
    assert_eq!(t.store.auto().unwrap()[2], id);
    t.store.ask("tune", "", id).unwrap();
    let parked = (id.to_string(), 60.0);
    let is = t.store.parked();
    assert_eq!((is.tuned, is.dial), parked);
    t.write("state.json", json!({ "written": now(), "playlist": id, "tuned": id, "playing": "rock/Old Rock/0", "name": "Old Rock" }));
    let plays = t.store.playing().unwrap();
    assert_eq!((plays.tuned.as_str(), plays.other.as_str()), (id, ""));
    assert_eq!(plays.song, "rock/Old Rock/0");

    // Switched off, Ambience stands in for it. The choice and its place are kept.
    let t = with(t, &[("rock", "Rock for Radio", rock)], false);
    assert!(!t.store.playlists().unwrap().iter().any(|p| p.id == id));
    assert_eq!(
        t.store.switched_off(),
        [("rock".to_string(), "Old Rock".to_string(), 60.0)]
    );
    assert_eq!(t.store.auto().unwrap()[2], AMBIENCE);
    assert_eq!(t.read("moments.json")["moments"]["battle"]["playlist"], id);
    assert!(!t.store.playing().unwrap().other.is_empty());
    assert!(t.store.file_of("rock/Old Rock/0", false).is_none());
    let why = t.store.move_list(&own, 60.0, true).unwrap_err();
    assert_eq!(why, "60.0 is kept for a station from a mod.");
}

#[test]
fn places_of_stations_from_mods_are_the_same_for_everybody() {
    let on = |name: &str, dial: Value| json!({ "format": 1, "name": name, "dial": dial, "songs": ["songs/one.ogg"] });
    let t = start(&[]);
    let own = t.store.new_list("Mine", 30.0, &[]).unwrap();
    let t = with(
        t,
        &[
            ("z", "Z", on("Same place", json!(66.5))),
            ("a", "A", on("Same place", json!(66.5))),
            ("b", "B", on("Anywhere", json!(null))),
            ("c", "C", on("On the game's", json!(52.1))),
            ("d", "D", on("On Ambience", json!(45))),
            ("e", "E", on("Too far", json!(1e300))),
            ("f", "F", on("Too low", json!(3))),
            ("g", "G", on("Wrong", json!("66.5"))),
        ],
        true,
    );
    let dials = [
        "a/Same place",
        "z/Same place",
        "c/On the game's",
        "d/On Ambience",
        "e/Too far",
        "f/Too low",
        &own,
        "b/Anywhere",
        "g/Wrong",
    ];
    let dials = dials.map(|id| t.dial(id));
    assert_eq!(
        dials,
        [66.5, 67.0, 53.0, 45.5, 87.5, 31.0, 30.0, 30.5, 31.5]
    );
}

#[test]
fn strange_stations_of_mods_do_no_harm() {
    let songs = json!(["songs/one.ogg"]);
    let bad = [
        json!(null),
        json!([]),
        json!({ "name": 5, "songs": songs }),
        json!({ "name": " \u{202e} ", "songs": songs }),
        json!({ "name": "No songs", "songs": [] }),
        json!({ "name": "No songs", "songs": "songs/one.ogg" }),
        json!({ "name": "No files", "songs": [null, 1, {}, { "file": 3 }] }),
        json!({ "name": "A mission's", "mission": "Cold Engine", "songs": songs }),
    ];
    let mods: Vec<_> = bad.into_iter().map(|b| ("bad", "Bad", b)).collect();
    let t = with(start(&[]), &mods, true);
    assert_eq!(t.store.playlists().unwrap().len(), 1);

    let many =
        json!({ "name": format!("{}\n", "a".repeat(5000)), "songs": vec!["songs/one.ogg"; 5000] });
    let t = with(t, &[("many", "<b>Many</b>", many)], true);
    let all = t.store.playlists().unwrap();
    assert_eq!((all[1].songs.len(), all[1].name.len()), (100, 60));
    assert_eq!(all[1].id, format!("many/{}", "a".repeat(100)));
}
