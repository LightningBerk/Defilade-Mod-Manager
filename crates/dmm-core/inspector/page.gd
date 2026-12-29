extends VBoxContainer
# One mod: whether it runs, what we see it change, clashes, the check of its files, and its settings.
# Beside a running battle it is a narrow sheet with the same in one column.

const UPDATES := {
	"none": ["good", "No newer version", "Nexus Mods, asked %s"],
	"newer": ["newer", "Version %s is out", "Get it in the mod manager"],
	"held": ["", "Not sure", "A newer file is out, but you may have it. See the mod manager"],
	"no_page": ["", "Unknown", "Its page on Nexus Mods isn't known"],
	"not_asked": ["", "Unknown", "The mod manager hasn't asked Nexus Mods"],
	"unknown": ["", "Unknown", "Nexus Mods doesn't know this file"],
	"staff": ["warn", "Taken down", "Nexus Mods staff removed its page"],
	"review": ["warn", "Under review", "Nexus Mods staff are looking at its page"],
	"quarantined": ["warn", "Flagged", "The virus scan of Nexus Mods flagged this file. That can be a mistake"],
	"gone": ["", "Page is gone", "Its author removed or hid the page"],
}
const FAR := 28.0

var _hub
var _look
var _m: Dictionary
var _wide: bool

func setup(hub, m: Dictionary, wide: bool) -> void:
	_hub = hub
	_look = hub.look
	_m = m
	_wide = wide
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pane: PanelContainer = _look.pane(_look.GLASS if wide else Color(_look.GLASS, 0.98))
	pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(pane)
	var all: VBoxContainer = _look.column()
	if wide:
		pane.add_child(all)
	else:
		var sheet: VBoxContainer = _look.column()
		pane.add_child(sheet)
		sheet.add_child(_look.margin(hub.small_head(m), 20, 14))
		sheet.add_child(_look.rule())
		sheet.add_child(_look.scroll(all))
	all.add_child(_title())
	all.add_child(_look.rule())
	for band in [_question(), _failed(), _unreadable()]:
		if band != null:
			all.add_child(band)
			all.add_child(_look.rule())
	all.add_child(_facts())
	all.add_child(_look.rule())
	var left := [_changes()]
	var middle := [_clashes(), _check(), _online()]
	var right := [_settings()]
	if not wide:
		for part in middle + left + right:
			all.add_child(_look.margin(part, 20, 16, 20, 4))
		all.add_child(_look.gap(0, 16))
		return
	var columns: HBoxContainer = _look.row()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	all.add_child(columns)
	for parts in [left, middle, right]:
		if parts != left:
			columns.add_child(_look.rule(true))
		var one: VBoxContainer = _look.column(24)
		for part in parts:
			one.add_child(part)
		var scroll: ScrollContainer = _look.scroll(_look.margin(one, FAR, 22))
		scroll.custom_minimum_size.x = _look.px(200)
		columns.add_child(scroll)

func _side() -> float:
	return FAR if _wide else 20.0

func _box(part: Control, top := 20.0) -> Control:
	return _look.margin(part, _side(), top)

func _title() -> Control:
	var names: VBoxContainer = _look.column(6)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_child(_look.paragraph(_m.name, 28 if _wide else 22, _look.INK, 2, 650))
	names.add_child(_look.paragraph(_hub.by_line(_m), 15, _look.SOFT, 2))
	if _m.description != "":
		names.add_child(_look.paragraph(_m.description, 15, _look.SOFT, 3 if _wide else 5))
	var tags: HFlowContainer = _look.flow()
	for tag in _hub.mods.list_of(_m.facts, "tags"):
		if tag is Dictionary:
			tags.add_child(_look.tag(str(tag.get("about")), str(tag.get("label", "")).left(60), tag.get("sure") == true))
	if tags.get_child_count() > 0:
		names.add_child(tags)
	var state: VBoxContainer = _look.column(6)
	var top: HBoxContainer = _look.row(12)
	state.add_child(top)
	top.add_child(_look.line({"running": "On and running", "failed": "On, but not running"}.get(_m.state, "Off"), 16, _look.INK, 600))
	var switch: Button = _look.switch(_m.on, "Turn it %s" % ("off" if _m.on else "on"))
	var no: String = _hub.mods.why_not(_m)
	switch.disabled = no != "" or _hub.is_busy()
	switch.pressed.connect(func() -> void: _hub.turn(_m.id, not _m.on))
	top.add_child(switch)
	var how := no
	if _hub.mods.in_battle():
		how = "A battle is running, so mods stay as they are until it ends."
	elif _hub.is_busy():
		how = "One moment…"
	elif no == "":
		how = "You can turn it %s right now, because no battle is running." % ("off" if _m.on else "on")
		if _m.warning.begins_with("Part of it"):
			how = "It replaces files that the game had loaded already. Restart Defilade for that part."
	state.add_child(_look.paragraph(how, 14, _look.SOFT, 4))
	if _hub.said_of == _m.id and _hub.said != "":
		state.add_child(_look.paragraph(_hub.said, 14, _look.WARN, 5))
	if not _wide:
		names.add_child(_look.gap(0, 2))
		names.add_child(state)
		return _box(names, 16)
	state.custom_minimum_size.x = _look.px(340)
	var both: HBoxContainer = _look.row(40)
	both.add_child(names)
	both.add_child(state)
	return _box(both)

