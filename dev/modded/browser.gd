extends SceneTree
# Tries the list of modded lobbies with a made-up Steam and made-up lobbies. Nothing of the game is needed.
#   godot --path dev/modded --script browser.gd [--resolution 1280x720] [-- --shots=<folder>]
# Without a screen: xvfb-run -a -s "-screen 0 1920x1080x24" in front of it.

const DIR := "../../crates/dmm-core/lobby/"
const ALL := 44

var failed := 0
var done := 0
var hub: Hub
var page
var shots := ""
var plain: Script


# The game's line to Steam, as far as our search uses it.
class Link extends Node:
	var on := true
	var answers_lost := 0
	var lobbies := {}                # number -> {key: text}, and "people"
	var asked := []
	var waiting: Array = []          # answers that Steam still owes
	var slow := false

	func ask_lobbies(who: String, filters: Array, done: Callable) -> void:
		asked.append([who, filters])
		waiting.append(done)
		if not slow:
			answer.call_deferred()

	func answer() -> void:
		if waiting.is_empty():
			return
		var out := []
		for id in lobbies:
			if lobbies[id].get("game") == "dmm_modded":
				out.append(id)
		waiting.pop_front().call(out)

	func give_up() -> void:
		answers_lost += 1
		waiting.pop_front().call([])

	func lobby_data(id: int, key: String) -> String:
		return str(lobbies.get(id, {}).get(key, ""))

	func member_count(id: int) -> int:
		return int(lobbies.get(id, {}).get("people", 0))

	func ping_place() -> String:
		return "here"

	func ping_between(_a: String, b: String) -> int:
		return int(b) if b.is_valid_int() else -1


class Lobby extends Node:
	var link: Link


class Line extends RefCounted:
	var problem := ""
	var lobby := Lobby.new()
	var scripts := {}

	func find() -> bool:
		return raw() != null and raw().link.on
	func raw():
		return lobby

	func script_of(path: String):
		return scripts.get(path)

	var joined := []

	func join(id: int) -> void:
		joined.append(id)

	func missing(_needs) -> Array:
		return []


# Any page beside ours. It notes what it was told.
class Other extends Control:
	var arg
	var news := []

	func setup(_hub) -> void: pass
	func opened(to) -> void: arg = to
	func closed() -> void: pass
	func refresh() -> void: pass
	func title() -> String: return "Other"
	func foot() -> Array: return []
	func back() -> bool: return false
	func update(row) -> void: news.append(row)
	func gone() -> void: news.append(null)


class Hub extends RefCounted:
	var line := Line.new()
	var window
	var consent_rules
	var look
	var told
	var parts := {}
	var have := {"running": [], "resting": []}

	func part(name: String):
		return parts.get(name)

	func panel(name: String):
		return parts.get(name)

	func mine() -> Dictionary:
		return have


func _script(path: String) -> GDScript:
	var made := GDScript.new()
	made.source_code = FileAccess.get_file_as_string(path)
	assert(made.source_code != "", path)
	made.reload()
	return made


func _made(code: String) -> GDScript:
	var made := GDScript.new()
	made.source_code = code
	made.reload()
	return made


