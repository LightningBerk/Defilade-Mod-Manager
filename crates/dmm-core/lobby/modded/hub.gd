extends Node
# dmm-lobby-mods-not-for-release
#
# Modded Multiplayer: puts its button into the game's main menu, swaps that menu for our window and back, and holds the
# parts together. `main.gd` adds it. docs/modded-multiplayer.md says which file does what.
#
# Of the game this touches only the menu. It is made anew every time it opens, so this looks for it twice a second. If an
# update changed it, there is no button, and everything else of the game stays as it is.

signal mods_changed

const TEXT := "Modded multiplayer"
const IN_LOBBY := "  ·  in a lobby"
const LOOK_EVERY := 0.5

var api
var main                             # main.gd of this helper
var consent_rules                    # the script of consent.gd
var loader := ""                     # DefiladeSE's version here
var look
var line
var window
var told                             # told.gd: what lobbies say about their mods
var teller                           # keeps what our own lobby says about its mods right
var matches                          # match.gd
var works := false                   # the button is there

var _mods := []
var _parts := {}
var _panels := {}
var _button: Button
var _hidden: CanvasLayer
var _next := 0.0
var _typing := false
var _owes_room := false             # we came into a lobby while there was no menu: by an invitation, or as the game started


## Before this is added to the tree.
func setup(to_api, to_main = null) -> void:
	api = to_api
	main = to_main
	name = "ModdedMultiplayer"
	process_mode = Node.PROCESS_MODE_ALWAYS
	consent_rules = api.load_script("consent.gd")
	look = part("look").new(consent_rules)
	line = part("line").new()
	line.setup(api.get_game, consent_rules)
	line.rests = rests
	add_child(line)
	told = part("told").new(consent_rules)
	teller = told.Teller.new(told)
	window = part("window").new()
	window.setup(self)
	add_child(window)
	matches = part("match").new()
	matches.setup(self)
	add_child(matches)
	line.changed.connect(window.refresh)
	line.entered.connect(func() -> void: _owes_room = not show_room())
	line.left.connect(_on_left)
	line.failed.connect(_on_failed)
	window.closed.connect(_give_back)


## The script `modded_<name>.gd`.
func part(name_of: String) -> Script:
	if not _parts.has(name_of):
		_parts[name_of] = api.load_script("modded_%s.gd" % name_of)
	return _parts[name_of]


## "settings" or "maps": one panel for the whole window, because list and room both ask it for words.
func panel(name_of: String) -> Control:
	if not _panels.has(name_of):
		_panels[name_of] = part(name_of).new()
		_panels[name_of].setup(self)
	return _panels[name_of]


## This player's mods that run now, without those they keep to themselves. Each is {id, name, version, print, kind, asks,
## page, hint}. `main.gd` says it whenever they change.
func set_mods(list: Array, of_loader := "") -> void:
	_mods = list
	loader = of_loader
	teller.set_mods(list, of_loader)
	mods_changed.emit()
	window.refresh()


## As compare.gd wants this PC's mods.
func mine() -> Dictionary:
	var from_main := {}
	for name_of in ["_listed", "_resting", "_private"]:
		var has = main.get(name_of) if main != null else null
		from_main[name_of] = has if has is Dictionary else {}
	return part("compare").mine_of(_mods, from_main["_listed"], from_main["_resting"], from_main["_private"])


## "Get missing mods" (catchup.gd), or null.
func catchup() -> Node:
	return main.get("_catchup") if main != null else null


## Why modded lobbies rest at the moment, or "": the mod manager isn't known to be the newest one (fresh.gd).
func rests() -> String:
	var fresh = main.get("fresh") if main != null else null
	return fresh.short() if fresh != null else ""


## The page that says so. `then` goes on once it's over.
func say_rest(then := Callable()) -> void:
	main.say_rest(then)


## The key of DefiladeSE's menu.
func menu_key() -> int:
	var asking = main.get("_asking") if main != null else null
	return asking.menu_key() if asking != null else KEY_F9


# --- The game's menu ------------------------------------------------------------------------------------

