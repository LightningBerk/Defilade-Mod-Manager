# Tell players how your mod works online

From version 0.6.2, Defilade Mod Management can ask everybody in a lobby whether mods may be on in their matches. One line in your `mod.json` tells them what they agree to:

```json
{
  "id": "my_mod",
  "name": "My mod",
  "version": "1.0",
  "lobby_mods": "host"
}
```

Your mod keeps working for everyone without the manager, because DefiladeSE ignores this line.

**This is experimental.** Nearly all of it was tried with made-up players outside the game (December 2026). In the real game it has run with one player alone, and for one evening with a second player who had no manager. No match between two real players who both have the manager has been played with it yet. Things can go wrong, so try your mod with a friend before you write the line.

## What happens in a lobby

1. The game tells mods that a match is online, and many mods hold back then.
2. The manager's helper in the game shows everybody in the lobby which mods want to be on. Players with the manager get a window, players without it a question in the lobby's chat.
3. If everybody says yes, your mod hears "not online" from `api.is_online_mp()` during those matches, and runs as in a battle alone.
4. If anybody says no, doesn't answer, or somebody new gets into the match, your mod hears the truth, and holds back as always. Everybody can still play.

A yes counts for exactly the files that were there. After an update of your mod, players are asked again.

Nothing else changes. The game's own online checks stay as they are, and no file of your mod is touched.

## Which word to choose

| `"lobby_mods"` | Choose it if | Who needs the mod | Players without the manager |
| --- | --- | --- | --- |
| `"visual"` | it only changes the picture or sound on the PC that has it, and gives no advantage | Only who wants it | Can agree in chat |
| `"host"` | it changes the battle, and the PC that runs the match can do all of it alone | Only the PC that runs the match | Can agree in chat |
| `"everyone"` | it works only if every player has it, such as new units, models or menus | Everybody, with the same files | The mod stays off while they are in the lobby |
| `"never"` | it has to stay out of online matches | | The mod always hears the truth |

- **Without the line**, players read "Not tested online" and that they should take the mod as never tried. It is treated like `"everyone"`, so it stays off if anybody lacks it.
- **A word that isn't in the table** counts as `"never"`, in case it means no. Write them in small letters.
- **Show an advantage honestly.** A mod that shows hidden enemies isn't `"visual"`, although it only draws something. Use `"never"` for it.
- **Not sure between `"host"` and `"everyone"`?** Take `"everyone"`. If a `"host"` mod adds something that only the host's PC knows, the others don't see it, or their game differs.

Only write what you have tried. If you haven't tried it online, leave the line out: that is an honest answer, too.

## What your mod has to do

**Ask each time.** The answer can change in the middle of a match, for example when somebody comes in.

```gdscript
var _active := false

func _process(_delta):
	var may: bool = not _api.is_online_mp()
	if may != _active:
		_active = may
		if not may:
			_undo()                  # put back what you changed
	if _active:
		_do_it()
```

- Don't ask once at the start and keep the answer.
- Put back what you changed as soon as the answer becomes "online".
- Ask with `is_online_mp()` of the `api` object that your mod got. The manager can't change the answer for a mod that looks at the game's network state itself. Such a mod decides alone, and players read that in the window.
- A mod that never asks runs whatever players answer. The window says that, too. If your mod changes the battle, please ask.
- A match that somebody hosts mostly runs in a process of its own, beside the window. Your mod is loaded in both. A
  `"host"` mod hears "not online" only in the one that runs the battle. The host's window and the players who join hear the truth, so
  don't let the battle half of your mod wait for a word from its window. All other kinds hear the same in both.
- Settings aren't compared, only advised about: if others have other settings for your mod, players are told. A mod for `"everyone"` can therefore still run differently at two players.

## If only one part of your mod holds back

Some mods run online anyway, apart from one mode. Then players can be asked about that mode alone, and only when the player whose PC runs the match wants it. This is more work, and you need it only for such a mode.

Name it in `mod.json`:

```json
"lobby_parts": {
  "night_drop": { "name": "Night drop", "kind": "host" }
}
```

- The name in front (`night_drop`) is for your script. Use only small letters, digits and `_`.
- `name` is what players read. `kind` is `"visual"`, `"host"` or `"everyone"`, as above.
- Up to 4 parts count. With `"lobby_mods": "never"`, none does.
- With parts, nobody is asked about the rest of your mod. So the rest has to be fine online without a question.

Then your script and the manager's helper talk through DefiladeSE's events:

| Event | Who sends it | Value |
| --- | --- | --- |
| `lobby_part` | Your mod, when the player switches the mode on or off in the lobby | `{"mod": "my_mod", "part": "night_drop", "on": true}` |
| `lobby_part_is` | The helper, after each wish and whenever something changes | `{"mod", "part", "state", "why", "yes", "all"}` |
| `lobby_part_use` | Your mod, when the player begins to use the mode in the match, and when they stop | `{"mod": "my_mod", "part": "night_drop", "on": true}` |

`state` is one of these:

| `state` | What it means |
| --- | --- |
| `none` | Nobody is asked: there is no normal lobby, the match runs on another PC, or the mode wasn't switched on. `why` can say more |
| `wait` | Not everybody has answered. `yes` of `all` players have agreed |
| `yes` | Everybody has agreed |
| `no` | Somebody said no |
| `on`, `off` | During a match: whether the mode may be used. `why` says why not |

```gdscript
var _may := false

func _mod_init(api):
	_api = api
	api.on("lobby_part_is", _heard)

func _wish(on: bool):                # from your button or setting, in the lobby
	_api.emit("lobby_part", {"mod": "my_mod", "part": "night_drop", "on": on})

func _heard(said):
	if said.get("mod") == "my_mod" and said.get("part") == "night_drop":
		_may = said.get("state") == "on"
```

- **No answer means no.** Without the manager nobody replies to `lobby_part`, and then the mode has to stay off online.
- The events reach only the game's window. If the battle runs in a process of its own, a `"host"` mode is `off` in the window, and `why`
  says so. In the battle's process, ask `_api.is_online_mp()`.
- A wish counts for one lobby and can't change during a match.
- After everybody's yes, `_api.is_online_mp()` says "not online" to your **whole** mod. For everything else in it, ask `_api.get_se().is_online_mp()`, which always tells the truth.
- Players read only the name of the mode, and no text of yours: any mod could make itself sound harmless. Say on your mod's page what it does.
- While you use the mode, the others who have the manager see a line about it on their screen.

## Before you publish

1. Play a battle alone: everything works as before.
2. Play online without anybody's yes: your mod holds back.
3. Play online with everybody's yes, once as the host and once as a player who joins.
4. Let somebody come into a match that runs: your mod stops and puts back what it changed.
5. Write in your description who needs the mod and what you have tried.

## For AI assistants

- Never add `lobby_mods` or `lobby_parts` because it seems right from the code. Ask the person what they have tried online, and leave the line out if they haven't.
- Check that the mod asks `api.is_online_mp()` each time and undoes its changes when the answer turns to true.
- Don't build a way around a "no", and don't change what `is_online_mp()` answers.
- Give the person the list "Before you publish" as steps to try.
