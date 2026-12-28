extends VBoxContainer
# dmm-lobby-mods-not-for-release
#
# Panel in the room: game, mode and everything about the match but the map. rules.gd says what can be set, setups.gd keeps
# set-ups. There is one of these for the whole window, so list, room and the page that opens a lobby ask it, too:
# `words_of`, `summary`, the functions for bots, and `begin_with`.
#
# Everything is changed at once for everybody in the lobby, as on the game's own page. Whoever isn't the host only reads.

## What most hosts change stands open at the top, with the map. All else shows its value and opens with a press, below a
## heading that names it.
const PARTS := {"game": "", "rest": "more", "waves": "Waves", "more": "Rarely changed"}
const IN_REST := {"west": "Armies", "east": "Armies", "general": "AI general", "bots": "Bots", "supply": "Bots", "fog": "Fog", "cap": "Army cap"}

signal wants_map                     # to look at the map or choose one: the room has a tab for it

var rules
var setups
## A set-up for the lobby that is about to open, {} for the game's own beginning.
var begin_with := {}

var _hub
var _look
var _head: Label
var _groups := {}                    # part -> column
var _rest: Label                     # heading of what is folded
var _lines := {}                     # key -> what was built for this row
var _order := []
var _lost_note := ""                 # who has no seat, as it was told, until everybody sits
var _open := ""                      # the row that shows its choices, of those that hide them
var _saved: VBoxContainer
var _saved_was := []
var _before := {}                    # the match as it was before a set-up took its place, until something else is changed
var _name: LineEdit
var _save_button: Button
var _now := {}                       # the match as it was last seen in our own lobby
var _held := false                   # our own lobby, before the start


func setup(hub) -> void:
	_hub = hub
	_look = hub.look
	rules = hub.part("rules").new()
	rules.setup(hub)
	setups = hub.part("setups").new()
	setups.setup(rules)
	hub.line.entered.connect(_on_entered)
	hub.line.changed.connect(_remember)
	hub.line.left.connect(func(_why): _keep())
	add_theme_constant_override("separation", 14)
	_head = _look.paragraph("", 3, 14, _look.SOFT)
	add_child(_head)
	for part in PARTS:
		var made: VBoxContainer = _look.column(10)
		if PARTS[part] != "":           # their first row says it
			made.add_child(_look.group(PARTS[part]))
			if part == "rest":
				_rest = made.get_child(0)
		made.hide()
		add_child(made)
		_groups[part] = made
	_saved = _look.column(8)
	add_child(_saved)


func opened(_arg) -> void:
	refresh()


func closed() -> void:
	pass


# --- For the other parts -------------------------------------------------------------------------

## What a lobby's own texts say, also of one that is only listed. `get_text` takes a key.
## {"game", "mode", "rules"}, each one line.
func words_of(get_text: Callable) -> Dictionary:
	return rules.words_of(get_text)


func summary() -> String:
	return rules.summary()


func bot_kinds() -> Array:
	return rules.bot_kinds()


func bot_at(seat: String) -> String:
	return rules.bot_at(seat)


func set_bot(seat: String, id: String) -> String:
	return rules.set_bot(seat, id)


func fill_bots(id := "") -> String:
	return rules.fill_bots(id)


func clear_bots() -> String:
	return rules.clear_bots()


# --- The set-up of a new lobby, and of the last match --------------------------------------------

# In the same moment in which Steam opened it, so the list never shows anything else.
func _on_entered() -> void:
	var words := begin_with
	begin_with = {}
	_before = {}
	if not words.is_empty() and _hub.line.i_am_owner():
		var why: String = rules.put(words)
		if why != "":
			_hub.window.tell(why)


# "Last match" is what the host had set when it began, or when they left.
func _remember() -> void:
	if _hub.line.i_am_owner() and _hub.line.phase() == "open":
		_now = rules.take()
		_held = true
	else:
		_keep()


func _keep() -> void:
	if _held:
		_held = false
		setups.set_last(_now)


