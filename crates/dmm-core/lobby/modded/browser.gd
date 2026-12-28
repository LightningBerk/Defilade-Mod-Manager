extends Control
# dmm-lobby-mods-not-for-release
#
# The page with the list of modded lobbies: search, filters, order, and beside the list what the chosen lobby plays and
# which mods its host lists. What it shows and in which order is decided in browser_rules.gd, and
# browser_search.gd asks Steam. All texts in a row come from strangers and only ever go into labels.
# Mods that differ never keep anybody out: they are named, and Join goes on to the page that helps with them.

const AGAIN := 10.0                  # seconds between two looks while the page is open
const AWAY := 60.0                    # and while the player is in another window, waiting for somebody to host
const STILL := 30.0                   # a pointer that hasn't moved for so long isn't aiming at a line
const KEPT := 30                      # lines at most for lobbies that went away under the pointer
const SLOW := 4.0                    # so long until it says that Steam takes its time
const SIDE := 400.0                  # width of what is told about the chosen lobby
const NARROW := 1180.0               # a page less wide than this gives that part less room
const ROW_H := 52.0
const NAMED := 3                     # mods named in a line of the list
const PICKED := 20                    # letters of the chosen mod on its button
const PICTURE := 112.0               # side of the map's picture
const BUILDING := 4000               # so many microseconds in a frame go into lines, or the picture would stop for a moment
const KEEP_FILE := "user://dmm_modded_list.json"
const MOST_KEPT := 4096
# Widths of the columns that don't grow.
const COLUMNS := {"people": 78.0}
# How the others share the rest.
const GROWS := {"title": 1.1, "game": 1.0, "mods": 1.15}
const HEADS := {"title": "Lobby", "game": "Game and map", "people": "Players", "mods": "Mods"}

var called := 0                      # how often the player was called back, for tries

var _hub
var _look
var _rules
var _search
var _rows: Array = []                # all lobbies
var _shown: Array = []
var _lines := {}                     # lobby -> its line in the list
var _chosen := 0
var _picked := false                 # a lobby was chosen, or the player searched, since the page was opened
var _watched := 0                    # the lobby that the page before joining is about
var _open := false
var _pointer := Vector2.INF            # where it was in the last frame
var _still := STILL                   # seconds since it moved
var _ever := false                   # an answer has come since the page was opened
var _trouble := ""
var _cut := false                    # Steam has no connection
var _next := 0.0
var _told := {}                      # what the side shows at the moment, so that it is only built anew when it changes
var _typing := 0.0
var _on_the_way := 0                  # the lobby that we are joining
var _blinked := false                # the player was called back and hasn't come yet
var _is_here := func() -> bool: return get_window().has_focus()
var _due := false                    # there are lines still to be built

var _field: LineEdit
var _games: Button
var _mods: Button
var _pick: Control                   # the list below one of these two
var _ticks := {}
var _heads := {}
var _heads_frame: MarginContainer
var _line_looks := {}
var _count: Label
var _all: Button
var _list: VBoxContainer
var _scroll: ScrollContainer
var _empty: VBoxContainer
var _side: Control
var _side_box: VBoxContainer
var _view: Control                   # of the chosen lobby's mods
var _picture: Control                # of the chosen lobby's map
var _facts: VBoxContainer            # what the lobby plays, beside the picture
var _picture_of := []


func setup(hub) -> void:
	_hub = hub
	_look = hub.look
	_rules = hub.part("browser_rules").new()
	# One line, whatever a stranger put into it.
	_rules.plain = func(text, most): return hub.consent_rules.plain(text, most)
	_rules.take(_read_kept())
	_search = hub.part("browser_search").new()
	_search.setup(hub, _rules)
	_search.found.connect(_on_found)
	_search.failed.connect(_on_failed)
	_view = hub.part("mods_view").new()
	_view.setup(hub)
	_build()
	resized.connect(_fit)


func title() -> String:
	return "Modded lobbies"


func opened(_arg = null) -> void:
	_open = true
	_pointer = Vector2.INF
	_still = STILL
	_watched = 0
	_search.stop()
	_ever = false
	_picked = false
	_trouble = ""
	_field.text = _rules.typed
	_look_now()
	_fill()
	_focus_first()


func closed() -> void:
	_pick.close()
	_open = false
	_search.stop()
	_drop_picture()
	_told = {}


func _notification(what: int) -> void:
	# These two are only in the page while a lobby is chosen.
	if what == NOTIFICATION_PREDELETE:
		for c in [_picture, _view]:
			if is_instance_valid(c) and c.get_parent() == null:
				c.free()


## Our own mods may have changed, or a lobby was left.
func refresh() -> void:
	_search.compare_all(_rows, _hub.mine())
	_fill()


