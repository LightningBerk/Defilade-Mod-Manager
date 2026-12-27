extends CanvasLayer
# Stands in for the game's main menu: where things are and what our button has to find, drawn by us. As in the game,
# MULTIPLAYER opens a page of its own, and that page comes back by itself when the menu opens while a lobby is there.

const ROWS := ["SINGLE PLAYER", "CAMPAIGN", "MULTIPLAYER", "REPLAYS", "WORKSHOP", "WIKI", "OPTIONS", "CREDITS", "QUIT"]
const SMALL := ["CREDITS", "QUIT"]
const LEFT := 72.0
const TOP := 286.0

var game: Node
var _buttons: Array[Button] = []
var _focus := 0
var _lobby_btn: Button
var _page: VBoxContainer
var _own: Label

func _ready() -> void:
	layer = 50
	var ground := ColorRect.new()
	ground.color = Color(0.1, 0.115, 0.13)
	ground.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(ground)
	var title := Label.new()
	title.text = "MADE-UP GAME"
	title.add_theme_font_size_override("font_size", 56)
	title.position = Vector2(LEFT, 110)
	add_child(title)
	_page = VBoxContainer.new()
	_page.position = Vector2(LEFT, TOP)
	_page.add_theme_constant_override("separation", 0)
	add_child(_page)
	for row in ROWS:
		_add(row)
	_lobby_btn = _buttons[ROWS.find("MULTIPLAYER")]
	_lobby_btn.pressed.connect(_show_own)
	_own = Label.new()
	_own.position = Vector2(LEFT, 45)
	_own.add_theme_font_size_override("font_size", 21)
	_own.hide()
	add_child(_own)
	_place_hint()
	if game != null and game.lobby != null and game.lobby.lobby != 0 and game.opens_own_page:
		game.own_page_opened += 1
		_show_own()
	else:
		_buttons[0].grab_focus.call_deferred()

func _add(text: String) -> void:
	var made := Button.new()
	made.text = text
	made.flat = true
	made.alignment = HORIZONTAL_ALIGNMENT_LEFT
	made.custom_minimum_size.x = 380
	made.add_theme_font_size_override("font_size", 17 if text in SMALL else 21)
	made.add_theme_color_override("font_color", Color(0.74, 0.77, 0.8))
	for state in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(1, 1, 1, {"hover": 0.05, "focus": 0.07}.get(state, 0.0))
		box.content_margin_left = 14
		box.content_margin_top = 7 if text in SMALL else 9
		box.content_margin_bottom = box.content_margin_top
		box.border_width_left = 2 if state == "focus" else 0
		box.border_color = Color(0.87, 0.73, 0.44)
		made.add_theme_stylebox_override(state, box)
	made.focus_entered.connect(func() -> void: _focus = _buttons.find(made))
	made.mouse_entered.connect(made.grab_focus)
	_page.add_child(made)
	_buttons.append(made)

func _show_own() -> void:
	_page.hide()
	_own.text = "THE GAME'S OWN MULTIPLAYER PAGE\nEsc: back"
	_own.show()
	if game != null and game.lobby != null:
		game.lobby.listing = game.lobby.lobby == 0

func _hide_own() -> void:
	_own.hide()
	_page.show()
	_buttons[_focus].grab_focus()

func shows_own() -> bool:
	return visible and _own.visible

func _place_hint() -> void:
	pass

func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed:
		return
	if event.keycode in [KEY_UP, KEY_DOWN] and _page.visible:
		_focus = wrapi(_focus + (1 if event.keycode == KEY_DOWN else -1), 0, _buttons.size())
		_buttons[_focus].grab_focus()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE and _own.visible:
		_hide_own()
