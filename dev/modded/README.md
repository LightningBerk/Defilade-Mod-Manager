# Modded Multiplayer without the game

Our real scripts (`crates/dmm-core/lobby/modded/`) on a made-up game and a made-up Steam. For people who work on it; only in builds with `lobby-mods`.
It needs Godot 4.7.1 (the editor's program), and `xvfb-run` where there is no screen.

```
dev/modded/run.sh <Godot> page room guest            # opens one page to click through, here the room as a joined player
dev/modded/run.sh <Godot> pictures <folder> room     # pictures of all states of a page (or of every page), 1280x720 and 1920x1080
dev/modded/run.sh <Godot> states                     # which pages and states there are
dev/modded/run.sh <Godot>                            # all tries
dev/modded/run.sh <Godot> whole                      # those with this in their name
SIZE=1280x720 dev/modded/run.sh <Godot> browser <folder>   # in another size, with the pictures a try takes on its way
```

| File in `project/` | |
| --- | --- |
| `steam.gd` | The made-up Steam, with the names of GodotSteam. Copies in several programs meet in a shared folder. Its top says what it does like the real one, and what can go wrong (`faults`) |
| `pc.gd` | One PC: its Steam, its lobby. Other players are PCs in the same program that play by themselves |
| `scripts/`, `game.gd`, `menu.gd` | The game: only names that ours use, with the simplest behaviour that will do |
| `world.gd` | Made-up lobbies, mods and people, and everything a stranger could put into a lobby (`hostile`) |
| `states.gd` | What each page can be looked at with. Add yours |
| `try_*.gd` | Tries: `func run(t)`, with `t.ok(what, right)`, `t.press("Join")`, `t.robot("Bo")` and more from `main.gd` |

**Nothing here is the game's.** The scripts in `scripts/` have names from the game that ours call, and our own code in them. When a part calls
something new, add it there with made-up values: never copy anything, no lists of maps, modes or rules either. What passes here can still fail in
the game: it shows that our side is right, not how the game reacts. A script with a mistake counts as a failure, whatever the try says.

| Try | What it goes through |
| --- | --- |
| `game` | The made-up game itself |
| `whole` | Menu, list, opening a lobby, others who come, match, rematch, leaving, a normal lobby that stays untouched, joining, being removed |
| `broken` | Lobbies full of nonsense, Steam that refuses or doesn't answer, a host whose PC crashes |
| `finding` | A lobby among many: by mod, game or friend. Joining that is stopped, refused or never answered, and more than a hundred lobbies |
| `strangers` | People with names nobody can see or that look like ours, a host who changes the label, and lobbies of the game opened right after ours |
| `finding_calm` | A hundred lobbies that change all the time: what is under the pointer stays there, and writing into the search doesn't lag |
| `finding_random` | Lobbies come, change and go while somebody presses at random: the list stays true, and nobody is in a lobby that they didn't choose |
| `finding_keys` | From the menu into a lobby with the keys alone, with a search, a page to go back from and nothing found on the way |
| `drops` | Random evenings: hosts, players and Steam drop at any moment while somebody presses whatever is there. `SEED=21` begins with another one, `EVENINGS=30` plays more |
| `restless` | A lobby that says something else at every search, and a host who changes the mods in the moment in which the player joins |
| `two` | Two copies in two programs, one of them killed in between |
| `unmodded` | Friends without the manager, also as the lobby's owner |
| `host_evening` | Three matches in one lobby, each set otherwise, a bot for somebody who leaves, sides swapped, kept as a set-up |
| `newcomer` | Somebody who only presses the button that stands out |
| `first_look` | What somebody new could press by mistake (double click, Enter once more), what tells them where they are, larger text in small windows |
| `keys` | Every page without a mouse |
| `speed` | What our scripts cost in a frame |

They look for words on buttons. Who changes such a word changes it here, too.