func _initialize() -> void:
	_run()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	var here := ProjectSettings.globalize_path("res://").path_join(DIR)
	DirAccess.remove_absolute("user://dmm_modded_list.json")
	hub = Hub.new()
	hub.line.lobby.link = Link.new()
	hub.line.scripts = {
		"core/build_stamp.gd": _made("static func label():\n\treturn \"v1\"\n"),
		"core/lobby_door.gd": _made("static func listed_lock(link, id):\n\treturn link.lobby_data(id, \"lock\") != \"\"\nstatic func listed_out(link, id):\n\treturn link.lobby_data(id, \"kick\") == \"me\"\n"),
	}
	plain = _script(here.path_join("consent.gd"))
	hub.consent_rules = plain
	hub.look = _script(here.path_join("modded/look.gd")).new()
	hub.parts = {"create": Other, "join_page": Other, "room": Other}
	for name in ["browser", "browser_rules", "browser_search", "told", "mods_view"]:
		hub.parts[name] = _script(here.path_join("modded/%s.gd" % name))
	hub.told = hub.parts.told.new(plain)
	# Stand-ins for the parts that compare a lobby's mods with ours and say what it plays.
	hub.parts.compare = _made("static func compare(theirs, mine, more):\n\tif theirs == null: return {\"state\": \"unknown\", \"word\": \"Can't be told\", \"speaks\": true, \"rows\": []}\n\tvar run = mine.running.map(func(m): return m.id)\n\tvar rest = mine.resting.map(func(m): return m.id)\n\tvar rows = theirs.map(func(m): return {\"mod\": m, \"state\": \"same\" if m.id in run else (\"off\" if m.id in rest else \"missing\"), \"have\": {}})\n\tvar g = rows.filter(func(x): return x.state == \"missing\").size()\n\tvar t = rows.filter(func(x): return x.state == \"off\").size()\n\treturn {\"rows\": rows, \"speaks\": g + t > 0, \"state\": \"get\" if g > 0 else (\"load\" if t > 0 else \"same\"), \"word\": \"%d to get\" % g if g > 0 else (\"%d to turn on\" % t if t > 0 else \"You have all\")}\n")
	hub.parts.settings = _made("extends RefCounted\nstatic func words_of(get):\n\treturn {\"game\": get.call(\"g\"), \"mode\": get.call(\"m\"), \"rules\": get.call(\"r\")}\n")
	hub.parts.maps = _made("extends RefCounted\nstatic func words_of(get):\n\treturn {\"map\": get.call(\"map\"), \"detail\": \"\", \"code\": \"\"}\nstatic func picture(_get, wide):\n\tvar c = ColorRect.new()\n\tc.color = Color(0.3, 0.35, 0.3)\n\tc.custom_minimum_size = Vector2(wide, wide)\n\tc.size_flags_horizontal = 0\n\treturn c\n")
	hub.have = {"running": [{"id": "undead"}, {"id": "gore"}], "resting": [{"id": "uniforms"}]}

	_rules()
	var behind := ColorRect.new()
	behind.color = Color(0.3, 0.34, 0.3)
	behind.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(behind)
	hub.window = _script(here.path_join("modded/window.gd")).new()
	hub.window.setup(hub)
	root.add_child(hub.window)
	await _wait(3)
	await _page()
	# An error in a script ends it in the middle, without a word. Then the number doesn't fit.
	if done != ALL:
		print("FAILED  %d tries instead of %d" % [done, ALL])
	print("All tries passed." if failed == 0 and done == ALL else "%d tries FAILED." % failed)
	quit(0 if failed == 0 and done == ALL else 1)


func _check(what: String, good: bool) -> void:
	done += 1
	print(("ok      " if good else "FAILED  ") + what)
	if not good:
		failed += 1


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


func _shot(name: String) -> void:
	if shots != "":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(shots.path_join(name + ".png"))


# --- The rules alone -----------------------------------------------------------------------------------

func _row(r, id: int, texts := {}, seen := {}) -> Dictionary:
	return r.row(id, {"host": "Host %d" % id, "places": "4", "state": "open"}.merged(texts, true), {"people": 1, "mods": [], "fit": {"state": "same"}}.merged(seen, true))


