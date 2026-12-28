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