func back() -> bool:
	if _pick.is_open:
		_pick.close()
		return true
	# Whoever goes back while Steam lets us in has thought better of it.
	if _hub.line.joining() != 0:
		_hub.line.stop_joining()
		_hub.window.redraw_foot()
		return true
	if _field.has_focus() and _field.text != "":
		_field.text = ""
		_on_typed("")
		return true
	return false


func foot() -> Array:
	var r := _row_of(_chosen)
	var why: String = _search.CUT_OFF if _cut else ""
	var bar: String = _rules.barred(r) if not r.is_empty() else "Choose a lobby first."
	if _hub.line.joining() != 0:
		why = "On the way into the lobby. Back stops it."
	# After a failure the way on is to ask again, not to host for nobody.
	return [
		{"text": "Refresh", "press": _look_now.bind(true), "main": _trouble != "" and (r.is_empty() or _cut), "off": ""},
		{"text": "Host a lobby", "press": func(): _hub.window.go("create"), "main": _rows.is_empty() and _trouble == "", "off": why},
		# Whoever sees nothing because of a filter or a typing mistake wants the list back.
		{"text": "Show all", "press": _show_all, "main": _trouble == "", "off": ""} if _shown.is_empty() and not _rows.is_empty() else
		{"text": "Joining ..." if _hub.line.joining() != 0 else "Join", "press": _join, "main": not r.is_empty() and not _cut, "off": why if why != "" else bar},
	]


func _process(delta: float) -> void:
	if not _open and not _is_watching():
		return
	if _blinked and _is_here.call():
		_blinked = false
	var pointer := get_global_mouse_position()
	_still = 0.0 if pointer != _pointer and _pointer != Vector2.INF else _still + delta
	_pointer = pointer
	_search.tick()
	if _hub.line.joining() != _on_the_way:
		_on_the_way = _hub.line.joining()
		_hub.window.redraw_foot()
		# It didn't work, or the player stopped it. The lobby may be full or gone, and the list should say so soon.
		if _on_the_way == 0 and _open:
			_next = minf(_next, 0.5)
	# The connection went or came back: that shows at once, not only at the next look.
	if not _search.searching and _search.is_cut_off() != _cut:
		_look_now()
	if _due:
		_put_lines()
	_typing = maxf(_typing - delta, 0.0)
	_next -= delta
	# Nobody looks at a window in the background, so Steam is asked less often for it.
	if _next <= 0.0 and _typing == 0.0 and _on_the_way == 0 and not _search.searching and (is_visible_in_tree() or not _open) and (_next <= AGAIN - AWAY or _is_here.call()):
		_look_now()
	_say_count()


# --- The answers of Steam ----------------------------------------------------------------------------

func _look_now(anew := false) -> void:
	_next = AGAIN
	_cut = _search.is_cut_off()
	_search.look(_hub.mine(), anew)


func _on_found(rows: Array) -> void:
	_next = AGAIN
	if not _open:
		_tell_watcher(rows)
		return
	var first := not _ever
	_ever = true
	_trouble = ""
	var was_empty := not first and _shown.is_empty()
	_rows = rows + _gone_ones(rows)
	# Nobody has aimed at a line yet when the page was only just opened, so the order from the last time doesn't count.
	_fill(first)
	_choose_best(first)
	# Whoever waits for a lobby in another window sees ours blink in the task bar, once.
	if was_empty and not _blinked and not _shown.is_empty() and not _is_here.call():
		_blinked = true
		get_window().request_attention()
		called += 1


# While the pointer is over the list, a lobby that went away keeps its line, or all lines below would move up under it in
# the moment of a click. The lines go with the first look after the pointer has left.
func _gone_ones(rows: Array) -> Array:
	if not _is_pointed_at():
		return []
	var here := {}
	for r in rows:
		here[r.id] = true
	var out := []
	for r in _shown:
		if not here.has(r.id) and out.size() < KEPT:
			var old: Dictionary = r.duplicate()
			old.gone = true
			out.append(old)
	return out


# Whoever comes here to play should only have to press what stands out, and not open one more lobby where nobody is. So
# the best lobby is chosen for them, once: if it goes away, no other takes its place, or Join would lead somewhere else
# than it did a moment ago.
func _choose_best(first: bool) -> void:
	if _picked or _chosen != 0 or _shown.is_empty() or _rules.barred(_shown[0]) != "":
		return
	_choose(_shown[0].id)
	# Later the player may be about to press something else.
	if first and _lines.has(_chosen) and _field.text == "":
		_lines[_chosen].grab_focus()


func _on_failed(why: String) -> void:
	if not _open:
		return
	var first := not _ever
	_ever = true
	_trouble = why
	_next = AGAIN
	_fill()
	# Until now Host stood out and had the focus. Enter shouldn't open a lobby when nothing can be found.
	if first and _field.text == "":
		_hub.window.focus_main.call_deferred()


