extends Node

# Put here by Defilade Mod Management while a modded game runs. Shows your mods inside the game: a list of
# all, and a page for each. It only shows, apart from two things that the F9 menu does as well: it turns
# mods on and off, and it changes their settings. In a battle's own process it does nothing.

const LAYER := 129                  # over DefiladeSE's own button and menu, which are at 128
const AUTOMATIC := "Automatic"
# The first that nobody else uses. Never F9, which is DefiladeSE's, or one of Defilade's own.
const KEYS := ["F6", "F7", "F5", "Insert", "End", "F2", "F1"]
const LOOK_MS := 2000
# In DefiladeSE. A release build says nothing about a name that is gone.
const NEEDS := {"mods": TYPE_DICTIONARY, "mod_order": TYPE_ARRAY, "registered_settings": TYPE_DICTIONARY, "registered_hotkeys": TYPE_ARRAY,
	"config": TYPE_DICTIONARY}
const NEEDS_CALLS := ["get_setting", "set_setting"]
# How the parts of a game listen to keys and mouse, and how to ask for it.
const LISTENS := [["is_processing_input", "set_process_input"], ["is_processing_unhandled_input", "set_process_unhandled_input"],
	["is_processing_unhandled_key_input", "set_process_unhandled_key_input"], ["is_processing_shortcut_input", "set_process_shortcut_input"]]

var look
var mods
var all := []                       # what there is to say about each mod, as `mods.all` gives it
# Where the player is, and was the last time.
var shown := ""                     # "" closed, "list", or "mod"
var one := ""                       # the id of the mod whose page it is
var tab := "all"
var searched := ""
var with_names := false
# A mod that waits for the player's word, and what came of the last try, with the mod it is about.
var asked_about := ""
var said := ""
var said_of := ""

var _api
var _se: Node
var _list_script
var _page_script
var _key := ""
var _layer: CanvasLayer
var _root: Control
var _body: Control
var _place: Label
var _was_in_battle := false
var _busy := false
var _redraw := false
var _news := false
var _next := 0
var _quiet := []                    # [node, the function that lets it listen again]
var _noinput_of = null
var _mouse_was := -1
var _size := Vector2.ZERO

func _mod_init(api) -> void:
	_api = api
	_se = api.get_se()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	set_process_input(false)
	if DisplayServer.get_name() == "headless":
		return
	for what in NEEDS:
		if typeof(_se.get(what)) != NEEDS[what]:
			return api.log_warn("This version of DefiladeSE has no \"%s\", so the mod inspector stays off." % what)
	if not NEEDS_CALLS.all(func(n): return _se.has_method(n)) or not _se.has_signal("mods_changed"):
		return api.log_warn("This version of DefiladeSE can't change settings, so the mod inspector stays off.")
	var parts := ["look.gd", "mods.gd", "list.gd", "page.gd"].map(func(file): return api.load_script(file))
	if null in parts:
		return api.log_warn("A file of the mod inspector is missing, so it stays off.")
	look = parts[0].new()
	mods = parts[1].new()
	mods.setup(_se, api)
	_list_script = parts[2]
	_page_script = parts[3]
	api.register_setting("key", {"type": "choice", "label": "Key that opens the mod inspector", "options": [AUTOMATIC] + KEYS, "default": AUTOMATIC,
			"description": "Automatic takes F6, or the next one that no other mod uses.", "callback": func(_value): _choose_key()})
	_se.mods_changed.connect(_on_change)
	set_process(true)
	set_process_input(true)

func _exit_tree() -> void:
	close()

# When DefiladeSE takes the mod out.
func _mod_unload() -> void:
	close()

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now >= _next:
		_next = now + LOOK_MS
		if mods.read() or _key == "":
			_on_change()
	if shown == "":
		return
	if mods.in_battle() != _was_in_battle or _body == null or get_viewport().get_visible_rect().size != _size:
		_draw()
	# Not between press and release of the mouse, or the click would be lost. News from elsewhere also waits
	# until nobody is typing.
	elif (_redraw or _news and not _is_typing()) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not _has_popup():
		_draw()
	_keep_quiet()

