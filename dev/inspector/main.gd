extends Node
# Starts DefiladeSE as its native part would, then uses the mod inspector as a player does: with keys and
# the mouse. With --pictures=<folder> it also saves what the screen shows.

var se: Node
var game: Node
var hub
var other: Node                     # a mod that notes the keys it hears
var failed := 0
var pictures := ""

func _ready() -> void:
	var behind := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pictures="):
			pictures = arg.trim_prefix("--pictures=")
		if arg.begins_with("--behind="):
			behind = arg.trim_prefix("--behind=")
	await _resize(Vector2i(1600, 900))
	game = load("res://game.gd").new()
	game.name = "Main"
	get_tree().root.add_child.call_deferred(game)
	await get_tree().process_frame
	_backdrop(behind)
	var Lobby = load("res://scripts/core/net_lobby.gd")
	Lobby.i = Lobby.new()
	game.add_child(Lobby.i)
	var Split = load("res://scripts/core/solo_split.gd")
	Split.i = Split.new()
	game.add_child(Split.i)
	var ears := Ears.new()
	ears.name = "Ears"
	game.add_child(ears)
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(OS.get_executable_path().get_base_dir().path_join("mods/DefiladeSE/core/DefiladeSE.gd"))
	script.reload(false)
	se = script.new()
	se.name = "DefiladeSE"
	get_tree().root.add_child(se)
	await get_tree().create_timer(0.5).timeout
	print("DefiladeSE ", se.SE_VERSION)
	hub = se.mods.dmm_inspector.instance
	other = se.mods.quiet_radio.instance
	_nexus()

	_check("it starts, and knows its key", hub != null and hub.key_name() == "F6" and hub.shown == "")
	await _press(KEY_F6)
	_check("F6 opens the list", hub.shown == "list" and hub.all.size() == 9)
	_check("without our own helpers", hub.all.all(func(m): return not m.id.begins_with("dmm_")))
	_check("what runs, what doesn't and why", _m("longer_sight").state == "running" and _m("night_battles").state == "off" and _m("drone_controls").short == "Didn't start: needs input_helper" and _m("broken_script").state == "failed" and not _m("bigger_maps").known)
	_check("the manager's part is there", _m("squad_names").facts.get("tags", []).size() > 0 and _m("longer_sight").warning == "Clashes with Rebel Tunnels Rework")
	await _picture("1-list")

	var ears_heard: Array = ears.heard
	ears_heard.clear()
	other.heard.clear()
	await _press(KEY_W)
	await _press(KEY_K)
	_check("the game and other mods don't hear keys meanwhile", ears_heard.is_empty() and other.heard.is_empty() and not ears.is_processing_unhandled_input())
	hub.tab = "look"
	hub._body._filter()
	_check("the tab for what needs a look", _rows() == ["longer_sight", "drone_controls", "rebel_tunnels", "broken_script"])
	hub.tab = "all"
	_find().grab_focus()
	await _type("KESTREL night")
	_check("finding, without telling other mods what is typed", _rows() == ["night_battles"] and other.heard.is_empty())
	hub.searched = ""
	hub.draw_again()
	await _frames(3)

	await _press(KEY_ESCAPE)
	_check("Esc closes", hub.shown == "" and ears.is_processing_unhandled_input())
	await _press(KEY_W)
	_check("and the keys are back", ears_heard == [KEY_W] and other.heard == [KEY_W])

	await _press(KEY_F6)
	await _click(hub._body._of.longer_sight, Vector2(0.4, 0.5))
	_check("a click on a row opens its page", hub.shown == "mod" and hub.one == "longer_sight")
	await _picture("2-page")
	await _settings()
	await _press(KEY_ESCAPE)
	_check("Esc leads back to the list, and to its row", hub.shown == "list" and get_viewport().gui_get_focus_owner() == hub._body._of.longer_sight)
	await _press(KEY_ENTER)
	_check("the keyboard is enough", hub.shown == "mod" and hub.one == "longer_sight")
	hub.step(1)
	await _frames(3)
	await _picture("3-didnt-start")
	hub.open_mod("bigger_maps")
	await _frames(3)
	_check("what lies in the other folder can't be turned on here, and it says so", "mod manager" in hub.mods.why_not(_m("bigger_maps")))
	await _picture("4-unknown")
	await _on_and_off()
	await _in_a_battle(ears)
	await _keys_of_others()
	_fonts()
	await _sizes()

	hub.close()
	await _press(KEY_F6)
	await _press(KEY_F9)
	_check("F9 closes it and opens the menu of DefiladeSE", hub.shown == "")
	await _press(KEY_F9)
	await _press(KEY_F6)
	se.mods.dmm_inspector.instance.queue_free()
	await _frames(3)
	_check("nothing stays when it goes", ears.is_processing_unhandled_input() and get_tree().root.get_children().filter(func(n): return n is CanvasLayer and n.layer == 129).is_empty())
	print("All good" if failed == 0 else "%d failed" % failed)
	get_tree().quit(mini(failed, 1))