# While the page between list and lobby is open, we go on looking for it: the player may be away for minutes to download,
# and meanwhile the host can change mods, start or leave.
func _is_watching() -> bool:
	if _watched != 0 and _hub.window.page != "join":
		_watched = 0
		_search.stop()
	return _watched != 0


func _tell_watcher(rows: Array) -> void:
	var page = _hub.window.page_of("join")
	if not is_instance_valid(page):
		return
	for r in rows:
		if r.id == _watched:
			if page.has_method("update"):
				page.update(r)
			return
	if page.has_method("gone"):
		page.gone()


func _row_of(id: int) -> Dictionary:
	for r in _rows:
		if r.id == id:
			return r
	return {}


func _join() -> void:
	var r := _row_of(_chosen)
	if r.is_empty() or _rules.barred(r) != "" or _hub.line.joining() != 0:
		return
	# The page in between only comes when there is something to say about the mods.
	if r.fit.get("speaks", false) == true:
		_watched = r.id
		_hub.window.go("join", r)
	else:
		_hub.line.join(r.id)


# --- What the player sets ----------------------------------------------------------------------------

func _on_typed(text: String) -> void:
	_typing = 1.0
	_picked = true
	_rules.typed = text
	_fill(true)
	_choose_first()


func _tick(name: String) -> void:
	_rules.set(name, not _rules.get(name))
	_changed_filters()


func _changed_filters() -> void:
	_picked = true
	_keep()
	_rows = _rows.filter(func(r): return not r.gone)
	_fill(true)
	_choose_first()


# Whoever has just said what they look for gets the best of what is left, and Join leads there.
func _choose_first() -> void:
	if _chosen == 0 and not _shown.is_empty() and _rules.barred(_shown[0]) == "":
		_choose(_shown[0].id)


func _pick_game() -> void:
	_pick.open(_games, _rules.games(_rows), _rules.game, "All games", func(id: String, _name: String) -> void:
		_rules.game = id
		_changed_filters())


func _pick_mod() -> void:
	_pick.open(_mods, _rules.mods(_rows), _rules.mod, "Any mod", func(id: String, name_: String) -> void:
		_rules.mod = id
		_rules.mod_name = name_
		_changed_filters())


func _show_all() -> void:
	_rules.show_all()
	_field.text = ""
	_changed_filters()
	_field.grab_focus()


func _keep() -> void:
	var file := FileAccess.open(KEEP_FILE, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_rules.keep()))


func _read_kept() -> Variant:
	var file := FileAccess.open(KEEP_FILE, FileAccess.READ)
	if file == null or file.get_length() > MOST_KEPT:
		return null
	var json := JSON.new()
	return json.data if json.parse(file.get_as_text()) == OK else null


# --- Showing it --------------------------------------------------------------------------------------

# `anew`: the player changed what to show, so everything may move.
func _fill(anew := false) -> void:
	var rows: Array = _rules.shown(_rows)
	if not anew and _is_pointed_at():
		# Also those that no longer fit the filters, because their battle has begun. Their line says so.
		var was: Array = _shown.map(func(r): return r.id)
		rows = _rules.held(rows + _rows.filter(func(r): return r.id in was and not rows.has(r)), was)
	_shown = rows
	var here := {}
	for r in rows:
		here[r.id] = true
	var had_focus := _focused_line()
	var at := _place_in(had_focus)
	for id in _lines.keys():
		if not here.has(id):
			_list.remove_child(_lines[id])
			_lines[id].queue_free()
			_lines.erase(id)
	_put_lines()
	if not here.has(_chosen):
		_chosen = 0
	# The line with the focus is gone: the one that took its place gets it, or keys would lead nowhere.
	if had_focus != 0 and not _lines.has(had_focus) and _list.get_child_count() > 0:
		(_list.get_child(clampi(at, 0, _list.get_child_count() - 1)) as Button).grab_focus()
	for name in _ticks:
		_ticks[name].button_pressed = _rules.get(name)
		_ticks[name].get_node("Mark").queue_redraw()
	_name_pick(_games, "Game", _rules.game, "all")
	_name_pick(_mods, "Mod", _hub.consent_rules.plain(_rules.mod_name, 40), "any")
	# There is nothing to choose from before the first lobby says what it plays.
	_games.visible = _rules.game != "" or _rows.any(func(r): return r.game != "")
	_mods.visible = _rules.mod != "" or _rows.any(func(r): return r.mods is Array and not r.mods.is_empty())
	for by in _heads:
		_heads[by].button_pressed = _rules.sort == by
		_heads[by].get_node("Mark").down = _rules.down
		_heads[by].get_node("Mark").queue_redraw()
	_say_empty()
	_say_count()
	_show_side()
	_hub.window.redraw_foot()


func _name_pick(b: Button, what: String, chosen: String, all: String) -> void:
	var text := "%s:  %s" % [what, chosen if chosen.length() <= PICKED else chosen.left(PICKED - 1).strip_edges() + "…"] if chosen != "" else "%s:  %s" % [what, all]
	if b.text != text:
		b.text = text
	b.add_theme_color_override("font_color", _look.ACCENT if chosen != "" else _look.INK)


