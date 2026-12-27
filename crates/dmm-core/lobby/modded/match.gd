extends Node
# dmm-lobby-mods-not-for-release
#
# Into the match, back from it, and everything put back. Only the frame so far.

signal changed

var _hub


func setup(hub) -> void:
	_hub = hub
	process_mode = Node.PROCESS_MODE_ALWAYS


## What the room shows: "open", "building", "joining", "can_go_in" or "in", and in words what is waited for.
func state() -> Dictionary:
	return {"step": "open", "text": "", "warn": false, "since": 0.0}


func go_in() -> void:
	pass


func let_go() -> void:
	pass
