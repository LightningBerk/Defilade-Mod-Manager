extends RefCounted
# What our scripts cost in a frame, without drawing. Made-up game, this computer: only good for comparing.

const WORLD := preload("res://world.gd")
var t: Node
var clock := Clock.new()


## Two nodes, one before and one after all others in a frame. Between them lies what all scripts take.
class Clock extends Node:
	var began := 0
	var took := 0.0
	var _last := Node.new()
	func _ready() -> void:
		process_priority = -100000
		_last.process_priority = 100000
		_last.set_script(load("res://speed_end.gd"))
		_last.clock = self
		add_child(_last)
	func _process(_seconds: float) -> void:
		began = Time.get_ticks_usec()


func run(main: Node) -> void:
	t = main
	t.add_child(clock)
	t.set_mods(WORLD.mods([1, 2, 4]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await _tell("at the menu", 0.3)
	WORLD.many(t.me.steam, 100)
	await t.press("Modded multiplayer")
	await t.wait(1.5)
	await _tell("the list with 100 lobbies", 2.0)
	t.hub.line.open({"title": "x", "public": true, "password": "", "words": {}})
	await t.until(func(): return t.hub.window.page == "room")
	await t.wait(1.0)
	await _tell("in the room", 1.0)
	await t.press("Start")
	await t.until(func(): return t.game.net_game.in_match())
	await t.wait(0.5)
	await _tell("in a match", 0.2)


func _tell(where: String, most: float) -> void:
	# With and without us in turns, because the made-up Steam and other programs cost something, too.
	var with := []
	var bare := []
	for turn in 10:
		for on in [false, true]:
			t.hub.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
			await t.get_tree().process_frame
			await t.get_tree().process_frame
			for n in 20:
				await t.get_tree().process_frame
				(with if on else bare).append(clock.took)
	with.sort()
	bare.sort()
	var ms: float = with[100] - bare[100]
	print("      %s: %.3f ms a frame in the middle, %.1f ms in the slowest of 20" % [where, ms, with[190] - bare[190]])
	t.ok("%s: less than %.1f ms" % [where, most], ms < most)
