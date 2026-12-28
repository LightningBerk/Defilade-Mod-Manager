//! Tries the reading of the game's numbers in a copy of the game, with nobody at the keyboard:
//! `try_numbers <folder of the copy> <new results folder> [arguments for the game]`
//!
//! The copy's folder holds `game`, with Defilade.exe and DefiladeSE, and `data`, which the game
//! gets as APPDATA. It is never the real install. The game starts three times, plays the beginning
//! of a skirmish each time and closes: with the battle in one process, the same without the
//! reading, to compare with, and in two. Other mods in the copy are switched off for that long.
//!
//! The results folder is also a `DMM_CONFIG_DIR`. `look.cmd` in it opens the window with what
//! was read, if the app lies beside this program. Everything but report.txt comes from the
//! game, so it stays on that computer.

use dmm_core::numbers::{self, Against, Fit, Reading, When};
use dmm_core::{extender, game::Game, mods, session};
use serde_json::{json, Value};
use std::ffi::OsString;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant, SystemTime};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

const TRIAL: &str = "dmm_try_numbers";
const SCRIPT: &str = include_str!("../../../dev/numbers/trial/main.gd");
/// The small mod ends the game by itself a little earlier.
const LONGEST: Duration = Duration::from_secs(330);
const LIBRARY: &str = "libsentry.windows.release.x86_64.dll";
const APPS: [&str; 3] = [
    "Defilade Mod Management.exe",
    "defilade-mod-manager.exe",
    "defilade-mod-manager",
];

fn main() -> Result<()> {
    let mut args = std::env::args_os().skip(1);
    let (Some(copy), Some(results)) = (args.next(), args.next()) else {
        return Err("Give the folder of the copy and a new folder for the results".into());
    };
    let extra: Vec<_> = args.collect();
    let (copy, results) = (std::path::absolute(copy)?, std::path::absolute(results)?);
    let steam = |c: std::path::Component| c.as_os_str().eq_ignore_ascii_case("steamapps");
    if copy.components().any(steam) {
        return Err("That is a Steam install. Use a copy elsewhere".into());
    }
    let data = copy.join("data");
    if !data.is_dir() {
        return Err("The copy has no data folder of its own, so it would use the real one".into());
    }
    // Before anything looks for the player's folder, and for the game too.
    std::env::set_var("APPDATA", &data);
    std::env::set_var("LOCALAPPDATA", copy.join("local"));
    let game = Game::at(&copy.join("game")).ok_or("Defilade isn't in the copy's game folder")?;
    if session::active(&game) {
        return Err("A Defilade is running. Close it first".into());
    }
    if extender::status(&game) != extender::Status::Installed {
        return Err("DefiladeSE isn't ready in that copy".into());
    }
    let own = game.mod_roots[0].join(TRIAL);
    if own.exists() || results.exists() {
        let (own, results) = (own.display(), results.display());
        return Err(format!("Remove {own} and {results} first").into());
    }
    let config = game.loader_config.clone().ok_or("No user folder")?;
    let user = config.parent().ok_or("No user folder")?.to_path_buf();
    fs::create_dir_all(&results)?;
    fs::create_dir_all(&user)?;
    let had = fs::read(&config).ok();
    if let Some(had) = &had {
        // In case this program is cut short.
        fs::write(results.join("defiladese_config-before.json"), had)?;
    }

    let mut report = Report {
        file: results.join("report.txt"),
        text: String::new(),
        failed: false,
    };
    let version = extender::version(&game).unwrap_or_default();
    report.say(&format!("     DefiladeSE {version}"));
    let trial = Trial {
        game: &game,
        own: &own,
        config: &config,
        user: &user,
        results: &results,
        store: results.join("numbers"),
        extra: &extra,
    };
    if let Err(e) = trial.all(&mut report) {
        report.check(&format!("finished ({e})"), false);
    }
    let _ = fs::remove_dir_all(&own);
    let back = match had {
        Some(had) => fs::write(&config, had),
        None => fs::remove_file(&config),
    };
    report.check("the copy's settings are as before", back.is_ok());
    report.say("Not tried here: a match with others.");
    match report.failed {
        true => Err("Something failed, see report.txt".into()),
        false => Ok(()),
    }
}