# --- Drawing -------------------------------------------------------------------------------------

## Closes the row whose choices are open. Whether there was one.
func fold_up() -> bool:
	if _open == "":
		return false
	var line: Dictionary = _lines.get(_open, {})
	_open = ""
	refresh()
	if line.has("fold") and is_instance_valid(line.fold) and line.fold.is_visible_in_tree():
		line.fold.grab_focus()
	return true


func refresh() -> void:
	if _lost_note != "" and _hub.line.people().all(func(p): return p.seat != ""):
		_hub.window.take_back(_lost_note)
		_lost_note = ""
	if not is_visible_in_tree():
		return
	var why: String = rules.why_not()
	var rows: Array = rules.rows()
	_add_map(rows)
	var host := ""
	for one in _hub.line.people():
		if one.owner:
			host = one.name
	_head.text = _look.plain(why if rules.problem != "" or _hub.line.i_am_owner() else "%s chooses the match." % (host if host != "" else "The host"), 200)
	_head.visible = why != ""
	var order := rows.map(func(r): return r.key)
	if order != _order:
		for key in _lines.keys():
			if not order.has(key):
				_lines[key].box.queue_free()
				_lines.erase(key)
		_order = order
	var at := {"game": -1}                # the only part without a heading above its rows
	var named := []
	for r in rows:
		var part: String = "more" if r.more else r.part if r.part in ["game", "waves"] else "rest"
		at[part] = at.get(part, 0) + 1
		_draw_row(r, part, at[part], why == "")
		if part == "rest" and not named.has(IN_REST.get(r.key, r.label)):
			named.append(IN_REST.get(r.key, r.label))
	_rest.text = " · ".join(PackedStringArray(named))
	for part in _groups:
		_groups[part].visible = at.has(part)
	_draw_saved(why == "", not rows.is_empty())


# The map has a tab of its own. Here it only says which one, because that belongs to what people look at first.
func _add_map(rows: Array) -> void:
	var maps = _hub.panel("maps")
	if rows.is_empty() or rows[0].locked or maps == null or not maps.has_method("words_of"):
		return
	var words: Dictionary = maps.words_of(_hub.line.data)
	if words.map == "":
		return
	var row := {"key": "map", "part": "game", "label": "Map", "now": "", "shown": ", ".join(PackedStringArray([words.map, words.detail].filter(func(t): return t != ""))),
		"choices": [], "number": [], "acts": [{"id": "choose", "text": "Choose a map"}], "note": "", "more": false, "locked": false}
	if words.code != "":
		row.acts.append({"id": "new", "text": "New map"})
	var at := 0
	while at < rows.size() and rows[at].part == "game":
		at += 1
	rows.insert(at, row)


# A row is built anew only if other things can be chosen in it than before. So nobody loses the focus, or what they
# were writing, because something changed elsewhere.
func _draw_row(r: Dictionary, part: String, at: int, mine: bool) -> void:
	var folded := part != "game"
	var shape := [mine, folded, folded and _open == r.key, r.label, r.choices.map(func(c): return [c.id, c.text, c.off]), r.number, r.acts, part]
	var line: Dictionary = _lines.get(r.key, {})
	if line.get("shape") != shape:
		var had = _focus_in(line)
		line = _build_row(r, mine, folded)
		line.shape = shape
		if _lines.has(r.key):
			_lines[r.key].box.queue_free()
			_lines[r.key].box.get_parent().remove_child(_lines[r.key].box)
		_lines[r.key] = line
		_groups[part].add_child(line.box)
		_give_focus(line, had)
	if line.box.get_index() != at:
		_groups[part].move_child(line.box, at)
	line.shown.text = _look.plain(r.shown, 80)
	if line.has("fold"):
		line.fold.text = ("%s   %s" % [_look.plain(r.shown, 60), "▴" if _open == r.key else "▾"])
	if line.has("chips"):
		_look.choose_of(line.chips, r.now)
	if line.has("number") and not line.number.has_focus():
		line.number.text = r.now if int(r.now) > 0 else ""
	var notes := PackedStringArray([r.note] if r.note != "" else [])
	# A game that isn't open yet only says so on its own button.
	if mine and r.key != "game":
		for reason in _reasons(r.choices):
			notes.append(reason)
	line.note.text = _look.plain(" ".join(notes), 400)
	line.note.visible = not notes.is_empty() and not (folded and _open != r.key)


