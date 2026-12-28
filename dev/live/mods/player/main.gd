extends Node
# Plays on a sound channel of its own.

const CHANNEL := "PlayerChannel"

var whose := "player"

func _ready() -> void:
	AudioServer.add_bus()
	var at := AudioServer.bus_count - 1
	AudioServer.set_bus_name(at, CHANNEL)
	AudioServer.set_bus_mute(at, false)
	AudioServer.set_bus_volume_db(at, -3.0)

func _mod_unload() -> void:
	AudioServer.remove_bus(AudioServer.get_bus_index(CHANNEL))