struct Report {
    file: PathBuf,
    text: String,
    failed: bool,
}

impl Report {
    /// Saved after each line, in case the run is cut short.
    fn say(&mut self, line: &str) {
        println!("{line}");
        self.text += &format!("{line}\n");
        let _ = fs::write(&self.file, &self.text);
    }

    fn check(&mut self, what: &str, ok: bool) {
        self.failed |= !ok;
        self.say(&format!("{} {what}", if ok { "ok  " } else { "FAIL" }));
    }
}

struct Trial<'a> {
    game: &'a Game,
    /// The small mod that starts the skirmish.
    own: &'a Path,
    config: &'a Path,
    user: &'a Path,
    results: &'a Path,
    store: PathBuf,
    extra: &'a [OsString],
}

impl Trial<'_> {
    fn all(&self, report: &mut Report) -> Result<()> {
        let settings = json!({ "game_dir": self.game.dir, "check_updates": false });
        fs::write(self.results.join("settings.json"), settings.to_string())?;
        let others: Vec<_> = mods::list(self.game).into_iter().map(|m| m.id).collect();
        for (name, processes, reading) in [
            ("one", "one", true),
            ("one-without", "one", false),
            ("two", "two", true),
        ] {
            let how = if reading { "" } else { ", without the reading" };
            report.say(&format!("\n== The battle in {processes}{how}"));
            self.round(name, processes, reading, &others, report)?;
        }
        report.say("\n== What was read");
        self.numbers(report)?;
        report.say("\n== The app");
        self.app(report)
    }

    /// What the app does from Play until the window is refreshed after the game.
    fn round(
        &self,
        name: &str,
        processes: &str,
        reading: bool,
        others: &[String],
        report: &mut Report,
    ) -> Result<()> {
        let two = processes == "two";
        let settings = json!({
            "disabled_mods": others, "battle_process": processes, "single_process_sp": !two,
        });
        fs::write(self.config, settings.to_string())?;
        let _ = fs::remove_dir_all(self.own);
        fs::create_dir(self.own)?;
        fs::write(self.own.join("main.gd"), SCRIPT)?;
        let manifest = json!({ "id": TRIAL, "name": "Try numbers", "version": "1" });
        fs::write(self.own.join("mod.json"), manifest.to_string())?;
        numbers::prepare(self.game, &self.store, reading)?;
        let helper = self.game.mod_roots[0].join("dmm_numbers");
        let there = helper.join("mod.json").exists();
        report.check(
            &format!("the helper is in place: {there}"),
            there == reading,
        );
        let library = self.game.dir.join(LIBRARY);
        let (before, saves) = (fs::read(&library)?, self.saves());
        if is_loader(&before) {
            report.say("     DefiladeSE's library was already in the game's folder");
        }

        let (since, begun) = (SystemTime::now(), Instant::now());
        let (mut child, mut guard) = (None, None);
        let started = session::play(
            self.game,
            true,
            || {
                let dir = self.game.dir.clone();
                guard = Some(std::thread::spawn(move || {
                    session::guard(&dir, None, None, None).map_err(|e| e.to_string())
                }));
                // It notes what the game's files look like, before the game starts.
                std::thread::sleep(Duration::from_secs(1));
                Ok(())
            },
            || {
                let run = Command::new(self.game.dir.join("Defilade.exe"))
                    .args(self.extra)
                    .current_dir(&self.game.dir)
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn();
                child = Some(run.map_err(|e| e.to_string())?);
                Ok(())
            },
        );
        let mut first = None;
        if let Some(child) = &mut child {
            while child.try_wait()?.is_none() {
                for when in When::ALL {
                    let file = helper.join(format!("{}.json", when.name()));
                    if when == When::Menu && first.is_none() && file.exists() {
                        first = Some(fs::read(&file)?);
                    }
                }
                if begun.elapsed() > LONGEST {
                    report.check("the game closed by itself", false);
                    stop(child)?;
                }
                std::thread::sleep(Duration::from_millis(200));
            }
            let code = child.wait()?;
            let took = begun.elapsed().as_secs();
            report.check(&format!("the game ended after {took} s, {code}"), {
                code.success()
            });
        }
        started?;

        let said = read(&self.own.join("said.json")).unwrap_or_default();
        report.check(
            &format!("the skirmish was played: {}", said["stage"]),
            said["stage"] == "done",
        );
        report.check("no match with others", said["online"] == false);
        report.check(
            &format!("DefiladeSE says two processes: {}", said["split"]),
            said["split"] == two,
        );
        let battle = self.own.join("battle.json").exists();
        report.check(
            &format!("mods ran in a battle's own process: {battle}"),
            battle == two,
        );
        pictures(&said["loading"], "from Play until the battle stood", report);
        for when in When::ALL {
            let name = when.name();
            let file = helper.join(format!("{name}.json"));
            let written = file.exists();
            report.check(
                &format!("the numbers were written: {name}, {written}"),
                written == reading,
            );
            let (during, after) = match reading {
                true => ("during the reading", "after the reading"),
                false => ("the first 5 seconds", "the next 5 seconds"),
            };
            pictures(&said[name]["during"], &format!("{name}, {during}"), report);
            pictures(&said[name]["after"], &format!("{name}, {after}"), report);
            if written {
                // Godot leaves control characters in its texts.
                let mut text = fs::read(&file)?;
                text.iter_mut().filter(|b| **b < 32).for_each(|b| *b = 32);
                work(
                    &serde_json::from_slice::<Value>(&text)?["work"],
                    name,
                    report,
                );
            }
        }
        if reading {
            let last = fs::read(helper.join("menu.json")).ok();
            report.check(
                "the battle left the menu's numbers alone",
                first.is_some() && first == last,
            );
        }

        let guard = guard.ok_or("no guard")?;
        let waiting = Instant::now();
        while !guard.is_finished() && waiting.elapsed() < Duration::from_secs(90) {
            std::thread::sleep(Duration::from_millis(500));
        }
        if !guard.is_finished() {
            return Err("a Defilade is still running, so the guard waits. Close it by hand".into());
        }
        guard.join().map_err(|_| "the guard panicked")??;
        self.logs(name, since, report);
        let at = Instant::now();
        numbers::collect(self.game, &self.store)?;
        report.say(&format!("     kept in {} ms", at.elapsed().as_millis()));
        report.check("the helper is gone", !helper.exists());
        if reading {
            let now = numbers::read(None, &self.store, When::Match)?;
            on_the_field(&now, &said["soldiers"], report);
        }
        report.check(
            "the game's own library is back",
            match fs::read(&library)? {
                now if is_loader(&before) => !is_loader(&now),
                now => now == before,
            },
        );
        report.check("the copy's saves are as before", self.saves() == saves);
        Ok(())
    }

    /// Path, size and date of what the player would miss.
    fn saves(&self) -> Vec<(PathBuf, u64, Option<SystemTime>)> {
        let mut found = Vec::new();
        let mut left = vec![self.user.join("campaigns"), self.user.join("saved_games")];
        while let Some(dir) = left.pop() {
            for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
                match entry.metadata() {
                    Ok(m) if m.is_dir() => left.push(entry.path()),
                    Ok(m) => found.push((entry.path(), m.len(), m.modified().ok())),
                    Err(_) => {}
                }
            }
        }
        found.sort();
        found
    }

    /// Keeps what the game and DefiladeSE wrote, and looks for trouble with our two mods.
    fn logs(&self, round: &str, since: SystemTime, report: &mut Report) {
        let into = self.results.join(format!("logs-{round}"));
        let _ = fs::create_dir_all(&into);
        let mut trouble = 0;
        let places = [
            self.user.join("logs"),
            self.user.to_path_buf(),
            self.game.mod_roots[0].join("DefiladeSE"),
        ];
        for (n, place) in places.iter().enumerate() {
            for entry in fs::read_dir(place).into_iter().flatten().flatten() {
                let (path, name) = (entry.path(), entry.file_name());
                let new = entry.metadata().and_then(|m| m.modified());
                let new = new.is_ok_and(|at| at >= since);
                if !new || path.extension().is_none_or(|e| e != "log") {
                    continue;
                }
                let text =
                    String::from_utf8_lossy(&fs::read(&path).unwrap_or_default()).to_string();
                let ours = |l: &&str| l.contains("dmm_numbers") || l.contains(TRIAL);
                let bad = |l: &&str| l.to_lowercase().contains("error") || l.contains("Failed");
                trouble += text.lines().filter(ours).filter(bad).count();
                let _ = fs::write(into.join(format!("{n}-{}", name.to_string_lossy())), text);
            }
        }
        report.check(
            &format!("lines in the logs about trouble with our mods: {trouble}"),
            trouble == 0,
        );
    }

    fn numbers(&self, report: &mut Report) -> Result<()> {
        for when in When::ALL {
            let name = when.name();
            let now = numbers::read(None, &self.store, when)?;
            report.say(&format!(
                "     {name}: Defilade {}, mods: {}",
                now.game,
                now.mods.join(", ")
            ));
            self.look(&now, report);
            card(&now, report);
            let told = numbers::told(&self.store, &now);
            let odd: Vec<_> = told.iter().filter(|t| t.fit != Fit::Same).collect();
            let titles: Vec<_> = odd.iter().map(|t| t.title.as_str()).collect();
            let what = format!(
                "{name}: {} explanations fit this version{}",
                told.len(),
                match odd.is_empty() {
                    true => String::new(),
                    false => format!(", but not {}", titles.join(", ")),
                }
            );
            report.check(&what, odd.is_empty());

            let into = self.results.join(format!("tables-{name}"));
            fs::create_dir_all(&into)?;
            let menu = match when {
                When::Match => Some(numbers::changes(None, &self.store, when, Against::Menu)?),
                When::Menu => None,
            };
            if let Some(menu) = &menu {
                report.say(&format!(
                    "     {} numbers are different in the battle than at the menu",
                    menu.changes.len() + menu.left_out
                ));
            }
            numbers::write_all(&now, &told, &into)?;
            let page = self.results.join(format!("{name}.html"));
            numbers::write_page(&now, &told, menu.as_ref(), &page)?;
            // The first round against the second. A script may keep something of the moment, such
            // as a time, but the tables shouldn't change.
            let last = numbers::changes(None, &self.store, when, Against::Last)?;
            let (moment, tables): (Vec<_>, Vec<_>) =
                last.changes.iter().partition(|c| c.place.ends_with(".gd"));
            let what = format!(
                "{name}: the two rounds differ in {} cells of tables, {} curves and {} values of scripts",
                tables.len(),
                last.curves.len(),
                moment.len() + last.left_out
            );
            match when {
                When::Menu => report.check(&what, tables.is_empty() && last.curves.is_empty()),
                // Another map can be another battle.
                When::Match => report.say(&format!("     {what}")),
            }
            for c in tables.iter().chain(&moment).take(10) {
                report.say(&format!("       {}: {}", c.place, c.what));
            }
        }
        Ok(())
    }

    fn look(&self, now: &Reading, report: &mut Report) {
        let name = now.when.name();
        report.check(
            &format!("{name}: names that are gone: {}", now.missing.join(", ")),
            now.missing.is_empty(),
        );
        report.say(&format!(
            "     {name}: scripts the game hasn't loaded yet, so their numbers are left out: {}",
            now.not_loaded.join(", ")
        ));
        report.check(
            &format!("{name}: the game's version is known: {}", now.game),
            !now.game.is_empty(),
        );
        for s in &now.sheets {
            let cells = s.rows.iter().flatten();
            let empty = cells.filter(|c| c.is_null()).count();
            let (rows, columns) = (s.rows.len(), s.columns.len());
            report.check(
                &format!(
                    "{name}: table {}: {rows} rows, {columns} columns, {empty} cells empty",
                    s.id
                ),
                rows > 0 && empty < rows * columns,
            );
        }
        for c in &now.curves {
            let points: usize = c.lines.iter().map(|l| l.points.len()).sum();
            // One value everywhere can be right, but somebody should look at it.
            let flat = |l: &&numbers::Line| l.points.windows(2).all(|p| p[0][1] == p[1][1]);
            let flat = c.lines.iter().filter(flat).count();
            let lines = c.lines.len();
            report.check(
                &format!(
                    "{name}: curve {}: {lines} lines, {points} points, {flat} lines flat",
                    c.id
                ),
                points > 0,
            );
        }
        let values: usize = now
            .values
            .values()
            .map(|s| s.constants.len() + s.variables.len())
            .sum();
        report.check(
            &format!("{name}: {} scripts with {values} values", now.values.len()),
            values > 0,
        );
    }

    /// Asks the app as an AI program does, if it lies beside this program.
    fn app(&self, report: &mut Report) -> Result<()> {
        let here = std::env::current_exe()?;
        let here = here.parent().ok_or("no folder")?;
        let Some(app) = APPS.iter().map(|n| here.join(n)).find(|p| p.is_file()) else {
            report.say("     The app isn't beside this program, so it wasn't asked");
            return Ok(());
        };
        let call = |id: u32, name: &str, with: Value| {
            json!({"jsonrpc": "2.0", "id": id, "method": "tools/call",
                "params": {"name": name, "arguments": with}})
        };
        let asked = [
            json!({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
                "protocolVersion": "2025-06-18", "capabilities": {},
                "clientInfo": {"name": "try", "version": "1"}}}),
            json!({"jsonrpc": "2.0", "method": "notifications/initialized"}),
            json!({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}),
            call(3, "list", json!({})),
            call(4, "sheet", json!({"id": "vehicles"})),
            call(5, "changes", json!({"when": "match", "against": "menu"})),
        ];
        let mut run = Command::new(&app)
            .arg("mcp")
            .env("DMM_CONFIG_DIR", self.results)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()?;
        // Dropped after the last line, which ends the program.
        let mut to = run.stdin.take().ok_or("no input")?;
        for line in &asked {
            writeln!(to, "{line}")?;
        }
        drop(to);
        let said = run.wait_with_output()?;
        let answers: Vec<Value> = String::from_utf8_lossy(&said.stdout)
            .lines()
            .filter_map(|l| serde_json::from_str(l).ok())
            .collect();
        for id in 1..=5 {
            let answer = answers.iter().find(|a| a["id"] == id);
            let good = |a: &Value| a["result"].is_object() && a["result"]["isError"] != true;
            let size = answer.map_or(0, |a| a.to_string().len());
            report.check(
                &format!("the app answers question {id} of an AI program, {size} letters"),
                answer.is_some_and(good),
            );
        }
        let look = format!(
            "@echo off\r\nchcp 65001 >nul\r\nset \"APPDATA={}\"\r\nset \"DMM_CONFIG_DIR={}\"\r\nstart \"\" \"{}\"\r\n",
            self.user.ancestors().nth(3).unwrap_or(self.user).display(),
            self.results.display(),
            app.display()
        );
        fs::write(self.results.join("look.cmd"), look)?;
        Ok(())
    }
}

