extends RefCounted
# Lobbies come, change and go while somebody presses whatever is there. After each step the list has to be true to itself,
# and nobody may be in a lobby that they didn't choose. The steps come from one number, so a failure can be repeated.

const WORLD := preload("res://world.gd")
const STEPS := 220
var t: Node
var page
var steam
var _dice := RandomNumberGenerator.new()
var _ids := []
var _wrong := []
var _friends := 0                    # the lobby with the friend in it
var _joined := 0
var _shown_most := 0
var _wanted := 0                     # the lobby for which Join was pressed last


func run(main: Node) -> void:
	t = main
	_dice.seed = int(t.args.get("seed", "28"))
	steam = t.me.steam
	t.set_mods(WORLD.mods([2, 3]))
	steam.friends = [steam.FIRST_PLAYER + 9002]
	for n in 12:
		_host(n)
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.press("Modded multiplayer")
	page = t.hub.window.page_of("browser")
	await t.until(func(): return page._ever)
	for n in STEPS:
		var what := _step(n)
		# Joining takes a moment. Half the time the player waits for it.
		await t.wait(0.4 if t.hub.line.joining() != 0 and _dice.randf() < 0.5 else 0.02 + 0.06 * _dice.randf())
		var bad := _look(what)
		if bad != "":
			_wrong.append("%d %s: %s" % [n, what, bad])
	t.ok("%d steps: the list stays true to itself" % STEPS, _wrong.is_empty(), "\n      ".join(PackedStringArray(_wrong.slice(0, 8))))
	t.ok("and they led somewhere: into lobbies, and to lists of some length", _joined >= 2 and _shown_most >= 5, "%d joined, %d shown at most" % [_joined, _shown_most])
	# Everything at rest: what is shown is what there is.
	if t.hub.line.number() != 0:
		t.hub.line.leave()
	steam.faults = {}
	t.hub.line.stop_joining()
	await t.wait(0.6)
	t.hub.open()
	t.hub.window.go("browser")
	page._show_all()
	await t.until(func(): return not page._search.searching)
	page._look_now(true)
	await t.wait(0.1)
	await t.until(func(): return not page._search.searching)
	await t.wait(0.3)
	var there: Array = _ids.filter(func(id): return FileAccess.file_exists(_file(id)))
	var shown: Array = page._shown.map(func(r): return r.id)
	there.sort()
	shown.sort()
	t.ok("in the end the list has every lobby once", there == shown, "%s there, %s shown" % [there.size(), shown.size()])
	t.ok("and there is a line for each", await t.until(func(): return page._list.get_child_count() == shown.size()), str(page._list.get_child_count()))


func _step(n: int) -> String:
	var at: int = _ids[_dice.randi() % _ids.size()] if not _ids.is_empty() else 0
	match _dice.randi() % 16:
		0, 1:
			_host(100 + n)
			return "host"
		2, 3:
			if _ids.size() > 3 and at != t.hub.line.number():
				DirAccess.remove_absolute(_file(at))
				_ids.erase(at)
			return "gone"
		4:
			if FileAccess.file_exists(_file(at)):
				steam.alter(at, func(l: Dictionary) -> void: l.data.merge(WORLD.texts("Now %d" % n, WORLD.mods([_dice.randi() % 7])), true))
			return "change"
		5, 6:
			if not page._shown.is_empty():
				page._choose(page._shown[_dice.randi() % page._shown.size()].id)
			return "choose"
		7, 8:
			if t.hub.window.page == "browser" and page._chosen != 0:
				_wanted = page._chosen
				page._join()
			return "join"
		9:
			steam.faults = [{}, {}, {}, {"no_join": true}, {"join": 4}, {"delay_ms": 300}][_dice.randi() % 6]
			return "faults"
		10, 11:
			t.hub.window.back()
			return "back"
		12:
			page._tick(["only_open", "no_locked", "only_ready"][_dice.randi() % 3])
			return "tick"
		13:
			page._field.text = ["", "now", "tank", "zzz"][_dice.randi() % 4]
			page._on_typed(page._field.text)
			return "type"
		14:
			if not page._pick.is_open and page.is_visible_in_tree():
				page._pick_mod()
				var lines: Array = page._pick._list.get_children()
				if not lines.is_empty() and _dice.randf() < 0.7:
					lines[_dice.randi() % lines.size()].pressed.emit()
			return "pick"
	page._look_now(_dice.randf() < 0.5)
	return "look"


# What has to hold at any moment.
func _look(_after: String) -> String:
	var number: int = t.hub.line.number()
	if number != 0 and number != _wanted:
		return "in a lobby that nobody asked for"
	if number != 0:
		_joined += 1
		t.hub.line.leave()
		return ""
	if t.hub.window.page != "browser":
		# Back at the menu, or on the page before joining: sometimes on from there, sometimes to the list.
		if t.hub.window.page == "":
			t.hub.open()
		elif t.hub.window.page == "join" and _dice.randf() < 0.5:
			t.hub.window.page_of("join")._join()
		return ""
	var ids: Array = page._shown.map(func(r): return r.id)
	_shown_most = maxi(_shown_most, ids.size())
	for id in ids:
		if ids.count(id) != 1:
			return "a lobby twice"
	if page._chosen != 0 and not page._chosen in page._rows.map(func(r): return r.id):
		return "chosen is a lobby that isn't in the list"
	for r in page._shown:
		if page._rules.mod != "" and not page._rules.has_mod(r, page._rules.mod):
			return "a lobby without the mod that was picked"
	var join: Array = page.foot().filter(func(b): return b.text == "Join")
	if t.hub.window.page == "browser" and page._chosen == 0 and not join.is_empty() and join[0].off == "":
		return "Join without a lobby"
	return ""


func _host(n: int) -> void:
	var mods := range(8).filter(func(_m): return _dice.randf() < 0.4)
	var texts: Dictionary = WORLD.texts("Lobby %d" % n, WORLD.mods(mods), [{}, {"lock": "77"}, {"state": "playing"}, {"build": "old"}][_dice.randi() % 4])
	var people := {steam.FIRST_PLAYER + 40000 + n: {"name": "P%d" % n}}
	# The one friend sits in one lobby at a time, and that one is only for friends.
	var with_friend: bool = _dice.randf() < 0.2 and not FileAccess.file_exists(_file(_friends))
	if with_friend:
		people[steam.FIRST_PLAYER + 9002] = {"name": "Zed"}
	_ids.append(steam.put_lobby(texts, people, 4, 1 if with_friend else 2))
	if with_friend:
		_friends = _ids[-1]


func _file(id: int) -> String:
	return steam.folder.path_join("lobbies/%d" % id)
