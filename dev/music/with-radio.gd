extends "res://help.gd"
## Radio in its made-up game, for dev/music/with-radio.mjs: runs until it is told to quit. Each line that
## is added to orders.txt in the player's folder is one order: battle, menu, end, quit, or a setting, as in
## "auto false". What the manager saved among DefiladeSE's settings counts from the start.


func test_run() -> void:
	var file := "user://defiladese_config.json"
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else null
	if saved is Dictionary:
		var ours: Dictionary = saved.get("mod_settings", {}).get("defilade_radio", {})
		for key: String in ours:
			se.settings["defilade_radio/%s" % key] = ours[key]
	# A mod without a script, which brings a station.
	se.mods["radio_station"] = {"dir": mods.path_join("radio_station"), "manifest": {"id": "radio_station"}, "instance": null, "api": null, "status": "loaded"}
	start_radio()
	var done := 0
	while true:
		await wait(0.1)
		var orders := FileAccess.get_file_as_string("user://orders.txt").split("\n", false)
		while done < orders.size():
			match orders[done]:
				"battle": game.begin(true)
				"menu": game.begin(false)
				"end": game.match_over = true
				"quit": return
				_:
					var setting := orders[done].split(" ", true, 1)
					radio.api.set_setting(setting[0], JSON.parse_string(setting[1]))
			done += 1