func _on_change() -> void:
	_choose_key.call_deferred()
	_news = true

# --- The key ---

func _choose_key() -> void:
	var wanted = _api.get_setting("key", AUTOMATIC)
	var taken := {}
	for other in _se.registered_hotkeys:
		if other is Dictionary and other.get("mod_id") != _api.mod_id:
			taken[int(other.get("keycode", 0))] = true
	var next := str(wanted)
	if not next in KEYS:
		var free := KEYS.filter(func(k): return not taken.has(OS.find_keycode_from_string(k)) and mods.users_of(k).is_empty())
		next = free[0] if not free.is_empty() else KEYS[0]
	if next == _key:
		return
	var first := _key == ""
	_key = next
	# At the end of DefiladeSE's list, where whoever comes first gets the key.
	_se.registered_hotkeys = _se.registered_hotkeys.filter(func(h): return not h is Dictionary or h.get("mod_id") != _api.mod_id)
	_api.register_hotkey("open", OS.find_keycode_from_string(_key), "Mod inspector", toggle)
	if _se.has_method("register_quick_button"):
		_api.register_quick_button("open", "Mod inspector", _key, toggle)
	if first and _api.get_setting("told", "") != _key and _se.has_method("show_toast"):
		_api.show_toast("Press %s to look at your mods." % _key, "info", 6.0)
		_api.set_setting("told", _key)
	_redraw = true

func key_name() -> String:
	return _key

# This comes before the game and before DefiladeSE, because `_ears` is the last in the tree.
func _hear(event: InputEvent) -> void:
	if shown == "" or not event is InputEventKey:
		return
	var full := _is_full()
	var typing := _is_typing()
	if event.pressed and not event.echo:
		if event.keycode == OS.find_keycode_from_string(_key):
			close()
			return get_viewport().set_input_as_handled()
		if event.keycode == KEY_ESCAPE:
			back()
			return get_viewport().set_input_as_handled()
		if event.keycode == int(_se.config.get("menu_hotkey", KEY_F9)):
			return close()
	# While the page covers everything, no other mod hears a key that isn't for it.
	if full and not typing and event.pressed and not event.keycode in [KEY_TAB, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_ENTER, KEY_KP_ENTER,
			KEY_SPACE, KEY_F11, KEY_F12, KEY_PAGEUP, KEY_PAGEDOWN, KEY_HOME, KEY_END]:
		get_viewport().set_input_as_handled()

func _is_typing() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit and _root != null and _root.is_ancestor_of(focus)

func _has_popup() -> bool:
	return _root != null and _root.find_children("*", "OptionButton", true, false).any(func(b): return b.get_popup().visible)

# --- Open and closed ---

func toggle() -> void:
	if shown == "":
		open()
	else:
		close()

func open() -> void:
	if look == null or shown != "":
		return
	look.borrow_font(_game_root())
	mods.read()
	_layer = CanvasLayer.new()
	_layer.layer = LAYER
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var ears := Ears.new()
	ears.heard = _hear
	_layer.add_child(ears)
	get_tree().root.add_child(_layer)
	shown = "mod" if one != "" else "list"
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		_mouse_was = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_draw()
	_keep_quiet()

func close() -> void:
	if shown == "":
		return
	shown = ""
	asked_about = ""
	said = ""
	_let_go()
	if is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null
	_root = null
	_body = null
	if _mouse_was != -1 and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = _mouse_was as Input.MouseMode
	_mouse_was = -1

func back() -> void:
	if asked_about != "":
		leave_it()
	elif shown == "mod":
		var was := one
		one = ""
		shown = "list"
		_draw()
		_body.give_focus(was)
	else:
		close()

func open_mod(id: String) -> void:
	one = id
	shown = "mod"
	asked_about = ""
	said = ""
	_body = null                     # what was open there says nothing about this one
	_draw()

