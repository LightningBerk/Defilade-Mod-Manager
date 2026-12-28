extends VBoxContainer
# The page `room`: who is in our lobby and where they sit, chat, Ready and Start, and beside them the
# panels for match, map and mods. It decides nothing about a match. Everything goes through line.gd,
# seats.gd and settings.gd, and what others wrote goes into plain labels, cut.

const EDGE := 2
const PASSWORD_MOST := 24
const MARK_LATE := 6.0               # seconds
const SILENT_LATE := 20.0            # the same for what their manager says, which it has to look up first
const WITHOUT := "They see Defilade's own lobby page and can play along. Mods that everybody needs stay off while they are here."
const MANAGERS := {"old": "Manager outdated", "older": "Manager outdated", "newer": "Newer manager than yours", "unsure": "Manager not checked", "changed": "Manager changed", "other": "Not the same manager", "silent": "Manager says no version"}
const TABS := [["settings", "Match"], ["maps", "Map"], ["mods_view", "Mods"]]
const NAME_MOST := 28
const TITLE_MOST := 40
const SAY_MOST := 120                # the game cuts there
const KEPT := 100                    # lines in the chat box
const CHAT_LINES := 90.0             # high at least, and what it can go down to
const CHAT_LEAST := 40.0
const SURE := 3.0                    # seconds in which the second press on Remove counts
const SETTLE := 1.2                  # changes of the host are told together once they pause for so long
const LONGEST := 5.0                 # and at the latest after this
const NO_NAME := "a player"          # what the game says while it doesn't know one
const NAME_LATE := 5000
const SEAT_LATE := 3000
const COMPANION := "[Mods] "         # what our companion writes for people without the manager
const TONES := {"text": "INK", "soft": "SOFT", "faint": "FAINT", "good": "GOOD", "warn": "WARN"}
const WORDS := {"game": "Game", "mode": "Mode", "rules": "Rules"}

var _hub
var _line
var _look
var _seats
var _panels := {}                    # name -> Control
var _frames := {}                    # name -> what it scrolls in
var _tab := "settings"

var _door: Control
var _door_edit: LineEdit
var _door_text: Label
var _inside: Control
var _typing: HBoxContainer           # stands in place of the tools while a host types
var _name_edit: LineEdit
var _typing_for := ""                # what is typed in there: "name" or "password"
var _about: Label
var _banner: Control
var _banner_text: Label
var _people: ScrollContainer
var _list: VBoxContainer
var _sides: GridContainer
var _loose: VBoxContainer
var _left: Control
var _chat_card: Control
var _tools: HFlowContainer
var _tabs: HBoxContainer
var _beside: Control
var _chat: VBoxContainer
var _chat_scroll: ScrollContainer
var _chat_edit: LineEdit
var _status: Label

var _rows := {}                      # seat -> its parts
var _cards := []                     # of the sides, in their order
var _shape := ""                     # which sides and seats are built
var _strip := {}                     # what is open below a row: {"key", "what", "id", "seat"}
var _moving := 0                     # the player who is being put on another seat
var _sure := 0                       # the player whom a second press removes
var _sure_for := 0.0
var _muted := {}
var _lobby := 0
var _begun := 0                      # when this lobby was seen first
var _seen := {}                      # id -> name, who was here at the last look
var _coming := {}                    # id -> when they came, until their name is there
var _where := {}                     # id -> seat
var _was_owner := 0
var _asked_for := ""                 # the seat this player chose by themselves last
var _last_line := 0
var _at_end := true
var _words := {}                     # what is set, at the last look
var _told := {}                      # what the chat box has told of
var _changed_for := -1.0             # since the first and the last change that isn't told yet
var _quiet_for := 0.0
var _ready_words := {}               # what was set when this player pressed Ready
var _loose_shown := ""
var _tools_shown := ""
var _mods_shown := ""
var _mods_known := {}                # the last list of mods that could be read: raw, by, mods (id -> name and version), more
var _was_ready := false
var _phase := ""
var _silent := {}                    # person -> since when their manager says nothing about itself
var _unmarked := {}                  # person -> since when they are here without a mark of the manager
var _look_again := 0.0
var _ready_left := ""                # who was ready when the last match ended, until that changes
var _mods_note: Label                # when the list may be old


func setup(hub) -> void:
	_hub = hub
	_line = hub.line
	_look = hub.look
	_seats = hub.part("seats").new()
	_seats.setup(hub)
	_build()


func title() -> String:
	if _line.number() == 0:
		return "Lobby"
	var said: String = _look.plain(_line.title(), TITLE_MOST)
	return said if said != "" else "%s's lobby" % _look.plain(_name_of(_line.owner_number()), NAME_MOST)


func opened(_arg = null) -> void:
	for name in ["settings", "maps"]:
		_panels[name].opened(null)
	_seats.watch(self)
	refresh()
	_scroll_down.call_deferred()


func closed() -> void:
	_seats.unwatch()
	_let_go_of_all()
	for name in ["settings", "maps"]:
		_panels[name].closed()


## Escape closes what is open here first. Leaving the lobby has a button of its own.
func back() -> bool:
	if _typing.visible:
		_stop_typing()
		return true
	if _moving != 0 or not _strip.is_empty():
		_let_go_of_all()
		refresh()
		return true
	return _panels.settings.fold_up()


## One begins on what comes next, not on the first seat. At the door that is the password.
func wants_foot() -> bool:
	return _line.at_door() == ""


func foot() -> Array:
	if _line.number() == 0:
		return []
	# The way on stands at the right end, as on every page. Leaving stands far from it.
	var leave := {"text": "Leave", "press": _leave, "main": false, "off": ""}
	if _line.at_door() != "":
		return [leave, {"text": "Join", "press": _knock, "main": true, "off": ""}]
	var invite := {"text": "Invite friends", "press": _line.invite, "main": false, "off": ""}
	if _line.joinable():
		return [leave, invite, {"text": "Join the match", "press": _hub.matches.go_in, "main": true, "off": "", "careful": true}]
	if _line.phase() != "open":
		return [leave, invite, {"text": "Join the match", "press": func(): pass, "main": true, "off": _match_words()}]
	if _line.i_am_owner():
		var alone := _has_nobody()
		invite.main = alone      # a match against nobody can be started, but isn't what somebody new is here for
		var start := {"text": "Start", "press": _start, "main": not alone, "off": _why_not_start(), "careful": true}
		return [leave, start, invite] if alone else [leave, invite, start]
	var ready := _am_ready()
	return [leave, invite, {"text": "Cancel ready" if ready else "Ready", "press": _set_ready.bind(not ready), "main": not ready, "off": ""}]


