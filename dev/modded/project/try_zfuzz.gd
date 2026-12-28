extends RefCounted
var t
func run(with) -> void:
	t = with
	var from := int(OS.get_environment("FUZZ")) if OS.get_environment("FUZZ") != "" else 1
	seed(from)
	t.set_mods(preload("res://world.gd").mods([0, 1, 2]))
	await t.host_with(2)
	t.open_window("room")
	var bo = t.robot("Zed")
	var end := Time.get_ticks_msec() + 45000
	var did := {}
	var n := 0
	while Time.get_ticks_msec() < end:
		if t.hub.window.page in ["", "browser"] :
			if t.hub.line.number() != 0: t.open_window("room")
			else: t.open_window("create")
			await t.wait(0.2)
		var all: Array = t.usable().filter(func(b): return b is Button and b.is_visible_in_tree() and not b.disabled)
		if all.is_empty():
			await t.wait(0.3); continue
		var b: Button = all[randi() % all.size()]
		var text := b.text
		if text in ["LEAVE", "BACK"] and randf() < 0.9: continue
		if text.begins_with("REALLY REMOVE") and randf() < 0.7: continue
		did[text] = did.get(text, 0) + 1
		n += 1
		b.grab_focus()
		b.pressed.emit()
		if randf() < 0.3: await t.wait(0.05)
		if randf() < 0.04 and t.me.lobby.lobby != 0:
			if bo.lobby.lobby == 0: bo.lobby.join(t.me.lobby.lobby)
			else: bo.lobby.leave()
		if randf() < 0.05 and bo.lobby.lobby != 0: bo.lobby.set_ready(randf() < 0.7)
		if t.hub.window.page == "room" and t.hub.line.number() != 0 and t.hub.line.phase() == "open" and t.hub.line.i_am_owner():
			await t.get_tree().process_frame
			await t.get_tree().process_frame
			var seen := {}
			var lb = t.me.lobby
			for s in lb.seats:
				var id = int(lb.seats[s])
				if id != 0 and seen.has(id): t.ok("twice seated after " + text, false, str(lb.seats))
				seen[id] = true
			for s in t.hub.panel("settings").rules.bots():
				if int(lb.seats.get(s, 0)) != 0: t.ok("bot on a taken seat after " + text, false, str(lb.seats))
		if t.game.has_method("leave_match") and t.hub.line.phase() in ["ready", "playing", "starting"] and randf() < 0.3:
			t.game.leave_match(); await t.wait(0.5)
	t.ok("pressed %d, %d kinds" % [n, did.size()], n > 50)
	print("ok ", did)
	print("ok END ", t.hub.window.page, " phase ", t.hub.line.phase(), " state ", t.hub.matches.state(), " why ", t.hub.line.why_not(), " menu ", t.hub._menu())
