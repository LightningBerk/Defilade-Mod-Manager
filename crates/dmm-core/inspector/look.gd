extends RefCounted
# Colours, type and shapes of the mod inspector, the same as in The Scenario Box, our other mod.
#
# Names and texts come from other people's mods. They only ever go into a Label made here, never into
# a RichTextLabel, whose tags can load files.

const INK := Color(0.94, 0.95, 0.96)
const SOFT := Color(0.76, 0.79, 0.82)
const FAINT := Color(0.58, 0.62, 0.66)
# Only for what can be pressed or is chosen.
const ACCENT := Color(0.435, 0.69, 1.0)
const ON_ACCENT := Color(0.043, 0.102, 0.173)
const WARN := Color(0.95, 0.66, 0.36)
const GOOD := Color(0.55, 0.8, 0.6)
const VIOLET := Color(0.72, 0.61, 1.0)
const LINE := Color(1, 1, 1, 0.12)
const GLASS := Color(0.027, 0.039, 0.059, 0.94)

# Sizes are for a window 900 high.
var big := 1.0
var _base: Font
var _engines: Font                  # Godot's own, which nobody chose. Mods can put another in its place later
var _fonts := {}
var _weight := 0

func _init() -> void:
	_weight = TextServerManager.get_primary_interface().name_to_tag("wght")
	_engines = ThemeDB.fallback_font

func px(size: float) -> int:
	return roundi(size * big)

# The one in which the game writes the most at the moment, so that the page fits in, also if a mod gave the
# game another. Otherwise the system's.
func borrow_font(from: Node) -> void:
	var votes := {}
	var todo: Array[Node] = [from]
	var looked := 0
	while looked < todo.size() and looked < 4000:
		var node := todo[looked]
		looked += 1
		if node is Label or node is Button:
			var used: Font = node.get_theme_font("font")
			while used is FontVariation and used.base_font != null:
				used = used.base_font
			if used is FontFile and used != _engines:
				votes[used] = votes.get(used, 0) + 1
		todo.append_array(node.get_children())
	var found: Font = null
	for used in votes:
		if found == null or votes[used] > votes[found]:
			found = used
	if found != _base:
		_base = found
		_fonts.clear()

func font(weight := 450) -> Font:
	if not _fonts.has(weight):
		var made := FontVariation.new()
		if _base != null:
			made.base_font = _base
			made.variation_opentype = {_weight: weight}
		else:
			var system := SystemFont.new()
			system.font_names = ["Inter", "Segoe UI", "Helvetica Neue", "Noto Sans"]
			system.font_weight = weight
			made.base_font = system
		_fonts[weight] = made
	return _fonts[weight]

# Without invisible characters that could hide or reorder words, and never endless.
static func plain(text: Variant, most := 1200) -> String:
	var out := ""
	for c in str(text).left(most):
		var u := c.unicode_at(0)
		if u == 10:
			out += "\n"
		elif u == 9:
			out += " "
		elif u < 32 or (u >= 0x7f and u < 0xa0) or u in [0xad, 0x34f, 0x61c, 0x115f, 0x1160, 0x180e, 0x3164, 0xfeff, 0xffa0] \
				or (u >= 0x200b and u <= 0x200f) or (u >= 0x2028 and u <= 0x202e) or (u >= 0x2060 and u <= 0x206f) or u >= 0xe0000:
			continue
		else:
			out += c
	return out.strip_edges()

func label(text: Variant, size := 15.0, colour := INK, weight := 450) -> Label:
	var made := Label.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.text = plain(text)
	made.add_theme_font_override("font", font(weight))
	made.add_theme_font_size_override("font_size", px(size))
	made.add_theme_color_override("font_color", colour)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

# On one line, and cut with "…" where it gets too narrow.
func line(text: Variant, size := 15.0, colour := INK, weight := 450) -> Label:
	var made := label(str(text).replace("\n", " "), size, colour, weight)
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return made

func paragraph(text: Variant, size := 15.0, colour := INK, lines := 12, weight := 450) -> Label:
	var made := label(text, size, colour, weight)
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	made.max_lines_visible = lines
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return made

