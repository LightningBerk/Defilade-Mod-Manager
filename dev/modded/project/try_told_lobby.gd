extends RefCounted
# Whether a real lobby of ours says the right things about its mods while they and its owner change.

const WORLD := preload("res://world.gd")

func run(t: Node) -> void:
	var hub = t.hub
	var told = hub.told
	var bo: Node = t.robot("Bo")
	t.set_mods(WORLD.mods([0, 1]))
	hub.line.open({"title": "Tanks only", "public": true, "password": "", "words": {}})
	t.ok("a lobby opens", await t.until(func(): return hub.line.number() != 0))
	var id: int = hub.line.number()
	var seen := func() -> Dictionary: return told.read(func(key): return bo.link.lobby_data(id, key))
	var names := func() -> Array: return seen.call().mods.map(func(m): return m.id)
	bo.link.ask_lobbies("x", [["str", "game", "dmm_modded"]], func(_l): pass)
	t.ok("whoever only looks for lobbies reads its mods", await t.until(func(): return names.call() == ["warhammer", "gore"], 3), str(names.call()))
	t.ok("just as they are here", seen.call().mods == WORLD.mods([0, 1]) and seen.call().loader == "1.3.2")
	bo.lobby.join(id)
	await t.until(func(): return bo.lobby.lobby == id)
	t.set_mods(WORLD.mods([0]))
	await t.wait(0.3)
	t.set_mods(WORLD.mods([0, 4, 8]))
	t.ok("a new mod is told", await t.until(func(): return names.call() == ["warhammer", "bigger_squads", "my_own"], 4), str(names.call()))
	bo.link.set_lobby_data(id, "mm_mods", "[]")
	await t.wait(0.7)
	t.ok("nobody else can write there", names.call().size() == 3)
	hub.line.leave()
	t.ok("after leaving, what the last owner said stands", await t.until(func(): return hub.line.number() == 0) and names.call().size() == 3)

	# The other way round: Bo's lobby, and then Bo goes.
	bo.lobby.leave()
	await t.until(func(): return bo.lobby.lobby == 0)
	bo.open_modded(WORLD.texts("Bo's", WORLD.mods([5, 6])))
	await t.until(func(): return bo.lobby.lobby != 0)
	var his: int = bo.lobby.lobby
	hub.line.join(his)
	await t.until(func(): return hub.line.number() == his)
	await t.wait(1.5)
	var here := func() -> Array: return told.read(func(key): return t.me.link.lobby_data(his, key)).mods.map(func(m): return m.id)
	t.ok("a guest changes nothing", here.call() == ["winter", "tank_pack"])
	bo.lobby.leave()
	t.ok("the new owner's mods take the place of the old ones", await t.until(func(): return hub.line.i_am_owner() and here.call() == ["warhammer", "bigger_squads", "my_own"], 6), str(here.call()))