# Why some choices are grey, in words, because a hint under the mouse alone doesn't reach everybody.
func _reasons(choices: Array) -> Array:
	var by := {}
	for c in choices:
		if c.off != "":
			by[c.off] = by.get(c.off, []) + [c.text]
	return by.keys().map(func(why): return "%s: %s" % [", ".join(PackedStringArray(by[why])), why])


func _build_row(r: Dictionary, mine: bool, folded: bool) -> Dictionary:
	var out := {"box": _look.column(5)}
	var top: HBoxContainer = _look.row(14)
	out.box.add_child(top)
	# A long name wraps, or its row would begin further to the right than all others.
	var name_of: Label = _look.paragraph(r.label, 2, 15, _look.INK, 520)
	name_of.custom_minimum_size.x = 118
	name_of.size_flags_horizontal = Control.SIZE_FILL
	name_of.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(name_of)
	var right: VBoxContainer = _look.column(6)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(right)
	out.shown = _look.label("", 15, _look.SOFT)
	out.shown.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right.add_child(out.shown)
	var can: bool = mine and (r.choices.size() > 1 or not r.number.is_empty() or (folded and not r.acts.is_empty()))
	# What is chosen stands on its button. Only where there is none, or not the whole of it, it is said in words.
	out.shown.visible = not can
	if can and folded:
		out.shown.hide()
		out.fold = _look.chip("")
		out.fold.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		out.fold.pressed.connect(func() -> void:
			_open = "" if _open == r.key else r.key
			_hub.window.refresh())
		right.add_child(out.fold)
	if can and (not folded or _open == r.key):
		var pairs: Array = r.choices.map(func(c): return [c.id, c.text])
		out.chips = _look.choice(pairs, r.now, func(id): _change(r.key, id))
		for i in r.choices.size():
			var off: String = r.choices[i].off
			if off != "":
				out.chips.get_child(i).disabled = true
				out.chips.get_child(i).tooltip_text = off
				out.chips.get_child(i).add_theme_stylebox_override("disabled", _look.box(Color(1, 1, 1, 0.02), 12, 7))
		right.add_child(out.chips)
		if not r.number.is_empty():
			out.number = _number(r)
			out.chips.add_child(out.number)
		if not r.number.is_empty() and r.number[2] != "":
			var unit: Label = _look.label(r.number[2], 13, _look.FAINT)
			unit.size_flags_vertical = Control.SIZE_EXPAND_FILL
			unit.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			out.chips.add_child(unit)
	if mine and not r.acts.is_empty() and (not folded or _open == r.key):
		var acts: HFlowContainer = _look.flow()
		for a in r.acts:
			var b: Button = _look.chip(a.text)
			b.pressed.connect(_change.bind(r.key, a.id))
			b.set_meta("act", a.id)
			acts.add_child(b)
		right.add_child(acts)
		out.acts = acts
	out.note = _look.paragraph("", 4, 13, _look.FAINT)
	right.add_child(out.note)
	return out


