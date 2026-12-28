extends HBoxContainer
# Page: opens a lobby. It only asks what has to be known before others can see it: a name, who can come in, and with which
# set-up it begins. Everything can still be changed in the room.

const MOST_TITLE := 40
const TOO_SOON := 600                # the second half of a double press on "Host a lobby"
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
var _mods: VBoxContainer
var _mods_shown := ""
var _chosen := ""
var _opened_at := 0
var _why := ""                         # why the button is off, as it was drawn last
var _all := []                       # [{"id", "name", "says", "words", "group", "saved"}]


func setup(hub) -> void:
	_hub = hub
	_look = hub.look
	# The next lobby begins as this one ends, not with what this one began with.
	hub.line.entered.connect(func(): _chosen = "")
	add_theme_constant_override("separation", 48)
	# The list stands first, so that the window gives it the focus and Esc leads out of a field and then back.
	var left: VBoxContainer = _look.column(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(left)
	left.add_child(_look.label("Begin with", 17, _look.INK, 560))
	left.add_child(_look.paragraph("You can change all of this in the room, also the map.", 2, 14, _look.FAINT))
	var frame: ScrollContainer = _look.scroll()
	left.add_child(frame)
	_list = _look.column(6)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.add_child(_list)
	var friend: HBoxContainer = _look.row(12)
	friend.add_child(_look.paragraph("A friend sent you a set-up as text? Copy all of it, then press Paste.", 2, 14, _look.FAINT))
	var paste: Button = _look.chip("Paste")
	paste.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	paste.pressed.connect(_paste)
	friend.add_child(paste)
	left.add_child(friend)
	var right: VBoxContainer = _look.column(22)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# With larger text or many mods this is more than the window holds
	var beside: ScrollContainer = _look.scroll()
	beside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	beside.size_flags_stretch_ratio = 0.8
	add_child(beside)
	beside.add_child(right)
	_title = _look.field("For example: Friday night, no rush", MOST_TITLE)
	_title.text_submitted.connect(func(_t): _create())
	right.add_child(_block("Name of the lobby", _title, "Without one, the list shows your own name."))
	_who = _look.choice([[true, "Everybody"], [false, "Friends and invited"]], true, _choose_who)
	var who := _block("Who can find it", _who, " ")
	_who_note = who.get_child(-1)
	right.add_child(who)
	_password = _look.field("None", MOST_PASSWORD)
	_password.text_submitted.connect(func(_t): _create())
	right.add_child(_block("Password", _password, "Take one that you use nowhere else."))
	_mods = _look.column(6)
	right.add_child(_mods)


func _block(text: String, what: Control, note: String) -> VBoxContainer:
	var made: VBoxContainer = _look.column(8)
	made.add_child(_look.label(text, 17, _look.INK, 560))
	made.add_child(what)
	made.add_child(_look.paragraph(note, 3, 14, _look.FAINT))
	return made


func opened(_arg) -> void:
	_opened_at = Time.get_ticks_msec()
	var before: Dictionary = _settings().setups.begin()
	if _title.text == "":
		_title.text = before.title
	_password.text = ""
	_look.choose_of(_who, before.public)
	_choose_who(before.public)
	_read()
	_draw_mods()
	if _rows.has(_chosen):
		_rows[_chosen].grab_focus()


func closed() -> void:
	_password.text = ""


func refresh() -> void:
	_draw_mods()


# What the list will say about this lobby's mods, and what that means for whoever joins. Read back from what the lobby is
# going to say, so that nothing stands here that isn't there, or the other way round.
func _draw_mods() -> void:
	var says: Dictionary = _hub.told.marks(_hub._mods, _hub.loader)
	var keeps: bool = _hub.mine().values().any(func(m): return m.private)
	if str([says, keeps]) == _mods_shown:
		return
	_mods_shown = str([says, keeps])
	for child in _mods.get_children():
		_mods.remove_child(child)
		child.queue_free()
	_mods.add_child(_look.label("Mods the list will name", 17, _look.INK, 560))
	var found: Dictionary = _hub.told.read(func(key): return says.get(key, ""))
	var compare: Script = _hub.part("compare")
	var needed: Array = found.mods.filter(compare.is_needed)
	var free: Array = found.mods.filter(func(m): return not compare.is_needed(m))
	if found.count == 0:
		_mods.add_child(_look.paragraph("None, so anybody can play along with the game alone.", 2, 14, _look.SOFT))
	if not needed.is_empty():
		_mods.add_child(_look.paragraph("Others need %s too." % _names(needed), 2, 14, _look.SOFT))
		_mods.add_child(_look.paragraph(_without_them(needed), 5, 14, _look.FAINT))
	if not free.is_empty():
		_mods.add_child(_look.paragraph("Others don't need %s." % _names(free), 2, 14, _look.SOFT))
	if found.more > 0:
		_mods.add_child(_look.paragraph(_hub.told.gaps(found), 2, 14, _look.SOFT))
	if keeps:
		_mods.add_child(_look.paragraph("Mods that you marked as only for you are never named.", 2, 14, _look.FAINT))


# What happens when somebody joins without them. Not every mod waits for the others: the same three cases as on the page
# before joining.
func _without_them(needed: Array) -> String:
	var waiting := needed.filter(func(m): return m.asks == 1)
	# 2: nobody can tell from its files whether it holds back
	var anyway := needed.filter(func(m): return m.asks != 1)
	var out := PackedStringArray(["Anybody can join without."])
	if not waiting.is_empty():
		var one := waiting.size() == 1
		out.append("%s then %s off for everybody." % ["It" if one and anyway.is_empty() else "They" if anyway.is_empty() else _names(waiting), "stays" if one else "stay"])
	if not anyway.is_empty():
		var one := anyway.size() == 1
		var runs := "may still run" if anyway.any(func(m): return m.asks != 0) else "still runs" if one else "still run"
		out.append("%s %s then, and the match can turn out differently for whoever lacks %s." % ["It" if one and waiting.is_empty() else "They" if waiting.is_empty() else _names(anyway), runs, "it" if one else "them"])
	return " ".join(out)


func _names(mods: Array) -> String:
	return _hub.told.line({"mods": mods, "count": mods.size()}, 4)


# A friend's set-up from the clipboard. It is kept with this player's own, and chosen.
func _paste() -> void:
	var from := _settings()
	var before: int = from.setups.all().size()
	_hub.window.tell(from.add_from_text(DisplayServer.clipboard_get()))
	if from.setups.all().size() > before:
		_chosen = "own " + from.setups.all()[0].name
		_read()
		_rows[_chosen].grab_focus()


# Steam's connection can go or come back while somebody types here.
func _process(_seconds: float) -> void:
	if is_visible_in_tree() and _why_off() != _why:
		_hub.window.redraw_foot()


func title() -> String:
	return "Host a lobby"


func foot() -> Array:
	_why = _why_off()
	return [{"text": "Create", "main": true, "off": _why, "press": _create}]


func _why_off() -> String:
	return "Opening the lobby." if _hub.line.busy() else _hub.line.why_not()


func back() -> bool:
	return false


func _settings() -> Control:
	return _hub.panel("settings")


func _choose_who(public: bool) -> void:
	_public = public
	# Everything else can be changed in the room. The game has nothing for this one.
	_who_note.text = ("Anybody finds it in the list." if public \
		else "Strangers don't find it. Your Steam friends see it in the list and can join, and so can friends of others in it. You can invite anybody.") + " This can't be changed later."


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
		_all.append({"id": one.id, "name": one.name, "says": " · ".join([one.about, _without(from.rules.words_for(one.words), one.name)].filter(func(t): return t != "")), "words": one.words, "group": "Defilade's modes"})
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
			if Time.get_ticks_msec() - _opened_at < TOO_SOON:
				return                     # it was meant for the page before
			if event is InputEventMouseButton and event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
				_create()
			# As in the list of lobbies: Enter on the one that is chosen goes on
			elif one.id == _chosen and event.is_action_pressed("ui_accept"):
				b.accept_event()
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
	if _why_off() != "":
		_hub.window.tell(_why_off())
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
