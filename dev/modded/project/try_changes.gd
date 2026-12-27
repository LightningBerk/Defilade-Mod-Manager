extends RefCounted
# A second player's way from the list into the room while mods change all the time, theirs and the host's. Only real
# presses and what Steam passes on: nobody hands a page its news here. What is asked each time: does the
# screen say what is true now, soon enough, without taking away what the player was at?

const WORLD := preload("res://world.gd")
const LONG := 14.0                           # the list asks Steam again after ten seconds
var t: Node
var host: Node
var id := 0


func run(main: Node) -> void:
	t = main
	i_have([1, 2, 4])
	host = t.robot("Marta")
	host.open_modded(WORLD.texts("Come in", WORLD.mods([1, 2, 4]), {"host": "Marta"}))
	await t.until(func(): return host.lobby.lobby != 0)
	id = host.lobby.lobby
	WORLD.put(t.me.steam, "Another one", WORLD.mods([0]), 1, {}, 4, 3)
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await _in_the_list()
	await _before_joining()
	await _in_the_room()
	await _new_host()
	await _gone()


func i_have(which: Array, off := []) -> void:
	t.companion._resting = {}
	for m in WORLD.mods(off):
		t.companion._resting[m.id] = m
	t.set_mods(WORLD.mods(which))


func host_has(which: Array) -> void:
	for key in ["mm_mods", "mm_n"]:
		host.link.set_lobby_data(id, key, WORLD.texts("", WORLD.mods(which))[key])


func shows(text: String, seconds := 2.0) -> bool:
	return await t.until(func(): return text.to_lower() in t.words().to_lower(), seconds)


## What the room's Mods tab lists. The chat and the line above the seats name mods, too, also those that were turned off.
func in_tab() -> String:
	return t.text_of(t.hub.window.page_of("room")._panels.mods_view)


func lists(text: String) -> bool:
	return await t.until(func(): return text in in_tab(), 2.0)


func lists_no(text: String) -> bool:
	return await t.until(func(): return in_tab() != "" and not text in in_tab(), 2.0)


func row() -> String:
	for one in t.usable():
		if one is BaseButton and one.size.x > 400 and "Come in" in t.text_of(one):
			return t.text_of(one)
	return ""


func row_says(text: String, seconds := 2.0) -> bool:
	return await t.until(func(): return text in row(), seconds)


func focused() -> String:
	var now: Control = t.get_viewport().gui_get_focus_owner()
	return t.text_of(now) if now != null else ""


func _in_the_list() -> void:
	await t.press("Modded multiplayer")
	t.ok("list: nothing to get for Marta's lobby", await row_says("Nothing to get", LONG), row())
	t.press_row("Come in")
	await t.wait(0.2)
	t.ok("list: the side tells of that lobby", await shows("Hosted by Marta"))
	i_have([1, 2, 4, 5])
	t.ok("list: a mod of one's own that nobody needs changes nothing", await row_says("Nothing to get"), row())
	host_has([1, 2, 4, 0, 6])
	t.ok("list: the host turns on two that all need", await row_says("2 to get", LONG), row())
	t.ok("list: the same lobby is still chosen", "Hosted by Marta" in t.words() and "Tank Expansion Pack" in t.words())
	t.ok("list: and the keys are still on it", "Come in" in focused(), focused())
	i_have([1, 2, 4, 0])
	t.ok("list: one of them has come, seen at once", await row_says("1 to get", 1.0), row())
	i_have([1, 2, 4, 0], [6])
	t.ok("list: the other is only off", await row_says("1 to turn on", 1.0), row())
	i_have([1, 2, 4, 0, 6])
	t.ok("list: now all are on", await row_says("You have all 2", 1.0), row())
	i_have([1, 2, 4])
	t.ok("list: and gone again", await row_says("2 to get", 1.0), row())
	await t.shot("changes-1-list")


func _before_joining() -> void:
	t.ok("before: Join leads to the page in between", await t.press("Join") and await t.until(func(): return t.hub.window.page == "join"), t.hub.window.page)
	t.ok("before: with both names", "Warhammer 40,000" in t.words() and "Tank Expansion Pack" in t.words())
	host_has([1, 2, 4, 3])
	t.ok("before: the host has others now", await shows("Foot Soldier", LONG) and not "Tank Expansion Pack" in t.words())
	await t.shot("changes-2-before")
	i_have([1, 2, 4, 3])
	t.ok("before: it has come, and joining is the way on", await t.until(func(): return t.button("Join") != null and t.text_of(t.button("Join")).to_lower() == "join"), t.text_of(t.button("Join")))
	host_has([])
	t.ok("before: the host plays without mods now", await shows("doesn't list any mods", LONG), t.words().right(300))
	host_has([0])
	t.ok("before: and with one again", await shows("Join anyway", LONG))
	host.link.set_lobby_data(id, "mm", "2")
	t.ok("before: the host has a newer version of ours", await shows("newer version", LONG))
	host.link.set_lobby_data(id, "mm", "1")
	t.ok("before: back again", await shows("Warhammer", LONG))
	# The host changes mods in the moment in which the player joins.
	host_has([1, 6])
	await t.press("Join anyway")
	t.ok("before: into the room", await t.until(func(): return t.hub.window.page == "room"))