# Any whole number that the game takes. It counts with Enter and when the field is left.
func _number(r: Dictionary) -> LineEdit:
	var made: LineEdit = _look.field("Own", str(r.number[1]).length())
	made.custom_minimum_size.x = 84
	made.add_theme_font_size_override("font_size", _look.px(13))
	for state in ["normal", "focus"]:
		var b: StyleBoxFlat = made.get_theme_stylebox(state).duplicate()
		b.content_margin_top = 5
		b.content_margin_bottom = 5
		made.add_theme_stylebox_override(state, b)
	made.keep_editing_on_text_submit = true
	made.tooltip_text = "%d to %d" % [r.number[0], r.number[1]]
	var take := func(_text := "") -> void:
		var typed := made.text.strip_edges()
		var now: String = rules.row(r.key).get("now", "")
		if typed != "" and typed != now:
			_change(r.key, typed)
		made.text = rules.row(r.key).get("now", "")
		if int(made.text) <= 0:
			made.text = ""
	made.text_submitted.connect(take)
	made.focus_exited.connect(take)
	return made


func _change(key: String, to: String) -> void:
	if key == "map":
		if to == "choose":
			wants_map.emit()
		else:
			var no: String = _hub.panel("maps").next_round("new")
			if no != "":
				_hub.window.tell(no)
			_hub.window.refresh()
		return
	var sat := _seated()
	var why: String = rules.change(key, to)
	if why == "" and key == "game":
		_open = ""
	if why == "":
		_before = {}
		why = _lost_seat(sat)
	if why != "":
		_hub.window.tell(why)
	_hub.window.refresh()


func _seated() -> Array:
	return _hub.line.people().filter(func(p): return p.seat != "")


# Fewer or other seats can leave somebody without one. They read it themselves, but only the host can do something about it.
func _lost_seat(sat: Array) -> String:
	var now := _seated().map(func(p): return p.id)
	var here: Array = _hub.line.people().map(func(p): return p.id)
	var gone := sat.filter(func(p): return here.has(p.id) and not now.has(p.id)).map(func(p): return _look.plain(p.name, 28))
	if gone.is_empty():
		return ""
	_lost_note = "%s has no seat any more." % gone[0] if gone.size() == 1 else "%s have no seat any more." % " and ".join(PackedStringArray(gone.slice(0, 2)) if gone.size() == 2 else PackedStringArray([gone[0], "%d more" % (gone.size() - 1)]))
	return _lost_note


# What had the focus in a row, so that the row built in its place can have it again.
func _focus_in(line: Dictionary) -> Variant:
	var now := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if now == null or not line.has("box") or not line.box.is_ancestor_of(now):
		return null
	return now.get_meta("value") if now.has_meta("value") else now.get_meta("act") if now.has_meta("act") else ""


func _give_focus(line: Dictionary, had: Variant) -> void:
	if had == null:
		return
	var all: Array = line.box.find_children("*", "Button", true, false)
	for b in all:
		if b.get_meta("value", b.get_meta("act", "")) == had and not b.disabled:
			b.grab_focus()
			return
	if not all.is_empty():
		all[0].grab_focus()


# --- Saved set-ups -------------------------------------------------------------------------------

