extends Node
# Plays on a sound channel of its own.

const CHANNEL := "CarelessChannel"

var whose := "careless"

func _ready() -> void:
	AudioServer.add_bus()
	var at := AudioServer.bus_count - 1
	AudioServer.set_bus_name(at, CHANNEL)
	AudioServer.set_bus_mute(at, false)
	AudioServer.set_bus_volume_db(at, -3.0)

# Never takes its channel away again.
