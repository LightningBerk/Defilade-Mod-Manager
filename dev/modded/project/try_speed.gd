extends RefCounted
# What our scripts cost in a frame, without drawing. Made-up game, this computer: only good for comparing.

const WORLD := preload("res://world.gd")
var t: Node


func run(main: Node) -> void:
	t = main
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
	# With and without us at the same place, because the made-up Steam costs something, too.
	t.hub.process_mode = Node.PROCESS_MODE_DISABLED
	var bare: float = await _cost()
	t.hub.process_mode = Node.PROCESS_MODE_INHERIT
	var ms: float = await _cost() - bare
	print("      %s: %.3f ms a frame" % [where, ms])
	t.ok("%s: less than %.1f ms" % [where, most], ms < most)


func _cost() -> float:
	var all := []
	for n in 150:
		await t.get_tree().process_frame
		all.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	all.sort()
	return all[all.size() / 2]
