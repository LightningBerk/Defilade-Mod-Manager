extends Node
# For the example try_numbers, in a copy of the game: once the helper has read the numbers at the
# menu it starts a skirmish, waits until they are read there too, and closes the game. Meanwhile
# it measures how long pictures take while the helper works, and just after. Without the helper
# it measures the same battle for as long, to compare with.
const LONGEST := 280.0

var _api
var _took := []
var _last := 0
var _said := {"stage": "menu"}

func _mod_init(api) -> void:
	_api = api
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		# The battle's own process. That we are here shows that mods run in it.
		_save("battle.json", {"mods": true})
		return
	get_tree().create_timer(LONGEST, true, false, true).timeout.connect(_end.bind("too long"))
	_run()

func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	_took.append((now - _last) / 1000.0)
	_last = now

func _run() -> void:
	# The helper waits as long before it begins.
	await _wait(5.0)
	await _measure("menu")
	var menus: Array = _api.find_nodes_by_script("scripts/ui/tester_menu.gd")
	if menus.is_empty() or not menus[0].has_signal("play_pressed") or not menus[0].has_method("set_reports"):
		return _end("no menu to start a skirmish from")
	# Trouble in a test is no use to the developers.
	menus[0].set_reports(false)
	_stage("starting a skirmish")
	_took.clear()
	menus[0].emit_signal.call_deferred("play_pressed", 1)
	while not _api.is_in_match():
		await _wait(0.25)
	_stage("in the skirmish")
	await _settle()
	_said["loading"] = _sum()
	_said["soldiers"] = _cards()
	_said["online"] = _api.is_online_mp()
	_said["split"] = _api.is_solo_split_active()
	await _measure("match")
	_end("done")

# How long pictures took while the helper read the numbers, and in the 5 seconds after that.
func _measure(when: String) -> void:
	_took.clear()
	var helper: String = _api.mod_dir.path_join("../dmm_numbers")
	if not DirAccess.dir_exists_absolute(helper):
		await _wait(5.0)
	else:
		while not FileAccess.file_exists(helper.path_join(when + ".json")):
			await _wait(0.1)
	var during := _sum()
	_took.clear()
	await _wait(5.0)
	_said[when] = {"during": during, "after": _sum()}

# What the game's own card says about a few soldiers on the field at the lowest rank.
func _cards() -> Array:
	var path := "res://scripts/ui/unit_stats.gd"
	var found := []
	if not ResourceLoader.has_cached(path):
		return found
	var stats: Variant = load(path)
	if not stats is GDScript or not stats.get_script_method_list().any(func(m): return m.name == "man" and m.args.size() == 1):
		return found
	for man in _api.find_nodes_by_script("scripts/units/soldier.gd"):
		if found.size() >= 6 or not is_instance_valid(man):
			break
		var card: Variant = stats.man(man)
		if card is Dictionary and card.get("grade") == 0 and card.get("cone") is Dictionary:
			var seen := found.any(func(c): return c.kind == card.kind and c.faction == card.faction)
			if not seen:
				found.append({"kind": card.kind, "faction": card.faction, "settled": card.cone.get("settled"), "damage": card.weapon.get("damage")})
	return found

func _sum() -> Dictionary:
	var all := _took.duplicate()
	all.sort()
	if all.is_empty():
		return {}
	return {"pictures": all.size(), "half": all[all.size() / 2], "longest": all[-1]}

# The helper waits in the same way: until 5 seconds went by without a long picture. A map is built in one go or in many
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

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _stage(name: String) -> void:
	_said["stage"] = name
	_save("said.json", _said)

func _end(why: String) -> void:
	_stage(why)
	get_tree().quit()

func _save(name: String, data: Dictionary) -> void:
	var file := FileAccess.open(_api.mod_dir.path_join(name), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data))
