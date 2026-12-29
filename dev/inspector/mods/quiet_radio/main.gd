extends Node
# Writes down the keys it hears, so that a try can tell whether they reach other mods.

var heard := []
var radio = null

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		heard.append(event.keycode)

func _start() -> void:
	radio.volume = 0.4
