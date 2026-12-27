extends RefCounted
# From START until everybody is back in the room, with our whole window: as host and as guest, again and again, and
# every way in which a match doesn't begin or ends early. Whether the made-up game opens its own page after a match or not.

const WORLD := preload("res://world.gd")
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	for own in [true, false]:
		t.game.opens_own_page = own
		var so := "the game opens its own page after a match: %s. " % own
		await _as_host(so)
		await _as_guest(so)
	await _host_goes()
	await _own_page()
	t.hub.let_go()
	t.ok("switched off: the menu is there", t.game.tester_menu.visible)


func _room() -> bool:
	return t.hub.window.page == "room" and t.hub.window.visible and t.game.tester_menu != null and not t.game.tester_menu.visible


func _back_in_room(seconds := 3.0) -> bool:
	return await t.until(_room, seconds) and not t.game.tester_menu._on_lobby


func step() -> String:
	return t.hub.matches.state().step


func says(part: String) -> bool:
	return part in t.hub.matches.state().text


func _as_host(so: String) -> void:
	t.hub.line.open({"title": "Again and again", "public": true, "password": "", "words": {}})
	await t.until(func(): return t.hub.line.number() != 0)
	t.ok(so + "In the room", await _back_in_room())
	var bo: Node = t.robot("Bo")
	bo.lobby.join(t.hub.line.number())
	await t.until(func(): return bo.lobby.my_seat() != "")
	for n in 3:
		bo.lobby.set_ready(true)
		await t.until(func(): return t.hub.line.can_start() == "")
		t.ok(so + "START %d" % n, t.hub.line.start() == "")
		await t.get_tree().process_frame
		await t.get_tree().process_frame
		t.ok("our window is gone with the menu", t.hub.window.page == "")
		t.ok("the match runs", await t.until(func(): return t.game.net_game.in_match()))
		t.ok("and is what we say", await t.until(func(): return step() == "in"))
		await t.wait(0.6)
		t.ok("nothing of ours over it", not t.hub.window.visible)
		t.game.net_game.finish()
		t.ok("back in the room", await _back_in_room())
		t.ok("which says that it's over", await t.until(func(): return step() == "open" and says("over")), t.hub.matches.state().text)
		t.ok("the keys are ours", await t.until(func(): return _focus_is_ours()))
	t.game.net_game.fails = "This made-up map has no ground."
	t.hub.line.start()
	t.ok("a map that doesn't come up: back in the room", await t.until(func(): return t.game.tester_menu == null) and await _back_in_room())
	t.ok("with the game's reason", await t.until(func(): return says("no ground")) and t.hub.matches.state().warn, str(t.hub.matches.state()))
	t.hub.line.leave()
	bo.lobby.leave()
	await _out()


func _as_guest(so: String) -> void:
	var host: Node = await _guest_of("Marta")
	for n in 2:
		host.lobby.start()
		t.ok(so + "As a guest: we read that the map is being built", await t.until(func(): return step() == "building" and says("Marta")) and _room(), t.hub.matches.state().text)
		host.lobby.ready_to_join_now()
		host.lobby.playing_now()
		t.ok("then in, and nothing of ours over it", await t.until(func(): return t.game.net_game.in_match()) and await t.until(func(): return not t.hub.window.visible))
		t.game.net_game.walk_out()
		t.ok("out by ourselves: the room, and the match goes on", await _back_in_room() and step() == "can_go_in" and says("still running"), str(t.hub.matches.state()))
		t.hub.matches.go_in()
		t.ok("and in again", await t.until(func(): return t.game.net_game.in_match() and not t.hub.window.visible))
		host.lobby.reopen()
		t.ok("the host ends it: the room", await _back_in_room() and await t.until(func(): return step() == "open" and says("over")))
	t.hub.line.leave()
	host.lobby.leave()
	await _out()


func _host_goes() -> void:
	var host: Node = await _guest_of("Nils")
	host.lobby.start()
	host.lobby.ready_to_join_now()
	host.lobby.playing_now()
	await t.until(func(): return t.game.net_game.in_match())
	host.crash()
	t.ok("the host's game crashes: back in the room", await _back_in_room(16.0))
	t.ok("we own the lobby, and it opens again by itself", await t.until(func(): return t.hub.line.i_am_owner() and t.hub.line.phase() == "open", 8.0), t.hub.line.phase())
	t.ok("so a match can begin", await t.until(func(): return t.hub.line.start() == "") and await t.until(func(): return t.game.net_game.in_match()))
	t.game.net_game.finish()
	t.ok("and end", await _back_in_room())
	t.hub.line.leave()
	await _out()


func _own_page() -> void:
	t.hub.line.open({"title": "Pages", "public": true, "password": "", "words": {}})
	await _back_in_room()
	t.hub.window.close()
	await t.wait(0.3)
	t.ok("Back leaves us in the lobby, in the menu", t.game.tester_menu.visible and t.hub.line.number() != 0 and t.hub.window.page == "")
	await t.press("MULTIPLAYER")
	t.ok("MULTIPLAYER leads to our room, not to the game's page under it", await _back_in_room())
	t.hub.matches.own_page(true)
	await t.wait(0.3)
	t.ok("the game's own page, if somebody asks for it", t.game.tester_menu.visible and t.game.tester_menu._on_lobby and t.hub.window.page == "")
	await t.key(KEY_ESCAPE)
	await t.wait(0.3)
	t.ok("and Esc leads to the menu", t.game.tester_menu.visible and not t.game.tester_menu._on_lobby)
	t.game.tester_menu._show_own()
	t.ok("asked for once only", await _back_in_room())
	t.hub.line.leave()
	t.game.lobby.listing = true          # as the game's closed page does it
	await t.wait(0.3)
	t.ok("no search goes on behind the menu", not t.game.lobby.listing)
	await _out()


func _guest_of(called: String) -> Node:
	var host: Node = t.robot(called)
	host.open_modded(WORLD.texts("Come in", WORLD.mods([1, 2]), {"host": called}))
	await t.until(func(): return host.lobby.lobby != 0)
	await t.wait(0.3)
	t.hub.line.join(host.lobby.lobby)
	t.ok("%s's room" % called, await _back_in_room())
	t.hub.line.set_ready(true)
	await t.until(func(): return host.lobby.is_ready(t.me.number))
	return host


func _out() -> void:
	await t.until(func(): return t.me.lobby.lobby == 0)
	t.hub.window.close()
	await t.until(func(): return t.game.tester_menu != null and t.game.tester_menu.visible)
	await t.wait(0.2)


func _focus_is_ours() -> bool:
	var now: Control = t.get_viewport().gui_get_focus_owner()
	return now != null and t.hub.window.is_ancestor_of(now)
