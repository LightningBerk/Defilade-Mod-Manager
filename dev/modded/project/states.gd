extends RefCounted
# What each page can be looked at with. The first of each page is what most people will see.
#   <page> <state>

const WORLD := preload("res://world.gd")
const LIST := {
	"browser": ["some", "none", "hundred", "slow", "no_answer", "hostile", "offline", "picking"],
	"create": ["plain", "saved"],
	"join": ["missing", "same", "nothing_told", "hostile"],
	"room": ["host", "alone", "guest", "full", "door", "hostile"],
	"settings": ["host", "guest", "waves", "front", "saved"],
	"maps": ["host", "guest"],
}

var main: Node


## Puts everything there and goes to the page. True when it could.
func go(page: String, state: String) -> bool:
	var steam = main.me.steam
	var mine := WORLD.mods([1, 2, 4])
	main.companion._resting = {WORLD.mods([6])[0].id: WORLD.mods([6])[0]}
	main.set_mods(mine)
	match page:
		"browser":
			match state:
				"some": WORLD.many(steam, 7)
				"hundred", "slow", "picking": WORLD.many(steam, 100)
				"hostile": WORLD.hostile(steam)
				"no_answer":
					main.me.steam.faults.no_list = true
					main.me.link.give_up = 1.0
				"offline": main.me.steam.faults.offline = true
			if state == "slow":
				main.me.steam.faults.list_ms = 6000
			main.open_window("browser")
			if state in ["hundred", "hostile", "picking"]:
				await main.until(func() -> bool: return main.hub.window.page_of("browser")._lines.size() > 0, 6.0)
			if state == "picking":
				await main.wait(0.4)
				await main.press("Mod:")
		"create":
			if state == "saved":
				_save_some()
			main.open_window("create")
		"join":
			var with := {"missing": [0, 1, 3, 4, 6], "same": [1, 2, 4], "nothing_told": [], "hostile": [0, 1]}
			var more := {}
			if state == "nothing_told":
				more = {"mm_mods": "", "mm_n": ""}
			if state == "hostile":
				more = {"mm_title": "[b]x[/b]\n".repeat(20), "mm_mods": "[[\"a\"]]"}
			# The row as the list hands it on. Going there by way of the list belongs to the tries.
			var id: int = WORLD.put(steam, "Friday night, no rush", WORLD.mods(with[state]), 2, more)
			steam.requestLobbyData(id)
			if not await main.until(func(): return main.me.link.lobby_data(id, "mm") != "", 5.0):
				return false
			main.open_window("browser")
			main.hub.window.go("join", main.row_of(id))
		"room", "settings", "maps":
			if state in ["guest", "door", "hostile"]:
				await main.join_robot(state)
			else:
				await main.host_with({"alone": 0, "full": 3}.get(state, 2))
			main.open_window("room")
			if page != "room":
				await main.wait(0.4)
				main.press({"settings": "Match", "maps": "Map"}[page])
	if page == "settings":
		var panel = main.hub.panel("settings")
		if state == "waves":
			panel.rules.change("game", "DEFEND")
			panel._open = "wave:first"
		if state == "front":
			panel.rules.change("game", "FRONTLINES")
		if state == "saved":
			_save_some()
			panel.rules.change("tickets", 1000)
			panel.rules.change("bots", "against")
			main.hub.window.refresh()
			await main.wait(0.4)
			panel.get_parent().scroll_vertical = 99999
	await main.wait(0.6 if state != "no_answer" else 1.5)
	return true


func _save_some() -> void:
	var panel = main.hub.panel("settings")
	var picks: Array = panel.rules.picks()
	panel.setups.save("Our Friday evening", picks[2].words)
	panel.setups.save("A long name for a short match", picks[1].words)
	panel.setups.set_last(picks[3].words)
