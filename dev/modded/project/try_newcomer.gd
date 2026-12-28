extends RefCounted
# Somebody new, who presses the button that stands out, and where none does, the first row of the list. That has to
# lead into a match: once with lobbies there, once without any. Whoever is invited comes, and is ready.

const WORLD := preload("res://world.gd")
var t: Node
var way := []
var friend: Node


func run(main: Node) -> void:
	t = main
	t.set_mods([])
	await t.until(func(): return t.button("Modded multiplayer") != null)
	t.ok("nobody is there: a lobby of their own, and a match", await _go(), " > ".join(PackedStringArray(way)))
	print("      ", " > ".join(PackedStringArray(way)))
	t.game.net_game.finish()
	await t.until(func(): return t.hub.window.page == "room")
	if friend != null:
		friend.lobby.leave()
	t.hub.line.leave()
	await t.wait(0.5)
	await t.to_menu()
	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Everybody welcome", WORLD.mods([1, 2])))
	await t.until(func(): return host.lobby.lobby != 0)
	_play(host)
	way.clear()
	t.ok("one lobby is there: into it, and a match", await _go(), " > ".join(PackedStringArray(way)))
	print("      ", " > ".join(PackedStringArray(way)))
	t.ok("it's the lobby that was there", host.lobby.members.size() == 2)
	host.lobby.reopen()
	await t.until(func(): return t.hub.window.page == "room")
	t.hub.line.leave()
	host.lobby.leave()
	await t.wait(0.5)
	await t.to_menu()
	# Nothing may end there only because the player lacks something.
	var other: Node = t.robot("Ivo")
	other.open_modded(WORLD.texts("Bring your mods", WORLD.mods([0, 3])))
	await t.until(func(): return other.lobby.lobby != 0)
	_play(other)
	way.clear()
	t.ok("a lobby with mods they don't have: a way on stands out everywhere", await _go(), " > ".join(PackedStringArray(way)))
	print("      ", " > ".join(PackedStringArray(way)))


func _play(host: Node) -> void:
	await t.until(func(): return host.lobby.members.size() == 2 and host.lobby.can_start() == "", 60.0)
	host.lobby.start()
	await t.wait(0.3)
	host.lobby.ready_to_join_now()
	host.lobby.playing_now()


func _go() -> bool:
	await t.press("Modded multiplayer")
	for n in 14:
		await t.wait(1.2)
		if t.game.net_game.in_match():
			return true
		await t.shot("newcomer-%d" % way.size())
		var there: Array = t.stands_out()
		if there.size() > 1:
			way.append("(%d buttons stand out)" % there.size())
		if there.is_empty():
			var rows: Array = t.usable(t.hub.window).filter(func(one): return one is BaseButton and one.size.x > 500 and not one.disabled)
			if rows.is_empty():
				way.append("nothing stands out on %s" % t.hub.window.page)
				continue
			way.append("a row")
			await t.click(rows[0])
			continue
		way.append("%s: %s" % [t.hub.window.page, t.text_of(there[0])])
		var invited: bool = t.text_of(there[0]) == "INVITE FRIENDS"
		await t.click(there[0])
		if invited:
			t.ok("Steam's window for invitations opens", not t.me.steam.invites.is_empty())
			friend = t.robot("Nils")
			friend.lobby.join(t.me.lobby.lobby)
			await t.until(func(): return friend.lobby.lobby != 0)
			await t.wait(0.5)
			friend.lobby.set_ready(true)
	return false
