extends RefCounted
# The other copy in try_two: comes in through its own window.
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(preload("res://world.gd").mods([1]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.press("Modded multiplayer")
	await t.until(func(): return not t.me.steam.all_lobbies().is_empty())
	t.hub.line.join(t.me.steam.all_lobbies()[0])
	await t.until(func(): return t.hub.window.page == "room")
	t.hub.line.say(preload("res://try_two.gd").TEXTS)
	await t.wait(0.5)
	await t.press("Ready")
	await t.until(func(): return t.game.net_game.in_match(), 60.0)
	_say("in")
	await t.until(func(): return not t.game.net_game.in_match() and t.hub.window.page == "room", 60.0)
	_say("again")
	await t.wait(60.0)


func _say(what: String) -> void:
	FileAccess.open(t.args.shared.path_join("said-" + what), FileAccess.WRITE).store_string("yes")
