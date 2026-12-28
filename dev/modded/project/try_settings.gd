extends RefCounted
# The page that opens a lobby, and the panel with everything about the match but the map. What the settings do in the
# game itself was tried with the game's own lobby scripts, which aren't here.

var t


func run(with) -> void:
	t = with
	t.set_mods([])
	t.open_window("create")
	await t.wait(0.2)
	var panel = t.hub.panel("settings")
	t.ok("nothing is missing for the settings", panel.rules.problem == "", panel.rules.problem)
	t.ok("without a last match it begins with one of the game's modes", "Conquest" in t.words())
	t.ok("everybody finds a lobby unless the player says otherwise", "Anybody finds it in the list." in t.words())
	t.ok("a set-up can be chosen", t.press_row("Conquest 1000"))
	t.ok("and who finds it", await t.press("Friends and invited"))
	await t.press("Create")
	await t.until(func(): return t.me.lobby.lobby != 0 and t.hub.window.page == "room")
	await t.wait(0.3)
	t.ok("the lobby begins with what was chosen", "Conquest 1000" in panel.summary(), panel.summary())
	t.ok("only for friends", t.me.steam.state_of(t.me.lobby.lobby).kind == 1)
	await t.press("Match")
	t.ok("Conquest 20 is one press", await t.press("Conquest 20") and "Conquest 20 " in panel.summary() + " ", panel.summary())
	await t.wait(0.1)
	var field := _field("Own")
	field.grab_focus()
	field.text = ""
	await t.type("347")
	t.me.lobby.changed.emit()                  # something else happens while somebody writes
	await t.wait(0.2)
	t.ok("what is being written stays", _field("Own") == field and field.text == "347" and field.has_focus(), field.text)
	await t.key(KEY_ENTER)
	await t.wait(0.1)
	t.ok("any number of tickets", "Conquest 347" in panel.summary(), panel.summary())
	field = _field("Own")
	field.grab_focus()
	field.text = "3"
	await t.key(KEY_ENTER)
	await t.wait(0.1)
	t.ok("too few aren't taken, and it says so", "Conquest 347" in panel.summary() and "from 20" in t.words(), t.hub.window._news.text + "|" + str(panel.rules.change("tickets", "3")))
	if panel.rules.row("rules").choices.any(func(c): return c.id == "supply"):
		panel.rules.change("rules", "supply")
		t.ok("supply lines keep the tickets", panel.rules.row("tickets").now == "347")
	await t.press("Legacy")
	await t.wait(0.1)
	t.ok("Legacy has no tickets", panel.rules.row("tickets").is_empty() and t.me.link.lobby_data(t.me.lobby.lobby, "stickets") == "")
	var legacy: Button = t.button("✓  Legacy")
	t.ok("the pressed button keeps the focus", legacy != null and legacy.has_focus())
	t.ok("the rest is folded below a heading that names it", "Armies · Bots · Fog" in t.words(), t.words())
	panel._open = "bots"
	panel.refresh()
	await t.wait(0.1)
	await t.press("Play against bots")
	await t.wait(0.1)
	t.ok("bots sit on the other side", panel.bot_at("e1") != "" and panel.bot_at("w2") == "", str(panel.rules.bots()))
	var supply: Dictionary = panel.rules.row("supply")
	t.ok("then their supply can be set", not supply.is_empty())
	await _save(panel)
	await _others(panel)


