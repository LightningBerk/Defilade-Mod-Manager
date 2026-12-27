extends RefCounted
# A lobby that says something else at every search, and one that changes in the moment in which the player joins.

const WORLD := preload("res://world.gd")
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([2]))
	var steam = t.me.steam
	var calm: int = WORLD.put(steam, "Always the same", WORLD.mods([2]), 1, {}, 4, 30)
	var restless: int = WORLD.put(steam, "Title 0", WORLD.mods([2]), 1, {}, 4, 60)
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.press("Modded multiplayer")
	await t.until(func(): return "Title 0" in t.words() and "Always the same" in t.words().replace("\n", " | "))
	var page = t.hub.window.page_of("browser")
	page._show_all()
	await t.wait(0.3)
	page._choose(restless)
	var faces := [
		{"mm_mods": "not json", "mm_n": "7"},
		{"map": "MADE UP SNOW", "kind": "FRONTLINES", "state": "playing"},
		{"mm": "99", "mm_title": "Title 2"},
		{"lock": "77", "seats": "", "places": "0"},
		WORLD.texts("Title 4", WORLD.mods(range(9))),
		{"mm_mods": "", "mm_n": "", "state": "", "fog": "x"},
		WORLD.texts("Title 6", []),
	]
	var lost := []
	var mixed := []
	for n in faces.size() * 2:
		var face: Dictionary = {"mm_title": "Title %d" % (n % faces.size())}.merged(faces[n % faces.size()], true)
		steam.alter(restless, func(l: Dictionary) -> void: l.data.merge(face, true))
		var title: String = face.mm_title
		page._look_now()
		if not await t.until(func(): return title in t.words(), 3.0):
			mixed.append("%s isn't shown" % title)
		if page._chosen != restless:
			lost.append(title)
		if page._shown.size() != 2 or page._list.get_child_count() != 2:
			mixed.append("%d lines at %s" % [page._list.get_child_count(), title])
	t.ok("whatever it says now is what the list shows", mixed.is_empty(), str(mixed))
	t.ok("and it stays the chosen one", lost.is_empty(), str(lost))
	# It goes away while it's chosen: Join may not lead into the other one.
	steam.alter(restless, func(l: Dictionary) -> void: l.data.game = "defilade")
	page._look_now()
	await t.until(func(): return page._shown.size() == 1)
	await t.wait(0.2)
	t.ok("gone from the list: nothing else is chosen for the player", page._chosen == 0 and page._shown[0].id == calm)
	page._join()
	await t.wait(0.4)
	t.ok("and Join leads nowhere", t.me.lobby.lobby == 0 and t.hub.window.page == "browser")

	# The list still says that both have the same mods, but the host has just added one.
	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Just changed", WORLD.mods([2])))
	await t.until(func(): return host.lobby.lobby != 0)
	await t.wait(0.3)
	page._look_now()
	await t.until(func(): return "Just changed" in t.words().replace("\n", " | "))
	page._choose(host.lobby.lobby)
	steam.alter(host.lobby.lobby, func(l: Dictionary) -> void: l.data.merge(WORLD.texts("Just changed", WORLD.mods([0, 2])), true))
	page._join()
	t.ok("joined with what the list knew", await t.until(func(): return t.hub.window.page == "room"))
	await t.wait(1.0)
	await t.shot("restless-room")
	var tab: Button = t.button("Mods (1 to sort out)")
	t.ok("the room says that a mod needs a look", tab != null)
	if tab != null:
		await t.click(tab)
		t.ok("and names it", await t.until(func(): return "Warhammer" in t.words(), 2.0))
