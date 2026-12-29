extends CanvasLayer
# Says why modded lobbies rest at the moment and what to do about it (fresh.gd). It opens when the player wants
# one, and once by itself in a lobby whose mods can't be asked about because of it. It keeps nobody from anything of the
# game's own.

signal closed

const WHY := "In modded lobbies the mod manager asks every player and decides which mods run. So everybody needs the same, newest version of it."
const FREE := "The game's own multiplayer works as always."
const WIDE := 640.0

var fresh                            # fresh.gd
var is_covered := func() -> bool: return false
var text_size := func() -> float: return 1.0   # how much larger than usual the player wants our pages

var _look
var _pane: PanelContainer
var _root: Control
var _box: VBoxContainer
var _shows := ""
var _before: Control                 # had the focus
var _then := Callable()              # what the player wanted before this came


func setup(look, of) -> void:
	_look = look
	fresh = of
	layer = 124
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()


# Not in `setup`: Godot turns it on again when a node comes into the tree. Hidden, this page would go on working, and its
# buttons would take the focus from whatever the player is writing in.
func _ready() -> void:
	set_process(visible)


## The look of Modded Multiplayer, which has the game's own font.
func use(look) -> void:
	_look = look


## `then`: what the player wanted. It goes on by itself once the manager is known to be the newest one.
func open(then := Callable()) -> void:
	_then = then
	if visible:
		return
	_before = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	_shows = ""
	show()
	set_process(true)
	_fill()


func close() -> void:
	if not visible:
		return
	hide()
	set_process(false)
	if is_instance_valid(_before) and _before.is_visible_in_tree():
		_before.grab_focus()
	_before = null
	closed.emit()


func _process(_seconds: float) -> void:
	fresh.look()
	if fresh.is_ok() and _then.is_valid():
		var then := _then
		close()
		then.call()
		return
	_fill()
	_fit()                           # a text knows how many lines it takes only once it has its width


func _fill() -> void:
	var told: Dictionary = fresh.told()
	var now := JSON.stringify(told)
	if now == _shows:
		return
	_shows = now
	if _root != null:
		remove_child(_root)
		_root.queue_free()
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.add_child(_look.shade(0.7))      # takes the mouse, so nothing below is pressed
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(middle)
	_pane = _look.pane(32.0, _look.GOOD if fresh.is_ok() else _look.WARN, Color(0.026, 0.034, 0.042, 0.98))
	middle.add_child(_pane)
	_box = _look.column(14)
	_box.custom_minimum_size.x = WIDE
	_pane.add_child(_box)
	_box.add_child(_look.paragraph(told.title, 2, 26, _look.INK, 640))
	_box.add_child(_look.paragraph(told.text, 3, 17, _look.INK))
	for n in told.steps.size():
		var row: HBoxContainer = _look.row(12)
		var number: Label = _look.label("%d." % (n + 1), 17, _look.ACCENT, 600)
		number.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		number.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(number)
		row.add_child(_look.paragraph(told.steps[n], 3, 17, _look.INK))
		_box.add_child(row)
	if not fresh.is_ok():
		_box.add_child(_look.rule())
		_box.add_child(_look.paragraph(WHY, 4, 15, _look.SOFT))
		_box.add_child(_look.paragraph(FREE, 2, 15, _look.SOFT))
	_box.add_child(_look.gap(4))
	var foot: HBoxContainer = _look.row(12)
	foot.alignment = BoxContainer.ALIGNMENT_END
	_box.add_child(foot)
	# After an update came out, looking again rarely helps.
	var likely: bool = told.again and fresh.state != "old"
	var close_it: Button = _look.button("Close", not likely)
	close_it.pressed.connect(close)
	foot.add_child(close_it)
	var first := close_it
	if told.again:
		var again: Button = _look.button("Try again", likely)
		first = again if likely else close_it
		again.pressed.connect(func() -> void:
			fresh.again()
			_fill())
		foot.add_child(again)
	first.grab_focus()
	_fit()


# As large as the player has our other pages, as long as all of it can be seen.
func _fit() -> void:
	var room := get_viewport().get_visible_rect().size
	var least := _pane.get_combined_minimum_size() + Vector2(24, 24)
	# In a released game, calling what is gone crashes.
	var wanted: float = text_size.call() if text_size.is_valid() else 1.0
	var by: float = maxf(minf(wanted, minf(room.x / least.x, room.y / least.y)), 0.5)
	scale = Vector2.ONE * by
	_root.size = room / by


func _input(event: InputEvent) -> void:
	if not visible or (is_covered.is_valid() and is_covered.call()) or not (event is InputEventKey or event is InputEventJoypadButton):
		return
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		close()
	elif event is InputEventKey and (event.keycode < KEY_F1 or event.keycode > KEY_F12) and not event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		get_viewport().set_input_as_handled()   # or the page below would take it
