extends Node
# Stands in for Steam: a folder that all copies share, with one file for each player in the lobby.

signal lobby_message(lobby: int, user: int, message: String, kind: int)

var my_id := 0
var folder := ""
var mine := {}

# As with Steam, nothing changes in the middle of a frame: a file that goes between two looks would be half a player.
var _read := {}
var _read_in := -1

func read(id: int) -> Dictionary:
	if _read_in != Engine.get_process_frames():
		_read_in = Engine.get_process_frames()
		_read = {}
	if not _read.has(id):
		_read[id] = _from_file(id)
	return _read[id]

func _from_file(id: int) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("%d.json" % id)))
	return data if data is Dictionary else {}

func write(id: int, data: Dictionary) -> void:
	_read.erase(id)
	var file := folder.path_join("%d.json" % id)
	var out := FileAccess.open(file + ".tmp", FileAccess.WRITE)
	out.store_string(JSON.stringify(data))
	out.close()
	DirAccess.rename_absolute(file + ".tmp", file)

func member_data(_lobby: int, id: int, key: String) -> String:
	return str((mine if id == my_id else read(id)).get(key, ""))

func set_member_data(_lobby: int, key: String, value: String) -> void:
	mine[key] = value
	write(my_id, mine)

func lobby_data(_lobby: int, key: String) -> String:
	return "defilade" if key == "game" else ""