# A line across the page for something the player should know first.
func _band(title: String, text: String, buttons: Array) -> Control:
	var back := PanelContainer.new()
	back.add_theme_stylebox_override("panel", _look.box(Color(_look.WARN, 0.12), _side(), 16))
	var words: VBoxContainer = _look.column(4)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(_look.paragraph(title, 17 if _wide else 15, _look.INK, 3, 600))
	words.add_child(_look.paragraph(text, 15 if _wide else 14, _look.SOFT, 8))
	var pressable: HFlowContainer = _look.flow(12)
	for b in buttons:
		pressable.add_child(b)
	var row: HBoxContainer = _look.row(18)
	row.add_child(_look.mark("warn", _look.WARN, 22))
	row.add_child(words)
	if _wide:
		pressable.custom_minimum_size.x = _look.px(320) if buttons.size() > 1 else 0
		for b in buttons:
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pressable.alignment = FlowContainer.ALIGNMENT_END
		pressable.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if not buttons.is_empty():
			row.add_child(pressable)
	elif not buttons.is_empty():
		words.add_child(pressable)
	back.add_child(row)
	return back

# Before a mod is turned on whose warnings nobody has accepted. It advises, and the player decides.
func _question() -> Control:
	if _hub.asked_about != _m.id:
		return null
	var found: Array = _hub.mods.not_accepted(_m)
	var yes: Button = _look.button("Turn it on anyway")
	yes.pressed.connect(func() -> void: _hub.turn(_m.id, true, true))
	var no: Button = _look.button("Leave it as it is" if _m.on else "Leave it off", true)
	no.pressed.connect(func() -> void: _hub.leave_it())
	return _band("The check of its files found something you haven't accepted yet",
			"\n".join(found.slice(0, 6).map(func(f) -> String: return "%s." % str(f.get("text", "")).trim_suffix("."))), [yes, no])

func _failed() -> Control:
	if _m.state != "failed" or _hub.asked_about == _m.id:
		return null
	var buttons := []
	if _m.has("needs"):
		var copy: Button = _look.button("Copy the name")
		copy.pressed.connect(func() -> void: _hub.copy(str(_m.needs), copy))
		buttons.append(copy)
	if _hub.mods.why_not(_m) == "" and not _hub.is_busy():
		var again: Button = _look.button("Try again", true)
		again.pressed.connect(func() -> void: _hub.turn(_m.id, true))
		buttons.append(again)
	return _band(_m.long, _m.help, buttons)

func _unreadable() -> Control:
	var problem = _m.facts.get("problem")
	if not problem is String or problem == "":
		return null
	return _band("The mod manager can't read this mod", problem, [])

