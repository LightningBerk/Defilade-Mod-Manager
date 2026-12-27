extends RefCounted
# The whole way with our window: the menu, the list, opening a lobby, others who come, the match, after it, and out again.
# It presses what a player presses. Words on buttons may change: then change them here.

const WORLD := preload("res://world.gd")
const DOOR := preload("res://scripts/core/lobby_door.gd")
var t: Node
var watcher: Node                            # somebody who looks at the normal list all the time
var seen_normal := []


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2, 4]))
	watcher = t.robot("Watcher")
	_watch()
	var before: Dictionary = {}
	t.ok("our button comes into the menu", await t.until(func(): return t.button("Modded multiplayer") != null))
	t.ok("below MULTIPLAYER", _rows().find("MODDED MULTIPLAYER") == _rows().find("MULTIPLAYER") + 1)
	before = t.normal()
	t.ok("it opens the list", await t.press("Modded multiplayer") and t.hub.window.page == "browser" and not t.game.tester_menu.visible)
	var presses: int = await t.to_menu()
	t.ok("Esc leads back to the menu, onto our button", await t.until(func(): return _focus_text() == "MODDED MULTIPLAYER"))
	t.ok("one press is enough", presses == 1, str(presses))
	t.ok("the keys of the menu go on", await _down_and_up())
	await t.press("Modded multiplayer")
	await _host()
	await _match("the first match")
	await _match("a rematch in the same lobby")
	await _leave()
	await _normal_lobby()
	await _guest()
	t.ok("nobody ever saw our lobby in the normal list", seen_normal.is_empty(), str(seen_normal))
	t.ok("everything of the game hears what it heard before", t.normal() == before)
	t.hub.let_go()
	await t.wait(0.1)
	t.ok("switched off, our button is gone", not "MODDED MULTIPLAYER" in _rows())
	t.ok("and the menu is there", t.game.tester_menu.visible)


func _watch() -> void:
	while is_instance_valid(watcher):
		watcher.link.ask_lobbies("w", [["str", "game", "defilade"]], func(found: Array) -> void:
			if t.has_meta("ours"):
				seen_normal.append_array(found))
		await t.wait(0.12)


func _host() -> void:
	t.set_meta("ours", true)
	t.ok("Host a lobby is there", await t.press("Host a lobby") and t.hub.window.page == "create")
	await t.key(KEY_ESCAPE)
	t.ok("Esc goes one step back", t.hub.window.page == "browser", t.hub.window.page)
	await t.press("Host a lobby")
	await t.shot("whole-1-create")
	t.ok("Create opens it", await t.press("Create"))
	t.ok("and leads into the room", await t.until(func(): return t.hub.window.page == "room" and t.hub.line.number() != 0))
	t.ok("with our label", t.me.link.lobby_data(t.me.lobby.lobby, "game") == "dmm_modded")
	var id: int = t.me.lobby.lobby
	if t.me.lobby.public:
		var found := []
		watcher.link.ask_lobbies("m", [["str", "game", "dmm_modded"]], func(l): found.append_array(l))
		t.ok("others find it in our list", await t.until(func(): return id in found))
	t.ok("it says which mods it has", await t.until(func(): return "gore" in t.me.link.lobby_data(id, "mm_mods") and t.me.link.lobby_data(id, "mm_n") == "3"))
	for n in 2:
		var one: Node = t.robot(["Bo", "Cy"][n])
		one.lobby.join(id)
		await t.until(func(): return one.lobby.my_seat() != "")
	t.ok("whoever comes in is named in the room", await t.until(func(): return "Bo" in t.words() and "Cy" in t.words()))
	t.robots[1].lobby.say("hello [b]there[/b]")
	t.ok("chat arrives, with its brackets", await t.until(func(): return "hello [b]there[/b]" in t.words()))
	await t.shot("whole-2-room")


