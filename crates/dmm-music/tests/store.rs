use dmm_music::{
    share,
    store::{Step, Store},
};
use serde_json::{json, Value};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{atomic::AtomicBool, Arc};

fn never() -> Arc<AtomicBool> {
    Arc::new(AtomicBool::new(false))
}

/// Two seconds of a tone, each number another one.
fn wav(path: &Path, tone: u32) -> PathBuf {
    let samples = (0..16_000u32).map(|i| ((i * tone / 40 % 200) as i16 - 100) * 90);
    let data: Vec<u8> = samples.flat_map(i16::to_le_bytes).collect();
    let mut out = b"RIFF".to_vec();
    out.extend((36 + data.len() as u32).to_le_bytes());
    out.extend(b"WAVEfmt \x10\0\0\0\x01\0\x01\0");
    out.extend(8000u32.to_le_bytes());
    out.extend(16_000u32.to_le_bytes());
    out.extend(b"\x02\0\x10\0data");
    out.extend((data.len() as u32).to_le_bytes());
    out.extend(data);
    fs::write(path, out).unwrap();
    path.into()
}

struct Try {
    _dir: tempfile::TempDir,
    from: PathBuf,
    store: Store,
}

fn start() -> Try {
    let dir = tempfile::tempdir().unwrap();
    let from = dir.path().join("Music");
    let own = dir.path().join("mod/ambience");
    fs::create_dir_all(&from).unwrap();
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("low.ogg"), "x").unwrap();
    let library = json!({
        "songs": [{ "id": "ambience-low-sun", "file": "low.ogg", "title": "Low Sun", "seconds": 300 }],
        "playlist": { "id": "ambience", "name": "Ambience", "songs": ["ambience-low-sun"] },
    });
    fs::write(own.join("library.json"), library.to_string()).unwrap();
    let store = Store::new(dir.path(), "radio", &dir.path().join("mod"));
    Try {
        _dir: dir,
        from,
        store,
    }
}

fn add(t: &Try, names: &[&str]) -> Vec<String> {
    let files: Vec<_> = (names.iter().enumerate())
        .map(|(i, n)| wav(&t.from.join(n), i as u32 + 7))
        .collect();
    let added = t.store.add(&files, &never(), &|_| {}).unwrap();
    added.into_iter().map(|a| a.id.unwrap()).collect()
}

#[test]
fn adds_removes_and_puts_back() {
    let t = start();
    let ids = add(&t, &["Night Drive.wav", "CON.wav", "a_b.wav"]);
    let songs = t.store.songs().unwrap();
    let titles: Vec<_> = songs.iter().map(|s| s.title.as_str()).collect();
    assert_eq!(titles[0], "Low Sun");
    assert_eq!((songs.len(), titles.contains(&"a b")), (4, true));
    assert!(t.store.dir().join("songs/Song CON.qoa").is_file());
    assert!(songs.iter().all(|s| !s.gone));

    // The same song under another name.
    fs::copy(t.from.join("CON.wav"), t.from.join("other.wav")).unwrap();
    let again = t
        .store
        .add(&[t.from.join("other.wav")], &never(), &|_| {})
        .unwrap();
    assert_eq!(again[0].id.as_ref(), Some(&ids[1]));
    assert!(again[0].why.is_some());

    // The original isn't needed any more, and a removed song keeps its place in its lists.
    fs::remove_dir_all(&t.from).unwrap();
    let list = t.store.new_list("Night", 0.0, &ids).unwrap();
    t.store.remove(&ids[..1]).unwrap();
    assert_eq!(t.store.songs().unwrap().len(), 3);
    assert_eq!(t.store.removed().unwrap()[0].title, "Night Drive");
    assert!(!t.store.dir().join("songs/Night Drive.qoa").exists());
    t.store.put_back(&ids[0]).unwrap();
    assert!(t.store.songs().unwrap().iter().all(|s| !s.gone));
    assert_eq!(t.store.playlists().unwrap()[1].songs, ids);

    t.store.remove(&ids[..1]).unwrap();
    t.store.empty_removed().unwrap();
    assert!(t.store.put_back(&ids[0]).is_err());
    assert_eq!(t.store.playlists().unwrap()[1].songs, ids[1..]);
    assert_eq!(t.store.playlists().unwrap()[1].id, list);
}

#[test]
fn takes_in_what_was_put_there_by_hand() {
    let t = start();
    let songs = t.store.dir().join("songs");
    fs::create_dir_all(&songs).unwrap();
    wav(&songs.join("By hand.wav"), 5);
    fs::write(songs.join("notes.txt"), "x").unwrap();
    let found = t.store.adopt(&never()).unwrap();
    assert_eq!(found.iter().filter(|a| a.id.is_some()).count(), 1);
    assert!(songs.join("By hand.qoa").is_file());
    assert!(t.store.dir().join("removed/By hand.wav").is_file());
    assert!(t
        .store
        .adopt(&never())
        .unwrap()
        .iter()
        .all(|a| a.id.is_none()));
    assert_eq!(t.store.songs().unwrap().len(), 2);
}