func step(by: int) -> void:
	var ids := all.map(func(m): return m.id)
	open_mod(ids[posmod(ids.find(one) + by, ids.size())])

class Ears extends Node:
	var heard: Callable

	func _input(event: InputEvent) -> void:
		heard.call(event)

# Whether the page lies over everything. Beside a battle, one mod is only a sheet at the edge.
func _is_full() -> bool:
	return shown == "list" or shown == "mod" and not mods.in_battle()

# While the page covers everything, or the player types beside a battle, the game and other mods get no keys. All of it is
# undone in `_let_go`, on every way out.
func _keep_quiet() -> void:
	var quiet := _is_full() or _is_typing()
	if quiet == (not _quiet.is_empty()):
		return
	if not quiet:
		return _let_go()
	var todo: Array[Node] = []
	for node in get_tree().root.get_children():
		if node != _se and node != _layer:
			todo.append(node)
	# Other mods are below DefiladeSE. It keeps its own ears, for F9.
	for node in _se.get_children():
		if node != self:
			todo.append(node)
	while not todo.is_empty():
		var node: Node = todo.pop_back()
		for how in LISTENS:
			if node.call(how[0]):
				_quiet.append([node, how[1]])
				node.call(how[1], false)
		todo.append_array(node.get_children())
	_quiet.append([null, ""])        # so that it isn't empty, whatever was there
	# In a battle, Defilade also asks for some keys by itself in every frame. It has a switch against that.
	var game = _api.get_game()
	if is_instance_valid(game) and mods.in_battle() and game.get("_noinput") is bool and not game.get("_noinput"):
		game.set("_noinput", true)
		_noinput_of = game

func _let_go() -> void:
	for held in _quiet:
		if is_instance_valid(held[0]):
			held[0].call(held[1], true)
	_quiet = []
	if is_instance_valid(_noinput_of):
		_noinput_of.set("_noinput", false)
	_noinput_of = null

func _game_root() -> Node:
	var game = _api.get_game()
	return game if is_instance_valid(game) else get_tree().root

# --- What shows ---

func draw_again() -> void:
	_redraw = true

func _draw() -> void:
	_redraw = false
	_news = false
	_size = get_viewport().get_visible_rect().size
	_was_in_battle = mods.in_battle()
	# As in a window 900 high, but text never gets too small to read.
	look.big = clampf(minf(_size.y / 900.0, _size.x / 1500.0), 0.86, 3.0)
	all = mods.all()
	var m = _mod(one)
	if shown == "mod" and m == null:
		shown = "list"
		one = ""
	var was := _where_was(_body)
	if _root != null:
		_layer.remove_child(_root)
		_root.queue_free()
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_root)
	if _is_full():
		_draw_full(m)
	else:
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_body = _page_script.new()
		# Below the unit cards, and away from the map and the build menu at the right.
		_body.position = Vector2(look.px(16), look.px(140))
		_body.size = Vector2(look.px(440), _size.y - look.px(140) - look.px(60))
		_root.add_child(_body)
		_body.setup(self, m, false)
	_go_where_was(_body, was)

