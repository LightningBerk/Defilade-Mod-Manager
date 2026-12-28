extends RefCounted
# An update of the mod manager is out, or nobody knows: modded lobbies rest, and a page says why.

const FILE := "manager.json"
var t: Node
var fresh


func say(state: String, more := {}) -> void:
	var said := {"format": 1, "state": state, "version": "0.6.2", "print": "0123456789abcdef", "checked": Time.get_unix_time_from_system(), "newer": null}
	said.merge(more, true)
	var file := FileAccess.open(t.api.resolve_path(FILE), FileAccess.WRITE)
	file.store_string(JSON.stringify(said))
	file.close()
	fresh._next = 0
	fresh.look()


func run(main: Node) -> void:
	t = main
	fresh = t.api.load_script("fresh.gd").new()
	fresh.setup(t.api)
	t.ok("at first the answer is on its way", fresh.state == "checking")
	fresh._asked -= 60000
	fresh._next = 0
	fresh.look()
	t.ok("without a word from the manager nothing opens", fresh.state == "gone")
	t.companion.fresh = fresh
	t.companion.page = t.api.load_script("rest_page.gd").new()
	t.companion.page.setup(t.hub.look, fresh)
	t.companion.page.text_size = t.hub.window.larger
	var field := LineEdit.new()
	t.add_child(field)
	field.grab_focus()
	t.add_child(t.companion.page)
	for state in ["checking", "ok", "old"]:
		say(state)
		await t.wait(0.1)
	t.ok("nobody who is writing notices the page before it opens", field.has_focus() and t.companion.page.get_child_count() == 0)
	field.free()
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.wait(0.3)
	for one in [["old", {"newer": {"version": "0.6.3", "site": "github", "button": true}}, "Update the mod manager first", "0.6.3"], ["unsure", {}, "didn't get through", "firewall"],
			["off", {}, "turned off", "Options"], ["changed", {}, "were changed", "Press Play"], ["gone", {"state": "ok", "checked": 5}, "doesn't answer", "leave it open"]]:
		say(one[0], one[1])
		await t.press("Modded multiplayer")
		await t.wait(0.2)
		var words: String = t.words()
		t.ok("%s: the page says so, and no list opens" % one[0], one[2] in words and one[3] in words and "multiplayer works as always" in words and t.hub.window.page == "")
		await t.shot("rests-%s-%d" % [one[0], t.get_window().size.x])
		var usual: float = t.companion.page.scale.x
		t.hub.window._saved().set_text_size(2)
		await t.wait(0.2)
		var pane: Rect2 = t.companion.page._pane.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, t.companion.page._pane.size)
		t.ok("%s: with the largest text it is larger, and all of it is there" % one[0], t.companion.page.scale.x > usual and t.get_viewport().get_visible_rect().encloses(pane), str(pane))
		await t.shot("rests-%s-largest-%d" % [one[0], t.get_window().size.x])
		t.hub.window._saved().set_text_size(0)
		await t.key(KEY_ESCAPE)
		await t.wait(0.1)
		t.ok("%s: Esc closes it, and the menu is as before" % one[0], not t.companion.page.visible and t.button("Modded multiplayer") != null)
	say("old", {"newer": {"version": "0.6.3", "site": "nexus", "button": false, "steps": true}})
	t.ok("the download from Nexus Mods shows the steps", "shows you the steps" in fresh.told().steps[1])
	say("old", {"newer": {"version": "../../x", "site": "", "button": "yes"}})
	t.ok("a strange answer is shown harmlessly", "../" not in fresh.told().text)
	var heard := []
	t.hub.line.failed.connect(func(why): heard.append(why))
	t.hub.line.open({"title": "x", "public": true, "password": "", "words": {}})
	t.ok("no other way opens a lobby either", heard.size() == 1 and "Update it first" in heard[0] and t.me.lobby.lobby == 0)
	say("unsure")
	await t.press("Modded multiplayer")
	await t.wait(0.1)
	t.ok("Try again reaches the manager", await t.press("Try again") and FileAccess.file_exists(t.api.resolve_path("again.json")) and fresh.state == "checking")
	DirAccess.remove_absolute(t.api.resolve_path("again.json"))
	say("ok")
	t.ok("and when it's good, the list opens by itself", await t.until(func(): return t.hub.window.page == "browser") and not t.companion.page.visible)
	await t.to_menu()
	await t.host_with(1)
	await t.until(func(): return t.hub.window.page == "room")
	var before: String = t.hub.line.can_start()
	say("old", {"newer": {"version": "0.6.3", "site": "nexus", "button": false}})
	await t.wait(0.7)
	t.ok("in an open room START waits, and says why", not "Update it first" in before and "Update it first" in t.hub.line.can_start() and "Update it first" in t.hub.line.start())
	var link = t.robots[0].link
	var id: int = t.me.lobby.lobby
	for one in [["0.6.2 0123456789abcdef ok", "Manager checked"], ["0.6.1 0123456789abcdef ok", "Manager outdated"], ["0.6.2 0123456789abcdee ok", "Not the same manager"]]:
		t.me.link.set_member_data(id, "dmm", "2")
		t.me.link.set_member_data(id, "dmm_app", "0.6.2 0123456789abcdef ok")
		link.set_member_data(id, "dmm", "2")
		link.set_member_data(id, "dmm_app", one[0])
		t.ok("the room shows a \"%s\"" % one[1], await t.until(func(): return one[1] in t.words()))
	t.ok("nobody is thrown out", t.me.lobby.lobby != 0 and t.hub.window.page == "room")
	await t.shot("rests-room-%d" % t.get_window().size.x)
	say("ok")
	t.ok("and goes on once it's good", t.hub.line.can_start() == before)
	# As when the helper is switched off while the page shows.
	say("old")
	var gone := Node.new()
	gone.set_script(t.api.load_script("modded_line.gd"))
	t.companion.page.text_size = gone.find
	t.companion.page.is_covered = gone.find
	t.companion.page.open()
	gone.free()
	await t.wait(0.2)
	await t.key(KEY_ESCAPE)
	t.ok("the page outlives the parts it asks, and still closes", not t.companion.page.visible)