#[test]
fn small_steps_of_two_writers_all_count() {
    let t = start();
    let ids = add(&t, &["1.wav", "2.wav", "3.wav", "4.wav"]);
    let id = t.store.new_list("Night", 0.0, &ids).unwrap();
    // The game writes the same file in between, as Godot does: numbers with a point.
    let file = t.store.dir().join(format!("playlists/{id}.json"));
    let mut json: Value = serde_json::from_slice(&fs::read(&file).unwrap()).unwrap();
    json["songs"]
        .as_array_mut()
        .unwrap()
        .push("ambience-low-sun".into());
    json["number"] = json!(7.0);
    json["dial"] = json!(92.1);
    fs::write(&file, json.to_string()).unwrap();
    let step = |s: Step| t.store.step(&id, &s).unwrap();
    step(Step::Put(
        vec![ids[3].clone(), ids[0].clone()],
        Some(ids[1].clone()),
    ));
    step(Step::Take(vec![ids[2].clone()]));
    let songs = t.store.playlists().unwrap()[1].songs.clone();
    assert_eq!(
        songs,
        [&ids[3], &ids[0], &ids[1], &"ambience-low-sun".to_string()].map(String::clone)
    );
    // In front of itself nothing changes.
    step(Step::Put(vec![ids[0].clone()], Some(ids[0].clone())));
    assert_eq!(t.store.playlists().unwrap()[1].songs, songs);
    let json: Value = serde_json::from_slice(&fs::read(&file).unwrap()).unwrap();
    assert_eq!((&json["number"], &json["dial"]), (&json!(9), &json!(92.1)));

    // A step on a list that the game took out brings nothing back.
    let kept = t.store.remove_list(&id).unwrap();
    assert!(t.store.step(&id, &Step::Shuffle(true)).is_err());
    assert_eq!(t.store.playlists().unwrap().len(), 1);
    t.store.put_back_list(&kept).unwrap();
    assert_eq!(t.store.playlists().unwrap()[1].songs, songs);
    assert!(t.store.step("ambience", &Step::Shuffle(true)).is_err());
    assert!(t.store.step("../../x", &Step::Shuffle(true)).is_err());
}