func _match(which: String) -> void:
	for one in [t.robots[1], t.robots[2]]:
		one.lobby.set_ready(false)
	await t.until(func(): return not t.me.lobby.is_ready(t.robots[1].number) and not t.me.lobby.is_ready(t.robots[2].number))
	t.ok("%s: no start before everybody is ready, and it says who is missing" % which, await t.until(func(): return _names_who_is_missing()))
	for one in [t.robots[1], t.robots[2]]:
		one.lobby.set_ready(true)
	await t.until(func(): return t.me.lobby.can_start() == "")
	t.ok("%s: Start" % which, await t.until(func(): return t.button("Start") != null and not t.button("Start").disabled) and await t.press("Start"))
	t.ok("%s: it runs" % which, await t.until(func(): return t.game.net_game.in_match() and t.me.lobby.state == "playing"))
	t.ok("%s: nothing of ours lies over it" % which, t.hub.window.page == "" and not t.hub.window.visible)
	t.game.net_game.finish()
	t.ok("%s: afterwards everybody is in our room again" % which, await t.until(func(): return t.hub.window.page == "room" and t.me.lobby.state == "open", 6.0), t.hub.window.page)


func _leave() -> void:
	t.ok("Leave", await t.press("Leave"))
	await t.wait(0.1)
	if t.me.lobby.lobby != 0:                 # it may ask first
		await t.press("Leave")
	t.ok("leads out and to the list", await t.until(func(): return t.me.lobby.lobby == 0 and t.hub.window.page == "browser"))
	t.ok("and the others keep the lobby", t.robots[1].lobby.lobby != 0)
	for one in [t.robots[1], t.robots[2]]:
		one.lobby.leave()
	t.remove_meta("ours")
	await t.to_menu()


func _normal_lobby() -> void:
	t.me.lobby.host(true)
	await t.until(func(): return t.me.lobby.lobby != 0)
	await t.wait(0.7)
	var id: int = t.me.lobby.lobby
	var texts: Dictionary = t.me.steam.state_of(id).data
	t.ok("a normal lobby stays one, without a word of ours", texts.game == "defilade" and not texts.keys().any(func(k): return k.begins_with("mm")), str(texts))
	t.ok("and our window stays away", t.hub.window.page == "" and t.hub.line.number() == 0, "page '%s', number %d" % [t.hub.window.page, t.hub.line.number()])
	t.me.lobby.leave()
	await t.wait(0.2)


func _guest() -> void:
	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Come in", WORLD.mods([1, 2, 4]), {"host": "Marta", "map": "SKIRMISH RTS"}))
	await t.until(func(): return host.lobby.lobby != 0)
	await t.wait(0.3)
	await t.press("Modded multiplayer")
	t.ok("Marta's lobby is in the list", await t.until(func(): return "Come in" in t.words(), 12.0))
	await t.shot("whole-3-list")
	await t.wait(0.3)
	t.press_row("Come in")
	await t.wait(0.3)
	if t.hub.window.page == "browser" and t.me.lobby.lobby == 0:
		await t.press("Join")
	await t.wait(0.5)
	if t.hub.window.page == "join":
		await t.press("Join")
	t.ok("joining leads into the room", await t.until(func(): return t.hub.window.page == "room" and t.me.lobby.lobby == host.lobby.lobby))
	t.ok("Ready", await t.until(func(): return t.button("Ready") != null or t.button("I'm ready") != null) and (await t.press("Ready") or await t.press("I'm ready")))
	t.ok("reaches the host", await t.until(func(): return host.lobby.is_ready(t.me.number)))
	host.lobby.start()
	await t.wait(0.4)
	host.lobby.ready_to_join_now()
	host.lobby.playing_now()
	t.ok("the host's start takes us along", await t.until(func(): return t.game.net_game.in_match() and t.hub.window.page == ""))
	host.lobby.reopen()
	t.ok("and back into the room", await t.until(func(): return t.hub.window.page == "room", 6.0))
	DOOR.kick(host.lobby, t.me.number)
	t.ok("removed: the list, and why", await t.until(func(): return t.hub.window.page == "browser" and "has removed you" in t.words()), t.hub.window.page + ": " + t.words().right(300).c_escape())
	host.lobby.leave()
	await t.to_menu()


func _rows() -> Array:
	return t.game.tester_menu._page.get_children().map(func(b): return b.text)


func _focus_text() -> String:
	var now: Control = t.get_viewport().gui_get_focus_owner()
	return now.text if now is Button else ""


func _down_and_up() -> bool:
	await t.key(KEY_DOWN)
	var below := _focus_text()
	await t.key(KEY_UP)
	return below == "REPLAYS" and _focus_text() == "MODDED MULTIPLAYER"


func _names_who_is_missing() -> bool:
	var start: Button = t.button("Start")
	return t.me.lobby.can_start() in t.words() or start != null and (start.disabled or "Bo" in start.tooltip_text)
