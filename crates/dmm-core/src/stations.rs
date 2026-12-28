//! Mods that bring a station for our mod Defilade - Radio, which needs no script for that: a
//! file beside `mod.json` says all of it, and the songs lie in the mod's folder.

use crate::{
    mods::{read_json, read_strict_json},
    text::one_line,
    Result,
};
use serde_json::Value;
use std::fs;
use std::path::Path;

pub(crate) const FILE: &str = "radio_station.json";
/// Radio refuses larger ones and more songs than that.
const MAX_SIZE: u64 = 256 * 1024;
const MAX_SONGS: usize = 100;

#[derive(Debug, PartialEq)]
pub(crate) struct Station {
    pub name: String,
    pub songs: usize,
}

pub(crate) fn has_file(dir: &Path) -> bool {
    fs::symlink_metadata(dir.join(FILE)).is_ok_and(|f| f.is_file())
}

/// What its file holds, all of it text from a stranger, read as Godot reads it. Nothing if it has
/// no such file.
pub fn read(dir: &Path) -> Result<Option<Value>> {
    if !has_file(dir) {
        return Ok(None);
    }
    let file = dir.join(FILE);
    if fs::symlink_metadata(&file).is_ok_and(|f| f.len() > MAX_SIZE) {
        return Err(format!("{FILE} is larger than {} KB.", MAX_SIZE / 1024));
    }
    let json = read_json(&file)?;
    match json["format"].as_f64() {
        Some(format) if format >= 2.0 => {
            return Err(format!("{FILE} is made for a newer Defilade - Radio."))
        }
        Some(format) if format >= 1.0 => {}
        _ => return Err(format!("{FILE} has to say \"format\": 1.")),
    }
    Ok(Some(json))
}

/// What the mod in this folder brings. Nothing if it has no such file, and an error if Radio
/// couldn't use it. The songs themselves aren't looked at.
pub(crate) fn station(dir: &Path) -> Result<Option<Station>> {
    let Some(json) = read(dir)? else {
        return Ok(None);
    };
    let songs = json["songs"].as_array().map_or(0, Vec::len);
    match songs {
        0 => return Err(format!("{FILE} names no songs.")),
        1..=MAX_SONGS => {}
        _ => return Err(format!("{FILE} names more than {MAX_SONGS} songs.")),
    }
    let name = json.get("name").and_then(Value::as_str).unwrap_or_default();
    let name = one_line(name, 60);
    Ok(Some(Station { name, songs }))
}

/// What the author should mend, also what only Godot lets pass.
pub(crate) fn mistake(dir: &Path) -> Option<String> {
    let strict = || read_strict_json(&dir.join(FILE));
    match station(dir) {
        Ok(found) => found.and_then(|_| strict().err()),
        Err(why) => Some(why),
    }
}