func _facts() -> Control:
	var update: Dictionary = _hub.mods.part_of(_m.facts, "update")
	var about: Array = UPDATES.get(update.get("state"), ["", "Unknown", _not_told()])
	var newer: String = about[1] % str(update.get("version", "")).left(40) if "%s" in about[1] else about[1]
	var asked: String = about[2] % _hub.moment(update.get("at")) if "%s" in about[2] else about[2]
	var facts := [["Update", about[0], newer, asked]]
	match _m.state:
		"running":
			facts.append(["Place in the order", "", "%s of %d that are on" % [_nth(_m.place), _m.places], "Where two mods set the same, the later one often counts"])
			facts.append(["Started", "good", "Yes", "Defilade doesn't log mistakes that a mod makes later"])
		"failed":
			facts.append(["Place in the order", "", "%s of %d that are on" % [_nth(_m.place), _m.places], ""])
			facts.append(["Started", "warn", "No", "The reason is above"])
		_:
			facts.append(["Place in the order", "", "None while it's off", ""])
			facts.append(["Started", "", "No, it's off", ""])
	var made: Container = _look.row() if _wide else _look.column()
	for fact in facts:
		if fact != facts[0] and _wide:
			made.add_child(_look.rule(true))
		var value: HBoxContainer = _look.row(8)
		if fact[1] != "":
			value.add_child(_look.mark(fact[1], {"good": _look.GOOD, "warn": _look.WARN}.get(fact[1], _look.ACCENT)))
		value.add_child(_look.line(fact[2], 15, _look.INK, 550))
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _wide:
			var one: VBoxContainer = _look.column(4)
			one.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			one.add_child(_look.label(fact[0], 13, _look.FAINT))
			one.add_child(value)
			one.add_child(_look.paragraph(fact[3], 13, _look.SOFT, 2))
			var cell: MarginContainer = _look.margin(one, FAR, 14)
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			made.add_child(cell)
			continue
		var called: Label = _look.label(fact[0], 14, _look.SOFT)
		called.custom_minimum_size.x = _look.px(140)
		var line: HBoxContainer = _look.row(8)
		line.add_child(called)
		line.add_child(value)
		made.add_child(_look.margin(line, 20, 10))
	return made

func _nth(place: int) -> String:
	var last := place % 10 if not place % 100 in [11, 12, 13] else 0
	return "%d%s" % [place, {1: "st", 2: "nd", 3: "rd"}.get(last, "th")]

func _not_told() -> String:
	return "The mod manager hasn't told us about this mod yet"

func _part(title: String, more: Control = null) -> VBoxContainer:
	var made: VBoxContainer = _look.column(10)
	var head: HBoxContainer = _look.row(10)
	head.add_child(_look.line(title, 15, _look.SOFT, 650))
	if more != null:
		head.add_child(more)
	made.add_child(head)
	return made

# With a sign in front, and more about it below.
func _point(kind: String, colour: Color, title: String, text: String, under: Control = null) -> Control:
	var row: HBoxContainer = _look.row(10)
	var mark: Control = _look.mark(kind, colour)
	mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_look.margin(mark, 0, 2))
	var words: VBoxContainer = _look.column(3)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(_look.paragraph(title, 15, _look.INK, 4))
	if text != "":
		words.add_child(_look.paragraph(text, 14, _look.SOFT, 8))
	if under != null:
		words.add_child(under)
	row.add_child(words)
	return row

func _changes() -> Control:
	var names: Dictionary = _hub.mods.part_of(_m.facts, "names")
	var some: Array = _hub.mods.list_of(names, "some")
	var show: Button = null
	if not some.is_empty():
		show = _look.link("In plain words" if _hub.with_names else "Show the names")
		show.pressed.connect(func() -> void: _hub.show_names(not _hub.with_names))
	var made := _part("What we see it change", show)
	if _m.facts.is_empty():
		made.add_child(_look.paragraph("Unknown. %s." % _not_told(), 15, _look.INK))
		return made
	if _hub.with_names and show != null:
		var more := int(names.get("more", 0))
		made.add_child(_look.paragraph("\n".join(some.map(func(n) -> String: return str(n))) + ("\nand %d more" % more if more > 0 else ""), 14, _look.INK, 100))
	for change in [] if _hub.with_names and show != null else _hub.mods.list_of(_m.facts, "changes"):
		if not change is Dictionary:
			continue
		var row: HBoxContainer = _look.row(12)
		var part: Label = _look.paragraph(str(change.get("part", "")), 15, _look.SOFT, 2)
		part.size_flags_stretch_ratio = 0.55
		row.add_child(part)
		row.add_child(_look.paragraph(_hub.what_changes(change), 15, _look.INK, 8))
		made.add_child(row)
		made.add_child(_look.rule())
	if _m.facts.get("packed") == true:
		made.add_child(_look.paragraph("It also brings packed files. We can't look inside those.", 14, _look.INK))
	elif some.is_empty():
		made.add_child(_look.paragraph("Nothing that we can read in its files.", 15, _look.INK))
	made.add_child(_look.paragraph("Read from its files. It can change more than we see.", 13, _look.FAINT))
	return made

