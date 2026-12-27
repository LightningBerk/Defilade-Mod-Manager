extends Node
# One made-up PC: its Steam, its line to it, its lobby. `first`: the one whose window we look at; the game's own
# scripts then lead to it. The others are players on other PCs who play by themselves, in the same program.

const STEAM := preload("res://steam.gd")
const LINK := preload("res://scripts/core/steam_link.gd")
const LOBBY := preload("res://scripts/core/net_lobby.gd")
const DOOR := preload("res://scripts/core/lobby_door.gd")

var steam
var link: Node
var lobby: Node
var number := 0


func setup(shared: String, who: int, called: String, first := false) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "PC%d" % who
	steam = STEAM.new()
	steam.setup(shared, who, called)
	link = LINK.new()
	link.api = steam
	add_child(link)
	link.start()
	number = link.my_id
	lobby = LOBBY.new()
	lobby.setup(link)
	add_child(lobby)
	if first:
		LINK.i = link
		LOBBY.i = lobby


## Opens a modded lobby the way our window does. `texts` are written before anybody can see it.
func open_modded(texts: Dictionary, public := true) -> void:
	lobby.changed.connect(func() -> void:
		if lobby.lobby != 0 and lobby.i_am_owner() and link.lobby_data(lobby.lobby, "game") == "defilade":
			for key in texts:
				link.set_lobby_data(lobby.lobby, key, texts[key]))
	lobby.host(public)


## Ends without a word to anybody, as in a crash.
func crash() -> void:
	link.on = false
	lobby.set_process(false)
