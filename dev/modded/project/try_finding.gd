extends RefCounted
# Finding a lobby among many: by a mod, by a game, by a friend who is in it. And what the list says while
# Steam lets the player in, when it doesn't, and when there are more lobbies than it gives at once.

const WORLD := preload("res://world.gd")
var t: Node
var page


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([2]))
	var steam = t.me.steam
	var quiet: int = WORLD.put(steam, "Tanks at dawn", WORLD.mods([2, 6]), 1, {}, 4, 1)
	var zombies: int = WORLD.put(steam, "Come in", WORLD.mods([1, 2, 5, 0]), 2, {"host": "Friend  Zed (friend)", "map": "MADE UP SNOW", "kind": "FRONTLINES"}, 4, 2)
	var closed: int = WORLD.put(steam, "Behind a password", WORLD.mods([2]), 1, {"lock": "77"}, 4, 3)
	# Only for friends, so no search finds it. The friend sits in there, and another one only in a normal lobby.
	var private: int = steam.put_lobby(WORLD.texts("Just us", WORLD.mods([2]), {"host": "Ana"}), {steam.FIRST_PLAYER + 9001: {"name": "Ana"}, steam.FIRST_PLAYER + 9002: {"name": "Zed"}}, 4, 1)
	steam.put_lobby(WORLD.texts("Normal", [], {"game": "defilade"}), {steam.FIRST_PLAYER + 9003: {"name": "Jun"}}, 4)
	steam.friends = [steam.FIRST_PLAYER + 9002, steam.FIRST_PLAYER + 9003, steam.FIRST_PLAYER + 9004]
	for one in steam.friends:
		steam.getFriendPersonaName(one)
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.wait(0.3)
	await t.press("Modded multiplayer")
	page = t.hub.window.page_of("browser")
	t.ok("a friend's lobby is there although no search finds it, and stands first", await t.until(func(): return page._shown.size() == 4 and page._shown[0].id == private), str(_titles()))
	t.ok("it says who", "Ana, with Zed" in t.words() and _is_tagged(private), t.words())
	t.ok("nobody else has the mark, whatever they write into their name", not _is_tagged(quiet) and not _is_tagged(zombies))
	t.ok("a friend in a normal lobby brings nothing here", not "Normal" in _titles())
	await t.shot("finding-friend")
	page._field.text = "zed"
	page._on_typed("zed")
	t.ok("friends can be searched for", _titles().has("Just us") and _titles().size() == 2, str(_titles()))
	page._show_all()

	# Written as people write.
	for pair in [["40k", "Come in"], ["40000", "Come in"], ["warhamer", "Come in"], ["wrahammer", "Come in"], ["tamks", "Tanks at dawn"], ["pasword", "Behind a password"]]:
		page._on_typed(pair[0])
		t.ok("\"%s\" finds it" % pair[0], pair[1] in _titles(), str(_titles()))
	t.ok("and the list says that it guessed", "Similar" in page._count.text, page._count.text)
	page._on_typed("tanks")
	t.ok("what is found needs no guess", _titles() == ["Tanks at dawn"] and not "Similar" in page._count.text, page._count.text)
	page._field.text = "qqqqq"
	page._on_typed("qqqqq")
	t.ok("nothing like it: the way to the list of mods", _titles().is_empty() and "Looking for a mod" in t.words(), str(_titles()))
	await t.shot("finding-nothing")
	t.ok("one press brings the list back", await t.press("Show all") and _titles().size() == 4)

	# By a mod.
	await t.press("Mod:")
	await t.wait(0.2)
	t.ok("the list of mods opens and has the focus", page._pick.is_open and page._pick.is_ancestor_of(t.get_viewport().gui_get_focus_owner()))
	t.ok("each mod with its number of lobbies, the most common first", _pick_lines().slice(0, 3) == ["Any mod", "Glass UI 4 lobbies", "Brutal Gore 1 lobby"], str(_pick_lines()))
	await t.shot("finding-mods")
	await t.key(KEY_ESCAPE)
	t.ok("Esc closes only that", not page._pick.is_open and t.hub.window.page == "browser" and page._mods.has_focus())
	await t.press("Mod:")
	await t.wait(0.1)
	for one in page._pick._list.get_children():
		if one.get_meta("id") == "tank_pack":
			await t.click(one)
	await t.wait(0.1)
	t.ok("one press leaves the lobbies with it", _titles() == ["Tanks at dawn"] and "Tank" in page._mods.text, "%s %s" % [_titles(), page._mods.text])
	t.ok("the first of them is chosen, so that Join stands out", page._chosen == quiet and page.foot()[2].main)
	t.ok("and it says how many are hidden", "3 hidden" in page._count.text, page._count.text)
	await t.shot("finding-by-mod")
	await t.press("Show all")
	t.ok("Show all takes it back", _titles().size() == 4 and page._mods.text == "Mod:  any")
	await t.press("Game:")
	await t.wait(0.1)
	var games := _pick_lines()
	t.ok("the games too", games.size() == 3 and games[0] == "All games", str(games))
	page._pick._list.get_child(1).pressed.emit()
	t.ok("chosen by one press", _titles() == ["Come in"], str(_titles()))
	page._show_all()
	page._rules.typed = "gore"
	t.ok("the mod that was searched for is named first", page._mods_word(page._row_of(zombies)).begins_with("4 mods: Brutal Gore"), page._mods_word(page._row_of(zombies)))
	page._rules.typed = ""
	t.ok("otherwise the one that is missing", page._mods_word(page._row_of(zombies)).begins_with("4 mods: Warhammer"), page._mods_word(page._row_of(zombies)))

	# Steam doesn't answer.
	page._choose(closed)
	steam.faults.no_join = true
	await t.press("Join")
	await t.wait(0.1)
	t.ok("it says that it's joining", t.button("Joining") != null and t.button("Joining").disabled)
	await t.shot("finding-joining")
	page._join()
	await t.key(KEY_ESCAPE)
	t.ok("Esc stops that and stays in the list", t.hub.line.joining() == 0 and t.hub.window.page == "browser" and t.button("Joining") == null)
	await t.press("Join")
	await t.wait(0.1)
	t.hub.line._join_wait = 0.1
	t.ok("without an answer it gives up and says so", await t.until(func(): return "didn't answer" in t.words()) and t.hub.line.joining() == 0)
	await t.until(func(): return t.button("Join") != null)
	t.ok("and Join can be pressed again", not t.button("Join").disabled)
	steam.faults.erase("no_join")
	steam.faults.join = 4
	await t.press("Join")
	await t.until(func(): return t.hub.line.joining() == 0)
	t.ok("a refusal comes with its reason", t.hub.window.page == "browser" and t.hub.window._news.text != "", t.hub.window._news.text)
	steam.faults.erase("join")
	# The list is right again by itself, and the lobby still open.
	await t.press("Join")
	t.ok("then it works", await t.until(func(): return t.hub.window.page == "room"))
	t.hub.line.leave()
	await t.wait(0.4)

	# Steam lets the player in after they have given up. Nobody may end up in a lobby then, and the list stays as it is.
	await t.until(func(): return page._shown.size() == 4)
	page._choose(quiet)
	steam.faults.delay_ms = 400
	await t.press("Join")
	await t.wait(0.1)
	await t.key(KEY_ESCAPE)
	var side: int = page._side.get_node("Scroll").scroll_vertical
	var moved := []
	for n in 12:
		await t.wait(0.1)
		if t.hub.window.page != "browser" or page._chosen != quiet or t.hub.line.number() != 0 or page._side.get_node("Scroll").scroll_vertical != side:
			moved.append(n)
	t.ok("Steam's late answer puts nobody into a lobby and moves nothing", moved.is_empty() and steam._in.is_empty() and t.hub.line.joining() == 0, "%s %s" % [moved, steam._in.keys()])
	# An invitation that was accepted meanwhile isn't thrown away with it.
	await t.press("Join")
	await t.wait(0.1)
	t.hub.line.raw().join(zombies)
	t.hub.line.stop_joining()
	t.ok("but an invitation accepted meanwhile still counts", await t.until(func(): return t.hub.line.number() == zombies), str(t.hub.line.number()))
	t.hub.line.leave()
	steam.faults.erase("delay_ms")
	await t.wait(0.4)

	# Friends with strange names, and one whose lobby goes away between two looks.
	if t.hub.window.page != "browser":
		t.hub.window.go("browser")
	var hostile: String = "[b]Zed[/b]\n\u202e" + "Z".repeat(300)
	var odd: int = steam.put_lobby(WORLD.texts("Odd names", WORLD.mods([2])), {steam.FIRST_PLAYER + 9005: {"name": "x"}, steam.FIRST_PLAYER + 9006: {"name": "y"}}, 6, 1)
	steam.friends += [steam.FIRST_PLAYER + 9005]
	steam._named[steam.FIRST_PLAYER + 9005] = ""
	page._look_now()
	await t.until(func(): return "Odd names" in _titles() and not page._search.searching)
	t.ok("a friend without a name is still one", _is_tagged(odd) and page._row_of(odd).friends == ["a friend"], str(page._row_of(odd).get("friends")))
	steam.friends += [steam.FIRST_PLAYER + 9006]
	steam._named[steam.FIRST_PLAYER + 9006] = hostile
	page._look_now()
	await t.until(func(): return page._row_of(odd).get("friends", []).size() == 2)
	var said: String = page._row_of(odd).friends[-1]
	t.ok("a hostile name stays one short line", said.length() <= 60 and not "\n" in said and not "\u202e" in said, said)
	page._choose(odd)
	await t.shot("finding-odd-friends")
	var times: int = steam.asked_for.count(odd)
	for n in 3:
		page._look_now()
		await t.until(func(): return not page._search.searching)
	t.ok("Steam isn't asked for a friend's lobby at every look", times == 1 and steam.asked_for.count(odd) == 1, str(steam.asked_for.count(odd)))
	await t.press("Refresh")
	await t.until(func(): return not page._search.searching)
	t.ok("but with Refresh", steam.asked_for.count(odd) == 2, str(steam.asked_for.count(odd)))
	DirAccess.remove_absolute(steam.folder.path_join("lobbies/%d" % odd))
	page._look_now()
	t.ok("a friend's lobby that is gone leaves the list", await t.until(func(): return not "Odd names" in _titles()) and not page._search._asked.has(odd))
	steam.friends = steam.friends.slice(0, 3)

	# A list that isn't true any more, as told.gd notices it.
	page._choose(quiet)
	t.ok("nothing is said about a list that its writer stands by", page._row_of(quiet).note == "")
	steam.alter(quiet, func(l: Dictionary) -> void:
		l.data["mm_by"] = str(steam.FIRST_PLAYER + 7)
		l.data["seats"] = "w1:0,e1:%d" % (steam.FIRST_PLAYER + 8))
	page._look_now()
	t.ok("a list from somebody who left is marked beside the mods", await t.until(func(): return "isn't on a seat" in t.words()) and not t.button("Join").disabled)
	await t.shot("finding-note")
	await t.press("Join")
	t.ok("and on the page before joining, where Join stays", await t.until(func(): return t.hub.window.page == "join") and "isn't on a seat" in t.words() and not t.button("Join").disabled)
	await t.shot("finding-note-join")
	t.hub.window.back()
	await t.wait(0.2)

	# Waiting for a lobby in another window.
	t.hub.window.close()
	for id in [quiet, zombies, closed, private]:
		steam.alter(id, func(l: Dictionary) -> void: l.joinable = false)
	steam.friends = []
	await t.press("Modded multiplayer")
	await t.until(func(): return page._ever and page._shown.is_empty())
	page._is_here = func(): return false
	var before: int = steam.asked
	page._next = 0.0
	await t.wait(0.3)
	t.ok("in the background it doesn't ask every few seconds", steam.asked == before)
	steam.alter(quiet, func(l: Dictionary) -> void: l.joinable = true)
	page._next = page.AGAIN - page.AWAY
	t.ok("but once a minute, and calls the player when somebody hosts", await t.until(func(): return page.called == 1 and page._shown.size() == 1))
	page._next = page.AGAIN - page.AWAY
	await t.wait(0.6)
	t.ok("only once", page.called == 1)
	page._is_here = func(): return true

	# More than Steam gives at once, and the first hundred are battles that run.
	for id in [quiet, zombies, closed, private]:
		DirAccess.remove_absolute(steam.folder.path_join("lobbies/%d" % id))
	for n in 104:
		steam.put_lobby(WORLD.texts("Battle %d" % n, [], {"state": "playing"}), {steam.FIRST_PLAYER + 20000 + n: {"name": "B%d" % n}}, 4, 2, steam.FIRST_LOBBY + n)
	steam.put_lobby(WORLD.texts("The open one", []), {steam.FIRST_PLAYER + 30000: {"name": "Last"}}, 4, 2, steam.FIRST_LOBBY + 9000000000)
	await t.until(func(): return not page._search.searching)
	var asked: int = steam.asked
	page._look_now()
	t.ok("the open one is found behind a hundred battles", await t.until(func(): return "The open one" in _titles(), 6.0), str(_titles()))
	t.ok("with two questions and no more", steam.asked - asked == 2, str(steam.asked - asked))
	t.ok("and the list doesn't claim to miss any", not page._search.is_cut)


func _is_tagged(id: int) -> bool:
	return page._lines.has(id) and page._lines[id].get_node("Cells/title/First/Friend").visible


func _titles() -> Array:
	return page._shown.map(func(r): return r.title)


func _pick_lines() -> Array:
	return page._pick._list.get_children().map(func(l): return t.text_of(l))