func _save(panel) -> void:
	var was: String = panel.summary()
	var name_of := _field("Name, if you like")
	name_of.grab_focus()
	name_of.text = "Our evening"
	await t.key(KEY_ENTER)
	await t.wait(0.1)
	t.ok("a set-up is saved", panel.setups.has("our evening"))
	var sent: String = panel.setups.as_text("Our evening")
	DisplayServer.clipboard_set("look at this: " + sent + " , good?")
	t.button("Paste a friend's set-up").grab_focus()      # it scrolls there
	await t.wait(0.1)
	await t.press("Paste a friend's set-up")
	await t.wait(0.1)
	t.ok("a friend's set-up is kept beside one of the same name", panel.setups.all().size() == 2 and panel.setups.all()[0].name == "Our evening 2" and panel.setups.all()[0].words == panel.setups.all()[1].words)
	var drop: Button = t.button("Delete")
	drop.grab_focus()
	drop.pressed.emit()
	var asked: bool = drop.text == "SURE?"
	drop.release_focus()
	t.ok("Delete asks first, and forgets it when the player goes elsewhere", asked and drop.text == "DELETE" and panel.setups.all().size() == 2)
	t.ok("without changing the match", panel.summary() == was)
	panel.setups.remove("Our evening 2")
	for bad in ["dmm-match-1:", "dmm-match-1:AAAA", "dmm-match-1:AAA", sent.left(-9), "dmm-match-1:" + Marshalls.utf8_to_base64('{"n":7,"w":{"game":"defilade","state":"playing"}}'),
			"dmm-match-1:" + Marshalls.utf8_to_base64("[1]"), "dmm-match-1:" + "A".repeat(9000)]:
		if panel.setups.from_text(bad).why == "":
			t.ok("damaged text is refused: " + bad.left(40), false)
	t.ok("damaged text adds nothing", panel.setups.all().size() == 1)
	_values_of_a_stranger(panel)
	for game in panel.rules.row("game").choices:
		var why: String = panel.rules.change("game", game.id)
		t.ok("game %s: %s" % [game.text, why], (why == "") == (game.off == "") and (why != "" or panel.rules.row("game").now == game.id))
		await t.wait(0.05)
		for r in panel.rules.rows():
			for c in r.choices if r.key != "game" else []:
				# One setting can take another away, such as the armies with three sides.
				if c.off == "" and panel.rules.row(r.key).get("choices", []).any(func(now): return now.id == c.id) and (panel.rules.change(r.key, c.id) != "" or panel.rules.row(r.key).now != c.id):
					t.ok("%s can be %s" % [r.label, c.text], false)
	await t.wait(0.1)
	await t.click(t.button("Use"))
	await t.wait(0.1)
	t.ok("and comes back whole", panel.summary() == was, "%s, not %s" % [panel.summary(), was])
	panel.rules.change("rules", "conquest:20")
	await t.wait(0.1)
	var mine: Dictionary = panel.rules.take()
	var use: Button = t.button("Use")
	use.grab_focus()
	await t.wait(0.1)
	await t.press("Use")
	await t.wait(0.1)
	var back: Button = t.button("Back to the match before")
	t.ok("a set-up that took the match's place can be taken back", panel.summary() == was and back != null)
	if back != null:
		back.grab_focus()
		await t.wait(0.1)
		await t.press("Back to the match before")
		await t.wait(0.1)
		t.ok("and everything is as before", panel.rules.take() == mine and t.button("Back to the match before") == null, "%s, not %s" % [panel.rules.take(), mine])
	panel._use("Our evening")
	await t.wait(0.1)


func _others(panel) -> void:
	var bo = t.robot("Bo")
	bo.lobby.join(t.me.lobby.lobby)
	await t.until(func(): return bo.lobby.lobby != 0)
	await t.wait(0.3)
	t.ok("no bot is put on a seat that is taken", panel.set_bot(t.me.lobby.seat_of(bo.number), "made_a") != "")
	panel.set_bot("e2" if t.me.lobby.seat_of(bo.number) != "e2" else "e1", "made_a")
	await t.wait(0.2)
	var seats := [t.me.lobby.seat_of(t.me.number), t.me.lobby.seat_of(bo.number)]
	var bots: Array = panel.rules.bots().keys()
	t.ok("sides can be swapped", await t.press("Swap sides"), t.words().left(400))
	await t.wait(0.3)
	var other := func(seat: String) -> String: return ("e" if seat[0] == "w" else "w") + seat[1]
	t.ok("everybody sits opposite of where they were", [t.me.lobby.seat_of(t.me.number), t.me.lobby.seat_of(bo.number)] == seats.map(other), str(t.me.lobby.seats))
	t.ok("the bots, too", panel.rules.bots().keys() == bots.map(other), "%s, before %s" % [panel.rules.bots(), bots])
	t.ok("and the other player's game says the same", bo.lobby.seat_of(bo.number) == other.call(seats[1]), str(bo.lobby.seats))
	await t.press("Swap sides")
	await t.wait(0.3)
	t.ok("and back", t.me.lobby.seat_of(t.me.number) == seats[0] and panel.rules.bots().keys() == bots)
	t.button("Choose a map").grab_focus()
	await t.wait(0.1)
	t.ok("the map is named beside the rest", await t.press("Choose a map") and t.hub.window.page_of("room")._tab == "maps")
	await t.press("Match")
	bo.lobby.set_ready(true)
	await t.wait(0.2)
	t.ok("the match starts", t.me.lobby.start() == "", t.me.lobby.can_start())
	await t.wait(0.2)
	t.ok("nothing changes once the match has started", panel.rules.change("fog", "0") != "" and not t.button("Conquest 20") is Button)
	t.ok("the match is remembered", panel.setups.last() == panel.rules.take())
	t.hub.line.leave()
	t.game.leave_match()
	await t.wait(1.0)
	t.open_window("create")
	await t.wait(0.2)
	t.ok("and is what the next lobby begins with", "As last time" in t.words() and "Our evening" in t.words(), t.words().left(500))
	t.ok("the short and the long Conquest say what is different", "20 tickets a side" in t.words() and "1000 tickets a side" in t.words())
	t.ok("it says which mods the list will name", "None, so anybody can play along" in t.words())
	t.set_mods(preload("res://world.gd").mods([0, 1, 2]))
	await t.wait(0.2)
	t.ok("also when they change meanwhile", "Warhammer 40,000: Dark Millennium too" in t.words() and "It then stays off for everybody" in t.words() and "Others don't need" in t.words(), t.words().left(900))
	var runs: Array = preload("res://world.gd").mods([3, 6])
	t.set_mods(runs)
	await t.wait(0.2)
	t.ok("a mod that may not wait for the others isn't said to stay off", "Tank Expansion Pack then stays off for everybody. Foot Soldier may still run" in t.words(), t.words().left(900))
	runs = [runs[0].merged({"asks": 0}, true)]
	t.set_mods(runs)
	await t.wait(0.2)
	t.ok("nor one that never waits", "It still runs then" in t.words() and not "stays off" in t.words(), t.words().left(900))
	DisplayServer.clipboard_set("nothing of the kind")
	await t.press("Paste")
	await t.wait(0.1)
	t.ok("a clipboard without a set-up adds nothing and says so", panel.setups.all().size() == 1 and "no set-up in what you copied" in t.words(), t.words().left(900))
	t.set_mods([])
	t.hub.window.back()
	# As a guest
	bo.lobby.leave()
	await t.join_robot("guest")
	t.open_window("room")
	await t.wait(0.3)
	await t.press("Match")
	await t.wait(0.1)
	t.ok("a guest reads", "Marta chooses the match" in t.words() and t.button("Legacy") == null, t.words().left(700))
	await _moved()
	t.ok("and is offered to keep the match, not a list that is of no use here", "Keep this match" in t.words() and t.button("Use") == null and t.button("Paste a friend's set-up") == null)
	t.button("Save this match").grab_focus()
	await t.wait(0.1)
	await t.press("Save this match")
	await t.wait(0.1)
	t.ok("without a name it gets one that says what it is", panel.setups.all().size() == 2 and panel.setups.all()[0].name.begins_with("Skirmish"), panel.setups.all()[0].name)
	t.ok("and can't change anything", panel.rules.change("fog", "0") != "" and panel.set_bot("e2", "made_a") != "")


