extends RefCounted
# From the menu into a lobby with the keys alone, by what has the focus: nothing here knows where a button is.

const WORLD := preload("res://world.gd")
var t: Node
var page


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([2]))
	var steam = t.me.steam
	WORLD.put(steam, "Tanks at dawn", WORLD.mods([2]), 1, {}, 4, 1)
	WORLD.put(steam, "Tanks at dusk", WORLD.mods([2, 6]), 1, {}, 4, 2)
	WORLD.put(steam, "Come in", WORLD.mods([1, 5]), 2, {"kind": "FRONTLINES"}, 4, 2)
	await t.until(func(): return t.button("Modded multiplayer") != null)
	t.button("Modded multiplayer").grab_focus()
	await t.key(KEY_ENTER)
	page = t.hub.window.page_of("browser")
	await t.until(func(): return page._shown.size() == 3)
	await t.wait(0.2)
	t.ok("the page opens with something in focus", _at() != "", _at())

	# Search, and on into the list.
	await _ctrl_f()
	t.ok("Ctrl+F goes to the search", page._field.has_focus(), _at())
	await t.type("tamks")
	t.ok("the search guesses", page._shown.size() == 2, str(page._shown.size()))
	await t.key(KEY_ENTER)
	t.ok("Enter goes on into the list", "Tanks at" in _at(), _at())
	var first := _at()
	await t.key(KEY_DOWN)
	t.ok("down is the next lobby, and it is chosen", _at() != first and "Tanks at" in _at() and page._shown.any(func(r): return r.id == page._chosen and r.title in _at()), _at())
	await t.shot("finding-keys")
	await t.key(KEY_ENTER)
	await t.wait(0.2)
	t.ok("Enter leads on: to the page before joining, or straight in", t.hub.window.page != "browser" or t.hub.line.joining() != 0, t.hub.window.page)

	# Back without joining, to the same lobby with the same search.
	if t.hub.window.page == "join":
		t.ok("there the way on has the focus", _at() != "", _at())
		await t.key(KEY_ESCAPE)
		await t.wait(0.2)
		t.ok("Esc leads back to the same lobby", t.hub.window.page == "browser" and "Tanks at" in _at() and page._field.text == "tamks", _at())

	# A filter by the keys: Space, and nothing is left.
	await _ctrl_f()
	page._field.select_all()
	await t.type("qqqqq")
	await t.key(KEY_ENTER)
	t.ok("Enter with nothing found leaves the focus where one can write on", page._field.has_focus(), _at())
	await _tab_to("Show all")
	t.ok("Tab reaches Show all", "show all" in _at().to_lower(), _at())
	await t.key(KEY_ENTER)
	await t.wait(0.1)
	t.ok("it brings all back, and the focus stays on the page", page._shown.size() == 3 and _at() != "", _at())

	# Into the one with everything on this PC.
	await _ctrl_f()
	await t.type("dawn")
	await t.key(KEY_ENTER)
	await t.key(KEY_ENTER)
	t.ok("in the lobby", await t.until(func(): return t.hub.window.page == "room"), t.hub.window.page)
	await t.wait(0.3)
	t.ok("and something there has the focus", _at() != "", _at())


func _at() -> String:
	var now: Control = t.get_viewport().gui_get_focus_owner()
	if now == null or not t.hub.window.is_ancestor_of(now):
		return ""
	return t.text_of(now) if t.text_of(now) != "" else now.get_class()


func _tab_to(text: String) -> void:
	for n in 25:
		if _at().to_lower().begins_with(text.to_lower()):
			return
		await t.key(KEY_TAB)


func _ctrl_f() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_F
	event.physical_keycode = KEY_F
	event.ctrl_pressed = true
	event.pressed = true
	t.get_viewport().push_input(event, true)
	await t.get_tree().process_frame