func _draw_full(m) -> void:
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var side := 72.0 if is_roomy() else 24.0
	var shade := ColorRect.new()
	shade.color = Color(0.012, 0.022, 0.036, 0.92)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)
	var column: VBoxContainer = look.column()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(column)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", look.box(Color(0.02, 0.03, 0.055, 0.9), side, 13))
	column.add_child(bar)
	var top: HBoxContainer = look.row(20)
	bar.add_child(top)
	if m != null and shown == "mod":
		var to_list: Button = look.button("All mods   Esc")
		to_list.pressed.connect(back)
		top.add_child(to_list)
	var title: Label = look.label("Mod inspector", 24, look.INK, 650)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(title)
	_place = look.line(_where(), 15, look.SOFT)
	_place.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_place)
	if m != null and shown == "mod":
		top.add_child(_steps(m))
	else:
		var copy: Button = look.button("Copy list")
		copy.tooltip_text = "The mods that are on, as text for a friend. The mod manager can read it."
		copy.pressed.connect(func() -> void: self.copy(mods.as_text(), copy))
		top.add_child(copy)
	var away: Button = look.button("Close   %s" % (_key if shown == "mod" else "Esc"))
	away.pressed.connect(close)
	top.add_child(away)
	_body = (_page_script if shown == "mod" else _list_script).new()
	var frame: MarginContainer = look.margin(_body, side, 24, side, 20)
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(frame)
	if shown == "mod":
		_body.setup(self, m, true)
		var told: Label = look.line("The mod manager last looked at your mods %s" % moment(mods.told_at()) if mods.is_told() else \
				"The mod manager hasn't told us yet what it knows about your mods.", 14, look.SOFT)
		told.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		column.add_child(look.margin(told, side, 0, side, 16))
	else:
		_body.setup(self)

# Whether the window is wide enough for everything beside each other.
func is_roomy() -> bool:
	return _size.x / look.big >= 1300.0

func _where() -> String:
	if mods.in_battle():
		return "In a battle. It goes on behind this page."
	return "In a lobby" if mods.in_lobby() else "Main menu"

func _steps(m: Dictionary) -> Control:
	var made: HBoxContainer = look.row(12)
	for by in [-1, 1]:
		var button: Button = look.button("‹" if by < 0 else "›")
		button.tooltip_text = "The mod before" if by < 0 else "The next mod"
		button.pressed.connect(step.bind(by))
		made.add_child(button)
		if by < 0:
			var at: Label = look.label("%d of %d" % [m.number, all.size()], 15, look.SOFT)
			at.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			made.add_child(at)
	return made

# Of the sheet beside a battle.
func small_head(m: Dictionary) -> Control:
	var made: HBoxContainer = look.row(10)
	var to_list: Button = look.button("All mods   Esc")
	to_list.pressed.connect(back)
	made.add_child(to_list)
	var at: Label = look.line("%d of %d" % [m.number, all.size()], 15, look.SOFT)
	at.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	at.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.add_child(at)
	var away: Button = look.button("Close   %s" % _key)
	away.pressed.connect(close)
	made.add_child(away)
	return made

func _mod(id: String):
	for m in all:
		if m.id == id:
			return m
	return null

# How far the lists were scrolled, and at which control the keyboard was. What is built anew looks the same.
func _where_was(from: Control) -> Dictionary:
	if from == null or not is_instance_valid(from) or not from.is_inside_tree():
		return {}
	var focus := get_viewport().gui_get_focus_owner()
	var way := []
	if focus != null and from.is_ancestor_of(focus):
		var node: Node = focus
		while node != from:
			way.push_front(node.get_index())
			node = node.get_parent()
	return {"like": from.get_script(), "way": way, "class": focus.get_class() if focus != null else "", "scrolled": _scrolls(from).map(func(s): return s.scroll_vertical)}

func _go_where_was(to: Control, was: Dictionary) -> void:
	if was.is_empty() or was.like != to.get_script():
		return _first_focus(to)
	var node: Node = to
	for i in was.way:
		node = node.get_child(i) if node != null and i < node.get_child_count() else null
	if not was.way.is_empty() and node is Control and node.get_class() == was["class"]:
		node.grab_focus()
	else:
		_first_focus(to)
	# They only know how long they are after they have been laid out.
	await get_tree().process_frame
	if not is_instance_valid(to) or not to.is_inside_tree():
		return
	var now := _scrolls(to)
	for i in mini(now.size(), was.scrolled.size()):
		now[i].scroll_vertical = was.scrolled[i]

func _scrolls(from: Control) -> Array:
	return from.find_children("*", "ScrollContainer", true, false)

