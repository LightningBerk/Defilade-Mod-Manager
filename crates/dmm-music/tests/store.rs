use dmm_music::store::{Step, Store};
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
    let added = t.store.add(&files, &never(), &|_, _| {}).unwrap();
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
        .add(&[t.from.join("other.wav")], &never(), &|_, _| {})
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
fn never_writes_over_what_it_cannot_read() {
    let t = start();
    add(&t, &["1.wav", "2.wav"]);
    let library = t.store.dir().join("library.json");
    fs::write(&library, "{ half").unwrap();
    assert!(t.store.songs().is_err());
    assert!(t
        .store
        .add(&[wav(&t.from.join("3.wav"), 99)], &never(), &|_, _| {})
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
        r#"{"songs": ["../x", "abc", "abc", "gone", 4]}"#,
    )
    .unwrap();
    assert_eq!(t.store.songs().unwrap().len(), 1);
    assert_eq!(t.store.file_of("abc", false), None);
    let lists = t.store.playlists().unwrap();
    assert_eq!(lists.last().unwrap().songs, ["abc"]);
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

#[test]
fn many_changes_at_once_all_count() {
    let t = start();
    let ids = add(&t, &["1.wav", "2.wav", "3.wav", "4.wav"]);
    let list = t.store.new_list("Night", 0.0, &[]).unwrap();
    let more: Vec<_> = (0..8)
        .map(|i| wav(&t.from.join(format!("more {i}.wav")), 40 + i))
        .collect();
    std::thread::scope(|s| {
        s.spawn(|| t.store.add(&more, &never(), &|_, _| {}).unwrap());
        for id in &ids {
            let list = &list;
            let store = &t.store;
            s.spawn(move || {
                for n in 0..10 {
                    store.retitle(id, &format!("{id} {n}"), "x").unwrap();
                }
                let put = Step::Put(vec![id.clone()], None);
                store.step(list, &put).unwrap();
                store.set_skip(id, true).unwrap();
                store.set_even(id, false).unwrap();
            });
        }
    });
    let songs = t.store.songs().unwrap();
    assert_eq!(songs.len(), 13);
    for id in &ids {
        let song = songs.iter().find(|s| s.id == *id).unwrap();
        assert_eq!(
            (song.title.clone(), song.skip, song.even),
            (format!("{id} 9"), true, false)
        );
    }
    assert_eq!(t.store.playlists().unwrap()[1].songs.len(), 4);
}

#[test]
fn removes_and_puts_back_many() {
    let t = start();
    let ids = add(&t, &["a.wav", "a_.wav", "b.wav"]);
    let removed = t.store.dir().join("removed");
    fs::create_dir_all(&removed).unwrap();
    fs::write(removed.join("a.qoa"), "somebody else's").unwrap();
    t.store.remove(&ids).unwrap();
    assert_eq!(t.store.songs().unwrap().len(), 1);
    assert!(t.store.removed().unwrap().iter().all(|s| !s.gone));
    // As after a power cut: noted as removed, and one file wasn't moved yet.
    let songs = t.store.dir().join("songs");
    fs::rename(removed.join("b.qoa"), songs.join("b.qoa")).unwrap();
    assert_eq!(t.store.put_back_all(&ids).unwrap(), 3);
    assert!(t.store.songs().unwrap().iter().all(|s| !s.gone));
    assert!(t.store.put_back_all(&ids).is_err());
    assert_eq!(t.store.songs().unwrap().len(), 4);
}

#[test]
fn loudness_can_be_left_alone() {
    let t = start();
    let id = add(&t, &["a.wav"]).remove(0);
    let song = || t.store.songs().unwrap().pop().unwrap();
    let before = song();
    assert!(before.even && before.gain != 0.0 && before.added > 1_700_000_000);
    for _ in 0..2 {
        t.store.set_even(&id, false).unwrap();
        assert_eq!(
            (song().gain, song().measured, song().even),
            (0.0, before.gain, false)
        );
    }
    for _ in 0..2 {
        t.store.set_even(&id, true).unwrap();
        assert_eq!(song(), before);
    }
}

#[test]
fn finds_damaged_and_lost_songs_again() {
    let t = start();
    let ids = add(&t, &["a.wav", "b.wav", "c.wav", "d.wav"]);
    let list = t.store.new_list("Night", 0.0, &ids).unwrap();
    let songs = t.store.dir().join("songs");
    let song = |id: &str| t.store.songs().unwrap().into_iter().find(|s| s.id == id);
    let state = |id: &str| song(id).map(|s| (s.gone, s.damaged));
    let good = fs::read(songs.join("a.qoa")).unwrap();

    fs::write(songs.join("a.qoa"), "nothing").unwrap();
    // Another song under the same name: it can be played, so it stays.
    wav(&songs.join("b.qoa"), 70);
    fs::remove_file(songs.join("c.qoa")).unwrap();
    fs::remove_file(songs.join("d.qoa")).unwrap();
    t.store.adopt(&never()).unwrap();
    assert_eq!(state(&ids[0]), Some((false, true)));
    assert_eq!(state(&ids[1]), Some((false, false)));
    assert_eq!(state(&ids[2]), Some((true, false)));
    // It repairs itself if the right file is back.
    fs::write(songs.join("a.qoa"), &good).unwrap();
    t.store.adopt(&never()).unwrap();
    assert_eq!(state(&ids[0]), Some((false, false)));
    fs::write(songs.join("a.qoa"), "nothing").unwrap();
    t.store.adopt(&never()).unwrap();

    // In a folder with other songs.
    let other = wav(&t.from.join("other.wav"), 90);
    let files = [other.clone(), t.from.join("a.wav"), t.from.join("c.wav")];
    assert_eq!(t.store.find_lost(&files, &never()).unwrap(), 2);
    assert_eq!(t.store.songs().unwrap().len(), 5);
    assert_eq!(state(&ids[0]), Some((false, false)));
    assert_eq!(fs::read(songs.join("a.qoa")).unwrap(), good);
    assert_eq!(state(&ids[2]), Some((false, false)));

    // A different file takes the place of the last one.
    t.store.retitle(&ids[3], "Mine", "Me").unwrap();
    t.store.set_skip(&ids[3], true).unwrap();
    assert!(t.store.replace(&ids[0], &other, &never()).is_err());
    let new = t.store.replace(&ids[3], &other, &never()).unwrap();
    assert_eq!(song(&ids[3]), None);
    let now = song(&new).unwrap();
    assert_eq!((&*now.title, &*now.artist, now.skip), ("Mine", "Me", true));
    let lists = t.store.playlists().unwrap();
    let lists = lists.iter().find(|p| p.id == list).unwrap();
    assert_eq!(
        lists.songs,
        [&ids[0], &ids[1], &ids[2], &new].map(String::clone)
    );

    // The same file simply brings it back.
    fs::remove_file(songs.join("a.qoa")).unwrap();
    let same = t.store.replace(&ids[0], &t.from.join("a.wav"), &never());
    assert_eq!(
        (same.unwrap(), state(&ids[0])),
        (ids[0].clone(), Some((false, false)))
    );
}

#[test]
fn removed_songs_leave_their_stations_until_they_come_back() {
    let t = start();
    let files = [wav(&t.from.join("a.wav"), 1), wav(&t.from.join("b.wav"), 2)];
    let added = t.store.add(&files, &never(), &|_, _| {}).unwrap();
    let ids: Vec<String> = added.into_iter().filter_map(|a| a.id).collect();
    let list = t.store.new_list("Both", 0.0, &ids).unwrap();
    let on = || {
        let all = t.store.playlists().unwrap();
        all.into_iter().find(|p| p.id == list).unwrap().songs
    };
    t.store.remove(&ids[..1]).unwrap();
    assert_eq!(on(), ids[1..]);
    t.store.put_back(&ids[0]).unwrap();
    assert_eq!(on(), ids);
    t.store.remove(&ids[..1]).unwrap();
    t.store.empty_removed().unwrap();
    assert_eq!(on(), ids[1..]);
}

#[test]
fn takes_the_cover_beside_a_song() {
    let t = start();
    let cover_of = |name| t.store.file_of(&add(&t, &[name])[0], true);
    fs::write(t.from.join("cover.jpg"), "not a picture").unwrap();
    assert!(cover_of("a.wav").is_none());
    let red = image::RgbImage::from_pixel(300, 200, image::Rgb([200, 20, 20]));
    red.save(t.from.join("folder.png")).unwrap();
    // Another song, or the library knows it already.
    let two = add(&t, &["a.wav", "b.wav"]);
    let small = image::open(t.store.file_of(&two[1], true).unwrap()).unwrap();
    assert!(small.width() == small.height() && small.to_rgb8()[(5, 5)][0] > 150);
}

#[test]
fn says_when_it_is_full() {
    let t = start();
    add(&t, &["a.wav"]);
    let file = t._dir.path().join("mod_music/radio/library.json");
    let mut library: Value = serde_json::from_slice(&fs::read(&file).unwrap()).unwrap();
    let songs = library["songs"].as_array_mut().unwrap();
    for i in songs.len()..2000 {
        let mut song = songs[0].clone();
        song["id"] = format!("{i:016x}").into();
        songs.push(song);
    }
    fs::write(&file, library.to_string()).unwrap();
    let files = [4, 5, 6].map(|n| wav(&t.from.join(format!("{n}.wav")), n));
    let added = t.store.add(&files, &never(), &|_, _| {}).unwrap();
    assert!(added
        .iter()
        .all(|a| a.why.as_ref().unwrap().contains("full")));
}

#[test]
fn never_puts_back_more_than_it_shows() {
    let t = start();
    let ids = add(&t, &["a.wav", "b.wav"]);
    t.store.remove(&ids).unwrap();
    let file = t._dir.path().join("mod_music/radio/library.json");
    let mut library: Value = serde_json::from_slice(&fs::read(&file).unwrap()).unwrap();
    let one = library["removed"][0].clone();
    library["songs"] = (0..1999)
        .map(|i| {
            let mut song = one.clone();
            song["id"] = format!("{i:016x}").into();
            song
        })
        .collect();
    fs::write(&file, library.to_string()).unwrap();
    assert_eq!(t.store.put_back_all(&ids).unwrap(), 1);
    let left = t.store.removed().unwrap();
    assert_eq!(left.len(), 1);
    assert!(!left[0].gone);
    let why = t.store.put_back(&left[0].id).unwrap_err();
    assert!(why.to_string().contains("full"));
}

#[test]
fn emptying_takes_a_song_whose_file_was_in_use() {
    let t = start();
    let ids = add(&t, &["a.wav", "b.wav"]);
    let dir = t._dir.path().join("mod_music/radio");
    let before = t.store.songs().unwrap();
    let file = &before.iter().find(|s| s.id == ids[0]).unwrap().file;
    t.store.remove(&ids[..1]).unwrap();
    // As if the game had it open, and it couldn't be moved.
    fs::rename(dir.join("removed").join(file), dir.join("songs").join(file)).unwrap();
    t.store.empty_removed().unwrap();
    assert!(t.store.adopt(&never()).unwrap().is_empty());
    let after = t.store.songs().unwrap();
    assert!(after.iter().all(|s| s.id != ids[0]));
    assert!(after.iter().any(|s| s.id == ids[1] && !s.gone));
}

#[test]
fn emptying_leaves_a_file_put_there_again_by_hand() {
    let t = start();
    let ids = add(&t, &["a.wav"]);
    let dir = t._dir.path().join("mod_music/radio");
    let all = t.store.songs().unwrap();
    let file = &all.iter().find(|s| s.id == ids[0]).unwrap().file;
    let bytes = fs::read(dir.join("songs").join(file)).unwrap();
    t.store.remove(&ids).unwrap();
    fs::write(dir.join("songs").join(file), bytes).unwrap();
    t.store.empty_removed().unwrap();
    assert!(dir.join("songs").join(file).is_file());
}
