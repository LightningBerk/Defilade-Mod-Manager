extends Control

signal play_pressed(map: int)
var reports_on := true

func set_reports(on: bool) -> void:
	reports_on = on