func column(space := 0.0) -> VBoxContainer:
	var made := VBoxContainer.new()
	made.add_theme_constant_override("separation", px(space))
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

func row(space := 0.0) -> HBoxContainer:
	var made := HBoxContainer.new()
	made.add_theme_constant_override("separation", px(space))
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

func flow(space := 8.0) -> HFlowContainer:
	var made := HFlowContainer.new()
	made.add_theme_constant_override("h_separation", px(space))
	made.add_theme_constant_override("v_separation", px(space))
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

func gap(width := 0.0, height := 0.0) -> Control:
	var made := Control.new()
	made.custom_minimum_size = Vector2(px(width), px(height))
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

func push() -> Control:
	var made := gap()
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return made

func rule(upright := false, colour := LINE) -> ColorRect:
	var made := ColorRect.new()
	made.color = colour
	made.custom_minimum_size = Vector2(1, 0) if upright else Vector2(0, 1)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

func margin(inside: Control, left: float, top: float, right := -1.0, bottom := -1.0) -> MarginContainer:
	var made := MarginContainer.new()
	var all := {"left": left, "top": top, "right": right if right >= 0 else left, "bottom": bottom if bottom >= 0 else top}
	for side in all:
		made.add_theme_constant_override("margin_" + side, px(all[side]))
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.add_child(inside)
	return made

func box(fill: Color, side := 16.0, top := 9.0, edge := Color.TRANSPARENT) -> StyleBoxFlat:
	var made := StyleBoxFlat.new()
	made.bg_color = fill
	made.content_margin_left = px(side)
	made.content_margin_right = px(side)
	made.content_margin_top = px(top)
	made.content_margin_bottom = px(top)
	if edge.a > 0.0:
		made.set_border_width_all(1)
		made.border_color = edge
	return made

# `main` is for the one button that people most likely want, `chosen` for the tab that shows.
func button(text: String, main := false, chosen := false) -> Button:
	var made := Button.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.text = plain(text)
	made.add_theme_font_override("font", font(600))
	made.add_theme_font_size_override("font_size", px(15))
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		made.add_theme_color_override(state, ON_ACCENT if main else INK)
	made.add_theme_color_override("font_disabled_color", FAINT)
	var fill := ACCENT if main else Color(ACCENT, 0.28) if chosen else Color(1, 1, 1, 0.06)
	var edge := ACCENT if chosen or main else Color(1, 1, 1, 0.24)
	made.add_theme_stylebox_override("normal", box(fill, 18, 10, edge))
	made.add_theme_stylebox_override("hover", box(fill.lightened(0.15) if main else Color(1, 1, 1, 0.13), 18, 10, edge))
	made.add_theme_stylebox_override("pressed", box(fill.lightened(0.15) if main else Color(1, 1, 1, 0.13), 18, 10, edge))
	made.add_theme_stylebox_override("disabled", box(Color(1, 1, 1, 0.03), 18, 10, LINE))
	made.add_theme_stylebox_override("focus", ring())
	return made

# Words that can be pressed, in the middle of others.
func link(text: String) -> Button:
	var made := Button.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.text = plain(text, 120)
	made.flat = true
	made.add_theme_font_override("font", font(550))
	made.add_theme_font_size_override("font_size", px(14))
	for state in ["font_color", "font_focus_color", "font_pressed_color"]:
		made.add_theme_color_override(state, ACCENT)
	made.add_theme_color_override("font_hover_color", ACCENT.lightened(0.35))
	for state in ["normal", "hover", "pressed", "disabled"]:
		made.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	made.add_theme_stylebox_override("focus", ring())
	made.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return made

# Around whatever the keyboard is at.
func ring() -> StyleBoxFlat:
	var made := box(Color.TRANSPARENT, 0, 0, ACCENT.lightened(0.3))
	made.draw_center = false
	made.set_border_width_all(2)
	made.set_expand_margin_all(px(2))
	return made

