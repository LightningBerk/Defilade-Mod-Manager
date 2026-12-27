extends "res://menu.gd"
# The menu under the name by which ours look for it, with what they call.

var _on_lobby: bool:
	get: return _own.visible

func _on_lobby_btn() -> void:
	_show_own()

func _close_lobby() -> void:
	_hide_own()
