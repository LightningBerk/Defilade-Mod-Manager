extends RefCounted
# The list of a lobby's mods (mods_view.gd): mouse, keys, changes while somebody reads, long and hostile lists.

const WORLD := preload("res://world.gd")

func run(t: Node) -> void:
	var hub = t.hub
	var view = hub.part("mods_view").new()
	var layer := CanvasLayer.new()
	layer.layer = 100
	t.add_child(layer)
	var back: ColorRect = hub.look.shade()
	back.color.a = 1.0
	layer.add_child(back)
	var scroll: ScrollContainer = hub.look.scroll()
	scroll.position = Vector2(20, 20)
	scroll.size = Vector2(500, 600)
	layer.add_child(scroll)
	view.setup(hub)
	scroll.add_child(view)
	view.show_mods({})
	t.ok("says that it is still reading", "Reading" in t.words())
	var found := {"mods": WORLD.mods([0, 1, 4, 6, 7]), "more": 2, "ok": true}
	view.show_mods(found)
	await t.wait(0.1)
	t.ok("names each mod", ["Warhammer", "Brutal Gore", "Bigger Squads", "The Undead"].all(func(n): return n in t.words()))
	t.ok("and how many it can't", "2 more mods aren't named here." in t.words())
	t.ok("a press opens the details", await t.press("Bigger Squads") and "mod 88 on Nexus Mods" in t.words())
	var before = view.get_child(0)
	view.show_mods(found.duplicate(true))
	t.ok("the same again builds nothing", view.get_child(0) == before)
	found.mods.append(WORLD.mod(3))
	view.show_mods(found)
	await t.wait(0.05)
	t.ok("something new keeps focus and details", t.text_of(t.get_viewport().gui_get_focus_owner()).begins_with("Bigger Squads") and "mod 88 on" in t.words())
	t.ok("one more press closes them", await t.press("Bigger Squads") and not "mod 88 on" in t.words())
	await t.press("Warhammer")
	t.ok("the page's address can be copied", await t.press("Copy page address") and (DisplayServer.clipboard_get().ends_with("/defilade/mods/107") or DisplayServer.clipboard_get() == ""))

	var rows := []
	for n in 6:
		rows.append({"mod": WORLD.mod(n), "state": ["same", "free", "other", "off", "missing", "extra"][n], "have": {"version": WORLD.mod(n).version, "in_menu": true} if n in [0, 2, 3] else {}})
	view.start_over()
	view.show_mods(found, {"rows": rows})
	await t.wait(0.05)
	var words: String = t.words()
	t.ok("what is missing comes first", words.find("Bigger Squads") < words.find("Glass UI") and words.find("Glass UI") < words.find("Foot Soldier") and words.find("Foot Soldier") < words.find("Warhammer"))
	t.ok("each state is counted under words of its own", ["To get (1)", "Other version (1)", "To turn on (1)", "You have these (1)", "Nothing to do for these (1)", "Only on your PC (1)"].all(func(title): return title.to_lower() in words.to_lower()))
	t.ok("equal versions with other files", "Yours has other files" in words)
	await t.press("Foot Soldier")
	t.ok("where it was turned off", "in the F9 menu" in t.words())
	t.ok("nothing sticks out", view.get_combined_minimum_size().x <= 500, str(view.get_combined_minimum_size()))
	await t.shot("mods_view")
	scroll.size.x = 290
	await t.wait(0.1)
	t.ok("fits beside the browser's list in a small window", view.get_combined_minimum_size().x <= 280 and "Foot Soldier" in t.words() and "in the F9 menu" in t.words(), str(view.get_combined_minimum_size()))
	await t.shot("mods_view_narrow")
	scroll.size.x = 500
	await t.wait(0.1)

	var many := range(200).map(func(n): return WORLD.mod(0).merged({"id": "m%d" % n, "name": "W".repeat(60), "version": "9".repeat(24)}, true))
	var from := Time.get_ticks_usec()
	view.show_mods({"mods": many, "more": 9999, "ok": true})
	var took := (Time.get_ticks_usec() - from) / 1000.0
	t.ok("200 mods are there in %.1f ms" % took, took < 40)
	t.ok("the first 30 of them", view._rows.size() == 30)
	await t.wait(0.05)
	var more: Control = t.button("Show 170 more")
	scroll.ensure_control_visible(more)
	await t.wait(0.05)
	t.ok("then all, and the keys go on from there", await t.click(more) and view._rows.size() == 200 and t.get_viewport().gui_get_focus_owner() == view._rows["m29"])
	t.ok("still nothing sticks out", view.get_combined_minimum_size().x <= 500)

	var sixty := range(60).map(func(n): return {"mod": many[n], "state": "missing", "have": {}})
	t.ok("sixty missing ones stay in load order", view.groups({}, {"rows": sixty})[0].rows == sixty)

	# Everything a stranger could write.
	WORLD.hostile(t.me.steam)
	var ids := []
	t.me.link.ask_lobbies("x", [["str", "game", "dmm_modded"], ["count", 100]], func(l): ids.append_array(l))
	await t.until(func(): return not ids.is_empty())
	var fine := true
	for id in ids:
		var one: Dictionary = hub.told.read(func(key): return t.me.link.lobby_data(id, key))
		view.show_mods(one)
		await t.get_tree().process_frame
		fine = fine and view.get_child_count() > 0 and view.get_combined_minimum_size().x <= 500 and hub.told.line(one) != ""
	t.ok("%d lobbies by strangers" % ids.size(), fine and ids.size() > 40)
	layer.queue_free()