## Going to the menu doesn't leave the lobby, so the button says where it leads.
func back_words() -> String:
	return "Main menu"


func _has_nobody() -> bool:
	return _people_here().size() == 1 and not _seats.sides().any(func(side): return side.seats.any(func(s): return s.id == 0 and _ai_at(s.seat) != ""))


# --- Building ------------------------------------------------------------------------------------

func _build() -> void:
	var door := _card("Password")
	_door = door.pane
	_door.custom_minimum_size.x = 480
	_door.size_flags_horizontal = SIZE_SHRINK_CENTER
	add_child(_door)
	_door_text = _look.paragraph("", 3, 15, _look.SOFT)
	door.body.add_child(_door_text)
	_door_edit = _look.field("Password", PASSWORD_MOST)
	_door_edit.secret = true
	_door_edit.text_submitted.connect(func(_t): _knock())
	_door_edit.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_door_edit.accept_event()
			_hub.window.back())
	door.body.add_child(_door_edit)

	_inside = _look.column(12)
	_inside.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(_inside)
	_build_head()
	_banner = _look.told(_look.WARN)
	var row: HBoxContainer = _look.row(12)
	_banner.add_child(row)
	_banner_text = _look.paragraph("", 3, 14)
	_banner_text.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(_banner_text)
	row.add_child(_small("All right", _seen_changes))
	_inside.add_child(_banner)

	var halves: HBoxContainer = _look.row(20)
	halves.size_flags_vertical = SIZE_EXPAND_FILL
	_inside.add_child(halves)
	var left: VBoxContainer = _look.column(10)
	# What is in here may never make the page higher than the window, so its size doesn't count.
	_left = Control.new()
	_left.mouse_filter = MOUSE_FILTER_IGNORE
	_left.size_flags_horizontal = SIZE_EXPAND_FILL
	_left.size_flags_stretch_ratio = 1.2
	halves.add_child(_left)
	left.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_left.add_child(left)
	_people = _look.scroll()
	_people.size_flags_vertical = SIZE_FILL
	left.add_child(_people)
	_list = _look.column(10)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.minimum_size_changed.connect(_fit)
	# What scrolls is cut off at its edge, which would take the outer lines of the frames along.
	var edge := MarginContainer.new()
	edge.size_flags_horizontal = SIZE_EXPAND_FILL
	edge.mouse_filter = MOUSE_FILTER_IGNORE
	for side in ["left", "top", "right", "bottom"]:
		edge.add_theme_constant_override("margin_" + side, EDGE)
	edge.add_child(_list)
	_people.add_child(edge)
	_sides = GridContainer.new()
	_sides.add_theme_constant_override("h_separation", 12)
	_sides.add_theme_constant_override("v_separation", 10)
	_list.add_child(_sides)
	_loose = _look.column(4)
	_list.add_child(_loose)
	# Outside of what scrolls, so that many seats never hide them.
	_tools = _look.flow()
	left.add_child(_tools)
	_build_typing(left)
	_build_chat(left)
	_left.resized.connect(_fit)

	_beside = _look.column(10)
	_beside.size_flags_horizontal = SIZE_EXPAND_FILL
	halves.add_child(_beside)
	_tabs = _look.row(6)
	_beside.add_child(_tabs)
	for entry in TABS:
		var panel: Control = _hub.panel(entry[0]) if entry[0] != "mods_view" else _hub.part(entry[0]).new()
		if entry[0] == "mods_view" and panel.has_method("setup"):
			panel.setup(_hub)
		var frame: ScrollContainer = _look.scroll()
		frame.size_flags_horizontal = SIZE_EXPAND_FILL
		panel.size_flags_horizontal = SIZE_EXPAND_FILL
		if entry[0] == "mods_view":
			var both: VBoxContainer = _look.column(8)
			both.size_flags_horizontal = SIZE_EXPAND_FILL
			_mods_note = _look.paragraph("", 3, 14, _look.WARN)
			_mods_note.hide()
			both.add_child(_mods_note)
			both.add_child(panel)
			frame.add_child(both)
		else:
			frame.add_child(panel)
		if entry[0] == "settings":
			panel.wants_map.connect(_show_tab.bind("maps"))
		_panels[entry[0]] = panel
		_frames[entry[0]] = frame
		var tab: Button = _look.chip(entry[1])
		tab.pressed.connect(_show_tab.bind(entry[0]))
		tab.set_meta("tab", entry[0])
		_tabs.add_child(tab)
		_beside.add_child(frame)
	_show_tab(_tab)


func _build_head() -> void:
	var head: HBoxContainer = _look.row(10)
	_inside.add_child(head)
	_about = _look.label("", 15, _look.SOFT)
	_about.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_about.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(_about)
	_status = _look.paragraph("", 3, 15, _look.SOFT, 560)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(_status)


# One field for the few things a host types, right where the button for it was.
func _build_typing(into: Control) -> void:
	_typing = _look.row(6)
	_typing.hide()
	into.add_child(_typing)
	_name_edit = _look.field("Name of the lobby", TITLE_MOST)
	_name_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	_name_edit.text_submitted.connect(_named)
	# A field keeps the first Esc to itself
	_name_edit.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_name_edit.accept_event()
			_stop_typing())
	_typing.add_child(_name_edit)
	for one in [["Save", func(): _named(_name_edit.text)], ["Cancel", _stop_typing]]:
		var made := _small(one[0], one[1])
		made.size_flags_vertical = SIZE_SHRINK_CENTER
		_typing.add_child(made)


func _build_chat(into: Control) -> void:
	var card := _card("Chat")
	card.pane.size_flags_vertical = SIZE_EXPAND_FILL
	_chat_card = card.pane
	into.add_child(card.pane)
	_chat_scroll = _look.scroll()
	_chat_scroll.custom_minimum_size.y = CHAT_LINES
	card.body.add_child(_chat_scroll)
	_chat = _look.column(3)
	_chat.size_flags_horizontal = SIZE_EXPAND_FILL
	_chat_scroll.add_child(_chat)
	var bar := _chat_scroll.get_v_scroll_bar()
	bar.value_changed.connect(func(v): _at_end = v + bar.page >= bar.max_value - 24.0)
	bar.changed.connect(func(): if _at_end: _chat_scroll.scroll_vertical = int(bar.max_value))
	_chat_edit = _look.field("Say something to everybody here", SAY_MOST)
	_chat_edit.text_submitted.connect(_say)
	card.body.add_child(_chat_edit)


