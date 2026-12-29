extends Node

func _mod_init(api) -> void:
	api.register_setting("speed", {"type": "int", "label": "Drone speed", "default": 5})
	api.register_hotkey("back", KEY_J, "Call the drone back", func(): pass)
