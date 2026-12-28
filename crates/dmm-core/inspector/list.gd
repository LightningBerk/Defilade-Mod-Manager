extends VBoxContainer
# All mods, one row each. A row leads to the mod's page.

const TABS := {"all": "All", "on": "On", "off": "Off", "look": "Needs a look"}
const COLUMNS := {"on": 72.0, "place": 56.0, "online": 196.0, "state": 330.0, "next": 24.0}

var _hub
var _look
var _tabs := {}
var _find: LineEdit
var _rows: VBoxContainer
var _nothing: Label
var _of := {}                        # the row of each mod, by id

func setup(hub) -> void:
	_hub = hub
	_look = hub.look
	add_theme_constant_override("separation", _look.px(16))
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var top: HBoxContainer = _look.row(10)
	add_child(top)
	for tab in TABS:
		_tabs[tab] = _look.gap()
		top.add_child(_tabs[tab])
	top.add_child(_look.push())
	var called: Label = _look.label("Find", 15, _look.SOFT)
	called.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(called)
	_find = _look.field(hub.searched, "Mod, author or what it changes", 100)
	_find.custom_minimum_size.x = _look.px(300)
	_find.text_changed.connect(func(text: String) -> void:
		_hub.searched = text
		_filter())
	top.add_child(_find)
	var pane: PanelContainer = _look.pane()
	add_child(pane)
	pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var inside: VBoxContainer = _look.column()
	pane.add_child(inside)
	inside.add_child(_head())
	inside.add_child(_look.rule())
	_rows = _look.column()
	inside.add_child(_look.scroll(_rows))
	_nothing = _look.label("", 15, _look.SOFT)
	inside.add_child(_look.margin(_nothing, 20, 20))
	var foot: HBoxContainer = _look.row(30)
	add_child(foot)
	var how := "Turning a mod on or off here counts right away where it can. Otherwise its row says that it waits for the next start."
	if hub.mods.in_battle():
		how = "Mods can be turned on or off at the main menu and in a lobby. During a battle everyone's mods stay as they are."
	foot.add_child(_look.paragraph(how, 14, _look.SOFT, 2))
	var read: Label = _look.paragraph("What a mod changes is read from its files. It can change more than we see.", 14, _look.SOFT, 2)
	read.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	foot.add_child(read)
	fill()

func _head() -> Control:
	var row: HBoxContainer = _look.row(18)
	for name_of in ["on", "place", "mod", "changes", "online", "state", "next"]:
		var text: String = {"on": "On", "place": "Order", "mod": "Mod", "changes": "What we see it change", "online": "Online", "state": "State"}.get(name_of, "")
		row.add_child(_cell(_look.line(text, 13, _look.FAINT), name_of))
	return _look.margin(row, 20, 12)

# In its column, which is as wide in every row.
func _cell(what: Control, name_of: String) -> Control:
	var made := MarginContainer.new()
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.clip_contents = name_of != "on"
	if COLUMNS.has(name_of):
		made.custom_minimum_size.x = _look.px(COLUMNS[name_of] if name_of != "state" or _hub.is_roomy() else 210.0)
	else:
		made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		made.custom_minimum_size.x = _look.px(120)
	made.add_child(what)
	return made

# Anew, but where the player was. After a mod was turned on or off, or the manager wrote something new.
func fill() -> void:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var was := ""
	for id in _of:
		if focus != null and _of[id].is_ancestor_of(focus) or focus == _of[id]:
			was = id
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_of = {}
	for m in _hub.all:
		var row := _row(m)
		_of[m.id] = row
		_rows.add_child(row)
	_filter()
	if _of.has(was):
		_of[was].grab_focus()