func field(text: String, hint := "", most := 500) -> LineEdit:
	var made := LineEdit.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.placeholder_text = hint
	made.max_length = most
	made.text = text
	made.context_menu_enabled = false
	made.add_theme_font_override("font", font())
	made.add_theme_font_size_override("font_size", px(15))
	made.add_theme_color_override("font_color", INK)
	made.add_theme_color_override("font_placeholder_color", FAINT)
	made.add_theme_color_override("font_uneditable_color", FAINT)
	made.add_theme_stylebox_override("normal", box(Color(1, 1, 1, 0.05), 12, 8, Color(1, 1, 1, 0.3)))
	made.add_theme_stylebox_override("read_only", box(Color.TRANSPARENT, 12, 8, LINE))
	made.add_theme_stylebox_override("focus", ring())
	return made

func choice(options: Array, chosen: int) -> OptionButton:
	var made := OptionButton.new()
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	for option in options.slice(0, 200):
		made.add_item(plain(option, 80))
	made.select(chosen)
	made.fit_to_longest_item = false
	made.clip_text = true
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	made.add_theme_font_override("font", font())
	made.add_theme_font_size_override("font_size", px(15))
	made.add_theme_color_override("font_color", INK)
	for state in ["normal", "hover", "pressed"]:
		made.add_theme_stylebox_override(state, box(Color(1, 1, 1, 0.12 if state == "hover" else 0.05), 12, 8, Color(1, 1, 1, 0.3)))
	made.add_theme_stylebox_override("focus", ring())
	var list := made.get_popup()
	list.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	list.add_theme_font_override("font", font())
	list.add_theme_font_size_override("font_size", px(15))
	list.add_theme_stylebox_override("panel", box(Color(0.05, 0.07, 0.1, 1), 8, 8, Color(1, 1, 1, 0.3)))
	return made

func scroll(inside: Control) -> ScrollContainer:
	var made := ScrollContainer.new()
	made.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	made.follow_focus = true
	made.size_flags_vertical = Control.SIZE_EXPAND_FILL
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.add_child(inside)
	return made

func pane(fill := GLASS) -> PanelContainer:
	var made := Pane.new()
	made.fill = fill
	made.cut = px(14)
	made.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	return made

# A dark sheet with one corner cut off.
class Pane extends PanelContainer:
	var cut := 14.0
	var fill := GLASS

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _draw() -> void:
		var shape := PackedVector2Array([Vector2.ZERO, Vector2(size.x - cut, 0), Vector2(size.x, cut), size, Vector2(0, size.y)])
		draw_colored_polygon(shape, fill)
		shape.append(Vector2.ZERO)
		draw_polyline(shape, LINE, 1.0, true)

func switch(on: bool, what: String) -> Switch:
	var made := Switch.new()
	made.on = on
	made.toggle_mode = false
	made.tooltip_text = plain(what, 200)
	made.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	made.custom_minimum_size = Vector2(px(46), px(24))
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for state in ["normal", "hover", "pressed", "disabled"]:
		made.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	made.add_theme_stylebox_override("focus", ring())
	return made

class Switch extends Button:
	var on := false:
		set(value):
			on = value
			queue_redraw()

	func _draw() -> void:
		var r := size.y * 0.5
		var back := StyleBoxFlat.new()
		back.set_corner_radius_all(int(r))
		back.bg_color = ACCENT if on else Color(1, 1, 1, 0.04)
		if disabled:
			back.bg_color.a *= 0.55
		if not on:
			back.set_border_width_all(1)
			back.border_color = Color(1, 1, 1, 0.45)
		draw_style_box(back, Rect2(Vector2.ZERO, size))
		draw_circle(Vector2(size.x - r if on else r, r), r * 0.66, ON_ACCENT if on else SOFT, true, -1, true)

# A small sign: "warn", "info", "good", "online", "battle", "newer", "next", "before".
func mark(kind: String, colour: Color, side := 16.0) -> Control:
	var made := Sign.new()
	made.kind = kind
	made.colour = colour
	made.custom_minimum_size = Vector2(px(side), px(side))
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

