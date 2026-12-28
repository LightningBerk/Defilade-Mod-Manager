extends RefCounted
# A hundred lobbies that change all the time: the line under the pointer stays where it is, the chosen one stays chosen,
# and writing into the search doesn't have to wait for any of it.

const WORLD := preload("res://world.gd")
const ROUNDS := 10
var t: Node
var page
var steam


func run(main: Node) -> void:
	t = main
	steam = t.me.steam
	t.set_mods(WORLD.mods([1, 2, 4]))
	var ids: Array = WORLD.many(steam, 100)
	await t.until(func(): return t.button("Modded multiplayer") != null)
	await t.press("Modded multiplayer")
	page = t.hub.window.page_of("browser")
	await t.until(func(): return page._shown.size() > 50 and page._list.get_child_count() == page._shown.size(), 20.0)
	page._scroll.scroll_vertical = 600
	await t.wait(0.2)
	var spot: Vector2 = page._scroll.get_global_rect().get_center()
	_point_at(spot)
	await t.wait(0.1)
	var under: int = _under(spot)
	t.ok("the pointer is on a line", under != 0 and page._is_pointed_at())
	page._choose(under)
	var dice := RandomNumberGenerator.new()
	dice.seed = 3
	var moved := []
	var lost := []
	var closed := {}
	for n in ROUNDS:
		for k in 8:
			var id: int = ids[dice.randi() % ids.size()]
			if id == under or closed.has(id):
				continue
			match k % 4:
				0:
					closed[id] = true
					DirAccess.remove_absolute(steam.folder.path_join("lobbies/%d" % id))
				1: steam.alter(id, func(l: Dictionary) -> void: l.data.state = "playing")
				2: steam.alter(id, func(l: Dictionary) -> void: l.data.merge(WORLD.texts("AA %d" % n, WORLD.mods([k])), true))
				3: WORLD.put(steam, "Aa new %d" % n, WORLD.mods([2]), 1, {}, 4, 500 + n)
		page._look_now()
		await t.until(func(): return not page._search.searching)
		await t.wait(0.15)
		if _under(spot) != under:
			moved.append(n)
		if page._chosen != under:
			lost.append(n)
	t.ok("%d looks, %d lobbies gone: the same line is under the pointer" % [ROUNDS, closed.size()], moved.is_empty(), str(moved))
	t.ok("and it is still the chosen one", lost.is_empty(), str(lost))
	var gone: Array = page._shown.filter(func(r): return r.gone)
	t.ok("lobbies that went away say so", not gone.is_empty() and page._state_word(gone[0]) == "gone")
	t.ok("they aren't counted", page._count.text.begins_with("%d lobbies" % (page._shown.size() - gone.size())), page._count.text)
	page._choose(gone[0].id)
	await t.wait(0.1)
	t.ok("and nobody can press Join for one", t.button("Join").disabled and "no longer has" in t.button("Join").tooltip_text)
	await t.shot("finding-gone")

	# Writing while Steam's answer is being read.
	page._field.grab_focus()
	var slow := []
	for letter in "conquest gore":
		page._look_now()
		var from := Time.get_ticks_usec()
		await t.type(letter)
		await t.get_tree().process_frame
		slow.append((Time.get_ticks_usec() - from) / 1000.0)
	slow.sort()
	print("      a letter takes %.0f ms in the middle, %.0f ms at worst, drawing included" % [slow[slow.size() / 2], slow[-1]])
	t.ok("every letter arrives", page._field.text == "conquest gore", page._field.text)
	t.ok("and none waits a quarter of a second", slow[-1] < 250.0, str(slow))

	# The pointer leaves: with the next look the list is right again.
	_point_at(Vector2(5, 5))
	page._show_all()
	await t.until(func(): return not page._search.searching)
	page._look_now()
	await t.wait(0.1)
	await t.until(func(): return not page._search.searching)
	await t.wait(0.1)
	t.ok("away from the list, the lines of gone lobbies go", not page._shown.any(func(r): return r.gone or closed.has(r.id)))


func _point_at(at: Vector2) -> void:
	var window: Window = t.get_window()
	window.warp_mouse(window.get_final_transform() * at)


func _under(at: Vector2) -> int:
	for id in page._lines:
		if page._lines[id].get_global_rect().has_point(at):
			return id
	return 0
