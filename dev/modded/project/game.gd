extends Node
# Stands in for the game's main object: the menu, a match, and what mods ask for.

signal menu_opened

const MENU := preload("res://scripts/ui/tester_menu.gd")
var arena = null
var cfg = null
var match_over := false
var tester_menu = null
var net_game: Node
var lobby: Node
var opens_own_page := true                   # whether that comes up by itself once the menu is back
var own_page_opened := 0                     # how often the game showed its own lobby page by itself
var _menu_backdrop := true
var _menu_in_match := false

func open_menu() -> void:
	if is_instance_valid(tester_menu):
		tester_menu.queue_free()
	tester_menu = MENU.new()
	tester_menu.game = self
	add_child(tester_menu)
	_menu_backdrop = true
	menu_opened.emit()

func enter_match() -> void:
	if is_instance_valid(tester_menu):
		tester_menu.queue_free()
	tester_menu = null
	_menu_backdrop = false
	if arena == null:
		arena = Label.new()
		arena.text = "MADE-UP MATCH"
		arena.set_anchors_preset(Control.PRESET_CENTER)
		add_child(arena)

func leave_match() -> void:
	if arena != null:
		arena.queue_free()
	arena = null
	open_menu()
