extends CanvasLayer
# The frame around every page of Modded Multiplayer: title, page, a line for news, and the buttons at the foot.
# A page and a panel are Controls with the functions in docs/modded-multiplayer.md. The window knows neither the game
# nor Steam.

signal closed

const LAYER := 60                    # over the game's menu, below the question about mods and "Get missing mods"
const TELL_FOR := 8.0
## How large everything is drawn. Every page has to work in LEAST, so more than that isn't offered in a small window.
const SIZES := [["Text: normal", 1.0], ["Text: large", 1.12], ["Text: largest", 1.25]]
const LEAST := Vector2(1280, 720)
const IN_SMALL := 1.12               # at most this much larger by itself where the game draws everything smaller
const TOO_SOON := 1000               # the second half of a double click isn't meant for the button that comes to that place
# A button that says something else now and is still the same one. Any other that comes to a place is a new one.
const SAME := {"Cancel ready": "Ready", "Send the list again": "Get them first", "Send the new list": "Get them first", "Join anyway": "Join"}
const PAGES := {"browser": "browser", "create": "create", "join": "join_page", "room": "room"}

var page := ""                       # the name of the page that shows, "" while the window is closed

var _hub
var _look
var _root: Control
var _title: Label
var _slot: MarginContainer
var _news: Label
var _foot: HBoxContainer
var _pages := {}
var _before := []                    # the pages that lead here, the newest last
var _tell_until := 0
var _foot_was := []
var _refresh := false
var _size_button: Button
var _size := 0                       # one of SIZES
var _shown_since := 0
var _opens := false                  # a page has just opened and hasn't given the focus to anything yet
var _came := {}                      # when a careful button came that the page did not have: name -> time


func setup(hub) -> void:
	_hub = hub
	_look = hub.look
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)


# Once the font is there. The game's menu has it.
func _build() -> void:
	_root.add_child(_look.shade(0.9))
	var all: VBoxContainer = _look.page_column()
	all.add_theme_constant_override("separation", 14)
	_root.add_child(all)
	var both: VBoxContainer = _look.column(-6)   # the title has air above it, and small windows have no room to give
	# On the left, because in a lobby the sign about its mods lies at the top right (consent_page.gd).
	var top: HBoxContainer = _look.row(16)
	top.add_child(_look.heading("Modded multiplayer  ·  experimental", _look.ACCENT))
	_size_button = _look.chip("")
	_size_button.pressed.connect(_next_size)
	top.add_child(_size_button)
	both.add_child(top)
	_title = _look.label("", 34, _look.INK, 740, 1)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	both.add_child(_title)
	both.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	all.add_child(both)
	all.add_child(_look.rule())
	_slot = MarginContainer.new()
	_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_slot.clip_contents = true
	# Room for the frame around whatever has the focus at the edge.
	for side in ["left", "right", "top", "bottom"]:
		_slot.add_theme_constant_override("margin_" + side, 4)
	_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	all.add_child(_slot)
	all.add_child(_look.rule())
	_foot = _look.row(12)
	_foot.custom_minimum_size.y = 48
	all.add_child(_foot)
	_news = _look.paragraph("", 2, 14, _look.WARN, 520)
	_news.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_news.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	get_viewport().size_changed.connect(_fit)
	_fit()


# In a small window the game draws everything smaller, down to letters of 9 pixels. Ours stay somewhat larger there, and
# larger still for those who want it. What a page has less room for scrolls.
func _fit() -> void:
	var room := get_viewport().get_visible_rect().size
	scale = Vector2.ONE * larger()
	_root.size = room / scale
	_size_button.text = SIZES[_size][0].to_upper()


## How much larger than usual ours are drawn. Also before this window was ever open, for rest_page.gd.
func larger() -> float:
	var saved = _saved()
	if saved != null:
		_size = clampi(saved.text_size(), 0, SIZES.size() - 1)
	var room := get_viewport().get_visible_rect().size
	var drawn := get_tree().root.get_final_transform().get_scale().y
	var most := maxf(minf(room.x / LEAST.x, room.y / LEAST.y), 1.0)
	var by: float = SIZES[_size][1] * clampf(1.0 / maxf(drawn, 0.1), 1.0, IN_SMALL)
	return minf(by, most)


func _next_size() -> void:
	_size = (_size + 1) % SIZES.size()
	var saved = _saved()
	if saved != null:
		saved.set_text_size(_size)
	_fit()


