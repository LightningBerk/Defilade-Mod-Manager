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
	var zombies: int = WORLD.put(steam, "Come in", WORLD.mods([1, 2, 5, 0]), 2, {"map": "MADE UP SNOW", "kind": "FRONTLINES"}, 4, 2)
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
	t.ok("it says who", "Ana, with Zed (friend)" in t.words(), t.words())
	t.ok("a friend in a normal lobby brings nothing here", not "Normal" in _titles())
	await t.shot("finding-friend")
	page._field.text = "zed"
	page._on_typed("zed")
	t.ok("friends can be searched for", _titles() == ["Just us"], str(_titles()))
	page._show_all()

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


func _titles() -> Array:
	return page._shown.map(func(r): return r.title)


func _pick_lines() -> Array:
	return page._pick._list.get_children().map(func(l): return t.text_of(l))
