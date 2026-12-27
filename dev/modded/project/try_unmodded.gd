extends RefCounted
# Friends without the manager: they come in by invitation, see the game's own page, and play. Then one of them becomes
# the owner, whose copy says nothing about mods.

const WORLD := preload("res://world.gd")
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.press("Modded multiplayer")
	t.hub.line.open({"title": "Mixed company", "public": true, "password": "", "words": {}})
	await t.until(func(): return t.hub.window.page == "room")
	var fred: Node = t.robot("Fred")
	fred.lobby.join(t.me.lobby.lobby)
	t.ok("Fred comes in", await t.until(func(): return "Fred" in t.words()))
	t.me.link.set_member_data(t.me.lobby.lobby, "dmm", "1")      # what the companion does, which isn't here
	t.ok("the room says that he hasn't got the manager", await t.until(func(): return "manager" in t.words(), 9.0), t.words().right(400).c_escape())
	await t.shot("unmodded-1-room")
	fred.lobby.say("y")
	fred.lobby.set_ready(true)
	t.ok("he can chat and get ready", await t.until(func(): return t.me.lobby.is_ready(fred.number)))
	t.ok("Start isn't kept from us", await t.until(func(): return t.button("Start") != null and not t.button("Start").disabled) and await t.press("Start"))
	t.ok("and he is taken along", await t.until(func(): return t.game.net_game.in_match() and fred.lobby.state == "playing"))
	t.game.net_game.finish()
	await t.until(func(): return t.hub.window.page == "room")
	# A third one stays when we go, so the lobby becomes Fred's.
	var id: int = t.me.lobby.lobby
	var gina: Node = t.robot("Gina")
	gina.lobby.join(id)
	await t.until(func(): return gina.lobby.my_seat() != "")
	await t.press("Leave")
	await t.wait(0.3)
	if t.me.lobby.lobby != 0:
		await t.press("Leave")
	t.ok("we leave, Fred owns it now", await t.until(func(): return fred.lobby.i_am_owner()))
	t.ok("our list still shows it, and nothing breaks", await t.until(func(): return "2" in t.words() and t.hub.window.page == "browser", 8.0), str(t.me.steam.state_of(id)).left(900) + t.words().right(200).c_escape())
	t.hub.line.join(id)
	t.ok("we come back into Fred's lobby", await t.until(func(): return t.hub.window.page == "room"))
	await t.wait(0.5)
	await t.press("Mods")
	await t.wait(0.2)
	t.ok("the list of mods says from whom it is", "last host" in t.words(), t.words().right(500).c_escape())
	await t.shot("unmodded-2-fred-owns")
	# In the game's own page nobody of ours is needed.
	fred.lobby.leave()
	t.ok("Fred goes, the next one owns it", await t.until(func(): return t.me.lobby.owner_id != fred.number))
