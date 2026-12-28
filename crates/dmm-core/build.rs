//! Works out one short text from everything this program is made of, so that two managers can tell
//! whether they come from the same source. It is the same on all systems, for every kind of
//! download. A program that was changed after it was built isn't noticed this way.

use sha2::{Digest, Sha256};
use std::{fs, path::Path};

/// From the repository's folder.
const MADE_OF: [&str; 7] = [
    "Cargo.lock",
    "Cargo.toml",
    "crates/dmm-core",
    "src-tauri/src",
    "src-tauri/Cargo.toml",
    "src-tauri/tauri.conf.json",
    "ui",
];
const KINDS: [&str; 8] = ["rs", "gd", "js", "css", "html", "json", "toml", "lock"];

fn main() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let mut found = vec![];
    for name in MADE_OF {
        println!("cargo:rerun-if-changed={}", root.join(name).display());
        collect(&root, name.to_string(), &mut found);
    }
    found.sort();
    let mut all = Sha256::new();
    for name in found {
        let text = fs::read(root.join(&name)).unwrap_or_default();
        // Git writes other line ends on Windows.
        let text: Vec<u8> = text.into_iter().filter(|b| *b != b'\r').collect();
        all.update(format!("{name}\n{}\n", text.len()));
        all.update(&text);
    }
    let print: String = all.finalize().iter().map(|b| format!("{b:02x}")).collect();
    println!("cargo:rustc-env=DMM_SOURCE_PRINT={}", &print[..16]);
}

fn collect(root: &Path, name: String, found: &mut Vec<String>) {
    let path = root.join(&name);
    if path.is_dir() {
        for entry in fs::read_dir(&path).into_iter().flatten().flatten() {
            let inside = entry.file_name().to_string_lossy().into_owned();
            // Tests and examples aren't in the program.
            if !inside.starts_with('.') && !["tests", "examples"].contains(&inside.as_str()) {
                collect(root, format!("{name}/{inside}"), found);
            }
        }
    } else if KINDS.iter().any(|kind| name.ends_with(&format!(".{kind}"))) {
        found.push(name);
    }
}