# What this PC keeps for our pages: setups.gd.
func _saved():
	var panel = _hub.panel("settings")
	return panel.get("setups") if panel != null else null


## One of PAGES. `arg` is what the page wants, such as the row that was pressed in the list.
func go(to: String, arg = null) -> void:
	if not PAGES.has(to):
		return
	if page != "" and page != to and page != "room":
		_before.append(page)
	if to in ["browser", "room"]:
		_before = []
	_show(to, arg)


func _show(to: String, arg = null) -> void:
	if _title == null:
		_build()
	var next := _page(to)
	if page != "" and page != to:
		_pages[page].closed()
		_pages[page].hide()
	page = to
	_shown_since = Time.get_ticks_msec()
	_foot_was = []
	tell("")                         # it was about what was there before
	visible = true
	next.show()
	next.opened(arg)
	# It may have gone on to another page by itself.
	if page == to:
		_draw_head()
		redraw_foot()
		_opens = true
		_give_focus.call_deferred()


func _page(name_of: String) -> Control:
	if not _pages.has(name_of):
		var made: Control = _hub.part(PAGES[name_of]).new()
		made.setup(_hub)
		made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		made.size_flags_vertical = Control.SIZE_EXPAND_FILL
		made.hide()
		_slot.add_child(made)
		_pages[name_of] = made
	return _pages[name_of]


## The page itself, for example for a test. Null if it was never opened.
func page_of(name_of: String) -> Control:
	return _pages.get(name_of)


## One step back, as with Esc. From the first page it closes the window.
func back() -> void:
	if page == "" or _pages[page].back() == true:
		return
	if _before.is_empty():
		close()
	else:
		_show(_before.pop_back())


func close() -> void:
	if page == "":
		return
	hide_page()
	_before = []
	closed.emit()


## Away without a word to the menu, because a match begins or the menu is gone.
func hide_page() -> void:
	if page == "":
		return
	var was := page
	page = ""
	visible = false
	_pages[was].closed()
	_pages[was].hide()
	_tell_until = 0


## A short line at the foot, for a few seconds.
func tell(text: String) -> void:
	if _news == null:
		return
	_news.text = _look.plain(text, 240)
	_news.add_theme_color_override("font_color", _look.WARN)
	_tell_until = Time.get_ticks_msec() + int(TELL_FOR * 1000) if text != "" else 0


## A note that is no longer true. Another one that has come since stays.
func take_back(text: String) -> void:
	if _news != null and _tell_until != 0 and _news.text.ends_with(_look.plain(text, 240)):
		tell("")
		redraw_foot()


## The lobby or the list changed. The page hears of it once in the next frame.
func refresh() -> void:
	_refresh = true


func _process(_seconds: float) -> void:
	if page == "":
		_refresh = false
		return
	if _refresh:
		_refresh = false
		_pages[page].refresh()
		if page != "":
			_draw_head()
			redraw_foot()
			# What had it has gone, such as the field for a password. Without it, no key would do anything.
			if get_viewport().gui_get_focus_owner() == null and not _opens:
				_focus_the_way_on()
	if _tell_until != 0 and Time.get_ticks_msec() > _tell_until:
		tell("")
		redraw_foot()


func _draw_head() -> void:
	_title.text = _look.plain(_pages[page].title(), 80)