func _field(hint: String) -> LineEdit:
	for one in t.usable():
		if one is LineEdit and one.placeholder_text == hint:
			return one
	return null


# Whoever has the manager and was ready for one side isn't ready for the other. The host's own game says so to them.
func _moved() -> void:
	var host = t.robots.back()
	t.hub.line.set_ready(true)
	await t.wait(0.3)
	var mine: String = t.me.lobby.seat_of(t.me.number)
	var here: String = ("w" if mine[0] == "w" else "e") + ("1" if mine[1] == "2" else "2")
	var there: String = ("e" if mine[0] == "w" else "w") + mine[1]
	for seat in [here, there]:
		var lb = host.lobby
		lb.seats[lb.seat_of(t.me.number)] = lb.seats[seat]
		lb.seats[seat] = t.me.number
		lb._put("seats", lb._seats_text())
		lb.changed.emit()
		await t.wait(0.4)
		t.ok("moved to %s from %s: %s" % [seat, mine, "still ready" if seat == here else "not ready any more"], t.me.lobby.seat_of(t.me.number) == seat and t.me.lobby.is_ready(t.me.number) == (seat == here), str(t.me.lobby.seats))


# A set-up from a stranger loses what the game can't handle, and keeps the rest.
func _values_of_a_stranger(panel) -> void:
	var rts: Script = panel.rules._rts()
	var nines := "9".repeat(20)
	var bad := {rts.KEY_TICKETS: [nines, "999999", "a1", "9," + nines], "skcap": [nines + "/1", "1,1/5"], "acap": [nines, "a:9;b:9"], "ssup": [nines, "x"],
		rts.KEY_ARMIES: [nines + "," + nines], "fdsetup": ["zz", "[1]", '{"v":{"men":[1]}}', '{"ver":{}}', '{"t":[[1]]}', '{"seed":1e30}']}
	var good := {rts.KEY_TICKETS: "347", "skcap": "40/12345678901234", "acap": "80", "ssup": "50", rts.KEY_ARMIES: "1,0",
		"fdsetup": '{"ver":2,"v":{"men":10},"fog":true,"t":["a"],"m":[],"seed":4242}'}
	var wrong := []
	for key: String in bad:
		var known: Array = panel.rules._all_keys()
		if key in known and panel.rules.clean({key: good[key]}) != {key: good[key]}:
			wrong.append("%s lost %s" % [key, good[key]])
		for text: String in bad[key]:
			if panel.rules.clean({"map": "M", key: text}) != {"map": "M"}:
				wrong.append("%s kept %s" % [key, text])
	t.ok("values that the game can't handle don't come in with a set-up", wrong.is_empty(), str(wrong))
