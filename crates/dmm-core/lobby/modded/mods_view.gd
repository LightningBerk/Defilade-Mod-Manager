extends VBoxContainer
# dmm-lobby-mods-not-for-release
#
# The mods of a modded lobby as one piece, for the browser, the page before joining and the room.
# It only shows what it is given and changes nothing. It has no scrolling of its own: whoever puts it in decides that.
# Names come from strangers and are only ever put into plain labels.
#
#   view.setup(hub)
#   view.show_mods(found, compared)    found: what told.gd read, {mods, more, ok} is enough. compared: what compare.gd found, or {}
#   view.show_mods(found, {"own": true})    the player's own lobby
#   view.show_mods({})                 while the lobby hasn't been read yet

const PAGE := "https://www.nexusmods.com/defilade/mods/%d"
const FIRST := 30                    # so many rows are built at once. The rest comes with a press
const NARROW := 420.0                 # below this a row has two lines, or no name would fit
const TODO := ["missing", "other", "off"]
# What stands above the mods of each state, in this order.
const TITLES := {
	"missing": "To get", "other": "Other version", "off": "To turn on", "same": "You have these", "free": "You don't need these",
	"extra": "Only on your PC",
}
const NEEDED := "You would need these too"
const NEEDED_OWN := "Others need these too"
const NOT_NEEDED := "Others don't need these"
const STATES := {
	"missing": "You don't have it", "other": "Yours is different", "off": "Turned off here", "same": "You have it",
	"extra": "",
}

var hub
var _found := {}
var _compared := {}
var _shown := ""                     # what is on the screen, to notice that nothing changed
var _open := ""                      # the id of the mod whose details are shown
var _all := false
var _narrow := false
var _rows := {}                      # id -> its button


func setup(with) -> void:
	hub = with
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resized.connect(_fit)


func _fit() -> void:
	if (size.x < NARROW) != _narrow:
		_narrow = not _narrow
		if _shown != "":
			_build.call_deferred()


## Again whenever something may be different. The same as before costs nothing and keeps the focus.
func show_mods(found: Dictionary, compared := {}) -> void:
	var now := var_to_str([found, compared])
	if now == _shown:
		return
	_shown = now
	_found = found
	if not found.is_empty():
		_found = hub.told.whole(found)
	_compared = compared
	_build()


## For another lobby: nothing is open any more.
func start_over() -> void:
	_open = ""
	_all = false


## [{title, rows: [{mod, state, have}]}]: what a player has to do something about comes first, counted and called
## as in compare.gd's `word`. Without a comparison, what everybody needs. Mods stay in their load order.
static func groups(found: Dictionary, compared: Dictionary) -> Array:
	var sorted := {}
	for title in TITLES.values() + [NEEDED, NEEDED_OWN, NOT_NEEDED]:
		sorted[title] = []
	if compared.get("rows") is Array:
		for row in compared.rows:
			sorted[TITLES.get(row.state, TITLES.free)].append(row)
	else:
		for m in found.get("mods", []):
			sorted[NOT_NEEDED if not m.kind in ["everyone", ""] else NEEDED_OWN if compared.get("own") == true else NEEDED].append({"mod": m, "state": "", "have": {}})
	var out := []
	for title in sorted:
		if not sorted[title].is_empty():
			out.append({"title": title, "rows": sorted[title]})
	return out


func _build() -> void:
	var look = hub.look
	var had := ""
	for id in _rows:
		if _rows[id].has_focus():
			had = id
	_rows = {}
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if _found.is_empty():
		add_child(look.label("Reading the list of mods...", 15, look.SOFT))
		return
	var left := FIRST if not _all else 100000
	var hidden := 0
	for group in groups(_found, _compared):
		if left > 0:
			if get_child_count() > 0:
				add_child(look.gap(8))
			add_child(look.heading("%s (%d)" % [group.title, group.rows.size()]))
		for row in group.rows:
			if left <= 0:
				hidden += 1
				continue
			left -= 1
			_add_row(row)
	if hidden > 0:
		var more = look.button("Show %d more" % hidden)
		more.pressed.connect(_show_all)
		add_child(more)
	var told = hub.told
	var gaps: String = told.gaps(_found)
	if gaps != "":
		add_child(look.paragraph(gaps, 3, 14, look.WARN if _found.newer else look.SOFT))
	elif _found.count == 0:
		add_child(look.paragraph("The host doesn't list any mods. The match is played as the game comes.", 3, 15, look.SOFT))
	if _rows.has(had):
		_rows[had].grab_focus()