## The seats take the room they need, but never so much that the chat has none.
func _fit() -> void:
	var rest := _chat_card.get_combined_minimum_size().y - _chat_scroll.custom_minimum_size.y + 10.0 \
		+ (_tools.get_combined_minimum_size().y + 10.0 if _tools.visible else 0.0) \
		+ (_typing.get_combined_minimum_size().y + 10.0 if _typing.visible else 0.0)
	var wanted := _list.get_combined_minimum_size().y + 2 * EDGE
	# Many seats in a small window: the chat gives up lines before a seat has to be scrolled to
	_chat_scroll.custom_minimum_size.y = clampf(_left.size.y - rest - wanted, CHAT_LEAST, CHAT_LINES)
	_people.custom_minimum_size.y = minf(wanted, maxf(_left.size.y - rest - _chat_scroll.custom_minimum_size.y, 100.0))


func _show_tab(name: String) -> void:
	_tab = name
	for key in _frames:
		_frames[key].visible = key == name
	for tab in _tabs.get_children():
		_look.light_chip(tab, tab.get_meta("tab") == name)


# --- Every change --------------------------------------------------------------------------------

func refresh() -> void:
	if _line.number() == 0:
		_lobby = 0
		return
	if _lobby != _line.number():
		_begin()
	var at_door: bool = _line.at_door() != ""
	var moved := _door.visible != at_door
	_door.visible = at_door
	_inside.visible = not at_door
	# Only the lobby's owner says whether there is a door, so it can come after the page
	if moved and is_visible_in_tree():
		if at_door:
			_door_edit.grab_focus()
		else:
			_hub.window.focus_main.call_deferred()
	if at_door:
		_draw_door()
		return
	var people := _people_here()
	_tell_people(people)
	_draw_head()
	_draw_sides(people)
	_draw_loose(people)
	_draw_tools()
	_draw_lines(people)
	_look_at_words()
	_draw_status(people)
	for name in ["settings", "maps"]:
		_panels[name].refresh()
	_draw_mods()


## Another lobby. Nothing of the last one may stay on the screen.
func _begin() -> void:
	_lobby = _line.number()
	_begun = Time.get_ticks_msec()
	_mods_shown = ""
	_phase = _line.phase()
	_ready_left = ""
	_unmarked = {}
	_silent = {}
	_let_go_of_all()
	_muted = {}
	_seen = {}
	_where = {}
	_coming = {}
	_was_owner = _line.owner_number()
	_asked_for = ""
	_last_line = 0
	_at_end = true
	_mods_known = {"raw": "", "by": 0, "mods": {}, "more": 0}
	_words = _words_now()
	_told = _words
	_changed_for = -1.0
	_ready_words = {}
	_was_ready = false
	for line in _chat.get_children():
		_chat.remove_child(line)
		line.queue_free()
	_chat_edit.text = ""
	_door_edit.text = ""
	if _seats.problem != "":
		_note("This version of Defilade changed its seats. Everything works but armies, colours and moving people.")


func _process(delta: float) -> void:
	if not is_visible_in_tree() or _line.number() == 0:
		return
	_seats.tick(delta)
	if _look_again > 0.0:
		_look_again -= delta
		if _look_again <= 0.0:
			refresh()
	if _sure != 0:
		_sure_for -= delta
		if _sure_for <= 0.0:
			_sure = 0
			_draw_strip()
	if _changed_for >= 0.0:
		_changed_for += delta
		_quiet_for += delta
		if _quiet_for >= SETTLE or _changed_for >= LONGEST:
			_tell_changes()


func _let_go_of_all() -> void:
	_strip = {}
	_moving = 0
	_sure = 0
	_typing.hide()
	_tools.visible = _tools.get_child_count() > 0


## Whoever was removed can stay in Steam's lobby until their game has heard of it.
func _people_here() -> Array:
	return _line.people().filter(func(p): return not p.removed)


# --- The door ------------------------------------------------------------------------------------

func _draw_door() -> void:
	var host: String = _look.plain(_name_of(_line.owner_number()), NAME_MOST)
	match _line.at_door():
		"wrong": _set_text(_door_text, "That password is wrong. Try again, or ask %s." % host, "warn")
		"asks": _set_text(_door_text, "Checking the password …", "soft")
		_: _set_text(_door_text, "%s has set a password for this lobby." % host, "soft")
	_hub.window.redraw_foot()


func _knock() -> void:
	var typed := _door_edit.text.strip_edges()
	if typed != "":
		_line.knock(typed)
		_door_edit.text = ""
	_door_edit.grab_focus()


# --- The head ------------------------------------------------------------------------------------

func _draw_head() -> void:
	var about := PackedStringArray()
	if _panels.settings.has_method("summary"):
		about.append(_look.plain(_panels.settings.summary(), 160))
	# Before the map: the end of a long line is cut off
	if _line.locked():
		about.append("with a password")
	var words := _words_now()
	var map := str(words.get("map", ""))
	if map != "":
		# Season and size: what people want to know of a map before they look at it.
		var detail := Array(str(words.get("detail", "")).split(", ", false)).slice(0, 2)
		about.append(", ".join(PackedStringArray([map] + detail.map(func(part): return part.left(1).to_lower() + part.substr(1)))))
	_set_text(_about, "  ·  ".join(about))


func _start_naming() -> void:
	_type_for("name", "Name of the lobby", _look.plain(_line.title(), TITLE_MOST), TITLE_MOST)


func _start_password() -> void:
	_type_for("password", "New password", "", PASSWORD_MOST)


func _type_for(what: String, hint: String, text: String, most: int) -> void:
	_typing_for = what
	_name_edit.placeholder_text = hint
	_name_edit.max_length = most
	_name_edit.text = text
	_typing.show()
	_tools.hide()
	_fit()
	_name_edit.grab_focus()
	_name_edit.select_all()


# Back to the button that it began with.
func _stop_typing() -> void:
	_name_edit.text = ""
	_typing.hide()
	_tools.visible = _tools.get_child_count() > 0
	_fit()
	if _tools.visible:
		_tools.get_child(1 if _typing_for == "password" and _tools.get_child_count() > 1 else 0).grab_focus()


func _named(text: String) -> void:
	if _line.i_am_owner() and _typing_for == "name":
		_line.set_title(_look.plain(text, TITLE_MOST))
	elif _line.i_am_owner() and text.strip_edges() != "":
		_line.set_password(text.strip_edges())
		_tell_password("The lobby has a new password now. Whoever is here stays.")
	_hub.window.refresh()
	_draw_head()
	_stop_typing()


