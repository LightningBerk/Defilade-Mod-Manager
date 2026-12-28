extends Node

func _mod_init(api) -> void:
	api.register_hotkey("dig", KEY_K, "Dig", func(): pass)

func _start(api) -> void:
	if not api.is_online_mp():
		for soldier in api.get_soldiers():
			soldier.sight_range = 200.0
			soldier.dig_speed = 2.0