func _clashes() -> Control:
	var made := _part("Clashes")
	if _m.facts.is_empty():
		made.add_child(_look.paragraph("Unknown. %s." % _not_told(), 15, _look.INK))
		return made
	var some := false
	for clash in _hub.mods.list_of(_m.facts, "clashes"):
		if not clash is Dictionary or not _hub.is_on(str(clash.get("with"))):
			continue
		some = true
		var loud: bool = clash.get("loud") == true
		var other: Button = _look.link("Open %s" % clash.get("name", ""))
		other.pressed.connect(func() -> void: _hub.open_mod(str(clash.get("with"))))
		made.add_child(_point("warn" if loud else "info", _look.WARN if loud else _look.SOFT,
				"%s, with %s" % [clash.get("what", ""), clash.get("name", "")], str(clash.get("text", "")), other))
	if not some:
		made.add_child(_look.paragraph("None found with the mods that are on. We see only part of what mods change." if _m.on else "We only compare mods that are on.", 15, _look.INK))
	return made

func _check() -> Control:
	var made := _part("Safety check")
	var check: Dictionary = _hub.mods.part_of(_m.facts, "check")
	if check.is_empty():
		made.add_child(_look.paragraph("Unknown. %s." % _not_told(), 15, _look.INK))
		return made
	var found: Array = _hub.mods.list_of(check, "found").filter(func(f) -> bool: return f is Dictionary)
	var accepted: bool = check.get("accepted") == true
	for f in found:
		var asks: bool = f.get("asks") == true
		var details := ", ".join(_hub.mods.list_of(f, "details").slice(0, 5).map(func(d) -> String: return str(d).left(80)))
		var text := details
		if asks:
			text += ("\n" if text != "" else "") + ("You accepted this in the mod manager." if accepted else "You haven't accepted this yet.")
		made.add_child(_point("warn" if asks and not accepted else "info", _look.WARN if asks and not accepted else _look.SOFT, str(f.get("text", "")), text))
	if found.is_empty():
		made.add_child(_look.paragraph("Nothing found that reaches beyond the game.", 15, _look.INK))
	made.add_child(_look.paragraph("The check reads its files. It can miss things.", 13, _look.FAINT))
	return made

func _online() -> Control:
	var made := _part("Online and solo battles")
	var some := false
	for tag in _hub.mods.list_of(_m.facts, "tags"):
		if tag is Dictionary:
			some = true
			var battle: bool = tag.get("about") == "battle"
			made.add_child(_point("battle" if battle else "online", _look.VIOLET if battle else _look.ACCENT, str(tag.get("label", "")), str(tag.get("text", ""))))
	if not some:
		made.add_child(_look.paragraph("Unknown. %s." % _not_told(), 15, _look.INK))
	return made

# --- Settings ---

func _settings() -> Control:
	var specs: Array = _hub.mods.settings(_m.id) if _m.state == "running" else []
	var usual: Button = null
	if specs.any(_is_changed):
		usual = _look.link("All to usual")
		usual.pressed.connect(func() -> void:
			for spec in specs.filter(_is_changed):
				_hub.mods.put(_m.id, spec.key, spec.default)
			_hub.draw_again())
	var made := _part("Settings", usual)
	for spec in specs.slice(0, 200):
		made.add_child(_setting(spec))
		made.add_child(_look.rule())
	if not specs.is_empty():
		made.add_child(_look.paragraph("Many settings count at once. Some mods read them only at the start of the next battle.", 13, _look.FAINT))
		return made
	var saved: Array = _hub.mods.list_of(_m.facts, "settings") if _m.state != "running" else []
	for one in saved:
		if not one is Dictionary:
			continue
		var row: HBoxContainer = _look.row(12)
		row.add_child(_look.paragraph(str(one.get("label", "")), 15, _look.FAINT, 3))
		var value: Label = _look.line("" if one.get("value") == null else _shown(one.value), 15, _look.FAINT)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.size_flags_stretch_ratio = 0.6
		row.add_child(value)
		made.add_child(row)
		made.add_child(_look.rule())
	made.add_child(_look.paragraph("It has none." if saved.is_empty() and _m.state == "running" else
			"These are the values saved last. You can change them once the mod runs." if not saved.is_empty() else "None that we know of while it isn't running.", 14, _look.SOFT))
	return made

func _is_changed(spec: Dictionary) -> bool:
	return spec.get("type") != "action" and spec.has("default") and not _same(_hub.mods.value_of(_m.id, spec), spec.default)

