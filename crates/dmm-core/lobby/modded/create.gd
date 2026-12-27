extends HBoxContainer
# dmm-lobby-mods-not-for-release
#
# Page: opens a lobby. It only asks what has to be known before others can see it: a name, who can come in, and with which
# set-up it begins. Everything can still be changed in the room.

const MOST_TITLE := 40
const MOST_PASSWORD := 24            # the game's own limit

var _hub
var _look
var _title: LineEdit
var _password: LineEdit
var _who: HFlowContainer
var _public := true
var _who_note: Label
var _list: VBoxContainer
var _rows := {}                      # id -> Button
var _chosen := ""
var _all := []                       # [{"id", "name", "says", "words", "group", "saved"}]


func setup(hub) -> void:
	_hub = hub
	_look = hub.look
	add_theme_constant_override("separation", 48)
	# The list stands first, so that the window gives it the focus and Esc leads out of a field and then back.
	var left: VBoxContainer = _look.column(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(left)
	left.add_child(_look.label("Begin with", 17, _look.INK, 560))
	left.add_child(_look.paragraph("You can change everything in the room, also the map and the password.", 2, 14, _look.FAINT))
	var frame: ScrollContainer = _look.scroll()
	left.add_child(frame)
	_list = _look.column(6)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.add_child(_list)
	var right: VBoxContainer = _look.column(22)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 0.8
	add_child(right)
	_title = _look.field("For example: Friday night, no rush", MOST_TITLE)
	_title.text_submitted.connect(func(_t): _create())
	right.add_child(_block("Name of the lobby", _title, "Everybody sees it in the list. Without one, your own name stands there."))
	_who = _look.choice([[true, "Everybody"], [false, "Friends and invited"]], true, _choose_who)
	var who := _block("Who can find it", _who, " ")
	_who_note = who.get_child(-1)
	right.add_child(who)
	_password = _look.field("None", MOST_PASSWORD)
	_password.text_submitted.connect(func(_t): _create())
	right.add_child(_block("Password", _password, "Whoever comes in has to know it. Take one that you use nowhere else."))


func _block(text: String, what: Control, note: String) -> VBoxContainer:
	var made: VBoxContainer = _look.column(8)
	made.add_child(_look.label(text, 17, _look.INK, 560))
	made.add_child(what)
	made.add_child(_look.paragraph(note, 3, 14, _look.FAINT))
	return made


func opened(_arg) -> void:
	var before: Dictionary = _settings().setups.begin()
	if _title.text == "":
		_title.text = before.title
	_password.text = ""
	_look.choose_of(_who, before.public)
	_choose_who(before.public)
	_read()
	if _rows.has(_chosen):
		_rows[_chosen].grab_focus()


func closed() -> void:
	_password.text = ""


func refresh() -> void:
	pass


func title() -> String:
	return "Host a lobby"


func foot() -> Array:
	var why: String = "Opening the lobby." if _hub.line.busy() else _hub.line.why_not()
	return [{"text": "Create", "main": true, "off": why, "press": _create}]


func back() -> bool:
	return false


func _settings() -> Control:
	return _hub.panel("settings")


func _choose_who(public: bool) -> void:
	_public = public
	_who_note.text = "It stands in the list of Modded Multiplayer." if public \
		else "Only your friends on Steam see it in their list. You can invite others, too."


# What there is to begin with. The first is chosen: the last match, if there was one.
func _read() -> void:
	var from := _settings()
	_all = []
	var last: Dictionary = from.setups.last()
	if not last.is_empty():
		_all.append({"id": "last", "name": "As last time", "says": from.rules.words_for(last), "words": last, "group": ""})
	for one in from.setups.all():
		_all.append({"id": "own " + one.name, "name": one.name, "says": one.says, "words": one.words, "group": "Your set-ups"})
	for one in from.rules.picks():
		_all.append({"id": one.id, "name": one.name, "says": _without(from.rules.words_for(one.words), one.name), "words": one.words, "group": "Defilade's modes"})
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows = {}
	var group := ""
	for one in _all:
		if one.group != group:
			group = one.group
			_list.add_child(_look.gap(4))
			_list.add_child(_look.group(group))
		var b: Button = _look.list_row(56)
		var inside: VBoxContainer = _look.two_lines(one.name, one.says)
		inside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inside.offset_left = 16
		inside.offset_right = -16
		b.add_child(inside)
		b.pressed.connect(_choose.bind(one.id))
		b.gui_input.connect(func(event) -> void:
			if event is InputEventMouseButton and event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
				_create())
		_list.add_child(b)
		_rows[one.id] = b
	if _all.is_empty():
		_list.add_child(_look.empty("The lobby begins as Defilade sets it", from.rules.problem))
	elif not _rows.has(_chosen):
		_chosen = _all[0].id
	_choose(_chosen)


# The name stands right above, so the line below says only the rest.
func _without(says: String, name_of: String) -> String:
	return " · ".join(Array(says.split(" · ")).filter(func(t): return t != name_of))


func _choose(id: String) -> void:
	_chosen = id
	for one in _rows:
		_look.choose_row(_rows[one], one == id)


func _create() -> void:
	if _hub.line.busy() or _hub.line.why_not() != "":
		_hub.window.tell("Opening the lobby." if _hub.line.busy() else _hub.line.why_not())
		return
	var words := {}
	for one in _all:
		if one.id == _chosen:
			words = one.words
	_settings().begin_with = words.duplicate()
	var name_of: String = _look.plain(_title.text, MOST_TITLE)
	_settings().setups.set_begin(name_of, _public)
	_hub.line.open({"title": name_of, "public": _public, "password": _password.text.strip_edges(), "words": {}})
	_hub.window.redraw_foot()
