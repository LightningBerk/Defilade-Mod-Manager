extends RefCounted
# dmm-lobby-mods-not-for-release
#
# Colours, type and the few shapes that all pages of Modded Multiplayer share. The colours and the font are
# read from the running game, so that ours stand beside its menu without looking foreign. If an update takes
# them away, the values here are used. Everything is drawn by us. Most of this comes from The Scenario Box.
#
# Text from other players only ever goes into a Label or Button made here: never into a RichTextLabel, whose tags
# can load files.

var INK := Color(0.94, 0.95, 0.96)
var SOFT := Color(0.74, 0.77, 0.8)
var FAINT := Color(0.56, 0.6, 0.65)
## What can be pressed, has the focus or is chosen.
var ACCENT := Color(0.87, 0.73, 0.44)
var ON_ACCENT := Color(0.09, 0.075, 0.035)
var GOOD := Color(0.55, 0.8, 0.6)
var WARN := Color(0.93, 0.62, 0.38)
var LINE := Color(1, 1, 1, 0.12)
var GLASS := Color(0.026, 0.034, 0.042, 0.92)

## Sizes are for a window 900 high. The game scales its interface to the real one.
const EDGE := 72.0
const MENU := "res://scripts/ui/menu_style.gd"
const FROM_MENU := {"INK": "INK", "DIM": "SOFT", "ACCENT": "ACCENT", "WARN": "WARN"}

var _rules: Script
var _base: Font
var _fonts := {}
var _fonts_before := []
var _tag := {}


## `consent_rules`: the script of consent.gd.
func _init(consent_rules: Script) -> void:
	_rules = consent_rules
	var ts := TextServerManager.get_primary_interface()
	_tag = {weight = ts.name_to_tag("wght"), size = ts.name_to_tag("opsz")}
	var menu = load(MENU) if ResourceLoader.exists(MENU) else null
	if menu is Script:
		for theirs in FROM_MENU:
			var colour = menu.get(theirs)
			if colour is Color and colour.a > 0.5:
				set(FROM_MENU[theirs], Color(colour, 1.0))


func px(size: float) -> int:
	return roundi(size)


## Takes the font of one of the game's own controls. Without one, a system font is used.
func use_font(font: Font) -> void:
	while font is FontVariation and font.base_font != null:
		font = font.base_font
	if font == _base:
		return
	_base = font
	# What is on the screen already takes the new one too. It still measures itself with the old one for a moment.
	for key in _fonts:
		_fonts_before.append(_fonts[key].base_font)
		_fill(_fonts[key], key[0])


func font(weight := 450, spacing := 0) -> Font:
	var key := [weight, spacing]
	if not _fonts.has(key):
		var made := FontVariation.new()
		_fill(made, weight)
		made.spacing_glyph = spacing
		_fonts[key] = made
	return _fonts[key]


func _fill(made: FontVariation, weight: int) -> void:
	if _base != null and not _base is SystemFont:
		made.base_font = _base
		made.variation_opentype = {_tag.weight: weight, _tag.size: 20}
	else:
		var system := SystemFont.new()
		system.font_names = ["Inter", "Segoe UI", "Helvetica Neue", "Noto Sans"]
		system.font_weight = weight
		made.base_font = system
		made.variation_opentype = {}


## Makes text from others fit to show, by the same rules as the question about mods: one line, nothing invisible,
## nothing that turns words around, never endless.
func plain(text: Variant, most := 600) -> String:
	return _rules.plain(text, most)


func label(text: Variant, size := 15, colour := INK, weight := 450, spacing := 0) -> Label:
	var made := Label.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.text = plain(text)
	made.add_theme_font_override("font", font(weight, spacing))
	made.add_theme_font_size_override("font_size", px(size))
	made.add_theme_color_override("font_color", colour)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


## A label that wraps, and ends in "..." after `lines` lines.
func paragraph(text: Variant, lines: int, size := 15, colour := INK, weight := 450) -> Label:
	var made := label(text, size, colour, weight)
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	made.max_lines_visible = lines
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return made


func heading(text: String, colour := FAINT) -> Label:
	var made := label(text, 13, colour, 600, 2)
	made.uppercase = true
	return made