func _open_to_all() -> void:
	_line.set_password("")
	_tell_password("The lobby has no password any more.")


func _tell_password(words: String) -> void:
	_note(words)
	refresh()


# --- Sides and seats -----------------------------------------------------------------------------

func _draw_sides(people: Array) -> void:
	var sides: Array = _seats.sides()
	var shape := str(sides.map(func(s): return [s.side, s.seats.map(func(one): return one.seat), s.note]))
	if shape != _shape:
		_shape = shape
		_build_sides(sides)
	var by_id := {}
	for one in people:
		by_id[one.id] = one
	for i in sides.size():
		var side: Dictionary = sides[i]
		_set_text(_cards[i].title, side.name)
		_set_text(_cards[i].aside, side.army if side.army.to_lower() != side.name.to_lower() else "")
		for seat in side.seats:
			_draw_seat(seat, by_id.get(seat.id))
	_draw_strip()


func _build_sides(sides: Array) -> void:
	var had := _focused_seat()
	for card in _sides.get_children():
		_sides.remove_child(card)
		card.queue_free()
	_rows = {}
	_cards = []
	_sides.columns = 3 if sides.size() == 3 or sides.size() > 4 else 2
	for side in sides:
		var card := _card(side.name)
		card.pane.size_flags_horizontal = SIZE_EXPAND_FILL
		_cards.append(card)
		_sides.add_child(card.pane)
		var box: Control = card.body
		if side.note != "":
			box.add_child(_look.paragraph(side.note, 3, 14, _look.FAINT))
		for seat in side.seats:
			box.add_child(_build_seat(seat.seat))
	if _rows.has(had):
		_rows[had].main.grab_focus()


func _build_seat(seat: String) -> Control:
	var all: VBoxContainer = _look.column(4)
	var line: HBoxContainer = _look.row(6)
	all.add_child(line)
	var without: Label = _look.label("Without the manager", 12, _look.FAINT)
	without.tooltip_text = WITHOUT
	var edge := StyleBoxEmpty.new()
	edge.content_margin_left = 23            # below the name
	without.add_theme_stylebox_override("normal", edge)
	without.mouse_filter = MOUSE_FILTER_PASS
	without.hide()
	all.add_child(without)
	var stripe := ColorRect.new()
	stripe.custom_minimum_size = Vector2(5, 0)
	stripe.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_child(stripe)
	var main: Button = _look.list_row(38)
	main.pressed.connect(_press_seat.bind(seat))
	line.add_child(main)
	var inside: HBoxContainer = _look.row(8)
	inside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inside.offset_left = 12
	inside.offset_right = -10
	main.add_child(inside)
	var words: Label = _look.label("", 16, _look.INK, 520)
	words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	inside.add_child(words)
	var tag: Label = _look.label("", 13, _look.SOFT, 560)
	inside.add_child(tag)
	var ai := _small("+ Bot", _open_ai.bind(seat))
	line.add_child(ai)
	var strip: HFlowContainer = _look.flow()
	strip.hide()
	all.add_child(strip)
	_rows[seat] = {"main": main, "words": words, "tag": tag, "ai": ai, "strip": strip, "without": without, "stripe": stripe, "mine": false, "strip_drawn": ""}
	return all


# The mark of somebody who has just come in needs a moment to arrive.
func _is_without(id: int) -> bool:
	if id == _line.me() or not _seats.is_without_manager(id):
		_unmarked.erase(id)
		return false
	if not _unmarked.has(id):
		_unmarked[id] = Time.get_ticks_msec()
		_look_again = MARK_LATE + 0.2
	return Time.get_ticks_msec() - _unmarked[id] > MARK_LATE * 1000


# Under each name: whether their manager is as new as ours and the same. Only that decides whether anybody can agree to mods.
func _draw_manager(at: Label, person) -> void:
	var words := ""
	var kind := "faint"
	var tip := WITHOUT
	if person != null and _is_without(person.id):
		words = "Without the manager"
	elif person != null:
		var wrong = _seats.manager_problem(person.id)
		if wrong == "":
			words = "Manager checked"
			tip = "Their mod manager says that it's the newest version, and it's the same as yours."
			if person.id == _line.me():
				tip = "Your mod manager is the newest version."
		elif wrong != null and (wrong != "silent" or Time.get_ticks_msec() - _since(person.id) > SILENT_LATE * 1000):
			words = MANAGERS.get(wrong, MANAGERS.silent)
			kind = "warn"
			tip = "Mods that need everybody's yes stay off as long as somebody's mod manager isn't the newest one, or not the same as the others'. You can play without them."
	_set_text(at, words, kind)
	at.tooltip_text = tip
	at.visible = words != ""


# When their manager was first seen to say nothing. What it says can come a moment after its mark.
func _since(id: int) -> int:
	if not _silent.has(id):
		_silent[id] = Time.get_ticks_msec()
		_look_again = SILENT_LATE + 0.2
	return _silent[id]


func _draw_seat(seat: Dictionary, person) -> void:
	var row: Dictionary = _rows[seat.seat]
	var open: bool = _line.phase() == "open"
	var owner: bool = _line.i_am_owner()
	var ai := _ai_at(seat.seat) if person == null else ""
	var main: Button = row.main
	var words := ""
	var tag := ""
	var kind := "soft"
	var off := false
	if person != null:
		words = _look.plain(person.name, NAME_MOST)
		tag = "Host" if person.owner else ("Ready" if person.ready else "Not ready")
		kind = "good" if person.ready or person.owner else "faint"
		if person.id in _not_back():
			tag = "At the end screen"
			kind = "faint"
		if person.id == _line.me():
			words += "  (you)"
	elif seat.id != 0:
		words = "Coming in …"
		off = true
	elif ai != "":
		words = ai
		tag = "Bot"
		off = not owner or not open
	else:
		words = "Free seat"
		off = not open
		tag = "Sit here" if open and _moving == 0 else ""
		kind = "faint"
	if _moving != 0:
		var here: bool = seat.id == _moving
		off = here or (seat.id != 0 and person == null)
		tag = "" if here else ("Swap" if person != null else "Put here")
	_set_text(row.words, words, "faint" if person == null and ai == "" else "text")
	_set_text(row.tag, tag, kind)
	_draw_manager(row.without, person)
	main.tooltip_text = words if person != null and words.length() > 10 else ""      # it may be cut off
	main.disabled = off
	main.focus_mode = FOCUS_NONE if off else FOCUS_ALL
	var mine: bool = person != null and person.id == _line.me()
	if mine != row.mine:
		row.mine = mine
		_look.choose_row(main, mine)
	row.stripe.color = seat.colour if person != null or ai != "" else Color(seat.colour, seat.colour.a * 0.3)
	row.ai.visible = owner and open and person == null and seat.id == 0 and ai == "" and _moving == 0 and _can_ai()


