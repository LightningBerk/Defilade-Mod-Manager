extends RefCounted
# Two copies in two programs, both with our window, and one of them is ended from outside: first the guest's, then the host's.

const WORLD := preload("res://world.gd")
const TEXTS := "[b]Привет[/b] 你好 · {x} %s"
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.press("Modded multiplayer")
	await t.press("Host a lobby")
	await t.press("Create")
	t.ok("our lobby is open", await t.until(func(): return t.hub.window.page == "room"))
	var guest: int = t.second_copy("two_guest", 2, "Zoë <b>")
	t.ok("the other copy finds it and comes in", await t.until(func(): return t.me.lobby.members.size() == 2, 30.0))
	t.ok("its name is there as written", await t.until(func(): return "Zoë <b>" in t.words()))
	t.ok("what it writes arrives as written", await t.until(func(): return TEXTS in t.words(), 5.0))
	t.ok("it says it's ready, from its own window", await t.until(func(): return t.me.lobby.can_start() == "" and t.me.lobby.my_seat() != "", 8.0), t.me.lobby.can_start())
	await t.press("Start")
	t.ok("the match runs in both", await t.until(func(): return t.game.net_game.in_match() and _said("in"), 8.0))
	t.game.net_game.finish()
	t.ok("afterwards both are in the room", await t.until(func(): return t.hub.window.page == "room" and _said("again"), 8.0), t.hub.window.page + str(_said("again")))
	OS.kill(guest)
	t.ok("its program is ended: it's gone from the room", await t.until(func(): return t.me.lobby.members.size() == 1 and not "Zoë" in _seats(), 20.0))
	await t.press("Leave")
	await t.until(func(): return t.me.lobby.lobby == 0)
	t.hub.window.go("browser")
	var host: int = t.second_copy("two_host", 3, "Ivo")
	t.ok("a lobby of the other copy turns up", await t.until(func(): return "Ivo's evening" in t.words(), 30.0), t.hub.window.page + ": " + t.words().right(300).c_escape())
	t.me.lobby.join(_first())
	t.ok("we're in it", await t.until(func(): return t.hub.window.page == "room"))
	t.ok("in a match with it", await t.until(func(): return t.me.lobby.members.size() == 2) and _ready() and await t.until(func(): return t.game.net_game.in_match(), 10.0))
	OS.kill(host)
	t.ok("its program is ended in the match: we get back to a menu or our room", await t.until(func(): return not t.game.net_game.in_match() and is_instance_valid(t.game.tester_menu), 25.0))
	t.ok("and the way out of there works", await _out())


func _ready() -> bool:
	t.me.lobby.set_ready(true)
	return true


func _out() -> bool:
	await t.wait(0.8)
	if t.hub.window.page == "room":
		await t.press("Leave")
		await t.wait(0.3)
	return await t.to_menu() != -1 and t.me.lobby.lobby == 0


func _said(what: String) -> bool:
	return FileAccess.file_exists(t.args.shared.path_join("said-" + what))


func _first() -> int:
	for id in t.me.steam.all_lobbies():
		return id
	return 0


func _seats() -> String:
	return str(t.me.lobby.members)
