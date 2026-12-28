extends RefCounted
var t
func run(with) -> void:
	t = with
	seed(int(OS.get_environment("FUZZ")) + 77)
	t.set_mods(preload("res://world.gd").mods([0, 1, 2]))
	var end := Time.get_ticks_msec() + 32000
	var n := 0
	var rounds := 0
	while Time.get_ticks_msec() < end:
		if t.me.lobby.lobby == 0:
			for r in t.robots:
				if r.lobby.lobby != 0: r.lobby.leave()
			await t.join_robot("guest")
			t.open_window("room")
			rounds += 1
		var host = t.robots[-1]
		if randf() < 0.25 and host.lobby.lobby != 0 and host.lobby.i_am_owner():
			var keys := {"map": ["SKIRMISH RTS", "FRONTLINES", "DEFEND", "SANDBOX", "nonsense", ""], "slay": ["2,1", "2,3", "3,1", "6,1", "2,2", "x", "9,9"], "srules": ["legacy", "conquest", "?"], "stickets": ["20", "-5", "99999999999", "1000"], "sbot": ["e1:made_a", "e1:made_a,w1:made_a", ":::"], "fog": ["0", "1", "2", "7"], "sgen": ["", "W2-zz", "W2-00003101100-25"], "state": ["open", "open", "starting", "playing", "ready"], "mm_title": ["a", "", "b".repeat(400)], "mm_mods": ["[]", "nope"]}
			var k: String = keys.keys()[randi() % keys.size()]
			host.link.set_lobby_data(host.lobby.lobby, k, keys[k][randi() % keys[k].size()])
		if randf() < 0.01: host.lobby.leave()
		var all: Array = t.usable().filter(func(b): return b is Button and b.is_visible_in_tree() and not b.disabled)
		if all.is_empty():
			await t.wait(0.2); 
			if t.hub.window.page == "": t.open_window("room")
			continue
		var b: Button = all[randi() % all.size()]
		if b.text in ["LEAVE", "BACK"] and randf() < 0.9: continue
		n += 1
		b.grab_focus()
		b.pressed.emit()
		await t.wait(0.03)
	t.ok("pressed %d in %d lobbies" % [n, rounds], n > 50)