func _process(seconds: float) -> void:
	teller.tick(Time.get_ticks_msec() / 1000.0, line)
	_next -= seconds
	if _next <= 0.0:
		_next = LOOK_EVERY
		var menu := _menu()
		if menu != null and not is_instance_valid(_button):
			_add_button(menu)
		if _owes_room and menu != null and is_instance_valid(_button):
			_owes_room = line.number() != 0 and not show_room()
	if window.page != "" and (_menu() == null or _menu().visible):
		# The game opened its menu anew or brought it back, or a battle began: it doesn't get covered.
		step_aside()
	if is_instance_valid(_button):
		# "Main menu" leads out of the room and not out of the lobby, so somebody could forget that they are in one.
		var words := (TEXT + (IN_LOBBY if line.number() != 0 else "")).to_upper()
		if _button.text != words:
			_button.text = words
	_say_typing(window.is_typing())


func _menu() -> CanvasLayer:
	var game = line.game()
	var menu = game.get("tester_menu") if game != null else null
	return menu if is_instance_valid(menu) and menu is CanvasLayer and menu.is_inside_tree() and not menu.is_queued_for_deletion() else null


func _add_button(menu: CanvasLayer) -> void:
	var above = menu.get("_lobby_btn")
	var order = menu.get("_buttons")
	if not is_instance_valid(above) or not above is Button or not order is Array or above.get_parent() == null:
		return
	# A copy of MULTIPLAYER brings its look along, but none of what it does.
	_button = above.duplicate(0)
	_button.name = "ModdedMultiplayerButton"
	_button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_button.text = TEXT.to_upper()
	_button.visible = true
	_button.disabled = false
	for child in _button.get_children():
		child.queue_free()
	_button.pressed.connect(open)
	_button.focus_entered.connect(func() -> void:
		var now = menu.get("_buttons")
		if now is Array:
			menu.set("_focus", now.find(_button)))
	_button.mouse_entered.connect(_button.grab_focus)
	above.add_sibling(_button)
	# The arrow keys follow this list. It only holds the main page's buttons while that page shows.
	var at: int = order.find(above)
	if at >= 0:
		order.insert(at + 1, _button)
	if menu.has_method("_place_hint"):
		menu.call_deferred("_place_hint")
	look.use_font(_button.get_theme_font("font"))
	works = true


## What the button does: our lobby if we are in one, or else the list.
func open() -> void:
	if line.number() != 0:
		show_room()
	elif rests() != "":
		say_rest(open)
	elif _cover():
		window.go("browser")


## The room, if the menu is there to be covered. `note` is said at its foot.
func show_room(note := "") -> bool:
	if line.number() == 0 or not _cover():
		return false
	if window.page != "room":
		window.go("room")
	if note != "":
		window.tell(note)
	return true


func _cover() -> bool:
	if window.page != "":
		return true
	var menu := _menu()
	if menu == null or not menu.visible:
		return false
	_hidden = menu
	menu.hide()
	return true


## Our window goes, and the menu comes back if there still is one. The lobby stays.
func step_aside() -> void:
	window.hide_page()
	_give_back()


func _give_back() -> void:
	if is_instance_valid(_hidden) and not _hidden.is_queued_for_deletion():
		_hidden.show()
		if is_instance_valid(_button) and _button.is_visible_in_tree():
			_focus_button.call_deferred()
	_hidden = null


# A moment later, because the menu has only just come back. The button can be gone again by then.
func _focus_button() -> void:
	if is_instance_valid(_button) and _button.is_visible_in_tree():
		_button.grab_focus()


func _on_left(why: String) -> void:
	if window.page != "":
		window.go("browser")
		if why != "":
			window.tell(why)


func _on_failed(why: String) -> void:
	window.refresh()
	window.tell(why)


# Some of the game's keys work everywhere unless it knows that somebody writes.
func _say_typing(now: bool) -> void:
	if now == _typing:
		return
	_typing = now
	var log_script: Script = line.script_of("core/play_log.gd")
	if log_script != null and log_script.get("typing") is bool:
		log_script.set("typing", now)


## Switched off or loaded anew: everything as it was. The player stays in the lobby.
func let_go() -> void:
	set_process(false)
	_say_typing(false)
	matches.let_go()
	step_aside()
	line.let_go()
	for one in _panels.values():
		if is_instance_valid(one) and one.get_parent() == null:
			one.free()
	_panels = {}
	if is_instance_valid(_button):
		var menu := _menu()
		if menu != null and menu.get("_buttons") is Array:
			menu.get("_buttons").erase(_button)
			# Without a focus the arrow keys would do nothing.
			var above = menu.get("_lobby_btn")
			if menu.visible and is_instance_valid(above) and above is Button and above.is_visible_in_tree():
				above.grab_focus()
		if _button.get_parent() != null:
			_button.get_parent().remove_child(_button)
		_button.queue_free()
	_button = null
	works = false