func tab() -> String:
	return t.text_of(t.button("Mods")) if t.button("Mods") != null else ""


func tab_says(text: String) -> bool:
	return await t.until(func(): return tab().to_lower() == text.to_lower(), 2.0)


func _in_the_room() -> void:
	t.ok("room: it counts what the host has now, not what the list said", await tab_says("Mods (1 to sort out)"), tab())
	await t.press("Mods")
	t.ok("room: and names it", await lists("Tank Expansion Pack") and await lists_no("Warhammer"))
	i_have([1, 2, 4, 6])
	t.ok("room: here now", await tab_says("Mods"), tab())
	host_has([1, 6, 0, 3])
	t.ok("room: the host turns on two more", await tab_says("Mods (2 to sort out)"), tab())
	t.ok("room: the tab stays open and shows them", await lists("Foot Soldier"))
	for one in t.usable():
		if one is BaseButton and "Foot Soldier" in t.text_of(one):
			await t.click(one)
			break
	t.ok("room: a press shows more of one", await shows("Copy page address"), t.words().right(400))
	i_have([1, 2, 4, 6, 0])
	await tab_says("Mods (1 to sort out)")
	t.ok("room: it stays open while others come", await shows("Copy page address") and tab().to_lower() == "mods (1 to sort out)", tab())
	await t.shot("changes-3-room")
	t.ok("room: Ready", await t.press("Ready") and await t.until(func(): return host.lobby.is_ready(t.me.number)))
	host_has([1])
	t.ok("room: the host turns them off again", await tab_says("Mods") and await lists_no("Foot Soldier"), tab())
	for n in 12:
		host_has([[0, 3], [1, 6], [0, 1, 6, 3], []][n % 4])
		i_have([[1], [0, 3], [1, 2, 4, 6], [0]][(n * 3) % 4])
		await t.wait(0.04)
	host_has([0, 3, 6])
	i_have([1, 6])
	t.ok("room: after much to and fro it is right", await tab_says("Mods (2 to sort out)"), tab())


func _new_host() -> void:
	var guest: Node = t.robot("Jun")
	guest.lobby.join(id)
	await t.until(func(): return guest.lobby.lobby == id)
	host.lobby.leave()
	t.ok("new host: it's us", await t.until(func(): return t.hub.line.i_am_owner()))
	var told := func() -> Array: return t.hub.told.read(func(key): return guest.link.lobby_data(id, key)).mods.map(func(m): return m.id)
	t.ok("new host: the lobby names our mods", await t.until(func(): return told.call() == ["gore", "tank_pack"], 4.0), str(told.call()))
	t.ok("new host: nothing left to sort out", await tab_says("Mods") and await lists_no("Warhammer"), tab())
	t.ok("new host: and no word of an old list", not "last host" in t.words())
	i_have([1, 6, 4])
	t.ok("new host: the others hear of a new mod", await t.until(func(): return told.call() == ["gore", "tank_pack", "bigger_squads"], 4.0), str(told.call()))
	t.ok("new host: and we see it", await lists("Bigger Squads"))
	# Steam hands the lobby to Jun, who doesn't have the manager.
	t.hub.line.leave()
	await t.until(func(): return guest.lobby.i_am_owner())
	await t.wait(0.5)
	t.me.lobby.join(id)
	await t.until(func(): return t.me.lobby.lobby == id and t.hub.window.page == "room")
	await t.press("Mods")
	t.ok("new host without the manager: the list is named as an old one", await shows("last host", 3.0), t.words().right(400))
	host = guest


func _gone() -> void:
	t.hub.line.leave()
	t.ok("after leaving: the list", await t.until(func(): return t.hub.window.page == "browser", 4.0), t.hub.window.page)
	host_has([0])
	t.ok("after leaving: with what the lobby says now", await row_says("1 to get", LONG), row())
	t.press_row("Come in")
	await t.wait(0.2)
	await t.press("Join")
	await t.until(func(): return t.hub.window.page == "join")
	host.lobby.leave()
	t.ok("closed while one looks: it says so", await shows("no longer has this lobby", LONG))
	await t.shot("changes-4-gone")
	await t.press("Join anyway")
	t.ok("closed: the press ends in words, not in silence", await t.until(func(): return "gone" in t.words() or "closed" in t.words() or "exist" in t.words(), 6.0), t.hub.window.page + ": " + t.words().right(300))
	await t.wait(0.5)
	await t.shot("changes-5-after")
