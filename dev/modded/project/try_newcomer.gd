extends RefCounted
# Somebody new, who presses the button that stands out, and where none does, the first row of the list. That has to
# lead into a match: once with lobbies there, once without any.

const WORLD := preload("res://world.gd")
var t: Node
var way := []


func run(main: Node) -> void:
	t = main
	t.set_mods([])
	await t.until(func(): return t.button("Modded multiplayer") != null)
	t.ok("nobody is there: a lobby of their own, and a match", await _go(), " > ".join(PackedStringArray(way)))
	print("      ", " > ".join(PackedStringArray(way)))
	t.game.net_game.finish()
	await t.until(func(): return t.hub.window.page == "room")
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
		await t.click(there[0])
	return false
