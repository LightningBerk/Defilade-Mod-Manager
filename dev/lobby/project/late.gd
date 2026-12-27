extends Node
# Three copies in one lobby: 21 runs the match in its window, 22 plays with them, and 23 only comes in while it runs, four
# times: with a yes, without an answer, with a no, and without one of the mods. Called by main.gd, started by late.sh.

const HOST := 21
const MATE := 22
const LATE := 23                     # and the three numbers after it, because each time it is somebody new
const PORT := 24731

var main: Node
var was_off := false                 # a mod went off here since this was last set to false
var watches := false


func play(me: int) -> void:
	await call({HOST: "_host", MATE: "_mate", LATE: "_late"}[me])


func _on() -> bool:
	return main._state() == "good" and not main._answers().everywhere


func _process(_delta: float) -> void:
	if watches and not _on():
		was_off = true


func _watch() -> void:
	was_off = false
	watches = true


# The game knows a player's Steam number as soon as it counts them in. Here they leave the number of their connection
# beside them in the lobby, so whoever has a connection counts once that is there.
func _count_in(peer: int) -> void:
	var lobby = main._lobby()
	var found := func(): return lobby.members.keys().filter(func(id): return lobby.link.member_data(lobby.lobby, id, "peer") == str(peer))
	await main._until(func(): return not found.call().is_empty())
	for id in found.call():
		main.net.clients[peer] = {"stage": 4, "steam_id": id}


func _join() -> void:
	main.net.join("steam", PORT)
	await main._until(func(): return main.net._peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED)
	main._lobby().link.set_member_data(main._lobby().lobby, "peer", str(main.net._peer.get_unique_id()))


func _enter(id: int) -> void:
	var lobby = main._lobby()
	if lobby.link == null:
		lobby.enter(main.sync.path_join("steam"), id, HOST)
		return
	lobby.link.my_id = id
	lobby.link.mine = {"name": "Player %d" % id}
	lobby.link.write(id, lobby.link.mine)
	lobby._look()
	lobby.lobby = 9


func _host() -> void:
	_enter(HOST)
	main._say("lobby")
	main._check("two are asked", await main._agree(2))
	main._check("both agreed", await main._until(func(): return main._consent().state() == "yes", 20.0))
	main._lobby().phase("ready")
	main._check("hosts", main.net.host(PORT) == OK)
	for one in main.net._peer.peer_connected.get_connections():
		main.net._peer.peer_connected.disconnect(one.callable)
	main.net._peer.peer_connected.connect(_count_in)
	main._say("ready")
	await main._heard("mate-good")
	main._check("a good lobby", await main._until(_on))
	_watch()
	main._say("come-1")
	await main._heard("late-in-1")
	await main._until(func(): return false, 5.0) # Longer than anybody is waited for.
	main._check("somebody who said yes is in the match, and nothing went off", not was_off and main.net.clients.size() == 2)
	main._say("go-1")
	await main._heard("late-gone-1")
	main._say("come-2")
	await main._heard("late-there-2")
	await main._until(func(): return false, 5.0)
	main._check("nor when somebody only looks in", not was_off and main.net.clients.size() == 1)
	watches = false
	main._say("join-2")
	main._check("off when they join without an answer", await main._until(func(): return not _on() and main.net.clients.size() == 2))
	main._say("go-2")
	main._check("on again when they are gone", await main._until(func(): return _on() and main.net.clients.size() == 1))
	await main._heard("late-gone-2")
	_watch()
	main._say("come-4")
	await main._heard("late-there-4")
	await main._until(func(): return false, 2.0)
	main._check("nothing went off for somebody who lacks a mod and only looks in", not was_off)
	watches = false
	main._say("come-3")
	await main._heard("late-in-3")
	main._check("off with a no", await main._until(func(): return main._all(true)))
	main._check("for the rest of the match", await main._until(func(): return main._state() == "bad"))
	main._say("go-3")
	await main._heard("mate-off")
	main.net.stop()
	main._lobby().phase("open")
	main._say("over")
	await main._heard("late-gone-3")
	main._check("what the two agreed to holds afterwards", await main._still(2, "yes"))
	main._say("end")


func _mate() -> void:
	await main._heard("lobby")
	_enter(MATE)
	main._check("is asked", await main._agree(2))
	await main._heard("ready")
	await _join()
	main._check("good", await main._until(_on, 20.0))
	main._say("mate-good")
	_watch()
	await main._heard("late-gone-1")
	main._check("nothing went off here either", not was_off)
	main._check("and nobody asked", not main._consent().asks_me())
	watches = false
	await main._heard("late-in-3")
	main._check("off here, too", await main._until(func(): return main._all(true)))
	main._say("mate-off")
	await main._heard("over")
	main.net.stop()
	await main._heard("end")


func _late() -> void:
	for n in [1, 2, 4, 3]:
		await main._heard("come-%d" % n)
		if n == 4:
			main.se.set_mod_enabled("everywhere", false)
		_enter(LATE + n - 1)
		var how := func() -> String: return main._helper().coming_in()
		if n == 4:
			main._check("lacks a mod: hears it, and isn't asked", await main._until(func(): return how.call() == "lacks") and await main._holds(func(): return not main._consent().asks_me(), 1.0))
		else:
			main._check("%d: is asked before joining" % n, await main._until(func(): return how.call() == "ask" and main._consent().asks_me(), 20.0))
		if n in [1, 3]:
			main._consent().answer(n == 1, main._consent().question)
			main._check("%d: hears what joining would do" % n, await main._until(func(): return how.call() == ("yes" if n == 1 else "no")))
			await main._until(func(): return false, 1.0)
		main._say("late-there-%d" % n)
		if n == 2:
			await main._heard("join-2")
		if n != 4:
			await _join()
		if n == 1:
			main._check("the mods are on here, too", await main._until(_on, 20.0))
		main._say("late-in-%d" % n)
		if n != 4:
			await main._heard("go-%d" % n)
			main.net.stop()
		else:
			await main._until(func(): return false, 3.0)
			main.se.set_mod_enabled("everywhere", true)
		main._lobby().leave()
		await main._until(func(): return main._state() == "off")
		main._say("late-gone-%d" % n)
	await main._heard("end")
