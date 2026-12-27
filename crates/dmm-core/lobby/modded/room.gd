extends VBoxContainer
# dmm-lobby-mods-not-for-release
#
# Page: the lobby itself. Only the frame so far.

var _hub


func setup(hub) -> void:
	_hub = hub
	add_child(hub.look.empty("In the lobby"))


func opened(_arg) -> void:
	pass


func closed() -> void:
	pass


func refresh() -> void:
	pass


func title() -> String:
	return "Lobby"


func foot() -> Array:
	return [{"text": "Leave", "press": func() -> void: _hub.line.leave()}]


func back() -> bool:
	return false
