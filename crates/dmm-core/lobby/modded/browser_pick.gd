extends Control
# dmm-lobby-mods-not-for-release
#
# A list to choose one thing from, which opens below a button of the page with the lobbies: a game, or a mod that has to
# be in the lobby. Each says how many lobbies it leaves. Names come from strangers and only go into plain labels.
# It lies over the whole page, so a click beside it closes it, and so does Esc or going elsewhere with the keys.

signal closed

const WIDE := 440.0
const HIGH := 460.0
const FROM := 9                      # with so many there is a field to search in
const MOST := 60                     # lines at once. Whoever looks for another one writes a part of its name
const LINE := 38.0

var is_open := false

var _look
var _plain: Callable
var _all := []                       # [{id, name, count}]
var _now := ""
var _any := ""
var _picked := Callable()
var _under: Control                  # the button that opened it
var _pane: PanelContainer
var _field: LineEdit
var _scroll: ScrollContainer
var _list: VBoxContainer
var _more: Label


func setup(look, plain: Callable) -> void:
	_look = look
	_plain = plain
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	hide()
	_pane = _look.pane(10.0, Color.TRANSPARENT, Color(0.05, 0.062, 0.075, 1.0))
	_pane.mouse_filter = MOUSE_FILTER_STOP
	add_child(_pane)
	var all: VBoxContainer = _look.column(6)
	_pane.add_child(all)
	_field = _look.field("Write a part of its name", 40)
	_field.text_changed.connect(func(_t): _fill())
	_field.text_submitted.connect(func(_t): _take_first())
	_field.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_field.accept_event()
			close())
	all.add_child(_field)
	_scroll = _look.scroll()
	all.add_child(_scroll)
	_list = _look.column(2)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_more = _look.paragraph("", 2, 13, _look.FAINT)
	all.add_child(_more)
	resized.connect(close)


## `any`: what the line on top says that takes the choice back. `picked(id, name)` comes with "" for that one.
func open(under: Control, all: Array, now: String, any: String, picked: Callable) -> void:
	_under = under
	_all = all
	_now = now
	_any = any
	_picked = picked
	_field.text = ""
	_field.visible = all.size() >= FROM
	is_open = true
	show()
	_fill()
	var at := under.get_global_rect()
	var here := get_global_rect()
	var wide := minf(_look.px(WIDE), here.size.x)
	var lines := minf(all.size(), MOST) + 1
	var high := minf(minf(_look.px(HIGH), here.end.y - at.end.y - 6.0), lines * (_look.px(LINE) + 2.0) + 24.0 + (56.0 if _field.visible else 0.0) + (40.0 if _more.visible else 0.0))
	_pane.size = Vector2(wide, high)
	_pane.global_position = Vector2(clampf(at.position.x, here.position.x, here.end.x - wide), at.end.y + 4.0)
	if _field.visible:
		_field.grab_focus()
	else:
		_line_of_now().grab_focus()
	if not get_viewport().gui_focus_changed.is_connected(_on_focus):
		get_viewport().gui_focus_changed.connect(_on_focus)


func close() -> void:
	if not is_open:
		return
	is_open = false
	var had := get_viewport().gui_get_focus_owner()
	hide()
	get_viewport().gui_focus_changed.disconnect(_on_focus)
	if is_instance_valid(_under) and _under.is_visible_in_tree() and (had == null or is_ancestor_of(had)):
		_under.grab_focus()
	closed.emit()


func _on_focus(to: Control) -> void:
	if is_open and to != null and not is_ancestor_of(to):
		close()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		accept_event()
		close()


# Letters go into the field, also while a line has the focus.
func _unhandled_key_input(event: InputEvent) -> void:
	if not is_open or not event.pressed or event.unicode <= 32 or event.is_command_or_control_pressed() or event.alt_pressed:
		return
	if _field.visible:
		_field.grab_focus()
		_field.caret_column = _field.text.length()
		_field.insert_text_at_caret(char(event.unicode))
		_fill()
	get_viewport().set_input_as_handled()


func _fill() -> void:
	for one in _list.get_children():
		_list.remove_child(one)
		one.queue_free()
	var words := _field.text.to_lower().split(" ", false)
	var fits := _all.filter(func(m): return Array(words).all(func(w): return w in m.name.to_lower() or w in m.id.to_lower()))
	if words.is_empty():
		_add("", _any, -1)
	for m in fits.slice(0, MOST):
		_add(m.id, m.name, m.count)
	_more.visible = fits.is_empty() or fits.size() > MOST
	_more.text = "None has this in its name." if fits.is_empty() and not words.is_empty() else "%d more. Write a part of the name to find them." % (fits.size() - MOST) if fits.size() > MOST else ""
	_more.visible = _more.text != ""
	_scroll.scroll_vertical = 0


func _add(id: String, text: String, count: int) -> void:
	var line: Button = _look.list_row(_look.px(LINE))
	_look.choose_row(line, id == _now)
	line.set_meta("id", id)
	var cells: HBoxContainer = _look.row(12)
	cells.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	cells.offset_left = 14
	cells.offset_right = -14
	var name_of: Label = _look.label(_plain.call(text, 48), 15, _look.INK, 520)
	name_of.size_flags_horizontal = SIZE_EXPAND_FILL
	name_of.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cells.add_child(name_of)
	if count >= 0:
		cells.add_child(_look.label("%d %s" % [count, "lobby" if count == 1 else "lobbies"], 13, _look.FAINT))
	line.add_child(cells)
	line.pressed.connect(_take.bind(id, text))
	_list.add_child(line)


func _line_of_now() -> Button:
	for one in _list.get_children():
		if one.get_meta("id") == _now:
			return one
	return _list.get_child(0)


# Enter in the field takes the first line that fits.
func _take_first() -> void:
	if _list.get_child_count() > 0 and _field.text.strip_edges() != "":
		_list.get_child(0).pressed.emit()


func _take(id: String, text: String) -> void:
	var picked := _picked
	close()
	picked.call(id, "" if id == "" else text)
