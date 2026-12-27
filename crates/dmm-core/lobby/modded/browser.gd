extends VBoxContainer
# dmm-lobby-mods-not-for-release
#
# Page: the list of modded lobbies. Only the frame so far.

var _hub


func setup(hub) -> void:
	_hub = hub
	add_child(hub.look.empty("No lobbies yet"))


func opened(_arg) -> void:
	pass


func closed() -> void:
	pass


func refresh() -> void:
	pass


func title() -> String:
	return "Lobbies"


func foot() -> Array:
	return [{"text": "Create a lobby", "main": true, "press": func() -> void: _hub.window.go("create")}]


func back() -> bool:
	return false