func _settings() -> void:
	var specs: Array = hub.mods.settings("longer_sight")
	_check("the settings of a mod", specs.size() == 6)
	var fields: Array = hub._body.find_children("*", "LineEdit", true, false)
	fields[0].grab_focus()
	fields[0].text = "999"
	await _press(KEY_ENTER)
	_check("a number stays within its limits", se.get_setting("longer_sight", "by_day") == 300)
	await _picture("5-setting-changed")
	for button in hub._body.find_children("*", "Button", true, false):
		if button.text == "Put back":
			button.pressed.emit()
			break
	await _frames(3)
	_check("and goes back to the usual", se.get_setting("longer_sight", "by_day") == 140)
	var switch: Button = hub._body.find_children("*", "Button", true, false).filter(func(b): return b.tooltip_text == "Tank crews too")[0]
	await _click(switch)
	_check("a switch", se.get_setting("longer_sight", "crews") == false)
	for button in hub._body.find_children("*", "Button", true, false):
		if button.text == "Press":
			button.pressed.emit()
	_check("a button of the mod", se.get_setting("longer_sight", "sign") == "Pressed")
	hub.show_names(true)
	await _frames(3)
	await _picture("6-names")
	hub.show_names(false)
	await _frames(3)

func _on_and_off() -> void:
	hub.open_mod("night_battles")
	await _frames(3)
	hub.turn("night_battles", true)
	await _frames(3)
	_check("a warning nobody has accepted comes first", hub.asked_about == "night_battles" and _m("night_battles").state == "off")
	await _picture("7-question")
	hub.turn("night_battles", true, true)
	await _wait()
	_check("then it starts right away", _m("night_battles").state == "running" and not "night_battles" in se.config.disabled_mods)
	await _frames(3)
	await hub.turn("night_battles", false)
	await _wait()
	_check("and stops again, but stays in the list", _m("night_battles").state == "off" and "night_battles" in se.config.disabled_mods)
	hub.back()
	await _frames(3)
	var row: Button = hub._body._of.winter_camouflage
	await _click(row.find_children("*", "Button", true, false)[0])
	await _wait()
	_check("off from the list", _m("winter_camouflage").state == "off" and hub.shown == "list")
	await hub.turn("winter_camouflage", true)
	await _wait()
	_check("and on", _m("winter_camouflage").state == "running")
	await hub.turn("broken_script", true, true)
	await _wait()
	_check("one that can't start says so on its page", hub.shown == "mod" and hub.one == "broken_script" and hub.said != "" and _m("broken_script").short == "Didn't start: a script can't be read")
	await _picture("8-try-again")

func _in_a_battle(ears: Node) -> void:
	game.arena = Node.new()
	hub.close()
	hub.one = ""
	await _press(KEY_F6)
	_check("in a battle the list covers everything", hub.shown == "list" and not ears.is_processing_unhandled_input())
	_check("and turns nothing on or off", hub.mods.why_not_now() != "")
	await _picture("9-list-in-battle")
	hub.open_mod("longer_sight")
	await _frames(3)
	ears.heard.clear()
	await _press(KEY_W)
	_check("beside the battle the game goes on hearing keys", ears.is_processing_unhandled_input() and ears.heard == [KEY_W])
	hub._body.find_children("*", "LineEdit", true, false)[0].grab_focus()
	await _frames(3)
	await _press(KEY_W)
	_check("but not while the player types", ears.heard == [KEY_W])
	await _picture("10-beside-the-battle")
	get_viewport().gui_release_focus()
	await _frames(3)
	await _press(KEY_W)
	_check("and then again", ears.heard == [KEY_W, KEY_W])
	game.arena.free()
	game.arena = null
	await _frames(3)
	_check("after the battle it is a whole page again", hub._is_full())

func _keys_of_others() -> void:
	se.registered_hotkeys.append({"mod_id": "quiet_radio", "keycode": KEY_F6, "label": "Mine", "callback": func(): pass})
	hub._choose_key()
	await _frames(2)
	_check("a key that another mod takes is left to it", hub.key_name() == "F7")
	se.registered_hotkeys = se.registered_hotkeys.filter(func(h): return h.get("mod_id") != "quiet_radio")
	se.set_setting("dmm_inspector", "key", "End")
	hub._choose_key()
	_check("the player's own choice counts", hub.key_name() == "End")
	_check("it has one key at a time", se.registered_hotkeys.filter(func(h): return h.get("mod_id") == "dmm_inspector").size() == 1)
	se.set_setting("dmm_inspector", "key", "Automatic")
	hub._choose_key()