/// The curves about soldiers against the game's unit card, which works them out by itself.
/// Only for factions that shoot as straight as normal, because the curves are for those.
fn card(now: &Reading, report: &mut Report) {
    let name = now.when.name();
    let Some(cards) = now.sheets.iter().find(|s| s.id == "cards") else {
        return report.check(&format!("{name}: there is a card to compare with"), false);
    };
    let at = |row: &[Value], column: &str| -> Value {
        let at = cards.columns.iter().position(|c| c.name == column);
        at.map(|at| row[at].clone()).unwrap_or_default()
    };
    let (mut compared, mut wrong) = (0, Vec::new());
    for row in &cards.rows {
        if at(row, "cone.aim").as_f64() != Some(1.0) {
            continue;
        }
        let (id, walk) = (at(row, "id"), at(row, "move.walk").as_f64());
        let kind = id.as_str().unwrap_or_default().rsplit_once(' ');
        let kind = kind.unwrap_or_default().0;
        for (curve, x, theirs) in [
            (
                "hit_chance",
                Some(30.0),
                at(row, "cone.hit")["settled"].as_f64(),
            ),
            ("cone_fear", Some(0.0), at(row, "cone.settled").as_f64()),
            ("cone_fear", Some(1.0), at(row, "cone.pinned").as_f64()),
            ("cone_speed", walk, at(row, "cone.walking").as_f64()),
        ] {
            let ours = x.and_then(|x| point(now, curve, kind, x));
            let same = |(a, b): (f64, f64)| (a - b).abs() <= b.abs() * 0.01;
            compared += 1;
            if !ours.zip(theirs).is_some_and(same) {
                wrong.push(format!("{id} {curve}: {ours:?}, the card {theirs:?}"));
            }
        }
    }
    report.check(
        &format!(
            "{name}: {compared} values of curves are those of the game's unit card{}",
            wrong
                .iter()
                .take(5)
                .map(|w| format!("; {w}"))
                .collect::<String>()
        ),
        compared > 0 && wrong.is_empty(),
    );
}

