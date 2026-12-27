extends Node

var soldier = null

func _mod_init(api) -> void:
	api.register_hotkey("dig", KEY_K, "Dig", func(): pass)

func _start(api) -> void:
	if not api.is_online_mp():
		soldier.sight_range = 200.0