# As Glass UI does it: another font for the game's texts, for whatever has none, and for Godot itself.
func _fonts() -> void:
	hub.close()
	var engines := ThemeDB.fallback_font
	var fonts := [engines.duplicate(), engines.duplicate(), engines.duplicate()]
	var texts := []
	for font in [fonts[0], fonts[1], fonts[1]]:
		var text := Label.new()
		text.add_theme_font_override("font", font)
		game.add_child(text)
		texts.append(text)
	hub.open()
	_check("the page has the font that the game writes most in", hub.look._base == fonts[1])
	hub.close()
	for text in texts:
		text.add_theme_font_override("font", fonts[2])
	ThemeDB.fallback_font = fonts[2]
	hub.open()
	_check("also if a mod gave the game another", hub.look._base == fonts[2])
	hub.close()
	ThemeDB.fallback_font = engines
	for text in texts:
		text.free()
	hub.open()
	_check("and never the one that Godot brings", hub.look._base != engines)

func _sizes() -> void:
	for size in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(1024, 768)]:
		await _resize(size)
		hub.open_mod("longer_sight")
		await _frames(4)
		_check("the page fits into %d x %d" % [size.x, size.y], _sticks_out() == "")
		await _picture("page-%dx%d" % [size.x, size.y])
		hub.back()
		await _frames(4)
		_check("and the list", _sticks_out() == "")
		await _picture("list-%dx%d" % [size.x, size.y])
	await _resize(Vector2i(1600, 900))

# --- Tools ---

# As if Nexus Mods had been asked.
func _nexus() -> void:
	var states := {"longer_sight": "newer", "squad_names": "none", "winter_camouflage": "quarantined"}
	hub.mods.read()
	for id in states:
		hub.mods._by_id[id].update = {"state": states[id], "version": "0.9.4", "at": Time.get_unix_time_from_system()}
		hub.mods._by_id[id].page = 1234.0

func _backdrop(file: String) -> void:
	var picture := TextureRect.new()
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if file != "":
		picture.texture = ImageTexture.create_from_image(Image.load_from_file(file))
	var layer := CanvasLayer.new()
	layer.layer = -10
	layer.add_child(picture)
	game.add_child(layer)

func _m(id: String) -> Dictionary:
	return hub.mods.all().filter(func(m): return m.id == id)[0]

func _rows() -> Array:
	return hub._body._of.keys().filter(func(id): return hub._body._of[id].visible)

func _find() -> LineEdit:
	return hub._body.find_children("*", "LineEdit", true, false)[0]

# What lies outside of the window, or is wider than what it is in, and isn't cut off on purpose.
func _sticks_out() -> String:
	var window := get_viewport().get_visible_rect()
	for node in hub._root.find_children("*", "Control", true, false):
		if not node.is_visible_in_tree():
			continue
		var at: Rect2 = node.get_global_rect()
		if at.position.x < -1 or at.end.x > window.end.x + 1 or node.get_parent() == hub._root and at.end.y > window.end.y + 1:
			print("Sticks out: ", node.get_class(), " ", at, " ", node.get("text"))
			return str(node)
	return ""

func _frames(many: int) -> void:
	for i in many:
		await get_tree().process_frame

func _wait() -> void:
	while hub.is_busy():
		await get_tree().process_frame
	await _frames(3)

func _press(key: int, letter := 0) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.unicode = letter if down else 0
		event.pressed = down
		Input.parse_input_event(event)
		await _frames(2)

func _type(text: String) -> void:
	for c in text:
		await _press(OS.find_keycode_from_string(c.to_upper()) if c != " " else KEY_SPACE, c.unicode_at(0))

func _click(on: Control, where := Vector2(0.5, 0.5)) -> void:
	var at := on.get_global_rect()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at.position + at.size * where
		event.global_position = event.position
		event.pressed = down
		Input.parse_input_event(event)
		await _frames(2)

func _resize(size: Vector2i) -> void:
	get_window().size = size
	await _frames(6)

func _picture(called: String) -> void:
	if pictures == "":
		return
	await _frames(3)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(pictures.path_join(called + ".png"))

func _check(what: String, ok: bool) -> void:
	print("ok      " if ok else "FAILED  ", what)
	failed += int(not ok)

class Ears extends Node:
	var heard := []

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed:
			heard.append(event.keycode)
