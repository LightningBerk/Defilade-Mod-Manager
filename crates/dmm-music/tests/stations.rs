use dmm_music::{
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