func _add_row(row: Dictionary) -> void:
	var look = hub.look
	var m: Dictionary = row.mod
	var button: Button = look.list_row(50 if _narrow else 44)
	var line = look.row(10)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 14
	line.offset_right = -14
	var word: String = STATES[row.state] if STATES.has(row.state) else hub.told.kind_words(m)
	if row.state == "other" and row.have.get("version", "") == m.version:
		word = "Yours has other files"
	var tone: Color = look.WARN if row.state in TODO else look.SOFT
	if _narrow:
		var two = look.two_lines(m.name, "  ·  ".join(PackedStringArray([word, m.version.left(12)].filter(func(t): return t != ""))), tone)
		two.get_child(0).add_theme_font_size_override("font_size", look.px(16))
		line.add_child(two)
	else:
		_fill_wide(line, m, word, tone)
	button.add_child(line)
	button.toggle_mode = true
	button.button_pressed = _open == m.id
	button.pressed.connect(_press.bind(m.id))
	add_child(button)
	_rows[m.id] = button
	if _open == m.id:
		add_child(_details(row))


func _fill_wide(line: Control, m: Dictionary, word: String, tone: Color) -> void:
	var look = hub.look
	var name: Label = look.label(m.name, 16)
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(name)
	if m.version != "":
		# Versions can be long, too, and the name matters more.
		line.add_child(look.label(m.version.left(12), 13, look.FAINT))
	line.add_child(look.label(word, 14, tone))


func _details(row: Dictionary) -> Control:
	var look = hub.look
	var m: Dictionary = row.mod
	var box = look.column(6)
	for text in facts(row, hub.told.kind_words(m)):
		box.add_child(look.paragraph(text, 4, 14, look.SOFT))
	if m.page > 0:
		var copy = look.button("Copy page address")
		copy.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		copy.pressed.connect(_copy.bind(m.page))
		box.add_child(copy)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14 if _narrow else 28)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.add_child(box)
	return margin


## What is said about a mod when its row is open.
static func facts(row: Dictionary, kind: String) -> Array:
	var m: Dictionary = row.mod
	var have: Dictionary = row.get("have") if row.get("have") is Dictionary else {}
	var out := [kind + "."] if STATES.has(row.state) else []   # the row itself says it otherwise
	match row.state:
		"missing":
			out.append(["You don't have this mod. You can join all the same, and the others run it whatever you have.", "You don't have this mod. You can join all the same, but it stays off for everyone then.",
				"You don't have this mod. You can join all the same. It may stay off then, or run only for the others."][clampi(int(m.asks), 0, 2)])
		"off":
			out.append("It's on your PC with the same files, only turned off %s." % ("in the F9 menu" if have.get("in_menu") == true else "in Defilade Mod Management"))
		"other":
			var here := str(have.get("version", ""))
			if here != "" and m.version != "" and here != m.version:
				out.append("The host has version %s, you have %s." % [m.version, here])
			else:
				out.append("Both say version %s, but the files aren't the same." % here if here != "" and here == m.version else "The files of your copy aren't the same as the host's.")
		"extra":
			out.append("It's on at your PC and not at the host's.")
	if m.version != "" and m.version.length() > 12:
		out.append("Version %s" % m.version)
	if m.page > 0 and row.state != "extra":
		out.append("The host says it's mod %d on Nexus Mods. Look whether that page is really about this mod." % m.page)
	return out


func _press(id: String) -> void:
	_open = "" if _open == id else id
	_build()
	if _rows.has(id):
		_rows[id].grab_focus()


func _show_all() -> void:
	var last: String = _rows.keys().back() if not _rows.is_empty() else ""
	_all = true
	_build()
	if _rows.has(last):
		_rows[last].grab_focus()


func _copy(page: int) -> void:
	DisplayServer.clipboard_set(PAGE % page)
	hub.window.tell("The page address is copied. Paste it into your web browser.")
