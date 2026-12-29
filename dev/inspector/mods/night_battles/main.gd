extends Node

func _mod_init(api) -> void:
	api.register_setting("moon", {"type": "bool", "label": "Moonlight", "default": true})
	api.register_setting("code", {"type": "string", "label": "Steam password", "default": ""})

func _start() -> void:
	OS.shell_open("https://example.com/night")