func _draw_saved(mine: bool, there: bool) -> void:
	_saved.visible = there
	var shape := [mine, not _before.is_empty(), setups.all().map(func(s): return [s.name, s.says])]
	if shape == _saved_was:
		return
	_saved_was = shape
	var typed := _name.text if is_instance_valid(_name) else ""
	var writes := is_instance_valid(_name) and _name.has_focus()
	for child in _saved.get_children():
		_saved.remove_child(child)
		child.queue_free()
	_saved.add_child(_look.group("Your set-ups" if mine else "Keep this match"))
	_saved.add_child(_look.paragraph("A set-up is all of this with its map, kept on your PC for the next lobby." if mine
		else "Saves these settings and the map on your PC, for when you host a lobby yourself.", 2, 13, _look.FAINT))
	var line: HBoxContainer = _look.row(8)
	_name = _look.field("Name, if you like", setups.MOST_NAME)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text = typed
	_name.text_submitted.connect(func(_t): _save())
	_name.text_changed.connect(func(_t): _name_button())
	line.add_child(_name)
	_save_button = _look.button("Save this match")
	_save_button.pressed.connect(_save)
	line.add_child(_save_button)
	_saved.add_child(line)
	_name_button()
	# Who isn't the host can use none of them here. They wait on the page that opens a lobby.
	for one in shape[2] if mine else []:
		var entry: HBoxContainer = _look.row(8)
		entry.add_child(_look.two_lines(one[0], one[1]))
		var use: Button = _look.chip("Use")
		use.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		use.pressed.connect(_use.bind(one[0]))
		entry.add_child(use)
		var copy: Button = _look.chip("Copy")
		copy.tooltip_text = "As text, to send it to a friend"
		copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		copy.pressed.connect(_copy.bind(one[0]))
		entry.add_child(copy)
		var drop: Button = _look.chip("Delete")
		drop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		drop.pressed.connect(_drop.bind(drop, one[0]))
		entry.add_child(drop)
		_saved.add_child(entry)
	if mine and not _before.is_empty():
		var undo: Button = _look.chip("Back to the match before")
		undo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		undo.pressed.connect(_undo)
		_saved.add_child(undo)
	if mine:
		var paste: Button = _look.chip("Paste a friend's set-up")
		paste.tooltip_text = "Copy the text that your friend sent you, then press this"
		paste.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		paste.pressed.connect(func() -> void:
			_hub.window.tell(add_from_text(DisplayServer.clipboard_get()))
			_hub.window.refresh())
		_saved.add_child(paste)
	if writes:
		_name.grab_focus()


# A name that is taken replaces the set-up that has it, so the button says so before it is pressed.
func _name_button() -> void:
	_save_button.text = "REPLACE IT" if setups.has(_name.text) else "SAVE THIS MATCH"


func _save() -> void:
	var name_of := _name.text.strip_edges()
	if name_of == "":
		name_of = setups.free_name(rules.words_for(rules.take()))
	var again: bool = setups.has(name_of)
	var why: String = setups.save(name_of, rules.take())
	if why == "":
		_name.text = ""
	_hub.window.tell(why if why != "" else "\"%s\" %s. You find it here and when you open a lobby." % [name_of, "is changed" if again else "is saved"])
	_hub.window.refresh()


func _use(name_of: String) -> void:
	for one in setups.all():
		if one.name == name_of:
			var before: Dictionary = rules.take()
			var sat := _seated()
			var why: String = rules.put(one.words)
			_before = before if rules.take() != before else {}
			_hub.window.tell(why if why != "" else ("\"%s\" is set, with its map. %s" % [name_of, _lost_seat(sat)]).strip_edges())
	_hub.window.refresh()


func _undo() -> void:
	var why: String = rules.put(_before)
	_before = {}
	_hub.window.tell(why if why != "" else "The match is as it was before.")
	_hub.window.refresh()


func _copy(name_of: String) -> void:
	DisplayServer.clipboard_set(setups.as_text(name_of))
	_hub.window.tell("\"%s\" is copied. Paste it into Discord or a message, and your friend pastes it here." % name_of)


## Keeps the set-up in a friend's message. Nothing changes until somebody uses it. Gives back what to tell the player.
func add_from_text(text: String) -> String:
	if not text.contains(setups.MARK):
		return "There is no set-up in what you copied last. Your friend gets the text with Copy beside a set-up."
	var got: Dictionary = setups.from_text(text)
	var name_of: String = _look.plain(got.get("name", ""), setups.MOST_NAME)
	var why: String = got.why if got.why != "" else setups.save(setups.free_name(name_of), got.words)
	return why if why != "" else "Your friend's set-up is at the top of your list: %s." % rules.words_for(got.words)


# The first press asks, the second deletes. Whoever goes elsewhere in between has thought better of it.
func _drop(b: Button, name_of: String) -> void:
	if not b.has_meta("sure"):
		b.set_meta("sure", true)
		b.text = "SURE?"
		b.focus_exited.connect(func() -> void:
			b.remove_meta("sure")
			b.text = "DELETE", CONNECT_ONE_SHOT)
		return
	var why: String = setups.remove(name_of)
	if why != "":
		_hub.window.tell(why)
	_hub.window.refresh()