## Builds the buttons anew only if they are others than before, so that none loses the focus.
func redraw_foot() -> void:
	if page == "" or _foot == null:
		return
	# A page from which this goes somewhere special has `back_words`.
	var wanted := [{"text": _pages[page].back_words() if _pages[page].has_method("back_words") else "Back", "press": back}]
	wanted.append_array(_pages[page].foot())
	var shape := wanted.map(func(b): return [b.text, b.get("main", false)])
	var had := ""
	# A page says all that it knows only a moment after it has opened.
	var opening := Time.get_ticks_msec() - _shown_since < TOO_SOON
	if shape != _foot_was:
		# Counted from the right, because the buttons lie there. The first is the way back, at the left.
		var before := _foot_was.map(func(one): return SAME.get(one[0], one[0]))
		# Whoever was on a button stays on the one with its name. Another one could have come to its place, such as Leave.
		for b in _foot.get_children():
			if b.has_focus():
				had = b.get_meta("name_of", "-")
		for b in _foot.get_children():
			_foot.remove_child(b)
			if b != _news:
				b.queue_free()
		for i in wanted.size():
			var one: Dictionary = wanted[i]
			var made: Button = _look.button(_look.plain(one.text, 40), one.get("main", false))
			made.set_meta("name_of", SAME.get(one.text, one.text))
			made.set_meta("careful", one.get("main", false) and one.get("careful", false))
			var stood := before.size() - wanted.size() + i
			if one.get("careful", false) and stood > 0 and not made.get_meta("name_of") in before:
				_came[made.get_meta("name_of")] = Time.get_ticks_msec()
			made.gui_input.connect(func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed:
					made.set_meta("double", event.double_click))
			made.pressed.connect(_press.bind(made))
			_foot.add_child(made)
			if _foot.get_child_count() == 1:
				_foot.add_child(_news)
		_foot_was = shape
	var buttons := _foot.get_children().filter(func(b): return b is Button)
	for i in wanted.size():
		var off := str(wanted[i].get("off", ""))
		buttons[i].set_meta("press", wanted[i]["press"])
		buttons[i].disabled = off != ""
		buttons[i].tooltip_text = off
		# Why the button that people look for can't be pressed.
		if wanted[i].get("main", false) and _tell_until == 0:
			_news.text = _look.plain(off, 240)
			_news.add_theme_color_override("font_color", _look.SOFT)
	if had != "":
		var same := buttons.filter(func(b): return b.get_meta("name_of") == had and not b.disabled)
		if not same.is_empty():
			same[0].grab_focus()
		elif opening:
			focus_main()
		else:
			_focus_the_way_on()


# The button that stands out. Not a careful one, such as Start for whoever was on Ready and has become the host.
func _focus_the_way_on() -> void:
	var buttons := _foot.get_children().filter(func(b): return b is Button)
	if buttons.any(func(b): return b.get_meta("careful", false)):
		buttons[0].grab_focus()
	else:
		focus_main()


func _press(button: Button) -> void:
	if not button.has_meta("press"):
		return
	var now := Time.get_ticks_msec()
	if button.get_meta("double", false) and now - _shown_since < TOO_SOON:
		return
	# Whoever presses in this moment meant the one that was there.
	if now - int(_came.get(button.get_meta("name_of"), -TOO_SOON)) < TOO_SOON:
		return tell("That button has just changed. Press again if you mean it.")
	button.get_meta("press").call()


# The page can take the focus itself in `opened`. Otherwise the first thing in it that can have it does.
func _give_focus() -> void:
	_opens = false
	if page == "":
		return
	var now := get_viewport().gui_get_focus_owner()
	if now != null and _root.is_ancestor_of(now):
		return
	# A page whose main button matters more than what stands in it has `wants_foot`.
	var first: Control = null if _pages[page].has_method("wants_foot") and _pages[page].wants_foot() == true else _first(_pages[page])
	if first == null:
		focus_main()
	if first != null:
		first.grab_focus()


## The button at the foot that stands out, or else the last one there.
func focus_main() -> void:
	var buttons := _foot.get_children().filter(func(b): return b is Button)
	var best: Button = null
	for i in buttons.size():
		if not buttons[i].disabled and (best == null or _foot_was[i][1] or not best.get_meta("main", false)):
			best = buttons[i]
			best.set_meta("main", _foot_was[i][1])
	if best != null:
		best.grab_focus()


func _first(node: Node) -> Control:
	for child in node.get_children():
		if child is Control and child.is_visible_in_tree():
			if child.focus_mode == Control.FOCUS_ALL and not (child is BaseButton and child.disabled):
				return child
			var inside := _first(child)
			if inside != null:
				return inside
	return null


## Whether the player writes into a field of ours.
func is_typing() -> bool:
	var now := get_viewport().gui_get_focus_owner() if page != "" else null
	return (now is LineEdit or now is TextEdit) and _root.is_ancestor_of(now)


# After our own fields and buttons, before the game's keys. Another window above ours has taken its keys by then.
func _unhandled_key_input(event: InputEvent) -> void:
	if page == "" or not event.is_pressed():
		return
	if event.keycode == KEY_ESCAPE and not event.is_echo():
		# Out of a field with something in it first. Never into another field, or nobody gets out of here.
		if is_typing() and get_viewport().gui_get_focus_owner().text != "":
			focus_main()
		else:
			back()
	# F keys go on, for F9 and pictures of the screen. The rest would reach the menu below.
	if event.keycode < KEY_F1 or event.keycode > KEY_F12:
		get_viewport().set_input_as_handled()
