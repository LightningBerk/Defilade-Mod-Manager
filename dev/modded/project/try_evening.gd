extends RefCounted
# One lobby for a whole evening: match after match, with mods turned on and off in the room, during a match and in the
# moment it ends. First as the host, then as somebody else's guest. Asked each time: does somebody who searches read
# what runs here now, and does the room say what is true?

const WORLD := preload("res://world.gd")
# What runs in the match, and what runs when it ends.
const EVENING := [[[1, 2], [1, 2, 0]], [[1, 0, 6], [1]], [[], [3, 4]], [[0, 1, 2, 3, 4, 5, 6, 7], [2]]]
var t: Node
var watcher: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	watcher = t.robot("Watcher")
	await _as_host()
	await _as_guest()


## The ids that somebody outside of the lobby reads.
func told(id: int) -> Array:
	watcher.steam.requestLobbyData(id)
	var found: Dictionary = t.hub.told.read(func(key): return watcher.link.lobby_data(id, key))
	return found.mods.map(func(m): return m.id) if found.ok and found.more == 0 else ["?"]


func same(id: int, which: Array, seconds := 4.0) -> bool:
	var ids := WORLD.mods(which).map(func(m): return m.id)
	ids.sort()
	return await t.until(func():
		var now := told(id)
		now.sort()
		return now == ids, seconds)


func in_room() -> bool:
	return await t.until(func(): return t.hub.window.page == "room" and t.hub.window.visible and t.hub.line.phase() == "open", 6.0)


func tab() -> String:
	return t.text_of(t.button("Mods")).to_lower() if t.button("Mods") != null else ""


func tab_says(text: String) -> bool:
	return await t.until(func(): return tab() == text, 3.0)


func _as_host() -> void:
	t.hub.line.open({"title": "All evening", "public": true, "password": "", "words": {}})
	await t.until(func(): return t.hub.line.number() != 0)
	await in_room()
	var id: int = t.hub.line.number()
	var bo: Node = t.robot("Bo")
	bo.lobby.join(id)
	await t.until(func(): return bo.lobby.my_seat() != "")
	for n in EVENING.size():
		var which := "host, match %d: " % (n + 1)
		t.set_mods(WORLD.mods(EVENING[n][0]))
		t.ok(which + "others read the mods that were just turned on", await same(id, EVENING[n][0]), str(told(id)))
		t.ok(which + "nothing for us to sort out", await tab_says("mods"), tab())
		bo.lobby.set_ready(true)
		await t.until(func(): return t.hub.line.can_start() == "")
		t.ok(which + "START", await t.press("Start") and await t.until(func(): return t.game.net_game.in_match()))
		t.set_mods(WORLD.mods(EVENING[n][1]))
		if n % 2 == 0:
			t.ok(which + "a change during it is passed on, too", await same(id, EVENING[n][1]), str(told(id)))
		t.game.net_game.finish()
		t.ok(which + "back in the room", await in_room())
		t.ok(which + "and the lobby says what runs now", await same(id, EVENING[n][1]), str(told(id)))
		await t.press("Mods")
		var names := WORLD.mods(EVENING[n][1]).map(func(m): return m.name)
		t.ok(which + "as does the room", await t.until(func(): return names.all(func(name): return name in t.words())), t.words().right(300))
	await t.shot("evening-1-host")
	t.hub.line.leave()
	bo.lobby.leave()
	await t.until(func(): return t.me.lobby.lobby == 0)


func _as_guest() -> void:
	t.set_mods(WORLD.mods([1]))
	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Come in", WORLD.mods([1]), {"host": "Marta"}))
	await t.until(func(): return host.lobby.lobby != 0)
	var id: int = host.lobby.lobby
	await t.wait(0.3)
	t.hub.line.join(id)
	await in_room()
	# Bigger Squads (4) is needed by the host alone.
	# What the host has from the match on, what we have by its end, and what is left to do then.
	var rounds := [[[0, 1, 6], [1, 6], "mods (1 to sort out)"], [[0, 1, 6], [0, 1, 6], "mods"], [[], [0], "mods"], [[3, 4], [], "mods (1 to sort out)"]]
	for n in rounds.size():
		var which := "guest, match %d: " % (n + 1)
		t.hub.line.set_ready(true)
		await t.until(func(): return host.lobby.is_ready(t.me.number))
		host.lobby.start()
		host.lobby.ready_to_join_now()
		host.lobby.playing_now()
		t.ok(which + "in", await t.until(func(): return t.game.net_game.in_match() and not t.hub.window.visible))
		var texts := WORLD.texts("", WORLD.mods(rounds[n][0]))
		for key in ["mm_mods", "mm_n"]:
			host.link.set_lobby_data(id, key, texts[key])
		t.set_mods(WORLD.mods(rounds[n][1]))
		await t.wait(0.3)
		t.ok(which + "nothing of ours comes up over it", not t.hub.window.visible)
		host.lobby.reopen()
		t.ok(which + "back in the room", await in_room())
		t.ok(which + "which counts by what both have now", await tab_says(rounds[n][2]), tab())
	await t.press("Mods")
	await t.shot("evening-2-guest")
	t.hub.line.leave()
	t.ok("and out", await t.until(func(): return t.me.lobby.lobby == 0))