func _rules() -> void:
	var r = hub.parts.browser_rules.new()
	r.plain = func(t, most): return plain.plain(t, most)
	var ids := func(rows): return rows.map(func(x): return x.id)
	var full := _row(r, 1, {}, {"people": 4})
	var good := _row(r, 2, {"title": "Big war"}, {"people": 3})
	var locked := _row(r, 3, {}, {"locked": true})
	var get := _row(r, 4, {"mode": "Conquest", "game": "Skirmish"}, {"people": 3, "fit": {"state": "get"}})
	var other := _row(r, 5, {}, {"same_game": false})
	var playing := _row(r, 6, {"state": "playing"})
	var all := [full, locked, get, other, playing, good]
	_check("the best are first: open, free to enter, with our mods", ids.call(r.shown(all)) == [2, 4, 3])
	r.only_open = false
	_check("without filters everything is there", r.shown(all).size() == 6)
	r.no_locked = true
	r.only_ready = true
	_check("locked ones and those with other mods can be hidden", ids.call(r.shown(all)).all(func(i): return not i in [3, 4]))
	r.show_all()
	r.typed = "  CONQ skir "
	_check("every word that is typed has to be somewhere", ids.call(r.shown(all)) == [4])
	r.typed = "gore"
	_check("lobbies can be found by a mod", ids.call(r.shown(all + [_row(r, 9, {}, {"mods": [{"id": "gore", "name": "Brutal Gore"}]})])) == [9])
	r.typed = ""
	r.sort_by("people")
	var up: Array = ids.call(r.shown(all))
	r.sort_by("people")
	_check("a second click turns the order round", up[0] == 1 and ids.call(r.shown(all)).back() == 1)
	r.sort_by("people")
	_check("a third one goes back to the best", r.sort == "best" and not r.down)
	_check("equal ones keep their places", ids.call(r.shown(all)) == ids.call(r.shown([good, playing, other, get, locked, full])))
	_check("while pointed at, lines stay where they are", ids.call(r.held([good, get, full], [1, 3, 2])) == [1, 2, 4])
	var bad: Dictionary = r.row(7, {"host": "\u202e\u200b", "title": "A".repeat(5000), "places": "99999999999", "state": "<b>"}, {"people": -5, "delay": 1 << 40, "more": -3, "mods": "x"})
	_check("whatever a stranger writes becomes a harmless row", bad.host == "A player" and bad.title.length() == 40 and bad.places == 0 and bad.state == "open" and bad.people == 0 and bad.delay <= 9999 and bad.more == 0 and r.fit_of(bad) == r.Fit.UNKNOWN)
	_check("a list that can't be read comes behind the readable ones", ids.call(r.shown([_row(r, 8, {}, {"mods": null, "fit": {}}), good])) == [2, 8])
	r.take({"sort": "nonsense", "game": 7, "only_open": "x", "down": 1})
	_check("a damaged file with the filters does no harm", r.sort == "best" and not r.down and r.only_open)
	r.take(["x"])
	r.sort = "delay"
	var again = hub.parts.browser_rules.new()
	again.plain = r.plain
	again.take(JSON.parse_string(JSON.stringify(r.keep())))
	_check("the filters come back the next time", again.keep() == r.keep())


# --- The page ---------------------------------------------------------------------------------------------

const MODS := {"undead": "The Undead", "gore": "Brutal Gore", "uniforms": "Winter Uniforms Remastered", "guns": "Heavy Guns", "sound": "Deep Sounds"}


func _lobby(title: String, host: String, more := {}, mods := ["undead"]) -> Dictionary:
	return {"game": "dmm_modded", "build": "v1", "mm": "1", "mm_title": title, "host": host, "state": "open", "places": "4", "people": 1, "g": "Skirmish", "m": "Conquest", "r": "500 tickets", "map": "Snow town, large"}.merged(hub.told.marks(mods.map(func(m): return {"id": m, "name": MODS.get(m, m), "version": "1.2.0", "print": "0123456789ab",
		"kind": "everyone" if m != "gore" else "visual", "asks": 1, "page": 0, "hint": ""}), "1.3.2"), true).merged(more, true)


func _click(at: Vector2, twice := false) -> void:
	for part in [[true, false], [false, false]] + ([[true, true], [false, false]] if twice else []):
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = part[0]
		e.double_click = part[1]
		e.position = at
		e.global_position = at
		root.push_input(e)
		await process_frame


func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.pressed = down
		root.push_input(e)
	await _wait(2)