# What doesn't fit into this frame follows in the next ones, so the list fills from the top.
func _put_lines() -> void:
	_due = false
	var from := Time.get_ticks_usec()
	var made := false
	for i in _shown.size():
		var r: Dictionary = _shown[i]
		if not _lines.has(r.id):
			# One in each frame, however long writing the others takes, or the list would never be done.
			if made and Time.get_ticks_usec() - from > BUILDING:
				_due = true
				return
			made = true
			_lines[r.id] = _new_line(r.id)
			_list.add_child(_lines[r.id])
		var line: Button = _lines[r.id]
		if line.get_index() != i:
			_list.move_child(line, i)
		_write_line(line, r)


func _is_pointed_at() -> bool:
	return _still < STILL and _scroll.is_visible_in_tree() and _scroll.get_global_rect().has_point(_scroll.get_global_mouse_position())


func _focused_line() -> int:
	for id in _lines:
		if _lines[id].has_focus():
			return id
	return 0


func _place_in(id: int) -> int:
	return _lines[id].get_index() if _lines.has(id) else 0


func _say_count() -> void:
	var slow: bool = _search.searching and Time.get_ticks_msec() - _search.asked_at > SLOW * 1000.0
	var hidden := _rows.size() - _shown.size()
	var gone := _shown.filter(func(r): return r.gone).size()
	var text := ""
	if slow:
		text = "Steam takes its time ..."
	elif _search.searching and not _ever:
		text = "Looking for lobbies ..."
	elif _trouble != "" and not _rows.is_empty():
		text = _trouble + " This list may be out of date."
	elif not _rows.is_empty():
		text = ("Nothing with exactly these words. Similar: " if not _rules.guessed.is_empty() else "") + _many(_shown.size() - gone, "lobby", "lobbies") + (", %d hidden by your filters" % hidden if hidden > 0 else "")
		if _search.is_cut:
			text += ". There are more than Steam lists at once"
	if _count.text != text:
		_count.text = text
	_all.visible = hidden > 0 and not _shown.is_empty()   # with nothing to show it is at the foot


func _say_empty() -> void:
	_empty.visible = _shown.is_empty()
	_scroll.visible = not _shown.is_empty()
	if not _shown.is_empty():
		return
	var head := ""
	var more := ""
	if not _ever:
		head = "Looking for lobbies ..."
	elif not _rows.is_empty():
		head = "No lobby fits your filters"
		more = "%s hidden. Show all brings them back." % ("One is" if _rows.size() == 1 else "%d are" % _rows.size())
		if _rules.typed.strip_edges() != "" and _mods.visible:
			more += " Looking for a mod? \"Mod\" at the top lists those that are being used."
	elif _trouble != "":
		head = "The list can't be shown"
		more = _trouble + (" The list comes back by itself." if _cut else "")
	else:
		head = "No modded lobbies right now"
		more = "Host one and others will find it here. The list looks again by itself every few seconds."
	_empty.get_node("Head").text = head
	_empty.get_node("More").text = more
	_empty.get_node("More").visible = more != ""


static func _many(n: int, one: String, more: String) -> String:
	return "%d %s" % [n, one if n == 1 else more]


# --- One line of the list ------------------------------------------------------------------------------

# Shared by all lines.
func _build_line_looks() -> void:
	var lit: StyleBoxFlat = _look.box(Color(1, 1, 1, 0.09), 0, 0)
	lit.border_width_left = 3
	lit.border_color = _look.ACCENT
	var ring: StyleBoxFlat = _look.box(Color.TRANSPARENT, 0, 0)
	ring.set_border_width_all(1)
	ring.border_color = _look.ACCENT
	_line_looks = {"normal": _look.box(Color.TRANSPARENT, 0, 0), "hover": _look.box(Color(1, 1, 1, 0.05), 0, 0), "pressed": lit, "hover_pressed": lit, "focus": ring}


func _new_line(id: int) -> Button:
	var line := Button.new()
	line.custom_minimum_size.y = _look.px(ROW_H)
	line.toggle_mode = true
	line.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	line.clip_contents = true
	for state in _line_looks:
		line.add_theme_stylebox_override(state, _line_looks[state])
	line.focus_entered.connect(_choose.bind(id))
	line.pressed.connect(_choose.bind(id))
	line.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventMouseButton and event.double_click and event.button_index == MOUSE_BUTTON_LEFT) or (event.is_action_pressed("ui_accept") and not event is InputEventMouseButton):
			line.accept_event()
			_choose(id)
			_join())
	var cells: HBoxContainer = _look.row(16)
	cells.name = "Cells"
	cells.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cells.offset_left = 16
	cells.offset_right = -16
	line.add_child(cells)
	for by in HEADS:
		_two(cells, by, GROWS.get(by, 0.0))
	return line


