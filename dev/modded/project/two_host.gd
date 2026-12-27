extends RefCounted
# The other copy in try_two: has a lobby of its own and starts as soon as somebody is there and ready.


func run(t: Node) -> void:
	t.set_mods(preload("res://world.gd").mods([1, 2, 3]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	t.hub.line.open({"title": "Ivo's evening", "public": true, "password": "", "words": {}})
	await t.until(func(): return t.me.lobby.members.size() == 2 and t.me.lobby.can_start() == "", 60.0)
	await t.wait(0.5)
	t.me.lobby.start()
	await t.wait(60.0)