# So that Tab and the arrows start inside, also in the full page. Beside a battle the keys stay the game's.
func _first_focus(to: Control) -> void:
	if _is_full():
		var first := to.find_next_valid_focus()
		if first != null and _root.is_ancestor_of(first) and not first is LineEdit:
			first.grab_focus()

# --- What the pages ask for ---

func is_busy() -> bool:
	return _busy

func is_on(id: String) -> bool:
	var m = _mod(id)
	return m != null and m.on

func turn(id: String, on: bool, anyway := false) -> void:
	var m = _mod(id)
	if _busy or m == null:
		return
	said = ""
	asked_about = ""
	var no: String = mods.why_not(m)
	if no != "" or on and not anyway and not mods.not_accepted(m).is_empty():
		# The page says why, or what to know before.
		if one != id or shown != "mod":
			open_mod(id)
		if no != "":
			return
		asked_about = id
		return draw_again()
	_busy = true
	draw_again()
	# One frame, so that the player sees that something happens: a large mod stops the game for a while.
	await get_tree().process_frame
	await get_tree().process_frame
	var why: String = await mods.turn(m, on)
	_busy = false
	if why != "":
		said = why
		said_of = id
		if shown == "list":
			open_mod(id)
			said = why
	draw_again()

func leave_it() -> void:
	asked_about = ""
	draw_again()

func show_names(on: bool) -> void:
	with_names = on
	draw_again()

func copy(text: String, button: Button) -> void:
	DisplayServer.clipboard_set(text)
	button.text = "Copied"

func by_line(m: Dictionary) -> String:
	if m.version == "" and m.author == "":
		return "Version and author unknown"
	return "%s, %s" % ["Version %s" % m.version if m.version != "" else "Version unknown", "by %s" % m.author if m.author != "" else "author unknown"]

func tag_text(tag: Dictionary) -> String:
	var text := str(tag.get("label", "")).left(60).trim_prefix("Online: ")
	return text.left(1).to_upper() + text.substr(1)

func what_changes(change: Dictionary) -> String:
	var what: Array = mods.list_of(change, "what").map(func(w) -> String: return str(w))
	var more := int(change.get("more", 0))
	if change.get("script") == true:
		what.push_front("replaces a script of the game")
	if more > 0:
		what.append("%d more" % more if not what.is_empty() else "%d value%s" % [more, "" if more == 1 else "s"])
	var text := (", " if change.get("part") != "Keys" else "\n").join(what)
	return text.left(1).to_upper() + text.substr(1)

# For a row in the list.
func changes_in_short(m: Dictionary) -> String:
	if m.facts.is_empty():
		return "Unknown"
	var parts := []
	for change in mods.list_of(m.facts, "changes"):
		if change is Dictionary:
			var part := str(change.get("part", ""))
			var many: int = mods.list_of(change, "what").size()
			parts.append(("%d key%s" % [many, "" if many == 1 else "s"]) if part == "Keys" else part)
	if m.facts.get("packed") == true:
		if parts.is_empty():
			return "Can't tell: its files are packed"
		parts.append("packed files")
	if parts.is_empty():
		return "Nothing we can read"
	for i in range(1, parts.size()):
		# "Command and AI" stays as it is after its first letter.
		parts[i] = parts[i].left(1).to_lower() + parts[i].substr(1)
	return ", ".join(parts)

func asks_password(m: Dictionary, key: String) -> bool:
	return mods.list_of(m.facts, "settings").any(func(s): return s is Dictionary and s.get("key") == key and s.get("asks_password") == true)

# In the player's own time: "today at 18:40".
func moment(at) -> String:
	if not (at is float or at is int) or at <= 0:
		return "at an unknown time"
	var shift := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var then := int(at) + shift
	var now := int(Time.get_unix_time_from_system()) + shift
	var clock := Time.get_time_string_from_unix_time(then).left(5)
	var days := now / 86400 - then / 86400
	if days == 0:
		return "today at %s" % clock
	return "yesterday at %s" % clock if days == 1 else "on %s" % Time.get_date_string_from_unix_time(then)
