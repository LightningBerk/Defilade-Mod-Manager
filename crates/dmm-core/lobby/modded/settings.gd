extends VBoxContainer
# dmm-lobby-mods-not-for-release
#
# Panel in the room: game, mode and everything about the match but the map. Only the frame so far.

var _hub


func setup(hub) -> void:
	_hub = hub


func opened(_arg) -> void:
	pass


func closed() -> void:
	pass


func refresh() -> void:
	pass


## What a lobby's own texts say, also of one that is only listed. `get_text` takes a key.
func words_of(_get_text: Callable) -> Dictionary:
	return {"game": "", "mode": "", "rules": ""}
