extends Node

# What DefiladeSE gives a mod, as far as the reader uses it.
class Api:
	var mod_dir := ""
	var in_match := false
	var online := false
	func is_online_mp() -> bool:
		return online
	func is_in_match() -> bool:
		return in_match
	func load_script(name: String) -> GDScript:
		var script := GDScript.new()
		script.source_code = FileAccess.get_file_as_string(mod_dir.path_join(name))
		script.reload()
		return script

const LOADED := ["core/build_stamp", "core/faction", "fx/shrapnel", "ui/unit_stats", "units/aim_cone", "units/soldier_class", "vehicles/vehicle", "weapons/mortar_bomb", "weapons/sniper_ballistics"]
var _keep := []
var _menu_in_match := false
var _menu_backdrop := false
var cfg = null
var arena = null
var net_game = null

func _ready() -> void:
	for name in LOADED:
		_keep.append(load("res://scripts/%s.gd" % name))
	if OS.get_environment("DMM_NUMBERS_TEST") == "":
		return _with_loader()
	var api := Api.new()
	api.mod_dir = OS.get_environment("DMM_NUMBERS_TEST")
	var mod: Node = api.load_script("main.gd").new()
	add_child(mod)
	mod._mod_init(api)
	await _until(api.mod_dir + "/menu.json")
	# In a match with others it has to keep still.
	api.online = true
	api.in_match = true
	await get_tree().create_timer(7.0).timeout
	print("online: ", FileAccess.file_exists(api.mod_dir + "/match.json"))
	api.online = false
	# A mode that makes everything reach farther.
	_keep[5].reach_scale = 1.5
	await _until(api.mod_dir + "/match.json")
	get_tree().quit()

func _until(path: String) -> void:
	while not FileAccess.file_exists(path):
		await get_tree().create_timer(0.1).timeout

# With the real DefiladeSE, for the example try_numbers.
func _with_loader() -> void:
	var se := GDScript.new()
	se.source_code = FileAccess.get_file_as_string(OS.get_executable_path().get_base_dir() + "/mods/DefiladeSE/core/DefiladeSE.gd")
	se.reload()
	var node = se.new()
	node.name = "DefiladeSE"
	get_tree().root.add_child.call_deferred(node)
	var split = load("res://scripts/core/solo_split.gd")
	if split.is_child:
		# The window ends first, then the battle.
		_menu_in_match = true
		get_tree().create_timer(25.0).timeout.connect(get_tree().quit)
		return
	$Menu.play_pressed.connect(func(_map: int) -> void:
		await get_tree().create_timer(1.0).timeout
		if split.on:
			var battle: Node = split.new()
			battle.name = "SoloSplit"
			add_child(battle)
			battle.start()
		_keep[5].reach_scale = 1.5
		_menu_in_match = true)
