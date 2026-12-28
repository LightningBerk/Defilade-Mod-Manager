//! Writes into the program files what they are and who made them, as Windows shows it under
//! Properties, Details.
fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_WINDOWS").is_err() {
        return;
    }
    let mut about = tauri_winres::WindowsResource::new();
    about.set("ProductName", "Defilade Mod Management");
    about.set("FileDescription", "Test of the protection for modded Defilade");
    about.set("CompanyName", "NotInTheBand");
    about.set("LegalCopyright", "GPL-3.0-only, github.com/NotInTheBand/Defilade-Mod-Manager");
    about.compile().expect("the name and version couldn't be written");
}
