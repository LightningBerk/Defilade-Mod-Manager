//! The window's part of `dmm_core::lobby`.

pub mod back;
pub mod fresh;
mod marks;

pub use marks::*;

use crate::{change_settings, find_game, read_settings};
use dmm_core::Result;
use tauri::{plugin::TauriPlugin, AppHandle, Runtime};

/// Puts the switch, the way to the lobbies and the way back to one into the page. All of it in one
/// script, because a plugin has only one: another call of `js_init_script` takes the place of the first.
pub fn toggle<R: Runtime>() -> TauriPlugin<R> {
    let parts = [
        include_str!("toggle.js"),
        include_str!("way.js"),
        include_str!("back.js"),
    ];
    let all: String = parts.map(|p| format!("(() => {{\n{p}\n}})();\n")).concat();
    tauri::plugin::Builder::new("lobby-mods")
        .js_init_script(all)
        .build()
}

#[tauri::command(async)]
pub fn multiplayer_mods(app: AppHandle) -> bool {
    read_settings(&app).multiplayer_mods
}

#[tauri::command(async)]
pub fn set_multiplayer_mods(app: AppHandle, on: bool) -> Result<()> {
    change_settings(&app, |s| s.multiplayer_mods = on)
}

/// Whether the player may keep mods to themselves. That is for people who build them. Whoever chose some
/// in a test version still sees them, and can take that back.
#[tauri::command(async)]
pub fn can_keep_mods(app: AppHandle) -> bool {
    env!("CARGO_PKG_VERSION").contains("-test") || !read_settings(&app).private_mods.is_empty()
}

/// Every mod that is on or that the player keeps to themselves: id, name, whether they do.
#[tauri::command(async)]
pub fn private_mods(app: AppHandle) -> Vec<(String, String, bool)> {
    let kept = read_settings(&app).private_mods;
    let all = find_game(&app).map_or(vec![], |g| dmm_core::mods::list(&g));
    let mut out: Vec<(String, String, bool)> = vec![];
    for m in all {
        let is_kept = kept.contains(&m.id);
        if (m.active_folder || is_kept) && !out.iter().any(|(id, ..)| *id == m.id) {
            out.push((m.id, m.name, is_kept));
        }
    }
    out
}

/// Also counts for the running game, from the next look at its list on, but never in a match that has begun.
#[tauri::command(async)]
pub fn set_private_mod(app: AppHandle, id: String, on: bool) -> Result<()> {
    change_settings(&app, |s| {
        s.private_mods.retain(|i| *i != id);
        if on {
            s.private_mods.push(id);
        }
    })?;
    match find_game(&app) {
        Some(g) => dmm_core::lobby::set_private(&g, &read_settings(&app).private_mods),
        None => Ok(()),
    }
}
