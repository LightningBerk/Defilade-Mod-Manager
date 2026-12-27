extends Node
# The last node of a frame, for try_speed.
var clock: Node


func _process(_seconds: float) -> void:
	clock.took = (Time.get_ticks_usec() - clock.began) / 1000.0
