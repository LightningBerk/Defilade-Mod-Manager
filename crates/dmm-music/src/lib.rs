//! Prototype. A player's own songs and playlists, kept for a mod that plays them in the game.
//!
//! Every sound file is a stranger's: it is only ever read by decoders written in Rust, with a
//! limit on its size, its length and the time it may take. See docs/music-page-prototype.md.

pub mod guests;
pub mod loudness;
pub mod qoa;
pub mod share;
pub mod stations;
pub mod store;
pub mod take_in;

pub type Result<T> = std::result::Result<T, String>;