func gap(height := 0.0, width := 0.0) -> Control:
	var made := Control.new()
	made.custom_minimum_size = Vector2(width, height)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


func rule() -> ColorRect:
	var made := ColorRect.new()
	made.color = LINE
	# In a small window everything is drawn smaller, and a line of 1 would fall between two pixels.
	made.custom_minimum_size.y = 2
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


func column(space := 0) -> VBoxContainer:
	var made := VBoxContainer.new()
	made.add_theme_constant_override("separation", space)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


func row(space := 0) -> HBoxContainer:
	var made := HBoxContainer.new()
	made.add_theme_constant_override("separation", space)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


## Like `row`, but what doesn't fit goes on in the next line: for small buttons, whose words can be long.
func flow(space := 6) -> HFlowContainer:
	var made := HFlowContainer.new()
	made.add_theme_constant_override("h_separation", space)
	made.add_theme_constant_override("v_separation", space)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


static func box(fill: Color, left := 16.0, top := 9.0) -> StyleBoxFlat:
	var made := StyleBoxFlat.new()
	made.bg_color = fill
	made.set_corner_radius_all(2)
	made.content_margin_left = left
	made.content_margin_right = left
	made.content_margin_top = top
	made.content_margin_bottom = top
	return made


## `main` is for the one button that people most likely want.
func button(text: String, main := false) -> Button:
	var made := Button.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.text = text.to_upper()
	made.add_theme_font_override("font", font(650 if main else 580, 1))
	made.add_theme_font_size_override("font_size", px(15))
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		made.add_theme_color_override(state, ON_ACCENT if main else INK)
	made.add_theme_color_override("font_disabled_color", FAINT)
	var fill := ACCENT if main else Color(1, 1, 1, 0.07)
	var plain_box := box(fill, 24, 12)
	var lit := box(fill.lightened(0.18) if main else Color(1, 1, 1, 0.13), 24, 12)
	var off := box(Color(1, 1, 1, 0.04), 24, 12)
	for b in [plain_box, lit, off]:
		b.set_border_width_all(1)
		b.border_color = Color(1, 1, 1, 0.14)
	made.add_theme_stylebox_override("normal", plain_box)
	made.add_theme_stylebox_override("hover", lit)
	made.add_theme_stylebox_override("pressed", lit)
	made.add_theme_stylebox_override("disabled", off)
	# Drawn on top of the others, so it is only a frame.
	var ring := box(Color.TRANSPARENT, 24, 12)
	ring.set_border_width_all(2)
	ring.set_expand_margin_all(3)
	ring.border_color = INK if main else ACCENT
	made.add_theme_stylebox_override("focus", ring)
	return made


## A line to write in.
func field(hint: String, most: int) -> LineEdit:
	var made := LineEdit.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.placeholder_text = hint
	made.max_length = most
	made.context_menu_enabled = false
	made.add_theme_font_override("font", font())
	made.add_theme_font_size_override("font_size", px(16))
	made.add_theme_color_override("font_color", INK)
	made.add_theme_color_override("font_placeholder_color", FAINT)
	made.add_theme_stylebox_override("normal", box(Color(1, 1, 1, 0.06), 14, 11))
	var focus: StyleBoxFlat = box(Color.TRANSPARENT, 14, 11)
	focus.set_border_width_all(1)
	focus.border_color = ACCENT
	made.add_theme_stylebox_override("focus", focus)
	return made


## A dark sheet with one cut corner. `mark` colours the short line at its top.
func pane(padding := 20.0, mark := Color.TRANSPARENT, fill := Color.TRANSPARENT) -> PanelContainer:
	var made := Pane.new()
	made.mark = mark
	made.fill = GLASS if fill == Color.TRANSPARENT else fill
	var empty := StyleBoxEmpty.new()
	empty.set_content_margin_all(padding)
	made.add_theme_stylebox_override("panel", empty)
	return made


