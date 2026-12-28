extends RefCounted
# Lobbies by strangers, and everything that can go wrong at Steam. Nothing may break, hang or get out of its place.

const WORLD := preload("res://world.gd")
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2, 4]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	var steam = t.me.steam
	var bad := WORLD.hostile(steam)
	var good: int = WORLD.put(steam, "Only good one", WORLD.mods([1]), 2, {}, 4, 90)
	# Four tries run at once here, so the limit has room. Alone it was below 150.
	var slowest := await _slowest(func() -> void: await t.press("Modded multiplayer"), func(): return "Only good one" in t.words(), 12.0)
	t.ok("the good lobby shows among %d bad ones" % bad.size(), "Only good one" in t.words())
	t.ok("no picture took longer than 300 ms", slowest < 300, "%d ms" % slowest)
	await t.wait(0.5)
	_clean("the list")
	# Each of them, one after the other: chosen, and joined if there is a way.
	var stuck := []
	for id in bad:
		if t.hub.window.page != "browser":
			t.hub.window.go("browser")
		t.hub.window.go("join", t.row_of(id))
		await t.get_tree().process_frame
		_clean("before joining %s" % _what(id), true)
		t.hub.window.go("browser")
		t.hub.line.join(id)
		if not await t.until(func(): return not t.hub.line.busy(), 3.0):
			stuck.append(_what(id))
		await t.wait(0.12)
		if t.me.lobby.lobby != 0:
			_clean("inside %s" % _what(id), true)
			t.hub.line.leave()
		await t.wait(0.05)
	t.ok("none of them keeps us stuck", stuck.is_empty() and t.me.lobby.lobby == 0, str(stuck))
	t.hub.window.go("browser")
	t.ok("no word of theirs became more than text", t.get_tree().root.find_children("*", "RichTextLabel", true, false).is_empty())
	# Joining fails.
	for answer in [2, 3, 4, 10, 5]:
		steam.faults = {"join": answer}
		t.hub.line.join(good)
		await t.until(func(): return not t.hub.line.busy())
		await t.wait(0.1)
		t.ok("Steam says no (%d): we stay in the list and it says why" % answer, t.hub.window.page == "browser" and t.me.lobby.status != "" and t.me.lobby.status in t.words(), t.words().right(200))
	steam.faults = {}
	# Without a connection the button says so by itself, also when it goes while the page is open.
	t.hub.window.go("create")
	await t.wait(0.3)
	var button: Button = t.button("Create")
	t.ok("with a connection a lobby can be opened", button != null and not button.disabled)
	steam.faults = {"offline": true}
	await t.wait(0.3)
	button = t.button("Create")
	t.ok("Steam loses its connection: no lobby can be opened, and it says why", button != null and button.disabled and "Steam isn't connected" in button.tooltip_text + t.words(), button.tooltip_text)
	t.hub.line.open({"title": "x", "public": true, "password": "", "words": {}})
	t.ok("and nothing is on its way", not t.hub.line.busy())
	steam.faults = {}
	await t.wait(0.3)
	button = t.button("Create")
	t.ok("the connection is back: a lobby can be opened again", button != null and not button.disabled)
	# Opening fails.
	steam.faults = {"create": 3}
	t.hub.window.go("create")
	t.hub.line.open({"title": "x", "public": true, "password": "", "words": {}})
	await t.until(func(): return not t.hub.line.busy())
	await t.wait(0.1)
	t.ok("Steam opens no lobby: it says so, and trying again is possible", t.me.lobby.status != "" and t.me.lobby.status in t.words(), t.words().right(200))
	steam.faults = {}
	t.hub.line.open({"title": "[b]x\u202e\n".repeat(30), "public": true, "password": "p", "words": {}})
	t.ok("then it works", await t.until(func(): return t.hub.window.page == "room"))
	# The host's PC goes.
	t.hub.line.leave()
	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Crash", WORLD.mods([1])))
	await t.until(func(): return host.lobby.lobby != 0)
	await t.wait(0.2)
	t.hub.line.join(host.lobby.lobby)
	await t.until(func(): return t.hub.window.page == "room")
	host.crash()
	t.ok("the host crashes: we become the owner and can go on", await t.until(func(): return t.hub.line.i_am_owner(), 14.0) and t.hub.window.page == "room")
	t.ok("then our own mods stand in the lobby", await t.until(func(): return "glass_ui" in t.me.link.lobby_data(t.me.lobby.lobby, "mm_mods"), 3.0))
	# Steam goes away and comes back.
	steam.faults = {"offline": true}
	await t.wait(1.0)
	t.ok("without a connection we stay where we are", t.hub.window.page == "room")
	steam.faults = {}
	t.hub.line.leave()
	await t.wait(0.3)
	t.me.link.give_up = 0.6
	steam.faults = {"no_list": true}
	t.hub.window.go("browser")
	await t.wait(2.0)
	t.ok("no answer to a search: something is said, and nothing hangs", t.usable().size() > 1)
	await t.shot("broken-no-answer")


## `quiet`: only a line if something is wrong.
func _clean(where: String, quiet := false) -> void:
	var out := []
	var room: Rect2 = t.get_viewport().get_visible_rect().grow(1)
	for one in t.hub.window.find_children("*", "Control", true, false):
		if not one.is_visible_in_tree() or one.size.x == 0 or _scrolled(one):
			continue
		if not room.encloses(one.get_global_rect()):
			out.append("%s outside" % one)
		if one.get("text") is String:
			for c in one.text:
				var u: int = c.unicode_at(0)
				if u < 32 and u != 10 or u >= 0x202a and u <= 0x202e or u >= 0x2066 and u <= 0x2069 or u >= 0x200b and u <= 0x200f:
					out.append("letter %x in %s" % [u, one.text.left(30)])
					break
	if not quiet or not out.is_empty():
		t.ok("%s: everything in its place" % where, out.is_empty(), str(out.slice(0, 4)))


func _scrolled(one: Node) -> bool:
	while one != null:
		if one is ScrollContainer:
			return true
		one = one.get_parent()
	return false


func _what(id: int) -> String:
	var texts: Dictionary = t.me.steam.state_of(id).get("data", {})
	return str(texts.get("mm_title", "")).left(20).c_escape() + " " + str(texts.get("mm_mods", "")).left(20).c_escape()


func _slowest(what: Callable, over: Callable, seconds: float) -> int:
	what.call()
	var worst := 0
	var last := Time.get_ticks_msec()
	var end := last + int(seconds * 1000)
	while not over.call() and Time.get_ticks_msec() < end:
		await t.get_tree().process_frame
		worst = maxi(worst, Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
	for n in 20:
		await t.get_tree().process_frame
		worst = maxi(worst, Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
	return worst