func _press_seat(seat: String) -> void:
	var id := 0
	for side in _seats.sides():
		for one in side.seats:
			if one.seat == seat:
				id = one.id
	if _moving != 0:
		var who := _moving
		_moving = 0
		_tell(_seats.move(who, seat))
	elif id != 0:
		_toggle({"key": seat, "what": "person", "id": id, "seat": seat})
	elif _ai_at(seat) != "":
		_open_ai(seat)
		return
	else:
		_asked_for = seat
		_seats.take(seat)
	refresh()


func _toggle(strip: Dictionary) -> void:
	_show_strip.call_deferred()
	_sure = 0
	_strip = {} if _strip.get("key") == strip.key and _strip.get("what") == strip.what and _strip.get("id") == strip.id else strip
	_draw_strip()


func _show_strip() -> void:
	await get_tree().process_frame
	if _rows.has(_strip.get("key")) and is_visible_in_tree():
		_people.ensure_control_visible(_rows[_strip.key].strip)


## What can be done with whoever is on a row, right below it.
func _draw_strip() -> void:
	if not _strip.is_empty() and _strip.what == "person" and not _seen.has(_strip.id):
		_strip = {}
	for seat in _rows:
		var row: Dictionary = _rows[seat]
		var mine: bool = _strip.get("key", "") == seat
		if mine and (_strip.what == "person") != (_seats.seat_of(_strip.id) == seat):
			_strip = {}
			mine = false
		var buttons: Array = _strip_buttons() if mine else []
		# With whom they are for: two people can change places in the moment of the press, and the words stay the same.
		var drawn := str([_strip.get("id", 0) if mine else 0, buttons.map(func(b): return [b[0], b.size() > 2])])
		row.strip.visible = not buttons.is_empty()
		if drawn == row.strip_drawn:
			continue
		var had := -1
		for i in row.strip.get_child_count():
			if row.strip.get_child(i).has_focus():
				had = i
		row.strip_drawn = drawn
		for old in row.strip.get_children():
			row.strip.remove_child(old)
			old.queue_free()
		for b in buttons:
			var made := _small(b[0], b[1])
			if b.size() > 2:
				made.add_theme_color_override("font_color", _look.WARN)
			row.strip.add_child(made)
		if had >= 0:
			if had < row.strip.get_child_count():
				row.strip.get_child(had).grab_focus()
			else:
				row.main.grab_focus()


func _strip_buttons() -> Array:
	if _strip.what == "ai":
		return _ai_buttons(_strip.seat)
	return _person_buttons(_strip.id)


func _person_buttons(id: int) -> Array:
	var out := []
	if id == _line.me():
		for colour in _seats.colours():
			if colour.free or colour.mine:
				out.append([colour.name + ("  ✓" if colour.mine else ""), func(): _seats.set_colour(colour.n)])
	if _line.i_am_owner() and _seats.why_no_move() == "" and _seats.seat_of(id) != "":
		out.append(["Move", _start_moving.bind(id)])
	if id != _line.me():
		out.append(["Show their chat" if _muted.has(id) else "Hide their chat", _mute.bind(id)])
		if _line.i_am_owner():
			var sure := _sure == id
			out.append(["Really remove?" if sure else "Remove", _remove.bind(id)] + (["danger"] if sure else []))
	return out


func _start_moving(id: int) -> void:
	_strip = {}
	_moving = id
	refresh()
	for seat in _rows:
		if not _rows[seat].main.disabled:
			_rows[seat].main.grab_focus()
			break


func _mute(id: int) -> void:
	if _muted.has(id):
		_muted.erase(id)
	else:
		_muted[id] = true
	for line in _chat.get_children():
		if line.get_meta("from", 0) == id:
			line.visible = not _muted.has(id)
	_draw_strip()


## The first press only asks. Whoever is removed can't come back to this lobby.
func _remove(id: int) -> void:
	if _sure == id:
		_sure = 0
		_strip = {}
		_tell(_line.remove(id))
		refresh()
		return
	_sure = id
	_sure_for = SURE
	_draw_strip()


# --- AI players ----------------------------------------------------------------------------------

func _ai_kinds() -> Array:
	var settings = _panels.get("settings")
	return settings.bot_kinds() if settings != null and settings.has_method("bot_kinds") else []


func _can_ai() -> bool:
	return not _ai_kinds().is_empty()


## What the AI on a seat is called, or "" without one.
func _ai_at(seat: String) -> String:
	var settings = _panels.get("settings")
	var id := str(settings.bot_at(seat)) if settings != null and settings.has_method("bot_at") else ""
	if id == "":
		return ""
	for kind in _ai_kinds():
		if kind.id == id:
			return kind.name
	return "Bot"


func _open_ai(seat: String) -> void:
	if _ai_at(seat) == "" and _ai_kinds().size() == 1:
		_set_ai(seat, _ai_kinds()[0].id)
		return
	_toggle({"key": seat, "what": "ai", "id": 0, "seat": seat})


func _ai_buttons(seat: String) -> Array:
	if not _line.i_am_owner() or _line.phase() != "open":
		return []
	var now := str(_panels.settings.bot_at(seat))
	var out := []
	for kind in _ai_kinds():
		out.append([kind.name + ("  ✓" if kind.id == now else ""), _set_ai.bind(seat, kind.id)])
	if now != "":
		out.append(["Take it out", _set_ai.bind(seat, "")])
	return out


func _set_ai(seat: String, id: String) -> void:
	_strip = {}
	_tell(_panels.settings.set_bot(seat, id))
	refresh()
	if _rows.has(seat) and not _rows[seat].main.disabled:
		_rows[seat].main.grab_focus()


# --- People without a seat, and what the host can do with all ------------------------------------

