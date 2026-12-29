extends Node

var squad = null

func _process(_delta: float) -> void:
	if squad != null:
		squad.shown_name = "Owls"
