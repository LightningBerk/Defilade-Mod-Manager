extends Node

# Written by Defilade Mod Management for its "Game data" tab. At the main menu, and once more
# in the first battle without other players, it writes down the numbers of the running game:
# units, guns, explosions, prices, every value in every script, and what the game's own
# functions answer for each distance. The lists stay on this computer, and this folder is
# removed afterwards. It never reads the game's code, changes nothing in the game, and does
# nothing in an online game.

# How long one frame may be held up, at the menu and in a battle.
const SLICE_MS := {"menu": 8, "match": 3}

var _api
var _held := {}
var _paths := []
var _began := 0

func _mod_init(api) -> void:
	_api = api
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Battles run in processes of their own, online ones too.
	if DisplayServer.get_name() == "headless" and OS.get_environment("DMM_NUMBERS_TEST") == "":
		return
	_run()

func _run() -> void:
	# By then all mods have loaded, so what they changed counts.
	await _wait(5.0)
	if not _in_match():
		await _write("menu")
	while true:
		await _wait(1.0)
		if not _in_match() or _api.is_online_mp():
			continue
		# A match changes some values as it begins.
		await _settle()
		if _in_match() and await _write("match"):
			return

func _in_match() -> bool:
	return _api.has_method("is_in_match") and _api.is_in_match() == true

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

# Waits until 5 seconds went by without a long picture. A map is built in one go or in many
# pieces, and a timer would run out in the middle of that. Not longer than a minute.
func _settle() -> void:
	var begun := Time.get_ticks_msec()
	var last := begun
	var quiet := begun
	while last - quiet < 5000 and last - begun < 60000:
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		if now - last > 500:
			quiet = now
		last = now

# True once it is written. It works in small pieces and gives each frame back in between.
func _write(when: String) -> bool:
	_began = Time.get_ticks_msec()
	var work := {"began": _began, "ended": 0, "pieces": []}
	if _paths.is_empty():
		var left := ["res://scripts"]
		while not left.is_empty():
			_list(left.pop_back(), left)
			if not await _breathe(when):
				_paths.clear()
				return false
		_paths.sort()
	for path in _paths:
		_take_loaded(path)
		if not await _breathe(when):
			return false
	var reader = _api.load_script("reader.gd").new()
	reader.setup(_held, when, _paths)
	var done := false
	while not done:
		var piece := Time.get_ticks_usec()
		done = reader.step()
		_note(work.pieces, reader.last, (Time.get_ticks_usec() - piece) / 1000.0)
		if not await _breathe(when):
			return false
	work.ended = Time.get_ticks_msec()
	reader.book["work"] = work
	return await _save(when, reader.book)

# Once a frame has been held up long enough, lets it go on. False if this has to stop.
func _breathe(when: String) -> bool:
	if Time.get_ticks_msec() - _began >= SLICE_MS[when]:
		await get_tree().process_frame
		_began = Time.get_ticks_msec()
	return not _api.is_online_mp() and (when != "match" or _in_match())

# The five pieces that took longest, in milliseconds.
func _note(pieces: Array, name: String, took: float) -> void:
	if pieces.size() < 5 or took > pieces[-1][1]:
		pieces.append([name, took])
		pieces.sort_custom(func(a, b): return a[1] > b[1])
		pieces.resize(mini(pieces.size(), 5))

# Only scripts the game has loaded itself. Loading another would run its first lines.
func _take_loaded(path: String) -> void:
	if not _held.has(path) and ResourceLoader.has_cached(path):
		var script = ResourceLoader.load(path)
		if script is GDScript:
			_held[path] = script

func _list(dir: String, left: Array) -> void:
	for name in ResourceLoader.list_directory(dir):
		if name.ends_with("/"):
			left.append(dir.path_join(name.trim_suffix("/")))
		elif name.ends_with(".gd"):
			_paths.append(dir.path_join(name))

# Moved into place when it is complete, so nobody reads half of it.
func _save(when: String, data: Dictionary) -> bool:
	var path: String = _api.mod_dir.path_join(when + ".json")
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if file == null:
		return true
	var stored := file.store_string("{")
	var first := true
	for key in data:
		stored = file.store_string(("" if first else ",") + JSON.stringify(key) + ":") and stored
		first = false
		var all: Variant = data[key]
		if not (all is Array or all is Dictionary):
			stored = file.store_string(JSON.stringify(all)) and stored
			continue
		# These are megabytes, so one entry after the other.
		stored = file.store_string("[" if all is Array else "{") and stored
		var between := ""
		for entry in all:
			var text := JSON.stringify(entry, "", false)
			if all is Dictionary:
				text += ":" + JSON.stringify(all[entry], "", false)
			stored = file.store_string(between + text) and stored
			between = ","
			if not await _breathe(when):
				file.close()
				DirAccess.remove_absolute(path + ".new")
				return false
		stored = file.store_string("]" if all is Array else "}") and stored
	stored = file.store_string("}") and stored
	file.close()
	if stored:
		DirAccess.rename_absolute(path + ".new", path)
	return true
