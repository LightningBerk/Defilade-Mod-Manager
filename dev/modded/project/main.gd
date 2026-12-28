extends Node
# The stand-in for Modded Multiplayer. run.sh starts it, and says how.
#   -- --scripts=<folder with our scripts> --shared=<folder of the made-up Steam> --do=page|tries|two [...]

const PC := preload("res://pc.gd")
const WORLD := preload("res://world.gd")
const GAME := preload("res://game.gd")
const NET := preload("res://scripts/core/net.gd")
const NET_GAME := preload("res://scripts/core/net_game.gd")
const API := preload("res://api.gd")
const STATES := preload("res://states.gd")

var args := {}
var api
var me: Node
var game: Node
var hub                                      # ours
var robots := []
var companion := Companion.new()             # what the hub asks of the companion's main.gd
var failed := 0
var done := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		args[arg.get_slice("=", 0).trim_prefix("--")] = arg.get_slice("=", 1)
	get_tree().auto_accept_quit = true
	process_mode = PROCESS_MODE_ALWAYS
	if not args.has("stay") and DisplayServer.get_name() != "headless":
		RenderingServer.render_loop_enabled = false      # nobody looks, and drawing is most of the work; `shot` draws
		Engine.max_fps = 60
	api = API.new()
	api.folder = args.scripts
	if args.has("size") and DisplayServer.get_name() != "headless":
		get_window().size = Vector2i(int(args.size.get_slice("x", 0)), int(args.size.get_slice("x", 1)))
	begin(args.shared, int(args.get("who", "1")), args.get("name", "Robin"))
	await get_tree().process_frame
	match args.get("do", "page"):
		"page": await _page()
		_: await load("res://%s.gd" % args.do).new().run(self)
	if not args.has("stay"):
		print("All good, %d checks" % done if failed == 0 else "%d of %d failed" % [failed, done])
		get_tree().quit(1 if failed > 0 else 0)


## A new PC with the game at its main menu and our scripts in it.
func begin(shared: String, who: int, called: String) -> void:
	me = PC.new()
	add_child(me)
	me.setup(shared, who, called, true)
	NET.session = NET.new()
	add_child(NET.session)
	game = GAME.new()
	game.lobby = me.lobby
	add_child(game)
	api.game = game
	game.net_game = NET_GAME.new()
	game.net_game.setup(game, me.lobby)
	add_child(game.net_game)
	game.open_menu()
	var script: GDScript = api.load_script("modded_hub.gd")
	if script == null:
		return
	hub = script.new()
	hub.setup(api, companion)
	if hub is Node:
		add_child(hub)


class Companion:
	var _listed := {}
	var _resting := {}
	var _private := {}
	var _catchup = null
	var _asking = null
	var fresh = null                       # fresh.gd, only in the try about it
	var page: Node

	func say_rest(then := Callable()) -> void:
		page.open(then)


func set_mods(list: Array) -> void:
	if hub != null and hub.has_method("set_mods"):
		hub.set_mods(list, "1.3.2")


## Nobody may write on a normal lobby or leave anything behind. What a try compares before and after.
func normal() -> Dictionary:
	var out := {}
	for one in [me.link, me.lobby]:
		for line in one.get_signal_list():
			out["%s %s" % [one.name, line.name]] = one.get_signal_connection_list(line.name).size()
	return out


func _page() -> void:
	await until(func(): return button("Modded multiplayer") != null)      # our window takes its font from there
	var states = STATES.new()
	states.main = self
	var page: String = args.get("page", "browser")
	var state: String = args.get("state", STATES.LIST[page][0])
	ok("%s %s opens" % [page, state], await states.go(page, state))
	if args.has("shot"):
		await shot("%s-%s-%d" % [page, state, get_window().size.x])


# --- What tries need -----------------------------------------------------------------------------

