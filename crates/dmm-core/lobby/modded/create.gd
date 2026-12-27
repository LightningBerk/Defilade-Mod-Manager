extends VBoxContainer
# dmm-lobby-mods-not-for-release
#
# Page: opens a lobby. Only the frame so far.

var _hub


func setup(hub) -> void:
	_hub = hub
	add_child(hub.look.empty("Create a lobby"))


func opened(_arg) -> void:
	pass


func closed() -> void:
	pass


func refresh() -> void:
	pass


func title() -> String:
	return "Create a lobby"


func foot() -> Array:
	return [{"text": "Create", "main": true, "off": "Opening the lobby." if _hub.line.busy() else "",
		"press": func() -> void: _hub.line.open({"title": "", "public": false, "password": "", "words": {}})}]


func back() -> bool:
	return false
