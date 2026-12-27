extends VBoxContainer
# dmm-lobby-mods-not-for-release
#
# Page: what this player lacks for a lobby, before joining it. Only the frame so far.

var _hub


func setup(hub) -> void:
	_hub = hub
	add_child(hub.look.empty("Join"))


func opened(_arg) -> void:
	pass


func closed() -> void:
	pass


func refresh() -> void:
	pass


func title() -> String:
	return "Before you join"


func foot() -> Array:
	return []


func back() -> bool:
	return false