# A cell with a word and a smaller one below it.
func _two(cells: Control, name_: String, grows: float) -> void:
	var cell: VBoxContainer = _look.column(1)
	cell.name = name_
	cell.alignment = BoxContainer.ALIGNMENT_CENTER
	if grows > 0.0:
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.size_flags_stretch_ratio = grows
	cell.custom_minimum_size.x = _look.px(COLUMNS.get(name_, 0.0))
	for part in [["Upper", 15, _look.INK, 560], ["Lower", 14, _look.FAINT, 450]]:
		var l: Label = _look.label("", part[1], part[2], part[3])
		l.name = part[0]
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if part[0] == "Upper":
			var first: HBoxContainer = _look.row(8)
			first.name = "First"
			if name_ == "title":
				first.add_child(_friend_tag())
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			first.add_child(l)
			cell.add_child(first)
		else:
			cell.add_child(l)
	cells.add_child(cell)


# In a frame of its own, because a stranger can write "friend" into a name or a title.
func _friend_tag() -> Label:
	var tag: Label = _look.label("Friend", 12, _look.ACCENT, 620)
	tag.name = "Friend"
	var frame: StyleBoxFlat = _look.box(Color.TRANSPARENT, 6, 0)
	frame.set_border_width_all(1)
	frame.border_color = _look.ACCENT
	tag.add_theme_stylebox_override("normal", frame)
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return tag


func _write_line(line: Button, r: Dictionary) -> void:
	line.button_pressed = r.id == _chosen
	line.get_node("Cells/title/First/Friend").visible = not r.friends.is_empty()
	var out: bool = _rules.barred(r) != ""
	var ink: Color = _look.FAINT if out else _look.INK
	_write(line, "title", r.title, _join_words(["Password" if r.locked else "", _host_words(r)]), ink)
	var plays := _join_words([r.game, r.mode])
	# A lobby that doesn't say what it plays: the map goes first, or that line stays empty.
	_write(line, "game", plays if plays != "" else r.map, r.map if plays != "" else r.detail, ink)
	_write(line, "people", "%d / %d" % [r.people, r.places] if r.places > 0 else str(r.people), _state_word(r), ink)
	var fit := _fit_words(r)
	_write(line, "mods", fit[0], _mods_word(r), _look.FAINT if out else fit[1])


func _write(line: Button, cell: String, upper: String, lower: String, colour: Color) -> void:
	var box := line.get_node("Cells/" + cell)
	var first := box.get_node("First/Upper")
	first.text = upper
	# Setting a colour lays the words out anew, also if it is the same one.
	if first.get_theme_color("font_color") != colour:
		first.add_theme_color_override("font_color", colour)
	box.get_node("Lower").text = lower
	box.get_node("Lower").visible = lower != ""


# Friends are what most people look for. Their names come from Steam, not from the lobby.
func _host_words(r: Dictionary) -> String:
	if r.friends.is_empty() or r.host in r.friends:
		return r.host
	return "%s, with %s" % [r.host, r.friends[0]] if r.friends.size() == 1 else "%s, with %d friends" % [r.host, r.friends.size()]


static func _join_words(words: Array) -> String:
	return "  ·  ".join(words.filter(func(w): return w != ""))


func _state_word(r: Dictionary) -> String:
	if r.gone:
		return "gone"
	if r.removed:
		return "removed"
	if not r.same_game:
		return "version"
	if r.state == "open" and r.places > 0 and r.people >= r.places:
		return "full"
	return {"open": "", "starting": "starting", "ready": "starting", "playing": "in battle"}[r.state]


# What the player has to do about the mods, in words and in a colour.
func _fit_words(r: Dictionary) -> Array:
	match _rules.fit_of(r):
		_rules.Fit.READY:
			return [str(r.fit.get("word", "Ready")), _look.GOOD]
		_rules.Fit.TURN_ON:
			return [str(r.fit.get("word", "Turned off")), _look.INK]
		_rules.Fit.GET:
			return [str(r.fit.get("word", "Some to get")), _look.WARN]
	return ["Can't be told", _look.FAINT]


# The names, because that is what people look for. A list that can't be read may still say how long it is.
func _mods_word(r: Dictionary) -> String:
	if not r.mods is Array or (r.mods.is_empty() and r.more == 0):
		return _many(r.count, "mod", "mods") if r.count > 0 else ""
	var names: Array = _rules.named(r, NAMED)
	var rest: int = r.mods.size() - names.size() + r.more
	if names.is_empty():
		return _many(rest, "mod", "mods")
	# The number goes first, or it would be the first thing to be cut off.
	return ("%d mods: " % (names.size() + rest) if rest > 0 else "") + ", ".join(names)


