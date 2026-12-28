extends RefCounted
# The page before joining for lobbies that only somebody with bad intentions would make, and for a small window.

const WORLD := preload("res://world.gd")


func run(t: Node) -> void:
	t.set_mods(WORLD.mods([1, 5]))
	WORLD.hostile(t.me.steam)
	t.hub.open()
	var list = t.hub.window.page_of("browser")
	await t.until(func(): return list._rows.size() > 30, 8.0)
	await t.wait(0.5)
	var rows: Array = list._rows.duplicate()
	t.ok("odd lobbies are in the list", rows.size() > 30, str(rows.size()))
	var wide := []
	var stuck := []
	for row in rows:
		t.hub.window.go("join", row)
		await t.get_tree().process_frame
		await t.get_tree().process_frame
		var page: Control = t.hub.window.page_of("join")
		if t.hub.window.page != "join" or t.button("Join") == null:
			stuck.append(row.get("title"))
		var most := page.get_global_rect().grow(2)
		for one in page.find_children("*", "Label", true, false):
			var at: Rect2 = one.get_global_rect()
			if one.is_visible_in_tree() and (at.end.x > most.end.x or at.position.x < most.position.x):
				wide.append(str(one.text).left(40))
		if page._view.global_position.y > most.end.y - 60:
			wide.append("no room for the mods: %s" % str(row.get("title")).left(30))
		t.hub.window.back()
	var row: Dictionary = rows[0].duplicate()
	row.merge({"mods": [], "more": 1}, true)
	t.hub.window.go("join", row)
	await t.wait(0.1)
	t.ok("a list in which nothing makes sense is no promise", "can't be read" in t.words() and not "Nothing to get" in t.words())
	t.ok("each can be joined from the page", stuck.is_empty(), str(stuck))
	t.ok("nothing sticks out", wide.is_empty(), str(wide))
	# Somebody who hasn't started the game with Play has nobody to get the mods from.
	# Not one with another version of the game: Join is off there. Which lobby comes first is chance.
	row = rows.filter(func(one): return one.same_game != false and one.removed != true)[0].duplicate()
	row.merge({"mods": WORLD.mods([0]), "more": 0, "found": {}}, true)
	t.hub.window.go("join", row)
	await t.wait(0.1)
	t.ok("without the manager one button stands out all the same", t.button("Get them first") == null and "JOIN ANYWAY" in str(t.stands_out().map(t.text_of)).to_upper(), str(t.stands_out().map(t.text_of)))