class Pane extends PanelContainer:
	var cut := 14.0
	var mark := Color.TRANSPARENT:
		set(value):
			mark = value
			queue_redraw()
	var fill := Color.BLACK
	var edge := Color(1, 1, 1, 0.13)
	## A thin line along the lower edge, from 1 (full) to 0. Shows how much time is left.
	var left := 0.0:
		set(value):
			left = value
			queue_redraw()
	var left_colour := Color.WHITE

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var shape := PackedVector2Array([Vector2.ZERO, Vector2(w - cut, 0), Vector2(w, cut), Vector2(w, h), Vector2(0, h)])
		draw_colored_polygon(shape, fill)
		shape.append(Vector2.ZERO)
		draw_polyline(shape, edge, 1.0, true)
		if mark.a > 0.0:
			draw_rect(Rect2(0, 0, 44, 2), mark)
		if left > 0.0:
			draw_rect(Rect2(0, h - 2, w * left, 2), left_colour)


static func clock(seconds: float) -> String:
	var whole := maxi(ceili(seconds), 0)
	if whole >= 3600:
		return "%d:%02d:%02d" % [whole / 3600, whole / 60 % 60, whole % 60]
	return "%d:%02d" % [whole / 60, whole % 60]


## Darkens what lies behind.
func shade(strength := 0.86) -> ColorRect:
	var made := ColorRect.new()
	made.color = Color(0.012, 0.022, 0.036, strength)
	made.set_anchors_preset(Control.PRESET_FULL_RECT)
	return made


## The column in which a whole page stands, with the same edges everywhere.
func page_column() -> VBoxContainer:
	var made := column()
	made.set_anchors_preset(Control.PRESET_FULL_RECT)
	made.offset_left = EDGE
	made.offset_right = -EDGE
	made.offset_top = 44
	made.offset_bottom = -34
	return made


## What stands in the place of a list when there is nothing to show: what is the case, and what to do.
## Buttons and more can be added below.
func empty(title: String, text := "") -> VBoxContainer:
	var made := column(8)
	made.alignment = BoxContainer.ALIGNMENT_CENTER
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for w in [[title, 2, 22, INK, 640], [text, 6, 15, SOFT, 450]]:
		if w[0] != "":
			var l := paragraph(w[0], w[1], w[2], w[3], w[4])
			l.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			l.custom_minimum_size.x = 460
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			made.add_child(l)
	return made


## A place that scrolls, with a thin bar.
func scroll() -> ScrollContainer:
	var made := ScrollContainer.new()
	made.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	made.size_flags_vertical = Control.SIZE_EXPAND_FILL
	made.follow_focus = true
	var bar := made.get_v_scroll_bar()
	for x in [["scroll", Color(1, 1, 1, 0.04)], ["scroll_focus", Color(1, 1, 1, 0.04)], ["grabber", Color(1, 1, 1, 0.24)], ["grabber_highlight", Color(1, 1, 1, 0.4)], ["grabber_pressed", ACCENT]]:
		var b := box(x[1], 8, 0)
		# Its left part stays empty, so that no text touches the bar.
		b.border_width_left = 10
		b.border_color = Color.TRANSPARENT
		bar.add_theme_stylebox_override(x[0], b)
	return made


## A row of a list: a button that others fill. `choose_row` marks the one that is chosen, also while the focus
## is elsewhere. `high` is for the usual size of text. `edge` is for one that matters without being chosen.
func list_row(high := 62.0) -> Button:
	var made := Button.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.custom_minimum_size.y = high
	made.clip_contents = true
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ring := box(Color.TRANSPARENT)
	ring.set_border_width_all(1)
	ring.border_color = ACCENT
	made.add_theme_stylebox_override("focus", ring)
	choose_row(made, false)
	return made


func choose_row(made: Button, yes: bool, edge := Color.TRANSPARENT) -> void:
	if yes and edge.a == 0.0:
		edge = ACCENT
	for x in [["normal", 0.03], ["hover", 0.07], ["pressed", 0.1], ["disabled", 0.02]]:
		var b := box(Color(ACCENT, 0.13 + x[1] * 0.6) if yes else Color(1, 1, 1, x[1]))
		b.border_width_left = 3 if edge.a > 0.0 else 0
		b.border_color = edge
		made.add_theme_stylebox_override(x[0], b)