func _draw_loose(people: Array) -> void:
	var entries := []
	for one in people:
		if one.waits_at_door or one.seat == "":
			entries.append([one.id, _look.plain(one.name, NAME_MOST), one.waits_at_door, _sure == one.id, one.id == _line.me()])
	var shown := str([entries, _line.i_am_owner()])
	if shown == _loose_shown:
		return
	_loose_shown = shown
	for old in _loose.get_children():
		_loose.remove_child(old)
		old.queue_free()
	for entry in entries:
		var row := HBoxContainer.new()
		var words := "%s hasn't given the password yet" if entry[2] else "%s has no seat"
		var label: Label = _text(words % entry[1] if not entry[4] else "You have no seat yet", "faint" if not entry[4] else "text")
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(label)
		if _line.i_am_owner() and entry[0] != _line.me():
			row.add_child(_small("Really remove?" if entry[3] else "Remove", _remove_loose.bind(entry[0])))
		_loose.add_child(row)


func _remove_loose(id: int) -> void:
	_remove(id)
	refresh()


func _draw_tools() -> void:
	var tools := []
	if _moving != 0:
		tools.append(["Leave %s where they are" % _look.plain(_name_of(_moving), NAME_MOST), _stop_moving])
	elif _line.i_am_owner() and _line.phase() == "open":
		tools.append(["Rename lobby", _start_naming])
		tools.append(["Change password" if _line.locked() else "Set a password", _start_password])
		if _line.locked():
			tools.append(["Remove password", _open_to_all])
		if _seats.why_no_move() == "" and _people_here().filter(func(p): return p.seat != "").size() > 1:
			tools.append(["Shuffle", func(): _tell(_seats.shuffle())])
			if not _seats.opposite().is_empty():
				tools.append(["Swap sides", func(): _tell(_seats.swap_sides(_panels.settings.rules.move_bots))])
	# The match has started, or the lobby is somebody else's now
	if _typing.visible and not (_line.i_am_owner() and _line.phase() == "open"):
		_stop_typing()
	var shown := str(tools.map(func(t): return t[0]))
	if shown == _tools_shown:
		return
	_tools_shown = shown
	for old in _tools.get_children():
		_tools.remove_child(old)
		old.queue_free()
	for tool in tools:
		_tools.add_child(_small(tool[0], tool[1]))
	_tools.visible = not tools.is_empty() and not _typing.visible
	_fit()


func _stop_moving() -> void:
	_moving = 0
	refresh()


# --- What happens in the lobby, told in the chat box of this player only -------------------------

func _tell_people(people: Array) -> void:
	var now := {}
	var where := {}
	for one in people:
		if not one.waits_at_door:
			now[one.id] = one.name
			where[one.id] = one.seat
	if not _seen.is_empty():
		for id in now:
			if not _seen.has(id):
				_coming[id] = Time.get_ticks_msec()
		for id in _seen:
			if not now.has(id):
				# Who came and went before their name was known isn't worth a line.
				if not _coming.erase(id):
					_note("%s left." % _look.plain(_seen[id], NAME_MOST))
		var owner: int = _line.owner_number()
		if owner != _was_owner and owner != 0:
			_note("You are the host now." if owner == _line.me() else "%s is the host now." % _look.plain(_name_of(owner), NAME_MOST))
	_was_owner = _line.owner_number()
	# Steam gives the name of somebody new a moment later. Until then the game says "a player".
	for id in _coming.keys():
		if str(now[id]) != NO_NAME or Time.get_ticks_msec() - _coming[id] > NAME_LATE:
			_note("%s came in." % _look.plain(now[id], NAME_MOST))
			_coming.erase(id)
	# Somebody else can put this player on another seat: the host, or a layout that lost theirs.
	var me: int = _line.me()
	var seat := str(where.get(me, ""))
	if _where.get(me, "") != "" and seat != _where[me] and seat != _asked_for:
		# Whoever was ready was ready for the side they sat on.
		var was := _side_of(_where[me])
		if _am_ready() and not _line.i_am_owner() and _line.phase() == "open" and seat != "" and was >= 0 and was != _side_of(seat):
			_line.set_ready(false)
			_note("You are on the other side now, so you aren't ready any more.")
		_note("You sit at %s now." % _seats.words_for(seat) if seat != "" else "You have no seat any more.")
	if seat != "" and seat == _asked_for:
		_asked_for = ""
	_seen = now
	_where = where
	if _moving != 0 and not now.has(_moving):
		_moving = 0
	if not now.has(_sure) and not people.any(func(p): return p.id == _sure):
		_sure = 0


func _side_of(seat: String) -> int:
	for side in _seats.sides():
		if side.seats.any(func(one): return one.seat == seat):
			return side.side
	return -1


func _words_now() -> Dictionary:
	var out := {}
	for name in ["settings", "maps"]:
		var panel = _panels.get(name)
		if panel != null and panel.has_method("words_of"):
			var words = panel.words_of(_line.data)
			if words is Dictionary:
				for key in words:
					out[key] = _look.plain(str(words[key]), 80)
	out["mods"] = _mods_now()
	return out


# Mods for the lines about changes. A list that can't be read, or that a host has left behind, says nothing new.
func _mods_now() -> Dictionary:
	var raw := str(["mm", "mm_mods", "mm_n", "mm_by"].map(_line.data)) + str(_line.owner_number())
	if raw != _mods_known.raw and _hub.told.has_method("read"):
		var found: Dictionary = _hub.told.read(_line.data)
		if found.ok and (found.by == 0 or found.by == _line.owner_number()):
			var mods := {}
			for m in found.mods:
				mods[m.id] = [_look.plain(m.name, NAME_MOST), m.version, m.print]
			_mods_known = {"raw": raw, "by": _line.owner_number(), "mods": mods, "more": found.more}
		else:
			_mods_known = _mods_known.merged({"raw": raw}, true)
	return {"by": _mods_known.by, "mods": _mods_known.mods, "more": _mods_known.more}


func _look_at_words() -> void:
	var now := _words_now()
	var ready := _am_ready()
	if ready != _was_ready:
		_was_ready = ready
		_ready_words = now if ready else {}
	if now != _words:
		_words = now
		_quiet_for = 0.0
		if _changed_for < 0.0:
			_changed_for = 0.0


func _tell_changes() -> void:
	_changed_for = -1.0
	if not _line.i_am_owner():
		# While the host tries things out, one line follows along instead of one for each step.
		var last: Control = _chat.get_child(-1) if _chat.get_child_count() > 0 else null
		if last != null and last.has_meta("before"):
			_told = last.get_meta("before")
			_chat.remove_child(last)
			last.queue_free()
		var changes := _differences(_told, _words)
		if not changes.is_empty():
			_note("  ·  ".join(changes))
			_chat.get_child(-1).set_meta("before", _told)
	_told = _words
	_draw_banner()


