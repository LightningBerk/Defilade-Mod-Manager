extends RefCounted
# From the page before joining into the lobby with nothing but the keyboard, while mods arrive one by one.

const WORLD := preload("res://world.gd")
const Try := preload("res://try_join.gd")


func run(t: Node) -> void:
	var on = Try.new()
	var hub = t.hub
	var helper := await on.with_helper(t)
	on.now_runs(WORLD.mods([1, 5]))
	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Friday night", WORLD.mods([0, 1, 4]), {"host": "Marta"}))
	await t.until(func(): return host.lobby.lobby != 0 and host.link.lobby_data(host.lobby.lobby, "game") == "dmm_modded")
	var id: int = host.lobby.lobby
	await t.wait(0.3)
	t.me.steam.requestLobbyData(id)
	await t.wait(0.3)
	hub.open()
	hub.window.go("join", t.row_of(id))
	await t.wait(0.3)
	hub.window.back()
	await t.until(func(): return t.button("Join") != null)
	await t.wait(0.3)
	t.button("Join").grab_focus()
	hub.window.go("join", t.row_of(id))
	await t.wait(0.3)
	t.ok("the keyboard begins at what stands out", focused(t) == "get them first", focused(t))
	await t.key(KEY_ENTER)
	await t.wait(0.3)
	t.ok("Enter sends the list", on.file("wanted.json").has("text"))
	t.ok("and the keyboard is still at the foot", focused(t) in ["send the list again", "join anyway"], focused(t))
	on.answer("opened.json", {"number": on.file("wanted.json").get("number", 0)})
	await on.says("has the list open")
	await t.wait(0.3)
	t.ok("also once the manager has it", focused(t) in ["join anyway", "back"], focused(t))
	# With keys to the list of mods and back again.
	for i in 6:
		await t.key(KEY_UP)
	var up := focused(t)
	for i in 12:
		await t.key(KEY_DOWN)
	t.ok("the arrows lead to the mods and back", up not in ["join anyway", "back"] and focused(t) in ["join anyway", "back"], "%s, then %s" % [up, focused(t)])
	on.now_runs(WORLD.mods([1, 5, 0]))
	await t.wait(0.8)
	t.ok("with all there, one Enter is enough", focused(t) == "join", focused(t))
	await t.key(KEY_ENTER)
	t.ok("and leads into the lobby", await t.until(func(): return t.me.lobby.lobby == id))
	t.ok("with its room", await t.until(func(): return hub.window.page == "room"))

	hub.line.leave()
	await t.until(func(): return t.me.lobby.lobby == 0)
	host.link.set_lobby_data(id, "mm", "2")
	await t.wait(0.3)
	t.me.steam.requestLobbyData(id)
	await t.wait(0.3)
	hub.open()
	var row: Dictionary = t.row_of(id)
	row.merge({"newer": true, "mods": null}, true)
	hub.window.go("join", row)
	t.ok("a lobby from a newer version says so", await on.says("newer version") and t.button("Join") != null)
	helper.queue_free()


func focused(t: Node) -> String:
	var now: Control = t.get_viewport().gui_get_focus_owner()
	return "nothing" if now == null else t.text_of(now).to_lower() if t.text_of(now) != "" else str(now)