#[test]
fn moments_skipping_and_asking() {
    let t = start();
    t.store.set_moment("fight", Some("ambience")).unwrap();
    t.store.set_moment("menu", Some("")).unwrap();
    t.store.set_moment("menu", None).unwrap();
    t.store.set_skip("ambience-low-sun", true).unwrap();
    assert!(t.store.songs().unwrap()[0].skip);
    assert_eq!(
        Value::Object(t.store.moments().unwrap()),
        json!({ "fight": { "playlist": "ambience" } })
    );
    t.store.ask("play", "x", "").unwrap();
    t.store.ask("next", "", "").unwrap();
    let ask = fs::read_to_string(t.store.dir().join("ask.json")).unwrap();
    assert_eq!(serde_json::from_str::<Value>(&ask).unwrap()["number"], 2);
    assert!(t.store.state().is_none());
    fs::write(t.store.dir().join("state.json"), r#"{"written": 5}"#).unwrap();
    assert!(t.store.state().is_none());
}

#[test]
fn never_writes_over_what_it_cannot_read() {
    let t = start();
    add(&t, &["1.wav", "2.wav"]);
    let library = t.store.dir().join("library.json");
    fs::write(&library, "{ half").unwrap();
    assert!(t.store.songs().is_err());
    assert!(t
        .store
        .add(&[wav(&t.from.join("3.wav"), 99)], &never(), &|_| {})
        .is_err());
    assert_eq!(fs::read_to_string(&library).unwrap(), "{ half");
    assert!(t.store.mend().unwrap());
    assert_eq!(t.store.songs().unwrap().len(), 3);
    // Both lost: the files are still there.
    fs::remove_file(&library).unwrap();
    fs::remove_file(t.store.dir().join("library.copy.json")).unwrap();
    t.store.adopt(&never()).unwrap();
    assert_eq!(t.store.songs().unwrap().len(), 3);
    assert!(t.store.dir().join("library.damaged.json").is_file());
}

#[test]
fn hostile_files_reach_nothing_outside() {
    let t = start();
    let songs: Vec<Value> = [
        "../../x",
        "\\\\server\\a.mp3",
        "C:x.mp3",
        "/etc/passwd",
        "a\u{0}b",
        "NUL.mp3",
        "",
    ]
    .iter()
    .map(|f| json!({ "id": "abc", "file": f }))
    .chain([
        json!({ "id": "../x", "file": "a.mp3" }),
        json!(5),
        json!({ "id": [], "file": {} }),
    ])
    .collect();
    fs::create_dir_all(t.store.dir().join("playlists")).unwrap();
    fs::write(
        t.store.dir().join("library.json"),
        json!({ "songs": songs }).to_string(),
    )
    .unwrap();
    fs::write(
        t.store.dir().join("playlists/ab.json"),
        r#"{"songs": 5, "name": {}, "place": 1e999}"#,
    )
    .ok();
    fs::write(
        t.store.dir().join("playlists/ac.json"),
        r#"{"songs": ["../x", "ok", "ok", 4]}"#,
    )
    .unwrap();
    assert_eq!(t.store.songs().unwrap().len(), 1);
    assert_eq!(t.store.file_of("abc", false), None);
    let lists = t.store.playlists().unwrap();
    assert_eq!(lists.last().unwrap().songs, ["ok"]);
}

#[test]
fn shares_a_list_as_text() {
    let t = start();
    let ids = add(&t, &["Night | Drive.wav", "Two.wav"]);
    t.store.retitle(&ids[1], "Two`", "Ferrow").unwrap();
    let mut all = ids.clone();
    all.insert(1, "ambience-low-sun".into());
    let id = t.store.new_list("Long nights", 57.0, &all).unwrap();
    t.store
        .step(&id, &Step::Often(ids[1].clone(), "rarely".into()))
        .unwrap();
    let list = t.store.playlists().unwrap().pop().unwrap();
    let text = share::text(&list, &t.store.songs().unwrap());
    assert!(text.starts_with("57.0 Long nights\n```\n1. "), "{text}");

    // Back to oneself: the same songs, and the next free frequency.
    let same = t
        .store
        .paste(&format!("{text}\nhave fun\n9. nothing"))
        .unwrap();
    let lists = t.store.playlists().unwrap();
    let same = lists.iter().find(|p| p.id == same).unwrap();
    assert_eq!(
        (&same.songs, same.dial, &*same.name),
        (&all, 57.5, "Long nights")
    );
    assert_eq!((&same.often, same.wanted.len()), (&list.often, 0));

    // To somebody who has other files: one is found by its name, one is waited for.
    let u = start();
    let theirs = wav(&u.from.join("two.wav"), 77);
    u.store.add(&[theirs], &never(), &|_| {}).unwrap();
    let id = u.store.paste(&text).unwrap();
    let get = || {
        u.store
            .playlists()
            .unwrap()
            .into_iter()
            .find(|p| p.id == id)
            .unwrap()
    };
    assert_eq!(
        (get().wanted.len(), get().songs[1].as_str()),
        (1, "ambience-low-sun")
    );
    assert_eq!(get().often.len(), 1);
    let again = share::text(&get(), &u.store.songs().unwrap());
    assert_eq!(share::read(&again).2.len(), 3);
    let missing = wav(&u.from.join("Night _ Drive.wav"), 78);
    u.store.add(&[missing], &never(), &|_| {}).unwrap();
    assert_eq!(get().wanted.len(), 0);
    let own: Vec<_> = u.store.songs().unwrap().into_iter().map(|s| s.id).collect();
    assert!(get().songs.iter().all(|s| own.contains(s)));
    assert!(u.store.paste("nothing here").is_err());
}

#[test]
fn no_two_lists_share_a_frequency() {
    let t = start();
    let first = t.store.new_list("A", 61.5, &[]).unwrap();
    let lists = t.store.dir().join("playlists");
    let mut json: Value =
        serde_json::from_slice(&fs::read(lists.join(format!("{first}.json"))).unwrap()).unwrap();
    // As if copied there by hand, and one on the game's own.
    for (id, place, dial) in [
        ("aa", 5, 61.5),
        ("ab", 6, 87.5),
        ("ac", 7, 87.5),
        ("ad", 8, 52.0),
    ] {
        json["id"] = id.into();
        json["place"] = place.into();
        json["dial"] = dial.into();
        fs::write(lists.join(format!("{id}.json")), json.to_string()).unwrap();
    }
    let dials: Vec<f64> = t
        .store
        .playlists()
        .unwrap()
        .iter()
        .skip(1)
        .map(|p| p.dial)
        .collect();
    assert_eq!(dials, [61.5, 62.0, 87.5, 30.0, 53.0]);
    for i in 0..95 {
        t.store.new_list(&i.to_string(), 0.0, &[]).unwrap();
    }
    let mut dials: Vec<_> = t
        .store
        .playlists()
        .unwrap()
        .iter()
        .map(|p| (p.dial * 2.0) as i64)
        .collect();
    dials.sort();
    dials.dedup();
    assert_eq!(dials.len(), 100 + usize::from(dials.contains(&0)));
    assert!(t.store.new_list("one more", 0.0, &[]).is_err());
}