func _differences(before: Dictionary, now: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var is_other := func(key: String) -> bool: return str(now.get(key, "")) != str(before.get(key, ""))
	for key in ["game", "mode", "rules"]:
		if is_other.call(key) and str(now.get(key, "")) != "":
			out.append("%s: %s" % [WORDS[key], now[key]])
	if is_other.call("map") or is_other.call("detail"):
		var map := PackedStringArray([str(now.get("map", "")), str(now.get("detail", ""))])
		var said := ", ".join(Array(map).filter(func(part): return part != ""))
		if said != "":
			out.append("Map: " + said)
	elif is_other.call("code") and str(now.get("code", "")) != "":
		out.append("Map: another one of the same kind")
	out.append_array(_mod_differences(before.get("mods", {}), now.get("mods", {})))
	return out


# A new host brings their own list. That isn't a change that somebody made.
func _mod_differences(before: Dictionary, now: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	if before.is_empty() or now.is_empty() or before.by == 0 or before.by != now.by:
		return out
	var on: Array = now.mods.keys().filter(func(id): return not before.mods.has(id))
	var off: Array = before.mods.keys().filter(func(id): return not now.mods.has(id))
	var other: Array = now.mods.keys().filter(func(id): return before.mods.has(id) and before.mods[id] != now.mods[id])
	if before.more > 0 or now.more > 0:
		# Not all of them are named, so nobody can tell what went and what only had no room.
		return PackedStringArray(["The host's mods changed"]) if on.size() + off.size() + other.size() > 0 or before.more != now.more else out
	for group in [["Mods turned on", on, now], ["Mods turned off", off, before], ["In another version", other, now]]:
		if not group[1].is_empty():
			out.append("%s: %s" % [group[0], _names(group[1].map(func(id): return {"name": group[2].mods[id][0]}))])
	return out


## Whoever was ready reads what is different from what they agreed to play. They stay ready.
func _draw_banner() -> void:
	var changes := PackedStringArray()
	if not _line.i_am_owner() and _am_ready() and not _ready_words.is_empty() and _line.phase() == "open":
		changes = _differences(_ready_words, _words)
	_banner.visible = not changes.is_empty()
	if not changes.is_empty():
		_set_text(_banner_text, "Changed since you were ready.  " + "  ·  ".join(changes))


func _seen_changes() -> void:
	_ready_words = _words
	_draw_banner()
	_chat_edit.grab_focus()


# --- Chat ----------------------------------------------------------------------------------------

func _draw_lines(people: Array) -> void:
	for line in _line.lines():
		if line.n <= _last_line:
			continue
		_last_line = line.n
		# Those are for people without the manager. The pop-up shows the same here.
		if line.text.begins_with(COMPANION) and line.id == _line.owner_number() and line.id != _line.me():
			continue
		_add_line(line.id, _look.plain(line.name, NAME_MOST), _look.plain(line.text, SAY_MOST), _colour_of(line.id, people))


func _note(text: String) -> void:
	_add_line(0, "", text, Color.TRANSPARENT)


func _add_line(from: int, name: String, text: String, colour: Color) -> void:
	var row := HBoxContainer.new()
	row.set_meta("from", from)
	row.add_theme_constant_override("separation", 8)
	if name != "":
		var who: Label = _text(name, "text")
		who.size_flags_vertical = SIZE_SHRINK_BEGIN
		if colour.a > 0.0:
			who.add_theme_color_override("font_color", colour.lightened(0.35))
		row.add_child(who)
	var said: Label = _text(text, "soft" if name != "" else "faint")
	said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	said.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(said)
	row.visible = not _muted.has(from)
	_chat.add_child(row)
	while _chat.get_child_count() > KEPT:
		var old := _chat.get_child(0)
		_chat.remove_child(old)
		old.queue_free()


func _say(text: String) -> void:
	text = text.strip_edges()
	if text != "":
		_line.say(text)
	_chat_edit.text = ""
	_at_end = true
	_chat_edit.grab_focus()
	_chat_edit.edit()


func _scroll_down() -> void:
	_at_end = true
	_chat_scroll.scroll_vertical = int(_chat_scroll.get_v_scroll_bar().max_value)


func _colour_of(id: int, _people: Array) -> Color:
	for side in _seats.sides():
		for seat in side.seats:
			if seat.id == id:
				return seat.colour
	return Color.TRANSPARENT


# --- Mods ----------------------------------------------------------------------------------------

## What the lobby says about its mods against what runs here. Only read again when either says something else.
func _draw_mods() -> void:
	var view: Control = _panels.mods_view
	if not view.has_method("show_mods") or not _hub.told.has_method("read"):
		return
	var mine: Dictionary = _hub.mine()
	var now := str(["mm", "mm_mods", "mm_n", "mm_se", "mm_by"].map(_line.data)) + str(mine.hash()) + str(_line.owner_number())
	if now == _mods_shown:
		return
	_mods_shown = now
	var found: Dictionary = _hub.told.read(_line.data)
	var compared := {"own": true} if _line.i_am_owner() else {}
	var judge: Script = _hub.part("compare")
	if not _line.i_am_owner() and judge.get_script_method_list().any(func(m): return m.name == "compare"):
		compared = judge.compare(found.mods if found.ok else null, mine, found.more)
	view.show_mods(found, compared)
	_mods_note.text = _hub.told.stale(found, _line.owner_number()) if _hub.told.has_method("stale") else ""
	_mods_note.visible = _mods_note.text != ""
	# In the same words as in the list of lobbies.
	var left: bool = compared.get("state", "") in ["get", "load"]
	for tab in _tabs.get_children():
		if tab.get_meta("tab") == "mods_view":
			tab.text = ("Mods: %s" % compared.word if left else "Mods").to_upper()


# --- Ready, start, leave -------------------------------------------------------------------------

func _am_ready() -> bool:
	return _people_here().any(func(p): return p.id == _line.me() and p.ready)


func _set_ready(on: bool) -> void:
	_was_ready = on
	_ready_words = _words_now() if on else {}
	_line.set_ready(on)
	_draw_banner()
	_hub.window.redraw_foot()


func _start() -> void:
	_tell(_line.start())
	refresh()


## The game names one player who isn't ready. All of them is more use to a host.
func _why_not_start() -> String:
	var why: String = _line.can_start()
	var late := _not_ready(_people_here())
	if why != "" and not late.is_empty() and _seats.seat_of(_line.me()) != "":
		return "Waiting for %s." % _names(late)
	return why


func _not_ready(people: Array) -> Array:
	return people.filter(func(p): return p.seat != "" and not p.owner and not p.ready)


func _names(people: Array) -> String:
	var names := people.map(func(p): return _look.plain(p.name, NAME_MOST))
	if names.size() > 3:
		return "%s, %s and %d more" % [names[0], names[1], names.size() - 2]
	return names[0] if names.size() == 1 else "%s and %s" % [", ".join(PackedStringArray(names.slice(0, -1))), names[-1]]


func _draw_status(people: Array) -> void:
	_draw_banner()
	var text := ""
	var kind := "soft"
	var phase: String = _line.phase()
	var ready := str(people.map(func(p): return [p.id, p.ready]))
	if phase == "open" and _phase != "open" and _phase != "":
		_ready_left = ready
	elif phase != "open" or ready != _ready_left:
		_ready_left = ""
	_phase = phase
	if phase != "open":
		# Otherwise it stands beside the button that can't be pressed.
		if _line.joinable():
			text = _match_words()
			kind = "warn" if _hub.matches.state().get("warn", false) == true else "text"
	elif _moving != 0:
		text = "Choose a seat for %s. Whoever sits there gets theirs." % _look.plain(_name_of(_moving), NAME_MOST)
	elif _line.i_am_owner() and _line.locked() and not _line.knows_password():
		text = "The last host's password lets nobody new in. Change or remove it."
		kind = "warn"
	elif _line.i_am_owner():
		# What START waits for stands beside it.
		if _why_not_start() == "":
			text = ("Everybody is ready." if _ready_left == "" else "Everybody is still ready from the last match.") if people.size() > 1 else "Everybody is ready. The others are bots."
			kind = "good"
			var empty := _empty_side()
			if _has_nobody():
				text = _what_alone()
				kind = "text"
			elif empty != "":
				text = "Everybody is ready, but nobody is on the %s side." % empty
				kind = "text"
			# Only said, because the host may start all the same.
			var away := people.filter(func(p): return p.id in _not_back())
			if not away.is_empty():
				text = "%s %s still at the end of the last match." % [_names(away), "is" if away.size() == 1 else "are"]
				kind = "soft"
	elif not _am_ready():
		text = _without_seat() if _seats.seat_of(_line.me()) == "" else "Press Ready when you want to play."
	elif _not_ready(people).is_empty():
		var host: String = _look.plain(_name_of(_line.owner_number()), NAME_MOST)
		var empty := _empty_side()
		if empty != "":
			text = "Everybody is ready, but nobody is on the %s side. %s starts the match." % [empty, host]
			kind = "text"
		elif _ready_left != "":
			text = "You are still ready from the last match. %s starts the next one." % host
			kind = "text"
		else:
			text = "Everybody is ready. %s starts the match." % host
			kind = "good"
	else:
		text = "Waiting for %s." % _names(_not_ready(people))
	if text == "" and _line.status() != "":
		text = _look.plain(_line.status(), 160)
	_set_text(_status, text, kind)


## The name of the one side of two on which there is neither a player nor a bot, or "". Only said, never in the way.
func _empty_side() -> String:
	var sides: Array = _seats.sides()
	if sides.size() != 2:
		return ""
	for side in sides:
		if not side.seats.is_empty() and side.seats.all(func(s): return s.id == 0 and _ai_at(s.seat) == ""):
			return side.name
	return ""


## What somebody does who has just opened a lobby.
func _what_alone() -> String:
	var more := " or add bots" if _can_ai() else ""
	if _line.is_public() == null:
		return "Nobody else is here any more. Invite friends%s." % more
	if _line.is_public() == false:
		return "Nobody else is here yet. Only friends find this lobby. Invite them%s." % more
	return "Nobody else is here yet. Others find this lobby in the list%s. Invite friends%s." % [", but need its password" if _line.locked() else "", more]


# The game gives a seat to whoever comes in, a moment later.
func _without_seat() -> String:
	if Time.get_ticks_msec() - _begun < SEAT_LATE:
		_look_again = SEAT_LATE / 1000.0
		return ""
	var free: bool = _seats.sides().any(func(side): return side.seats.any(func(s): return s.id == 0 and _ai_at(s.seat) == ""))
	return "Choose a free seat, then press Ready." if free else "All seats are taken. Wait for one, or ask %s for more." % _look.plain(_name_of(_line.owner_number()), NAME_MOST)


## Who still has the last match on their screen. Only known of players with the manager.
func _not_back() -> Array:
	return _hub.matches.not_back() if _hub.matches.has_method("not_back") else []


## What a match that is starting or running waits for.
func _match_words() -> String:
	var said := str(_hub.matches.state().get("text", ""))
	if said != "":
		return _look.plain(said, 200)
	if _line.phase() == "starting":
		return "The map is being built." if _line.i_am_owner() else "The host is building the map."
	return "The match is running. You can join it." if _line.joinable() else "The match is running."


func _leave() -> void:
	_line.leave()


func _name_of(id: int) -> String:
	for one in _people_here():
		if one.id == id:
			return one.name
	return _seen.get(id, "a player")


# --- Small things --------------------------------------------------------------------------------

func _tell(why: String) -> void:
	if why != "":
		_hub.window.tell(why)


func _set_text(label: Label, text: String, kind := "") -> void:
	if label.text != text:
		label.text = text
	if kind != "" and label.get_meta("kind", "") != kind:
		label.set_meta("kind", kind)
		label.add_theme_color_override("font_color", _look.get(TONES[kind]))


func _text(words: String, kind: String) -> Label:
	var made: Label = _look.label(words, 14, _look.get(TONES[kind]))
	made.set_meta("kind", kind)
	return made


func _small(words: String, press: Callable) -> Button:
	var made: Button = _look.chip(words)
	made.pressed.connect(press)
	return made


## A sheet with a heading: {"pane", "title", "aside", "body"}.
func _card(words: String) -> Dictionary:
	var pane: PanelContainer = _look.pane(12)
	var body: VBoxContainer = _look.column(6)
	pane.add_child(body)
	var head: HBoxContainer = _look.row(8)
	body.add_child(head)
	var name: Label = _look.heading(words, _look.SOFT)
	name.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(name)
	var aside: Label = _look.heading("")
	head.add_child(aside)
	return {"pane": pane, "title": name, "aside": aside, "body": body}


func _focused_seat() -> String:
	for seat in _rows:
		if _rows[seat].main.has_focus():
			return seat
	return ""


func _exit_tree() -> void:
	if _seats != null:
		_seats.unwatch()