class Sign extends Control:
	var kind := ""
	var colour := Color.WHITE

	func _draw() -> void:
		var s := minf(size.x, size.y)
		var at := func(x: float, y: float) -> Vector2: return Vector2(x, y) * s
		var w := maxf(s * 0.09, 1.2)
		match kind:
			"warn":
				draw_polyline([at.call(0.5, 0.1), at.call(0.95, 0.88), at.call(0.05, 0.88), at.call(0.5, 0.1), at.call(0.6, 0.27)], colour, w, true)
				draw_line(at.call(0.5, 0.38), at.call(0.5, 0.62), colour, w, true)
				draw_circle(at.call(0.5, 0.74), w * 0.65, colour, true, -1, true)
			"info":
				draw_arc(at.call(0.5, 0.5), s * 0.43, 0, TAU, 32, colour, w, true)
				draw_line(at.call(0.5, 0.46), at.call(0.5, 0.72), colour, w, true)
				draw_circle(at.call(0.5, 0.3), w * 0.65, colour, true, -1, true)
			"good":
				draw_polyline([at.call(0.12, 0.52), at.call(0.4, 0.8), at.call(0.9, 0.24)], colour, w * 1.2, true)
			"online":
				draw_arc(at.call(0.5, 0.5), s * 0.42, 0, TAU, 32, colour, w, true)
				draw_line(at.call(0.08, 0.5), at.call(0.92, 0.5), colour, w, true)
				var turned := PackedVector2Array()
				for i in 25:
					turned.append(at.call(0.5 + cos(TAU * i / 24.0) * 0.18, 0.5 + sin(TAU * i / 24.0) * 0.42))
				draw_polyline(turned, colour, w, true)
			"battle":
				draw_rect(Rect2(at.call(0.24, 0.24), at.call(0.52, 0.52)), colour, false, w, true)
				for i in [0.38, 0.62]:
					draw_line(at.call(i, 0.04), at.call(i, 0.24), colour, w, true)
					draw_line(at.call(i, 0.76), at.call(i, 0.96), colour, w, true)
					draw_line(at.call(0.04, i), at.call(0.24, i), colour, w, true)
					draw_line(at.call(0.76, i), at.call(0.96, i), colour, w, true)
			"newer":
				draw_line(at.call(0.5, 0.14), at.call(0.5, 0.88), colour, w, true)
				draw_polyline([at.call(0.2, 0.44), at.call(0.5, 0.14), at.call(0.8, 0.44)], colour, w, true)
			"next":
				draw_polyline([at.call(0.36, 0.18), at.call(0.68, 0.5), at.call(0.36, 0.82)], colour, w, true)
			"before":
				draw_polyline([at.call(0.64, 0.18), at.call(0.32, 0.5), at.call(0.64, 0.82)], colour, w, true)

# How a mod is limited. Dashed if nobody has said it.
func tag(about: String, text: String, sure: bool) -> Control:
	var made := Tag.new()
	made.colour = VIOLET if about == "battle" else ACCENT
	made.sure = sure
	made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	made.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.add_theme_stylebox_override("panel", box(Color.TRANSPARENT, 11, 4))
	var both := row(6)
	both.add_child(mark("battle" if about == "battle" else "online", made.colour, 13))
	both.add_child(label(text, 13, INK, 500))
	made.add_child(both)
	return made

class Tag extends PanelContainer:
	var colour := Color.WHITE
	var sure := true

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _draw() -> void:
		var r := size.y * 0.5 - 0.5
		var round := PackedVector2Array()
		for i in 17:
			round.append(Vector2(size.x - r - 0.5, r + 0.5) + Vector2.from_angle(-PI / 2 + PI * i / 16.0) * r)
		for i in 17:
			round.append(Vector2(r + 0.5, r + 0.5) + Vector2.from_angle(PI / 2 + PI * i / 16.0) * r)
		round.append(round[0])
		if sure:
			draw_polyline(round, colour, 1.0, true)
			return
		# Pieces of the same length all the way round.
		var done := 0.0
		for i in round.size() - 1:
			var way := round[i + 1] - round[i]
			var at := 0.0
			while at < way.length():
				var left := 4.0 - fmod(done, 4.0)
				var step := minf(left, way.length() - at)
				if int(done / 4.0) % 2 == 0:
					draw_line(round[i] + way.normalized() * at, round[i] + way.normalized() * (at + step), colour, 1.0, true)
				at += step + 0.001
				done += step + 0.001