func _row(m: Dictionary) -> Control:
	var made := Button.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.custom_minimum_size.y = _look.px(66)
	for state in ["normal", "disabled"]:
		made.add_theme_stylebox_override(state, _look.box(Color.TRANSPARENT, 0, 0))
	for state in ["hover", "pressed"]:
		made.add_theme_stylebox_override(state, _look.box(Color(1, 1, 1, 0.06), 0, 0))
	var ring: StyleBoxFlat = _look.ring()
	ring.set_expand_margin_all(-2)
	made.add_theme_stylebox_override("focus", ring)
	made.pressed.connect(_hub.open_mod.bind(m.id))
	var row: HBoxContainer = _look.row(18)
	var inside: MarginContainer = _look.margin(row, 20, 0)
	inside.set_anchors_preset(Control.PRESET_FULL_RECT)
	made.add_child(inside)
	var ink: Color = _look.INK if m.on else _look.SOFT
	var switch: Control
	if _hub.mods.in_battle():
		switch = _look.label("On" if m.on else "Off", 15, _look.INK if m.on else _look.FAINT)
	else:
		switch = _look.switch(m.on, "Turn %s %s" % [m.name, "off" if m.on else "on"])
		switch.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		# Those that can't be turned on from here lead to their page, which says why.
		switch.pressed.connect(func() -> void: _hub.turn(m.id, not m.on))
	row.add_child(_cell(switch, "on"))
	row.add_child(_cell(_look.label(str(m.place) if m.place > 0 else "", 15, ink), "place"))
	var both: VBoxContainer = _look.column(1)
	both.add_child(_look.line(m.name, 16, ink, 600))
	both.add_child(_look.line(_hub.by_line(m), 13, _look.FAINT))
	row.add_child(_cell(both, "mod"))
	row.add_child(_cell(_look.line(_hub.changes_in_short(m), 15, _look.SOFT), "changes"))
	var online: Control = _look.gap()
	for tag in _hub.mods.list_of(m.facts, "tags"):
		if tag is Dictionary and tag.get("about") == "online":
			online = _look.tag("online", _hub.tag_text(tag), tag.get("sure") == true)
	row.add_child(_cell(online, "online"))
	var state: HBoxContainer = _look.row(8)
	if m.warning != "":
		state.add_child(_look.mark("warn", _look.WARN))
		state.add_child(_look.line(m.warning, 15, _look.WARN))
	else:
		state.add_child(_look.line("Running" if m.state == "running" else "Off", 15, _look.INK if m.on else _look.FAINT))
	row.add_child(_cell(state, "state"))
	row.add_child(_cell(_look.mark("next", _look.SOFT, 14), "next"))
	var under: ColorRect = _look.rule()
	under.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	under.offset_top = -1
	made.add_child(under)
	return made

func _is_in(tab: String, m: Dictionary) -> bool:
	match tab:
		"on":
			return m.on
		"off":
			return not m.on
		"look":
			return m.warning != ""
	return true

func _filter() -> void:
	var words: PackedStringArray = _hub.searched.to_lower().split(" ", false)
	var shown := 0
	var found := {}
	for m in _hub.all:
		var text: String = " ".join([m.name, m.author, m.id, _hub.changes_in_short(m)]).to_lower()
		var fits := Array(words).all(func(word: String) -> bool: return word in text)
		for tab in TABS:
			found[tab] = found.get(tab, 0) + int(fits and _is_in(tab, m))
		_of[m.id].visible = fits and _is_in(_hub.tab, m)
		shown += int(_of[m.id].visible)
	_draw_tabs(found)
	_nothing.get_parent().visible = shown == 0
	_nothing.text = "No mod fits what you typed." if not words.is_empty() else \
			{"look": "Nothing here needs a look, as far as we can see.", "on": "No mod is on.", "off": "No mod is off."}.get(_hub.tab, "You have no mods yet. Add some in the mod manager.")

func _draw_tabs(found: Dictionary) -> void:
	for tab in TABS:
		var old: Control = _tabs[tab]
		var made: Button = _look.button("%s  %d" % [TABS[tab], found.get(tab, 0)], false, tab == _hub.tab)
		made.pressed.connect(func() -> void:
			_hub.tab = tab
			_filter()
			_tabs[tab].grab_focus())
		var row := old.get_parent()
		row.add_child(made)
		row.move_child(made, old.get_index())
		row.remove_child(old)
		old.queue_free()
		_tabs[tab] = made

func give_focus(id: String) -> void:
	if _of.has(id) and _of[id].visible:
		_of[id].grab_focus()