/// The value of a curve, on a straight line between the two points beside it.
fn point(now: &Reading, curve: &str, line: &str, x: f64) -> Option<f64> {
    let curve = now.curves.iter().find(|c| c.id == curve)?;
    let points = &curve.lines.iter().find(|l| l.name == line)?.points;
    let two = points.windows(2).find(|p| p[0][0] <= x && x <= p[1][0])?;
    let part = (x - two[0][0]) / (two[1][0] - two[0][0]);
    Some(two[0][1] + part * (two[1][1] - two[0][1]))
}

/// The table against the card of soldiers who stood in the battle.
fn on_the_field(now: &Reading, men: &Value, report: &mut Report) {
    let men = men.as_array().map(Vec::as_slice).unwrap_or(&[]);
    let cards = now.sheets.iter().find(|s| s.id == "cards");
    let same = |man: &&Value| {
        cards.is_some_and(|s| {
            let at = |name| s.columns.iter().position(|c| c.name == name);
            let is = |row: &[Value], name, value: &Value| {
                let ours = at(name).and_then(|at| row[at].as_f64());
                ours.zip(value.as_f64())
                    .is_some_and(|(a, b)| (a - b).abs() <= b.abs() * 0.01)
            };
            s.rows.iter().any(|row| {
                is(row, "kind", &man["kind"])
                    && is(row, "faction", &man["faction"])
                    && is(row, "cone.settled", &man["settled"])
                    && is(row, "weapon.damage", &man["damage"])
            })
        })
    };
    let good = men.iter().filter(same).count();
    let what = format!(
        "{good} of {} soldiers on the field have the card of the table",
        men.len()
    );
    match men.len() {
        0 => report.say(&format!("     {what}")),
        n => report.check(&what, good == n),
    }
}