func _choose(id: int) -> void:
	_picked = true
	if _chosen != id:
		_chosen = id
		for other in _lines:
			_lines[other].button_pressed = other == id
		_show_side()
		_hub.window.redraw_foot()
	elif _lines.has(id):
		_lines[id].button_pressed = true


# --- What is told about the chosen lobby ----------------------------------------------------------------

func _show_side() -> void:
	var r := _row_of(_chosen)
	if r == _told and not _told.is_empty() and _side_box.get_child_count() > 0:
		return
	var same_lobby: bool = r.get("id", 0) == _told.get("id", -1)
	_told = r
	var pane: ScrollContainer = _side.get_node("Scroll")
	var at := pane.scroll_vertical if same_lobby else 0
	# These two stay the same ones. The picture lies one row deeper.
	for c in [_picture, _view]:
		if is_instance_valid(c) and c.get_parent() != null:
			c.get_parent().remove_child(c)
	for c in _side_box.get_children():
		_side_box.remove_child(c)
		c.queue_free()
	if r.is_empty():
		_drop_picture()
		if _rows.is_empty():
			_side_how()
		else:
			_side_box.add_child(_look.paragraph("Choose a lobby to see what it plays and which mods it uses.", 4, 15, _look.FAINT))
		return
	_side_box.add_child(_look.paragraph(r.title, 2, 22, _look.INK, 620))
	var host: Label = _look.label("Hosted by %s" % r.host, 14, _look.FAINT)
	host.clip_text = true
	host.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_side_box.add_child(host)
	var barred: String = _rules.barred(r)
	if barred != "":
		_side_box.add_child(_look.gap(6))
		_side_box.add_child(_look.paragraph(barred, 3, 15, _look.WARN, 560))
	_side_box.add_child(_look.gap(12))
	var about: HBoxContainer = _look.row(10)
	_side_box.add_child(about)
	_facts = _look.column(5)
	_facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	about.add_child(_facts)
	_fact("Game", _join_words([r.game, r.mode]))
	_fact("Rules", r.rules)
	_fact("Map", _join_words([r.map, r.detail]))
	_fact("Players", ("%d of %d places taken" % [r.people, r.places]) if r.places > 0 else str(r.people))
	_fact("Now", "" if r.gone else {"open": "Waiting for players", "starting": "Starting", "ready": "Starting", "playing": "In battle"}[r.state])
	_fact("Friend", ", ".join(r.friends.slice(0, 4)) + (" and %d more" % (r.friends.size() - 4) if r.friends.size() > 4 else ""))
	_fact("Entry", "Asks for a password" if r.locked else "")
	_side_picture(r, about)
	_side_box.add_child(_look.gap(14))
	_side_mods(r, same_lobby)
	pane.set_deferred("scroll_vertical", at)


# For whoever has never seen this page, and most likely sees it empty.
func _side_how() -> void:
	_side_box.add_child(_look.heading("How it works"))
	_side_box.add_child(_look.gap(6))
	for text in ["Each lobby here says which mods its host has on, and whether you have them, too.",
			"Missing mods never keep you out. You see beforehand which ones they are and what comes of it.",
			"Mods that hold back online are only turned on once everyone in the lobby has agreed.",
			"Friends without Defilade Mod Management can join, too: host a lobby and invite them through Steam."]:
		_side_box.add_child(_look.paragraph(text, 5, 15, _look.SOFT))
		_side_box.add_child(_look.gap(6))


# It stays the same one while the map does, because drawing it takes a while and it would flicker at each look.
func _side_picture(r: Dictionary, beside: Control) -> void:
	var of := [r.id, r.map, r.code]
	if _picture_of != of:
		_drop_picture()
		_picture_of = of
		var maps = _hub.panel("maps")
		if maps.has_method("picture"):
			_picture = maps.picture(_search.text_of(r.id), _look.px(PICTURE))
		# None there and none on its way: then no empty frame for it either.
		if _picture is TextureRect and _picture.texture == null and str(_picture.get("asked")) in ["", "<null>"]:
			_picture.free()
			_picture = null
	if _picture != null:
		_picture.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		beside.add_child(_picture)


func _drop_picture() -> void:
	if is_instance_valid(_picture):
		_picture.queue_free()
	_picture = null
	_picture_of = []


func _fact(name_: String, text: String) -> void:
	if text == "":
		return
	var line: HBoxContainer = _look.row(8)
	# The same mark as in the list, beside whom it is about: the host may be somebody else.
	var head: Label = _friend_tag() if name_ == "Friend" else _look.label(name_, 14, _look.FAINT)
	head.custom_minimum_size.x = _look.px(54)
	head.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	line.add_child(head)
	line.add_child(_look.paragraph(text, 3, 14, _look.INK))
	_facts.add_child(line)