func ok(what: String, right: bool, more := "") -> bool:
	done += 1
	if not right:
		failed += 1
	print("%s  %s%s" % ["ok    " if right else "FAILED", what, "" if right or more == "" else ": " + more])
	return right


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func until(what: Callable, seconds := 4.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not what.call():
		if Time.get_ticks_msec() > end:
			return false
		await get_tree().process_frame
	return true


func open_window(page: String) -> void:
	hub.open()
	if hub.window.page != page:
		hub.window.go(page)


## A lobby as browser.gd hands it to the page before joining.
func row_of(id: int) -> Dictionary:
	var read := func(key: String) -> String: return me.link.lobby_data(id, key)
	var about: Dictionary = hub.told.read(read) if hub.told != null and hub.told.has_method("read") else {}
	return {"id": id, "title": read.call("mm_title"), "host": read.call("host"), "people": me.link.member_count(id), "places": int(read.call("places")), "state": read.call("state"),
		"locked": read.call("lock") != "", "removed": false, "same_game": true, "build": read.call("build"), "mods": about.mods if about.get("ok") == true else null, "more": maxi(about.get("more", 0), about.get("count", 0) - about.get("mods", []).size()), "told": about}


## All buttons, fields and so on that somebody could use now.
func usable(under: Node = null) -> Array:
	var out := []
	for one in (under if under != null else get_tree().root).find_children("*", "Control", true, false):
		if one.is_visible_in_tree() and one.focus_mode != Control.FOCUS_NONE and (one is BaseButton or one is LineEdit or one is TextEdit or one is Range):
			out.append(one)
	return out


## What stands on a button: its own text, or that of the labels in it.
func text_of(one: Control) -> String:
	var words := [str(one.get("text")) if one.get("text") != null else ""]
	for label in one.find_children("*", "Label", true, false):
		words.append(label.text)
	return " ".join(PackedStringArray(words)).strip_edges()


func button(text: String) -> BaseButton:
	var near: BaseButton = null
	for one in usable():
		if not one is BaseButton:
			continue
		var says := text_of(one).to_lower()
		if says == text.to_lower():
			return one
		if near == null and says.begins_with(text.to_lower()):
			near = one
	return near


## With Esc until the menu with our button is in front. How often it took, or -1.
func to_menu() -> int:
	for n in 7:
		if hub.window.page == "" and button("Modded multiplayer") != null:
			return n
		await key(KEY_ESCAPE)
		await wait(0.1)
	return -1


## The buttons in our strong colour: what somebody new takes for the way on.
func stands_out() -> Array:
	return usable().filter(func(one) -> bool:
		if not one is Button or one.disabled:
			return false
		var box = one.get_theme_stylebox("normal")
		return box is StyleBoxFlat and box.bg_color.a > 0.9 and box.bg_color.v > 0.5)


## A second copy of the made-up game in a program of its own, on the same made-up Steam.
func second_copy(what: String, who: int, called: String) -> int:
	OS.set_environment("HOME", OS.get_user_data_dir().path_join("copy%d" % who))
	OS.set_environment("XDG_DATA_HOME", OS.get_user_data_dir().path_join("copy%d" % who))
	return OS.create_process(OS.get_executable_path(), ["--path", ProjectSettings.globalize_path("res://"), "--rendering-driver", "opengl3", "--audio-driver", "Dummy",
		"--log-file", args.shared.path_join("%s.log" % what), "--", "--scripts=" + args.scripts, "--shared=" + args.shared, "--do=" + what, "--who=%d" % who, "--name=" + called])


## Presses it as a mouse would: where it is on the screen, so that something lying over it is noticed.
func press(text: String) -> bool:
	var it := button(text)
	return it != null and not it.disabled and await click(it)


func click(it: Control) -> bool:
	var pressed := [false]
	var heard := func(_x = null): pressed[0] = true
	if it is BaseButton:
		it.pressed.connect(heard)
	var at := it.get_global_transform_with_canvas() * (it.size / 2)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = at
		event.global_position = at
		get_viewport().push_input(event, true)
		await get_tree().process_frame
	if is_instance_valid(it) and it is BaseButton and it.pressed.is_connected(heard):
		it.pressed.disconnect(heard)
	return pressed[0] or not it is BaseButton


func press_row(text: String) -> bool:
	for one in usable():
		if one is BaseButton and one.size.x > 400 and text.to_lower() in text_of(one).to_lower():
			one.grab_focus()
			one.pressed.emit()
			return true
	return false


func key(code: Key, letter := 0) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.unicode = letter if down else 0
		event.pressed = down
		get_viewport().push_input(event, true)
		await get_tree().process_frame


func type(text: String) -> void:
	for letter in text:
		await key(KEY_NONE, letter.unicode_at(0))


## Every word on the screen.
func words() -> String:
	var out := []
	for one in get_tree().root.find_children("*", "Control", true, false):
		if one.is_visible_in_tree() and one.get("text") is String:
			out.append(one.text)
	return "\n".join(PackedStringArray(out))


func shot(called: String) -> void:
	if not args.has("shot") or DisplayServer.get_name() == "headless":
		return
	var drew := RenderingServer.render_loop_enabled
	RenderingServer.render_loop_enabled = true
	for n in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	RenderingServer.render_loop_enabled = drew
	get_viewport().get_texture().get_image().save_png(args.shot.path_join(called + ".png"))


## A player on another PC, who plays by themselves.
func robot(called: String) -> Node:
	var one := PC.new()
	add_child(one)
	one.setup(args.shared, 100 + robots.size(), called)
	robots.append(one)
	return one


func host_with(others: int) -> void:
	me.open_modded(WORLD.texts("Friday night, no rush", WORLD.mods([1, 2, 4])))
	await until(func(): return me.lobby.lobby != 0)
	for n in others:
		var one := robot(WORLD.NAMES[n])
		await wait(0.15)
		one.lobby.join(me.lobby.lobby)
		await until(func(): return one.lobby.lobby != 0)
		one.lobby.set_ready(n == 0)
	if others > 0:
		robots[0].lobby.say("hi, which map?")
	await wait(0.5)


func join_robot(state: String) -> void:
	var host := robot("Marta")
	var texts := WORLD.texts("Friday night, no rush", WORLD.mods([0, 1, 4]), {"host": "Marta"})
	if state == "hostile":
		texts.merge({"mm_title": "[b]x[/b]\n".repeat(30), "mm_mods": "[".repeat(3000), "slay": "999,999", "map": "[url=x]" + "Y".repeat(3000)}, true)
	host.open_modded(texts)
	await until(func(): return host.lobby.lobby != 0)
	if state == "door":
		PC.DOOR.set_password(host.lobby, "secret")
	await wait(0.2)
	me.lobby.join(host.lobby.lobby)
	await until(func(): return me.lobby.lobby != 0)
	host.lobby.say("welcome")
	await wait(0.5)