/// How long pictures took, as the small mod measured it.
fn pictures(m: &Value, what: &str, report: &mut Report) {
    let ms = |n: &str| m[n].as_f64().unwrap_or(-1.0);
    report.say(&format!(
        "     {what}: {} pictures, half of them under {:.1} ms, the longest {:.1} ms",
        m["pictures"],
        ms("half"),
        ms("longest")
    ));
}

/// What the helper noted about its own work. A picture waits for one piece at a time.
fn work(work: &Value, name: &str, report: &mut Report) {
    let ms = |n: &str| work[n].as_i64().unwrap_or(0);
    let pieces = work["pieces"].as_array().map(Vec::as_slice).unwrap_or(&[]);
    let named: Vec<_> = pieces
        .iter()
        .map(|p| format!("{} {:.1} ms", p[0], p[1].as_f64().unwrap_or(-1.0)))
        .collect();
    report.say(&format!(
        "     {name}: the reading took {} ms in all, its longest pieces: {}",
        ms("ended") - ms("began"),
        named.join(", ")
    ));
    let longest = pieces.first().and_then(|p| p[1].as_f64());
    report.check(
        &format!("{name}: no piece of it held up a picture for 50 ms"),
        longest.is_some_and(|ms| ms < 50.0),
    );
}

/// DefiladeSE's library, or another stand-in for the game's own.
fn is_loader(library: &[u8]) -> bool {
    let mark = b"libsentry_orig";
    library.windows(mark.len()).any(|w| w == mark)
}

fn read(file: &Path) -> Result<Value> {
    Ok(serde_json::from_slice(&fs::read(file)?)?)
}

/// The game we started, and the battle's own process that it started.
fn stop(child: &mut Child) -> Result<()> {
    if cfg!(windows) {
        let _ = Command::new("taskkill")
            .args(["/F", "/T", "/PID", &child.id().to_string()])
            .status();
    }
    let _ = child.kill();
    Ok(())
}