## The two lines of most rows, one above the other, each cut where the row ends.
func two_lines(title: String, under: String, tone := FAINT) -> VBoxContainer:
	var made := column(1)
	made.alignment = BoxContainer.ALIGNMENT_CENTER
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for l in [label(title, 19, INK, 560), label(under, 13, tone, 480)]:
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		made.add_child(l)
	return made


## The heading of a group in a list.
func group(text: String) -> Label:
	var made := heading(text, ACCENT.lerp(FAINT, 0.35))
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return made


## A small button for one of several choices. The chosen one has a tick, so nobody has to tell it by its colour.
func chip(text: String, on := false) -> Button:
	var made := button(("✓  " if on else "") + text)
	made.add_theme_font_size_override("font_size", px(13))
	light_chip(made, on)
	return made


func light_chip(made: Button, on: bool) -> void:
	for x in [["normal", 0.0], ["hover", 0.08], ["pressed", 0.12], ["hover_pressed", 0.12]]:
		var b := box(Color(ACCENT, 0.2 + x[1]) if on else Color(1, 1, 1, 0.06 + x[1]), 12, 7)
		b.set_border_width_all(1)
		b.border_color = Color(ACCENT, 0.7) if on else Color(1, 1, 1, 0.1)
		made.add_theme_stylebox_override(x[0], b)


## Something that is said in a page and doesn't belong to its list: a bar at the left in the colour of how much it matters.
func told(tone := ACCENT) -> PanelContainer:
	var made := PanelContainer.new()
	var back := box(Color(tone, 0.09), 16, 11)
	back.border_width_left = 3
	back.border_color = tone
	made.add_theme_stylebox_override("panel", back)
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return made


## Which keys do what, for the foot of a page.
func keys(text: String) -> Label:
	var made := paragraph(text, 2, 13, FAINT, 500)
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return made


# --- For settings ---------------------------------------------------------------------------------------

## A line with a name at the left and `what` at the right. `note` is a small line below the name.
func setting(text: String, what: Control, note := "") -> HBoxContainer:
	var made := row(16)
	var left := column(1)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.7
	left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.add_child(paragraph(text, 1, 15, INK, 520))
	if note != "":
		left.add_child(paragraph(note, 3, 12, FAINT))
	made.add_child(left)
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	what.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.add_child(what)
	return made


## Small buttons of which one is chosen. `all`: [[value, text], ...]. Picking one marks it and calls `picked(value)`.
## `choose_of` marks another one later without calling anything.
func choice(all: Array, now: Variant, picked: Callable) -> HFlowContainer:
	var made := flow()
	for one: Array in all:
		var b := chip(str(one[1]), typeof(one[0]) == typeof(now) and one[0] == now)
		b.set_meta("value", one[0])
		b.set_meta("text", str(one[1]))
		b.pressed.connect(func() -> void:
			choose_of(made, one[0])
			picked.call(one[0]))
		made.add_child(b)
	return made


func choose_of(made: HFlowContainer, now: Variant) -> void:
	for b in made.get_children():
		if b is Button and b.has_meta("value"):
			var on: bool = typeof(b.get_meta("value")) == typeof(now) and b.get_meta("value") == now
			b.text = (("✓  " if on else "") + str(b.get_meta("text"))).to_upper()
			light_chip(b, on)


## On or off. `picked(bool)`.
func toggle(on: bool, picked: Callable, yes := "On", no := "Off") -> HFlowContainer:
	return choice([[true, yes], [false, no]], on, picked)


## A field for a whole number. `done(int)` comes with Enter and when the field is left, always between `least` and
## `most`. What isn't a number goes back to what was there.
func number_field(now: int, least: int, most: int, done: Callable) -> LineEdit:
	var made := field("", str(most).length() + 1)
	made.text = str(now)
	made.custom_minimum_size.x = 110
	made.set_meta("value", now)
	var take := func(_text := "") -> void:
		var typed := made.text.strip_edges()
		if typed.is_valid_int():
			var is_now := clampi(typed.to_int(), least, most)
			if is_now != int(made.get_meta("value")):
				made.set_meta("value", is_now)
				done.call(is_now)
		made.text = str(made.get_meta("value"))
	made.text_submitted.connect(take)
	made.focus_exited.connect(take)
	return made
