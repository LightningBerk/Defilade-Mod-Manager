extends RefCounted
# Hosts and players who come, go, crash and change everything at any moment, while somebody presses whatever is there.
# After each evening it gets quiet, and then our pages have to fit what the game says. SEED=<number> begins with another one,
# EVENINGS=<number> plays more, and a mistake names the evening and what happened last.

const WORLD := preload("res://world.gd")
const QUIET := 3.5
var t: Node
var _rng := RandomNumberGenerator.new()
var _last := []
var _host: Node = null
var _guests := []


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	var first := int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 1
	for evening in range(first, first + maxi(int(OS.get_environment("EVENINGS")), 10)):
		await _evening(evening)


func _evening(number: int) -> void:
	_rng.seed = number * 7919
	_last = []
	_new_host()
	_guests = []
	for n in 14:
		await _something()
		await t.wait([0.0, 0.03, 0.1, 0.3][_rng.randi() % 4])
	t.me.steam.faults = {}
	var wrong := ""
	await t.wait(QUIET)
	# Something slow may still end, such as an opening that Steam didn't answer.
	await t.until(func(): return _wrong() == "", 14.0)
	wrong = _wrong()
	t.ok("evening %d: %s, %s" % [number, "no lobby" if t.me.lobby.lobby == 0 else "own lobby" if t.me.lobby.i_am_owner() else "a guest", t.hub.window.page if t.hub.window.page != "" else "menu"], wrong == "", "%s. Before: %s" % [wrong, ", ".join(PackedStringArray(_last))])
	t.me.lobby.leave()
	t.hub.window.hide_page()
	if t.game.tester_menu == null or not t.game.tester_menu.visible:
		t.game.open_menu()
	for one in t.robots:
		if one.link.on:
			one.lobby.leave()
			one.crash()
	await t.wait(0.3)


## What doesn't fit together, or "".
func _wrong() -> String:
	var lb = t.me.lobby
	var line = t.hub.line
	var page: String = t.hub.window.page
	if line.busy():
		return "still opening or joining"
	if line.joining() != 0 if line.has_method("joining") else false:
		return "still joining"
	if lb.lobby == 0:
		if line.number() != 0:
			return "we think we are in lobby %d" % line.number()
		return "in the room of no lobby" if page == "room" else ""
	var label: String = t.me.link.lobby_data(lb.lobby, "game")
	if label == "defilade":
		return "a normal lobby counts as ours" if line.number() != 0 else "words of ours in a normal lobby" if t.me.link.lobby_data(lb.lobby, "mm") != "" else ""
	if label == "dmm_modded" and line.number() != lb.lobby:
		return "we don't notice that we are in %d" % lb.lobby
	if lb.i_am_owner() and label == "dmm_modded" and t.me.link.lobby_data(lb.lobby, "mm_by") != str(t.me.number):
		return "ours, with the list of '%s'" % t.me.link.lobby_data(lb.lobby, "mm_by")
	if page == "room" and lb.state == "open":
		if not t.stands_out().any(func(b): return not b.disabled) and lb.my_seat() != "" and not lb.is_ready(t.me.number) and not lb.i_am_owner():
			return "nothing stands out"
	return ""


func _new_host() -> void:
	_host = t.robot(["Marta", "Ole", "Kim"][_rng.randi() % 3])
	_host.open_modded(WORLD.texts("Evening", WORLD.mods([1, 2, 4] if _rng.randf() < 0.5 else [1])))


func _something() -> void:
	var there: bool = _host != null and _host.link.on and _host.lobby.lobby != 0
	var what: String = ["press", "press", "press", "press", "press", "open", "join", "crash", "leave", "new", "kick", "label", "guest", "guest goes", "slow", "offline",
		"state", "password", "normal", "mods", "invited", "text", "ours"][_rng.randi() % 23]
	match what:
		"press":
			var all: Array = t.usable().filter(func(b): return b is BaseButton and not b.disabled)
			if all.is_empty():
				return
			var one: BaseButton = all[_rng.randi() % all.size()]
			what = "press '%s'" % t.text_of(one).left(24)
			one.pressed.emit()
		"open":
			t.hub.open()
		"join":
			if not there or t.me.lobby.lobby != 0:
				return
			t.hub.line.join(_host.lobby.lobby)
		"invited":
			if not there:
				return
			t.me.steam.accept_invite(_host.lobby.lobby, _host.number)
		"crash":
			if there:
				_host.crash()
		"leave":
			if there:
				_host.lobby.leave()
		"new":
			if there:
				return
			_new_host()
		"kick":
			if not there or _guests.is_empty() and t.me.lobby.lobby != _host.lobby.lobby:
				return
			t.PC.DOOR.kick(_host.lobby, t.me.number)
		"label":
			if there:
				_host.link.set_lobby_data(_host.lobby.lobby, "game", ["defilade", "dmm_modded", ""][_rng.randi() % 3])
		"guest":
			var id: int = _host.lobby.lobby if there and _rng.randf() < 0.5 else t.me.lobby.lobby
			if id == 0 or _guests.size() > 3:
				return
			_guests.append(t.robot("Guest"))
			_guests.back().lobby.join(id)
		"guest goes":
			if _guests.is_empty():
				return
			var gone: Node = _guests.pop_back()
			if _rng.randf() < 0.5:
				gone.crash()
			else:
				gone.lobby.leave()
		"slow":
			t.me.steam.faults = {"delay_ms": [200, 900, 2500][_rng.randi() % 3]}
		"offline":
			t.me.steam.faults = {} if t.me.steam.faults.has("offline") else {"offline": true}
		"state":
			if there:
				_host.link.set_lobby_data(_host.lobby.lobby, "state", ["open", "starting", "ready", "playing", "nonsense"][_rng.randi() % 5])
		"password":
			if there:
				t.PC.DOOR.set_password(_host.lobby, ["secret", ""][_rng.randi() % 2])
		"normal":
			if t.me.lobby.lobby != 0:
				return
			t.me.lobby.host(true)
		"ours":
			if t.me.lobby.lobby != 0:
				return
			t.hub.line.open({"title": "Mine", "public": _rng.randf() < 0.5, "password": "", "words": {}})
		"mods":
			t.set_mods(WORLD.mods([1, 2, 4] if _rng.randf() < 0.5 else []))
		"text":
			if there:
				_host.link.set_lobby_data(_host.lobby.lobby, ["mm_mods", "seats", "owner", "host", "mm_by", "map"][_rng.randi() % 6], ["", "[", "w1:0", "9".repeat(40)][_rng.randi() % 4])
	_last.append(what)