# A saved number comes back with a decimal point.
static func _same(a, b) -> bool:
	if (a is int or a is float) and (b is int or b is float):
		return is_equal_approx(a, b)
	return typeof(a) == typeof(b) and a == b or str(a) == str(b)

static func _shown(value) -> String:
	if value is bool:
		return "On" if value else "Off"
	if value is float:
		return str(int(value)) if value == floorf(value) and absf(value) < 1e15 else str(snappedf(value, 0.001))
	return str(value).left(80)

func _setting(spec: Dictionary) -> Control:
	var kind := str(spec.get("type", "bool"))
	var value = _hub.mods.value_of(_m.id, spec)
	var words: VBoxContainer = _look.column(2)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_child(_look.paragraph(str(spec.get("label", spec.key)), 15, _look.INK, 3))
	var about := str(spec.get("description", ""))
	if about != "":
		words.add_child(_look.paragraph(about, 13, _look.FAINT, 4))
	if _hub.asks_password(_m, spec.key):
		words.add_child(_look.paragraph("This field is from the mod. Neither Defilade nor the mod manager ever needs the password of an account, so don't type one here.", 13, _look.WARN, 5))
	if _is_changed(spec):
		var back: HFlowContainer = _look.flow(10)
		back.add_child(_look.label("Usual: %s" % _shown(spec.default), 13, _look.FAINT))
		var put: Button = _look.link("Put back")
		put.pressed.connect(func() -> void: _put(spec, spec.default))
		back.add_child(put)
		words.add_child(back)
	var row: HBoxContainer = _look.row(14)
	row.add_child(words)
	var control := _control(spec, kind, value)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	return row

func _control(spec: Dictionary, kind: String, value) -> Control:
	match kind:
		"bool":
			var switch: Button = _look.switch(bool(value) if value is bool or value is float or value is int else false, str(spec.get("label", "")))
			switch.pressed.connect(func() -> void: _put(spec, not switch.on))
			return switch
		"int", "float":
			var field: LineEdit = _look.field(_shown(float(value)) if value is int or value is float else "", "", 20)
			field.custom_minimum_size.x = _look.px(90)
			var least = spec.get("min")
			var most = spec.get("max")
			if (least is int or least is float) and (most is int or most is float):
				field.tooltip_text = "From %s to %s" % [_shown(float(least)), _shown(float(most))]
			_on_done(field, func(text: String) -> void:
				var number := text.replace(",", ".").trim_suffix("%").strip_edges()
				if not number.is_valid_float():
					field.text = _shown(float(value)) if value is int or value is float else ""
					return
				var next := number.to_float()
				if least is int or least is float:
					next = maxf(next, least)
				if most is int or most is float:
					next = minf(next, most)
				_put(spec, roundi(next) if kind == "int" else next))
			return field
		"choice":
			var options: Array = _hub.mods.list_of(spec, "options")
			var chosen := options.map(func(o) -> String: return str(o)).find(str(value))
			var choice: OptionButton = _look.choice(options, chosen)
			var words: float = _look.font().get_string_size(_shown(value), HORIZONTAL_ALIGNMENT_LEFT, -1, _look.px(15)).x
			choice.custom_minimum_size.x = clampf(words + _look.px(50), _look.px(150), _look.px(210))
			choice.tooltip_text = _look.plain(_shown(value))
			choice.item_selected.connect(func(i: int) -> void: _put(spec, str(options[i])))
			return choice
		"action":
			var button: Button = _look.button("Press")
			button.pressed.connect(func() -> void:
				var done = spec.get("callback")
				if done is Callable and done.is_valid():
					done.call(true)
				_hub.draw_again())
			return button
		"string":
			var field: LineEdit = _look.field(str(value))
			field.custom_minimum_size.x = _look.px(170)
			_on_done(field, func(text: String) -> void: _put(spec, text))
			return field
	return _look.label(_shown(value), 15, _look.SOFT)

# With Enter, or when the player goes on to something else.
func _on_done(field: LineEdit, then: Callable) -> void:
	var last := [field.text]        # a list, because a function in place gets a copy of anything else
	var done := func() -> void:
		if field.text != last[0] and not field.is_queued_for_deletion():
			last[0] = field.text
			then.call(field.text)
	field.text_submitted.connect(func(_text: String) -> void: done.call())
	field.focus_exited.connect(func() -> void: done.call())

func _put(spec: Dictionary, value) -> void:
	_hub.mods.put(_m.id, spec.key, value)
	_hub.draw_again()
