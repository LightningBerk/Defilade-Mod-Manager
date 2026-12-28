extends RefCounted
# What a host does over an evening: three matches in one lobby, each set otherwise, somebody who leaves in between and a
# bot in their place, sides swapped, and the last match kept as a set-up. The others play by themselves.

var t
var set


func run(with) -> void:
	t = with
	t.set_mods([])
	t.open_window("create")
	await t.wait(0.2)
	t.press_row("Conquest 20")
	await t.key(KEY_ENTER)
	t.ok("Enter right after the page came opens nothing", t.me.lobby.lobby == 0 and t.hub.window.page == "create")
	await t.wait(0.7)
	await t.key(KEY_ENTER)
	await t.until(func(): return t.me.lobby.lobby != 0 and t.hub.window.page == "room")
	set = t.hub.panel("settings")
	var lb = t.me.lobby
	var guests := []
	for n in 3:
		var one = t.robot(["Marta", "Jun", "Bo"][n])
		one.lobby.join(lb.lobby)
		await t.until(func(): return one.lobby.lobby != 0)
		guests.append(one)
	await t.until(func(): return lb.seat_of(guests[2].number) != "")
	# Too few seats for a moment, and enough again.
	await t.press("1v1")
	t.ok("who lost a seat is said", await t.until(func(): return "no seat any more" in t.words()), t.words().right(300))
	await t.press("2v2")
	t.ok("and no longer once everybody sits", await t.until(func(): return not "no seat any more" in t.words(), 3.0) and guests.all(func(one): return lb.seat_of(one.number) != ""), t.words().right(300))
	set._lines.fog.fold.pressed.emit()
	await t.wait(0.1)
	var opened: String = set._open
	await t.key(KEY_ESCAPE)
	await t.wait(0.1)
	t.ok("Esc closes an opened row first", opened == "fog" and set._open == "" and t.hub.window.page == "room")
	await _match("first", "Conquest 20", guests)
	t.ok("after it: who was ready still is, and it says so", "still ready" in t.words(), t.words().left(300))

	# Second: other tickets, other sides, and Bo goes home.
	var mine: String = lb.seat_of(t.me.number)
	t.ok("sides swapped for the rematch", await t.press("Swap sides") and await t.until(func(): return lb.seat_of(t.me.number)[0] != mine[0]))
	t.button("Conquest 1000").grab_focus()
	await t.wait(0.1)
	await t.press("Conquest 1000")
	var empty: String = lb.seat_of(guests[2].number)
	guests[2].lobby.leave()
	guests.pop_back()
	await t.until(func(): return lb.seats[empty] == 0)
	await t.wait(0.3)
	t.ok("a bot for whoever left", await t.press("+ Bot"))
	await t.wait(0.2)
	if set.bot_at(empty) == "":            # more than one kind to choose from
		await t.press(set.bot_kinds()[0].name)
		await t.wait(0.2)
	t.ok("sits on their seat", set.bot_at(empty) != "" and "1 bot" in set.summary(), set.summary())
	await _match("second", "Conquest 1000", guests)
	t.ok("the bot is still there", set.bot_at(empty) != "")

	# Third: without tickets, one against one for the two who stay longest. The bot goes, not a person.
	guests.back().lobby.leave()
	guests.pop_back()
	await t.wait(0.3)
	set.rules.change("rules", "legacy")
	set.rules.change("teams", "2x1" if "2x1" in set.rules.row("teams").choices.map(func(c): return c.id) else set.rules.row("teams").choices[0].id)
	await t.wait(0.4)
	t.ok("both people sit, the bot is gone", lb.seat_of(t.me.number) != "" and lb.seat_of(guests[0].number) != "" and set.rules.bots().is_empty(), "%s %s" % [lb.seats, set.rules.bots()])
	await _match("third", "Legacy", guests)

	var save: Button = t.button("Save this match")
	save.grab_focus()
	await t.wait(0.1)
	await t.press("Save this match")
	await t.wait(0.1)
	var kept: Array = set.setups.all()
	t.ok("kept for the next evening", kept.size() == 1 and kept[0].words == set.rules.take() and "Legacy" in kept[0].says, str(kept))
	await t.press("Leave")
	await t.until(func(): return t.hub.window.page == "browser")
	t.open_window("create")
	await t.wait(0.2)
	var page = t.hub.window.page_of("create")
	t.ok("a new lobby begins as the last one was", page._chosen == "last" and page._all[0].words == kept[0].words, "%s, not %s" % [page._all[0].words, kept[0].words])
	t.ok("and offers what was kept", page._rows.has("own " + kept[0].name))


func _match(which: String, says: String, guests: Array) -> void:
	for one in guests:
		one.lobby.set_ready(true)
	await t.until(func(): return t.button("Start") != null and not t.button("Start").disabled)
	t.ok(which + " match: the room says what is played", says in set.summary() and says in t.words(), set.summary())
	t.ok(which + " match: START", await t.press("Start") and await t.until(func(): return t.game.net_game.in_match()), t.words().right(200))
	for one in guests:
		t.ok(which + " match: the others read the same", says in set.words_of(func(key): return one.link.lobby_data(one.lobby.lobby, key)).mode)
	await t.wait(0.3)
	t.game.net_game.finish()
	t.ok(which + " match: back in the room", await t.until(func(): return t.hub.window.page == "room" and t.hub.line.phase() == "open", 8.0), t.hub.window.page + " " + t.hub.line.phase())
	await t.wait(0.3)
