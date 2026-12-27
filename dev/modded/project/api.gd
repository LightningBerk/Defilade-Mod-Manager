extends RefCounted
# Stands in for what DefiladeSE gives each mod, as far as our companion uses it.

var folder := ""                             # where the scripts lie, as in the game's mods folder
var game: Node                               # game.gd
var online := false
var said := []                               # what the player was told
var warned := []
var se := SE.new()
var _heard := {}
var _kept := {}

class SE:
	extends Node
	var config := {}
	var mods := []
	func is_online_mp() -> bool:
		return false

func load_script(file: String) -> GDScript:
	if not _kept.has(file):
		var made := GDScript.new()
		made.source_code = FileAccess.get_file_as_string(folder.path_join(file))
		var error := made.reload() if made.source_code != "" else ERR_FILE_NOT_FOUND
		if error != OK:
			printerr("FAILED  %s doesn't load: %s" % [file, error_string(error)])
			return null
		_kept[file] = made
	return _kept[file]

func resolve_path(file: String) -> String:
	return folder.path_join(file)

func get_se() -> Node:
	return se

func is_online_mp() -> bool:
	return online

func is_in_match() -> bool:
	return online

func on(what: String, to: Callable) -> void:
	_heard.get_or_add(what, []).append(to)

func emit(what: String, with = null) -> void:
	for to in _heard.get(what, []):
		if to.is_valid():
			to.call(with)

func notify(text: String, _seconds := 4.0) -> void:
	said.append(text)

func log_info(_text: String) -> void:
	pass

func log_warn(text: String) -> void:
	warned.append(text)

func log_error(text: String) -> void:
	warned.append(text)

func get_game() -> Node:
	return game
