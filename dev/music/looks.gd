extends SceneTree
## Makes the pictures of the radio beside its settings (src-tauri/src/music/looks/), with the radio's own window and without the game.
## Needs a clone of Defilade - Radio. Do it again when the radio looks different:
##   xvfb-run -a godot --path <radio>/dev/window --resolution 3200x1800 --script <this file> -- --to=<new folder>
##   python3 dev/music/looks.py <that folder>


func _initialize() -> void:
	var to := ""
	for one in OS.get_cmdline_user_args():
		if one.begins_with("--to="):
			to = one.trim_prefix("--to=")
	DirAccess.make_dir_recursive_absolute(to)
	root.transparent_bg = true
	var m: Control = load("res://main.tscn").instantiate()
	root.add_child(m)
	for i in 3:
		await process_frame
	m.back.color = Color.TRANSPARENT
	var places := [m._place("ambience", "Ambience", 45.0), m._place("winter", "Winter road", 49.5), m._place("calm", "Calm evening", 57.0), m._place("loud", "Loud ones", 61.5)]
	var song := {"title": "Lantern", "at": 127.0, "seconds": 312.0}
	var on := {"part": "battle", "places": places, "song": song, "tuned": "auto", "at": 29.0, "on": "ambience", "has_auto": true}
	var off := on.merged({"tuned": "ambience", "at": 45.0, "has_auto": false}, true)
	for plain in [false, true]:
		for name_ in ["auto", "off", "hidden", "slip"]:
			m.anew()
			m.window.is_calm = true
			m.window.look.use_plain(plain)
			m.window.place()
			m.show_(on if name_ == "auto" else off)
			if name_ in ["hidden", "slip"]:
				m.window.has_slips = name_ == "slip"
				m.window.set_open(false)
				m.show_({"song": {"title": "Until Morning", "at": 0.0, "seconds": 200.0}})
			await process_frame
			for i in 2:
				await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s%s.png" % [to, name_, "-plain" if plain else ""])
	quit()