# What stands behind Join. The list itself says how many of what.
func _what_comes(r: Dictionary) -> String:
	match _rules.fit_of(r):
		_rules.Fit.READY:
			return "You have everything you need." if r.more == 0 else "You have what is named here."
		_rules.Fit.TURN_ON:
			return "All on your PC, but not all turned on. You can join all the same."
		_rules.Fit.GET:
			return "Join shows what is missing and helps you get it. You can join without it, too."
	return "Nobody can tell whether you have these. You can join all the same."


func _side_mods(r: Dictionary, same_lobby: bool) -> void:
	_side_box.add_child(_look.heading("Mods the host lists"))
	_side_box.add_child(_look.gap(4))
	if not r.mods is Array:
		_side_box.add_child(_look.paragraph("This lobby was made with a newer version of Defilade Mod Management, so its list can't be read." if r.newer
			else "The list of mods can't be read.", 4, 14, _look.WARN))
		return
	if r.mods.is_empty() and int(r.found.get("bad", 0)) > 0:
		_side_box.add_child(_look.paragraph("The host lists mods, but the list can't be read.", 4, 14, _look.WARN))
		return
	if r.mods.is_empty() and r.more == 0:
		_side_box.add_child(_look.paragraph("None.", 1, 14, _look.FAINT))
		return
	if r.note != "":
		_side_box.add_child(_look.paragraph(r.note, 5, 14, _look.WARN, 560))
		_side_box.add_child(_look.gap(6))
	if not r.gone:
		_side_box.add_child(_look.paragraph(_what_comes(r), 3, 14, _fit_words(r)[1], 560))
	_side_box.add_child(_look.gap(4))
	if not same_lobby:
		_view.start_over()
	_view.show_mods(r.found, r.fit)
	_side_box.add_child(_view)


# --- Building it once ----------------------------------------------------------------------------------

func _build() -> void:
	_build_line_looks()
	var all: VBoxContainer = _look.column(8)
	all.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(all)
	var top: HBoxContainer = _look.row(10)
	all.add_child(top)
	_field = _look.field("Search lobbies, hosts, maps or mods", _rules.TYPED)
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.text_changed.connect(_on_typed)
	_field.text_submitted.connect(func(_t): _focus_list())
	# The field keeps Esc to itself otherwise. The first one empties it, the next one leaves the page.
	_field.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_field.accept_event()
			_hub.window.back())
	top.add_child(_field)
	_games = _small("Game:  all")
	_games.pressed.connect(_pick_game)
	_mods = _small("Mod:  any")
	_mods.pressed.connect(_pick_mod)
	for b in [_mods, _games]:
		_sign(b, Down.new(), 9.0, false, true)
		top.add_child(b)
	for spec in [["only_open", "Joinable"], ["no_locked", "No password"], ["only_ready", "I have the mods"]]:
		var b := _small(spec[1])
		b.toggle_mode = true
		_sign(b, Tick.new(), 14.0, true)
		b.pressed.connect(_tick.bind(spec[0]))
		_ticks[spec[0]] = b
		top.add_child(b)

	var said: HBoxContainer = _look.row(14)
	_count = _look.label("", 13, _look.FAINT)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count.clip_text = true
	_all = _small("SHOW ALL")
	_all.pressed.connect(_show_all)
	for state in ["normal", "hover", "pressed", "focus"]:
		var low = _all.get_theme_stylebox(state).duplicate()
		low.content_margin_top = 4
		low.content_margin_bottom = 4
		_all.add_theme_stylebox_override(state, low)
	said.custom_minimum_size.y = _look.px(32)
	said.add_child(_count)
	said.add_child(_all)
	all.add_child(said)

	var middle: HBoxContainer = _look.row(16)
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	all.add_child(middle)
	var left: PanelContainer = _look.pane(8.0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_child(left)
	var rows: VBoxContainer = _look.column(4)
	left.add_child(rows)
	rows.add_child(_build_heads())
	rows.add_child(_look.rule())
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(_scroll)
	# The heads stay above their columns when the bar takes some of the width.
	var bar := _scroll.get_v_scroll_bar()
	bar.visibility_changed.connect(func() -> void:
		_heads_frame.add_theme_constant_override("margin_right", 16 + (int(bar.size.x) if bar.visible else 0)))
	_list = _look.column(2)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_empty = _look.column(8)
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty.alignment = BoxContainer.ALIGNMENT_CENTER
	for spec in [["Head", 18, _look.INK, 600], ["More", 14, _look.FAINT, 450]]:
		var l: Label = _look.paragraph("", 3, spec[1], spec[2], spec[3])
		l.name = spec[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_empty.add_child(l)
	rows.add_child(_empty)

	_side = _look.pane(20.0)
	middle.add_child(_side)
	var pane := ScrollContainer.new()
	pane.name = "Scroll"
	pane.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side.add_child(pane)
	_side_box = _look.column(5)
	_side_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.add_theme_constant_override("margin_right", 12)
	room.add_child(_side_box)
	pane.add_child(room)

	_pick = _hub.part("browser_pick").new()
	_pick.setup(_look, func(text, most): return _hub.consent_rules.plain(text, most))
	add_child(_pick)


func _build_heads() -> Control:
	var frame := MarginContainer.new()
	_heads_frame = frame
	frame.add_theme_constant_override("margin_left", 16)
	frame.add_theme_constant_override("margin_right", 16)
	var heads: HBoxContainer = _look.row(16)
	frame.add_child(heads)
	for by in HEADS:
		var b := Button.new()
		b.toggle_mode = true
		b.text = HEADS[by].to_upper()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.add_theme_font_override("font", _look.font(600, 1))
		b.add_theme_font_size_override("font_size", _look.px(12))
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(state, _look.FAINT if state == "font_color" else _look.INK)
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, _look.box(Color.TRANSPARENT, 0, 6))
		var ring: StyleBoxFlat = _look.box(Color.TRANSPARENT, 0, 6)
		ring.border_width_bottom = 2
		ring.border_color = _look.ACCENT
		b.add_theme_stylebox_override("focus", ring)
		if GROWS.has(by):
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.size_flags_stretch_ratio = GROWS[by]
		b.custom_minimum_size.x = _look.px(COLUMNS.get(by, 0.0))
		_sign(b, Turn.new(), 9.0, false)
		b.pressed.connect(func():
			_rules.sort_by(by)
			_changed_filters())
		_heads[by] = b
		heads.add_child(b)
	return frame


func _small(text: String) -> Button:
	var b: Button = _look.button(text)
	b.text = text
	b.add_theme_font_size_override("font_size", _look.px(14))
	return b


# A small drawn sign in a button, on its left side, right behind its words, or at its right end.
func _sign(b: Button, sign_: Control, side: float, left: bool, at_end := false) -> void:
	sign_.name = "Mark"
	sign_.look = _look
	sign_.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s: float = _look.px(side)
	sign_.size = Vector2(s, s)
	b.add_child(sign_)
	if left or at_end:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
			var box = b.get_theme_stylebox(state).duplicate()
			box.content_margin_left = 14 + s + 9 if left else 16.0
			box.content_margin_right = 16.0 if left else 14 + s + 9
			b.add_theme_stylebox_override(state, box)
	var put := func() -> void:
		var x := 14.0
		if at_end:
			x = b.size.x - s - 14.0
		elif not left:
			x = minf(b.get_theme_font("font").get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x + 6.0, b.size.x - s)
		sign_.position = Vector2(x, (b.size.y - s) / 2.0)
	b.resized.connect(put)


# A box with a tick in it, so that on and off differ in more than a colour.
class Tick extends Control:
	var look

	func _draw() -> void:
		var on: bool = get_parent().button_pressed
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), look.ACCENT if on else look.FAINT, false, 1.0)
		if on:
			draw_polyline(PackedVector2Array([size * Vector2(0.22, 0.52), size * Vector2(0.43, 0.73), size * Vector2(0.8, 0.27)]), look.ACCENT, 2.0, true)