func _middle(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _titles() -> Array:
	return page._list.get_children().map(func(l): return l.get_node("Cells/title/Upper").text)


func _again() -> void:
	page._look_now()
	await _wait(6)


func _page() -> void:
	var link: Link = hub.line.lobby.link
	link.slow = true
	hub.window.go("browser")
	page = hub.window.page_of("browser")
	await _wait(3)
	_check("it asks at once, for modded lobbies only and in our name", link.asked.size() == 1 and link.asked[0][0] == "dmm_modded" and ["str", "game", "dmm_modded"] in link.asked[0][1])
	_check("it says that it is looking", page._empty.visible and "Looking" in page._empty.get_node("Head").text)
	await _shot("1-looking")
	link.give_up()
	await _wait(3)
	_check("no answer isn't told as no lobbies", "can't be shown" in page._empty.get_node("Head").text)
	link.slow = false
	await _again()
	_check("an empty list says what to do", "No modded lobbies" in page._empty.get_node("Head").text)
	_check("then hosting is the button that stands out", page.foot()[1].main and not page.foot()[2].main and page.foot()[2].off != "")
	await _shot("2-none")

	link.lobbies = {
		11: _lobby("Friday night, no rush", "Marla", {"people": 3, "mm_at": "38"}),
		12: _lobby("", "Old Tom", {"people": 2, "mm_at": "61", "m": "Legacy", "r": ""}, ["undead", "gore"]),
		13: _lobby("Winter war", "Kestrel", {"people": 2, "mm_at": "24"}, ["undead", "uniforms"]),
		14: _lobby("Everything at once, please bring patience", "A very long name of a host who likes long names", {"people": 1, "mm_at": "210", "g": "Frontlines", "m": "", "map": "Industrial town by the river"}, MODS.keys()),
		15: _lobby("Clan practice", "Rook", {"lock": "x", "people": 1, "mm_at": "45"}),
		16: _lobby("Already fighting", "Bram", {"state": "playing", "people": 4}),
		17: _lobby("From an older game", "Ines", {"build": "v0"}),
		18: _lobby("Not for you", "Grudge", {"kick": "me"}),
		19: _lobby("Damaged list", "Glitch", {"mm_mods": "[[[", "mm_n": "3", "people": 1}),
		20: _lobby("A normal lobby", "Nobody", {"game": "defilade"}),
	}
	await _again()
	if OS.is_stdout_verbose():
		print(_titles())
	_check("lobbies that are open are shown, the best first", _titles() == ["Friday night, no rush", "Old Tom's lobby", "Winter war", "Everything at once, please bring patienc", "Damaged list", "Clan practice"])
	_check("it says how many are hidden", "3 hidden" in page._count.text and page._all.visible)
	_check("nothing is chosen by itself", page._chosen == 0)
	await _shot("3-list")
	await _click(_middle(page._lines[14]))
	_check("a click chooses", page._chosen == 14 and page._lines[14].button_pressed and hub.window.page == "browser")
	_check("Join is there although mods are missing", page.foot()[2].off == "" and page.foot()[2].main)
	await _wait(3)
	await _shot("4-chosen")
	var picture = page._picture
	link.lobbies[14].people = 2
	await _again()
	_check("the map's picture stays while the rest changes", picture != null and page._picture == picture and page._told.people == 2)
	link.lobbies[14].people = 1
	await _again()
	await _key(KEY_UP)
	_check("arrow keys choose the next one", page._chosen == 13)
	await _key(KEY_ENTER)
	var other = hub.window.page_of("join")
	_check("Enter goes on to the page about the mods, if there is something to say", hub.window.page == "join" and other.arg.id == 13 and hub.line.joined.is_empty())
	link.lobbies[13].people = 3
	page._next = 0.0
	await _wait(6)
	_check("that page hears how the lobby changes", other.news.size() == 1 and other.news[0].people == 3)
	var kept: Dictionary = link.lobbies[13]
	link.lobbies.erase(13)
	page._next = 0.0
	await _wait(6)
	_check("and when it is gone", other.news.size() == 2 and other.news[1] == null)
	link.lobbies[13] = kept
	link.lobbies[13].people = 2
	hub.window.back()
	await _wait(6)
	_check("on the way back the choice is still there", hub.window.page == "browser" and page._chosen == 13 and page._watched == 0)
	await _click(_middle(page._lines[11]), true)
	_check("a double click joins at once when the mods are the same, and only once", hub.line.joined == [11] and hub.window.page == "browser")

	# The list changes while the player points at it.
	var move := InputEventMouseMotion.new()
	move.position = _middle(page._lines[12])
	move.global_position = move.position
	root.push_input(move)
	root.warp_mouse(move.position)
	await _wait(3)
	var before := _titles()
	link.lobbies[13].people = 4
	link.lobbies[12].people = 3
	link.lobbies[21] = _lobby("Brand new", "Zoe", {"people": 3, "mm_at": "10"})
	link.lobbies.erase(15)
	await _again()
	var now := _titles()
	before.erase("Clan practice")
	before.erase("Winter war")
	_check("nothing moves away under the pointer, new ones come below", now == before + ["Brand new"])
	_check("the choice and the focus stay", page._chosen == 11 and page._lines[11].has_focus())
	link.lobbies.erase(11)
	await _again()
	_check("when the chosen lobby closes, keys still lead somewhere", page._focused_line() != 0)

	await _click(_middle(page._ticks.only_ready))
	_check("a filter works at once", _titles().size() == 2 and page._ticks.only_ready.button_pressed)
	await _click(_middle(page._field))
	page._field.text = "zzz"
	page._on_typed("zzz")
	await _wait(3)
	_check("a search without a result says so", "filters" in page._empty.get_node("Head").text)
	await _shot("5-nothing-fits")
	await _click(_middle(page._all))
	_check("Show all brings everything back", page._shown.size() == link.lobbies.size() - 1 and page._field.text == "")
	await _wait(2)
	page._choose(18)
	_check("who was removed can't join, and hears why", "removed" in page.foot()[2].off)
	await _wait(3)
	await _shot("6-all")
	await _click(_middle(page._heads.title))
	var names: Array = _titles().map(func(t): return t.to_lower())
	var sorted := names.duplicate()
	sorted.sort()
	_check("a click on a head sorts", names == sorted)

	# Steam fails while there is a list.
	link.slow = true
	page._look_now()
	await _wait(2)
	link.give_up()
	await _wait(3)
	_check("the old list stays when Steam doesn't answer, and says so", page._shown.size() > 3 and "didn't answer" in page._count.text)
	link.slow = false
	link.on = false
	page._look_now()
	await _wait(3)
	_check("without Steam it says what to do", "Start Steam" in page._count.text)
	link.on = true

	# As many as there can be, with texts meant to hurt.
	link.lobbies = {}
	for i in 140:
		link.lobbies[1000 + i] = _lobby("\u202e[b]x[/b]\n\n" + "W".repeat(300), "M".repeat(200), {"people": i % 5, "g": "Game %d" % (i % 30), "map": "\u0301".repeat(200), "places": "-4", "mm_at": "9999999"},
			range(60).map(func(k): return "mod_%d_%d" % [i, k]))
	var start := Time.get_ticks_msec()
	page._look_now()
	var worst := 0
	# Without the drawing, which takes long on a computer without a graphics card.
	page.set_process(false)
	while page._search.searching or page._due:
		await process_frame
		var from := Time.get_ticks_usec()
		page._process(0.016)
		worst = maxi(worst, Time.get_ticks_usec() - from)
	page.set_process(true)
	print("        100 lobbies with 60 mods each: %d ms in all, at most %.1f ms in a frame" % [Time.get_ticks_msec() - start, worst / 1000.0])
	_check("never more than a hundred lines", page._rows.size() == 100 and page._list.get_child_count() == 100)
	_check("no frame takes long", worst < 40000)
	await _wait(3)
	page._choose(page._shown[3].id)
	await _wait(3)
	_check("long texts push nothing out of the page", page._side.get_global_rect().end.x <= page.get_global_rect().end.x + 1.0 and page._scroll.get_global_rect().end.x < page._side.get_global_rect().position.x)
	await _shot("7-hostile")
	hub.window.close()
	var asked := link.asked.size()
	page._next = 0.0
	await _wait(5)
	_check("a closed page asks nobody", link.asked.size() == asked)
