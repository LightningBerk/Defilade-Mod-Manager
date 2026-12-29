# What a modded lobby says about its mods

For people who work on this. **Experimental** (feature `lobby-mods`). Tried in the real game and with real Steam by one person alone, never with
other players (December 2026). The code is `crates/dmm-core/lobby/modded/told.gd`, its tests `dev/modded/project/try_told.gd`, `try_told_lobby.gd`,
`try_changes.gd` (joining while mods change on both sides) and `try_evening.gd` (one lobby over many matches).

Somebody who looks for a lobby isn't in it yet. Steam gives them the lobby's own data and nothing that lies beside its players, so the
mods have to be there. Only the lobby's owner can write it. After joining, what counts is the list beside each player and everybody's
answer (`docs/lobby-consent.md`), never this one: this is an advertisement, written by a stranger.

| Key | Value |
| --- | --- |
| `mm` | `1`: the version of the keys that begin with `mm`. Small additions would be `1.1`. With another first number the lobby is still shown and can be joined, but its list isn't read |
| `mm_mods` | `[[id, name, version, print, kind, asks, page], ..., more]`, at most 7,000 bytes, in load order. The fields are those of `dmm_mods`. `more`: how many had no room, only there if there are any. More fields behind the seventh are ignored |
| `mm_n` | How many mods in all, so that there is a number even if the list can't be read |
| `mm_se` | The version of DefiladeSE there |
| `mm_by` | The Steam number of the owner whose mods these are. If the lobby has another owner by now, one without the manager, nobody could write the list anew, and the room says so. Somebody outside isn't told who owns a lobby, so the reader looks whether that number still has a seat in the game's own `seats`: if not, `left` is true, and `gone` has the words for it |

**Room.** Steam takes 8,192 bytes for one value (its documentation names the limit, the number is from its published headers). About 65 mods fit in full. After that names are cut to 24 letters (with … at the end), then
versions go, then the names of mods that only the host needs or that only change how things look, then all names. If it's still too long, such mods are left out before those that everybody
needs. How much Steam takes for a lobby as a whole isn't documented, and nobody has tried it with a full list.

**What it leaves out.** Mods that the player keeps to themselves ("Mods I'm building, only for me") aren't named and not counted. So no text
may say that a list shows all mods.

## Reading what a stranger wrote

- An entry that makes no sense takes only itself out and counts as one of those that aren't named, and if none is left the list counts as one that can't be read, never as one that asks for nothing. A label that we don't know counts as "not tested". Numbers are cut.
- Texts lose invisible letters and those that turn text around (`plain` in `consent.gd`). They only ever go into plain labels.
- A name that looks like an address on the web isn't shown, because a public list is a good place for advertising. The mod's id takes its place.
- Nothing is downloaded, opened or loaded because of a list. `page` is a number for a page of Defilade on Nexus Mods and may be the wrong one.
- Texts for which Godot would fill the log (letters 0, numbers that are far too large) are refused before it reads them (`read_list` in `consent.gd`).
- The most work that fits into one lobby takes about 4 ms (one computer in the cloud, December 2026). So the browser reads a lobby anew only when its
  texts have changed, and few in each frame.

## Keeping it right

The owner's `Teller` writes when a lobby opens, one second after the last change of mods, and when Steam makes this player the owner. It writes
only what differs, because everybody in the lobby hears of each change.