# Says that a list opens below.
class Down extends Control:
	var look

	func _draw() -> void:
		draw_colored_polygon(PackedVector2Array([size * Vector2(0, 0.25), size * Vector2(1, 0.25), size * Vector2(0.5, 0.8)]), look.FAINT)


# Which way a column is sorted.
class Turn extends Control:
	var look
	var down := false

	func _draw() -> void:
		if not get_parent().button_pressed:
			return
		var y := [0.25, 0.75] if down else [0.75, 0.25]
		draw_colored_polygon(PackedVector2Array([size * Vector2(0, y[0]), size * Vector2(1, y[0]), size * Vector2(0.5, y[1])]), look.ACCENT)


func _fit() -> void:
	_side.custom_minimum_size.x = _look.px(SIDE if size.x >= NARROW else SIDE * 0.8)


# --- Keys ----------------------------------------------------------------------------------------------

func _focus_first() -> void:
	if _lines.has(_chosen):
		_focus_list()
	elif _shown.is_empty():
		# Once the window has drawn its foot. What was there the last time may be gone, so nothing of it is chosen.
		_hub.window.focus_main.call_deferred()


func _focus_list() -> void:
	if _lines.has(_chosen):
		_lines[_chosen].grab_focus()
	elif not _shown.is_empty():
		_lines[_shown[0].id].grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if not _open or _pick.is_open or not is_visible_in_tree() or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F5:
			_look_now()
		KEY_F when event.is_command_or_control_pressed():
			_field.grab_focus()
			_field.select_all()
		_:
			# Whoever just types means the search, also when a lobby has the focus.
			if event.unicode <= 32 or event.is_command_or_control_pressed() or event.alt_pressed:
				return
			_field.edit()
			_field.caret_column = _field.text.length()
			_field.insert_text_at_caret(char(event.unicode))
			_on_typed(_field.text)
	get_viewport().set_input_as_handled()
