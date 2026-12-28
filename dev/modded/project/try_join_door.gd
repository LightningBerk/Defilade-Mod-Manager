extends RefCounted
# A lobby with a password, chosen on the page and joined by itself after a restart. And a player who went
# somewhere else after the restart: nobody takes them to the old lobby then.

const WORLD := preload("res://world.gd")
const Try := preload("res://try_join.gd")
const DOOR := preload("res://scripts/core/lobby_door.gd")


func run(t: Node) -> void:
	var on = Try.new()
	var hub = t.hub
	await on.with_helper(t)
	on.now_runs(WORLD.mods([1, 5]))
	var hosts := []
	for name in ["Marta", "Otto"]:
		var host: Node = t.robot(name)
		host.open_modded(WORLD.texts("Lobby of %s" % name, WORLD.mods([0, 1]), {"host": name}))
		await t.until(func(): return host.lobby.lobby != 0 and host.link.lobby_data(host.lobby.lobby, "game") == "dmm_modded")
		hosts.append(host)
	var id: int = hosts[0].lobby.lobby
	var other: int = hosts[1].lobby.lobby
	DOOR.set_password(hosts[0].lobby, "secret")
	await t.wait(0.3)
	t.me.steam.requestLobbyData(id)
	await t.wait(0.3)
	hub.open()
	var row: Dictionary = t.row_of(id)
	row.locked = true
	hub.window.go("join", row)
	t.ok("the page says that it takes a password, before anything is downloaded", await on.says("Make sure that you know it"))
	hub.window.close()

	on.answer("back.json", {"number": 3, "lobby": str(id), "seat": "", "join": true})
	t.ok("after a restart the player stands at its door", await t.until(func(): return t.me.lobby.lobby == id and hub.line.at_door() == "wants", 6.0), hub.line.at_door())
	t.ok("and is asked for the password", await on.says("has set a password"))
	await t.wait(1.0)
	t.ok("and can type it at once", hub.window.page_of("room")._door_edit.has_focus())
	t.ok("without a word that they aren't in", not "aren't in the lobby" in t.words())
	hub.line.knock("nonsense")
	t.ok("a wrong one is named", await on.says("That password is wrong"))
	hub.line.knock("secret")
	t.ok("the right one lets them in", await t.until(func(): return hub.line.at_door() == "" and t.me.lobby.my_seat() != ""))
	await t.wait(0.2)
	var on_now = t.get_viewport().gui_get_focus_owner()
	t.ok("and then stands on a button, not nowhere", on_now is Button and on_now.is_visible_in_tree(), str(on_now))
	hub.line.leave()
	await t.until(func(): return t.me.lobby.lobby == 0)
	await t.wait(1.5)
	t.ok("whoever leaves stays out", t.me.lobby.lobby == 0)

	hub.line.join(other)
	await t.until(func(): return t.me.lobby.lobby == other)
	on.answer("back.json", {"number": 4, "lobby": str(id), "seat": "", "join": true})
	await t.wait(1.5)
	t.ok("in another lobby nobody is taken out of it", t.me.lobby.lobby == other)
	hub.line.leave()
	await t.until(func(): return t.me.lobby.lobby == 0)
	await t.wait(2.0)
	t.ok("nor led to the old one afterwards", t.me.lobby.lobby == 0 and not "aren't in the lobby" in t.words())
