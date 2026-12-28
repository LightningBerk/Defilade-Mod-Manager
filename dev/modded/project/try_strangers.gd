extends RefCounted
# What the review of 28 December 2026 found: our lobby and the game's own in each other's way, people whose name nobody can
# see, a host who takes our label off, and lists of mods whose writer has gone.

const WORLD := preload("res://world.gd")
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([1, 2]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await _normal_after_ours()
	await _unseen_names()
	await _label_goes()
	await _writer_goes()
	await _reloaded_while_opening()
	_many_words()
	_huge_numbers()


func _is_normal(what: String) -> void:
	await t.until(func(): return t.me.lobby.lobby != 0)
	await t.wait(0.8)
	var lb = t.me.lobby
	t.ok(what, lb.lobby != 0 and t.me.link.lobby_data(lb.lobby, "game") == "defilade" and t.me.link.lobby_data(lb.lobby, "mm") == "" and t.hub.line.number() == 0,
		"lobby %d, label '%s'" % [lb.lobby, t.me.link.lobby_data(lb.lobby, "game")])
	lb.leave()
	await t.wait(0.3)


# Whoever gives up on ours and opens a lobby on the game's own page gets that one, and it stays theirs.
func _normal_after_ours() -> void:
	var steam = t.me.steam
	var lb = t.me.lobby
	var ours := {"title": "Ours", "public": true, "password": "", "words": {}}
	steam.faults = {"no_create": true}
	t.hub.line.open(ours)
	t.hub.line._wait = 0.05
	t.ok("Steam never answers: ours is given up", await t.until(func(): return not t.hub.line.busy()))
	steam.faults = {}
	lb.host(true)
	await _is_normal("a normal lobby right after that stays open and normal")
	t.hub.line._late = false
	lb._makes = []
	steam.faults = {"no_create": true}
	t.hub.line.open(ours)
	t.hub.line._wait = 0.05
	await t.until(func(): return not t.hub.line.busy())
	lb.make_lost = 0
	await t.wait(0.1)
	lb.make_lost = 20000
	steam.faults = {}
	lb.host(true)
	await _is_normal("the same once the game expects no answer to ours any more")
	t.hub.line._late = false
	lb._makes = []
	t.hub.line.open(ours)
	t.ok("ours is on its way", t.hub.line.busy())
	await t.wait(0.05)
	lb.host(true)
	await _is_normal("a normal lobby while ours is still on its way: the last wish counts")
	# And without all that, a late answer to ours alone still goes away again.
	lb._makes = []
	steam.faults = {"delay_ms": 300}
	t.hub.line.open(ours)
	t.hub.line._wait = 0.05
	await t.until(func(): return not t.hub.line.busy())
	await t.wait(1.2)
	t.ok("a late answer to ours alone opens nothing", lb.lobby == 0)
	steam.faults = {}


# A line without a name looks like one that we wrote ourselves.
func _unseen_names() -> void:
	t.hub.line.open({"title": "Names", "public": true, "password": "", "words": {}})
	await t.until(func(): return t.hub.window.page == "room")
	var n := 0
	for name in ["\u3164", "\u200b\u2060", "\ufe0f", "\u034f\u034f", "\u180b", "\U01d173"]:
		var one: Node = t.robot(name)
		one.lobby.join(t.me.lobby.lobby)
		await t.until(func(): return one.lobby.lobby != 0 and t.me.lobby.members.has(one.number))
		await t.wait(0.3)
		var says := "The lobby has no password any more %d" % n
		n += 1
		one.lobby.say(says)
		await t.until(func(): return says in t.words())
		var signed := false
		for label in t.hub.window.find_children("*", "Label", true, false):
			if label.text == says:
				var before: Node = label.get_parent().get_child(0)
				signed = before != label and before.text == "a player"
		t.ok("a line by %s says that a player wrote it" % name.c_escape().uri_encode(), signed)
		t.ok("and their seat isn't blank", t.hub.line.people().all(func(p): return t.hub.consent_rules.plain(p.name, 28) != ""))
		one.lobby.leave()
		await t.wait(0.2)
	t.ok("a mod can't have an unseen letter in its id", not t.hub.consent_rules.can_show({"id": "glass_ui\ufe0f", "print": "0123456789ab", "kind": ""}))
	t.hub.line.leave()
	await t.wait(0.2)


func _label_goes() -> void:
	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Now you see me", WORLD.mods([1])))
	await t.until(func(): return host.lobby.lobby != 0)
	await t.wait(0.2)
	t.hub.line.join(host.lobby.lobby)
	await t.until(func(): return t.hub.window.page == "room")
	host.link.set_lobby_data(host.lobby.lobby, "game", "something else")
	await t.until(func(): return t.hub.window.page != "room")
	await t.wait(0.1)
	t.ok("we are still in it", t.me.lobby.lobby == host.lobby.lobby)
	t.ok("and nobody says that we aren't", not "no longer in it" in t.words() and "still in it" in t.words(), t.words().right(300).c_escape())
	t.me.lobby.leave()
	host.lobby.leave()
	await t.wait(0.3)


# Steam makes somebody else the owner, and without the manager nobody writes the list anew.
func _writer_goes() -> void:
	var told = t.hub.told
	var steam = t.me.steam
	var with := {"mm_by": str(steam.FIRST_PLAYER + 7)}
	var here := WORLD.texts("x", WORLD.mods([1, 2]), with.merged({"seats": "w1:%s,e1:%d" % [with.mm_by, steam.FIRST_PLAYER + 8]}))
	var gone := WORLD.texts("x", WORLD.mods([1, 2]), with.merged({"seats": "w1:0,e1:%d" % (steam.FIRST_PLAYER + 8)}))
	var none := WORLD.texts("x", WORLD.mods([1, 2]), with.merged({"seats": ""}))
	var read := func(texts: Dictionary) -> Dictionary: return told.read(func(key): return texts.get(key, ""))
	t.ok("who wrote the list still sits there", read.call(here).get("left") == false)
	t.ok("they have gone: the list says so", read.call(gone).get("left") == true)
	t.ok("nobody sits anywhere: nothing is claimed", read.call(none).get("left") == false)
	t.ok("in words, too", told.gone(read.call(gone)) != "" and told.gone(read.call(here)) == "")
	for seats in ["w1:1,".repeat(1600), ":::,,", "w1:99999999999999999999999", "x".repeat(8000)]:
		read.call(WORLD.texts("x", [], with.merged({"seats": seats})))
	t.ok("nonsense there does no harm", true)


# Our mod goes while Steam still opens our lobby. Nobody would know that a normal public one stands there. Last, because
# the page has to go for it.
func _reloaded_while_opening() -> void:
	var steam = t.me.steam
	var lb = t.me.lobby
	if lb.lobby != 0:
		lb.leave()
	await t.wait(0.3)
	var ours := {"title": "Ours", "public": true, "password": "", "words": {}}
	for case in ["ours alone", "a normal one asked for before", "a normal one asked for afterwards", "Steam says no"]:
		var line = t.hub.line.get_script().new()
		line.setup(t.hub.line._get_game)
		t.add_child(line)
		await t.until(line.find)
		lb._makes = []
		steam.faults = {"delay_ms": 300}
		if case == "Steam says no":
			steam.faults["create"] = 2
		line.open(ours)
		t.ok("%s: on its way" % case, line.busy())
		if case.ends_with("before"):
			lb.host(true)
		line.let_go()
		line.queue_free()
		await t.wait(0.05)
		if case.ends_with("afterwards"):
			lb.host(true)
		await t.wait(1.5)
		if case.begins_with("a normal"):
			t.ok("%s: it stays" % case, lb.lobby != 0 and t.me.link.lobby_data(lb.lobby, "game") == "defilade")
		else:
			t.ok("%s: no lobby is left open" % case, lb.lobby == 0, "lobby %d" % lb.lobby)
		if lb.lobby != 0:
			lb.leave()
			await t.wait(0.3)
		# Whatever we left behind is used up: the next normal lobby is the player's.
		steam.faults = {}
		lb._makes = []
		lb.host(true)
		await t.wait(0.8)
		t.ok("%s: the next normal lobby stays" % case, lb.lobby != 0)
		lb.leave()
		await t.wait(0.3)


# Lobbies full of words that look like what the player typed, with a mistake in it.
func _many_words() -> void:
	var rules = t.hub.window.page_of("browser")._rules.get_script().new()
	var rows := []
	for i in 200:
		var mods := []
		for m in 60:
			mods.append({"name": " ".join(range(6).map(func(n): return "tank%d" % (i * 360 + m * 6 + n))), "id": "m%d" % m, "kind": "", "asks": 1})
		rows.append({"title": "", "host": "", "game": "", "mode": "", "map": "", "rules": "", "friends": [], "mods": mods})
	rules.typed = "tankk tamk zzzzz"
	var words := 0
	for near in rules._similar(rows).values():
		words += near.size()
	t.ok("a list full of similar words doesn't stand still over a typing mistake", words > 0 and words < 50, "%d words to look for in every lobby" % words)


class Counter extends Logger:
	var lines := 0
	func _log_error(_f: String, _file: String, _line: int, _code: String, _why: String, _editor: bool, _type: int, _traces: Array[ScriptBacktrace]) -> void:
		lines += 1


# Godot writes a line for each number that is far too large. With a list full of them, looked at again and again, that adds up.
func _huge_numbers() -> void:
	var rules = t.hub.window.page_of("room")._panels.settings.rules
	var count := Counter.new()
	var nines := "9".repeat(20)
	var noisy := []
	OS.add_logger(count)
	for game: String in rules._games().games():
		for key: String in rules._all_keys():
			for text in [nines, nines + "," + nines, nines + "x" + nines, "e1:" + nines]:
				var before := count.lines
				rules.words_of(func(k): return game if k == "map" else text if k == key else "")
				if count.lines > before:
					noisy.append(key)
		for text in [nines, nines + "," + nines, nines + ":" + nines, "g1:" + nines]:
			var before := count.lines
			t.hub.window.page_of("room")._panels.maps.words_of(func(k): return game if k == "map" else text)
			if count.lines > before:
				noisy.append("the map of " + game)
	OS.remove_logger(count)
	t.ok("huge numbers in a listed lobby don't fill the log", noisy.is_empty(), str(noisy))
