extends RefCounted
# The room as host and as guest: seats, moving, removing, chat, READY, a password, strangers' texts, a new host.

const DOOR := preload("res://scripts/core/lobby_door.gd")
const EVIL := "[b]x[/b]\n\u202eevil [img]res://x.png[/img]"

var t: Node


func run(with: Node) -> void:
	t = with
	await _as_host()
	t.hub.line.leave()
	await t.wait(0.3)
	await _as_guest()


func _room() -> Control:
	return t.hub.window.page_of("room")


func _seat(seat: String) -> bool:
	return await t.click(_room()._rows[seat].main)


func _chat() -> String:
	var out := []
	for row in _room()._chat.get_children():
		if row.visible:
			out.append(" ".join(PackedStringArray(row.get_children().map(func(l): return l.text))))
	return "\n".join(PackedStringArray(out))


func _as_host() -> void:
	await t.host_with(2)
	t.open_window("room")
	await t.wait(0.3)
	var lobby: Node = t.me.lobby
	var bo: Node = t.robots[0]
	var cy: Node = t.robots[1]
	t.ok("everybody has a row", _room()._rows.size() == 4 and _room()._rows.w2.words.text == bo.link.my_name, str(_room()._rows.keys()))
	t.ok("who isn't ready is named beside START", t.words().contains("Waiting for %s." % cy.link.my_name))
	t.ok("START waits for them", t.button("Start").disabled)
	# Moving: with a free seat, and as an exchange.
	await _seat("w2")
	t.ok("pressing a player opens what can be done", t.button("Move") != null and t.button("Remove") != null)
	await t.press("Move")
	await _seat("e2")
	t.ok("the host moves a player", await t.until(func(): return bo.lobby.my_seat() == "e2"), bo.lobby.my_seat())
	await _seat("e2")
	await t.press("Move")
	await _seat("w1")
	t.ok("or swaps two", await t.until(func(): return bo.lobby.my_seat() == "w1" and lobby.my_seat() == "e2"))
	bo.lobby.set_ready(true)
	cy.lobby.set_ready(true)
	t.ok("then START can be pressed", await t.until(func(): return t.button("Start") != null and not t.button("Start").disabled))
	# Chat, from somebody who means no good.
	cy.lobby.say(EVIL)
	await t.wait(0.3)
	t.ok("chat is plain text on one line", "[b]x[/b]" in _chat() and not "\u202e" in _chat() and not t.get_tree().root.find_children("*", "RichTextLabel", true, false).any(func(l): return l.is_visible_in_tree()))
	for n in 150:
		cy.lobby.say("again %d" % n)
	await t.wait(0.5)
	t.ok("a flood of it stays small", _room()._chat.get_child_count() <= 100 and "again 149" in _chat(), str(_room()._chat.get_child_count()))
	var at: String = cy.lobby.my_seat()
	await _seat(at)
	await t.press("Hide their chat")
	cy.lobby.say("nobody reads this")
	await t.wait(0.3)
	t.ok("one player's chat can be hidden", not "nobody reads this" in _chat())
	# Removing takes two presses.
	await t.press("Remove")
	await t.wait(0.1)
	t.ok("removing asks once more", lobby.members.has(cy.number) and t.button("Really") != null)
	await t.press("Really")
	t.ok("and then they are out", await t.until(func(): return cy.lobby.lobby == 0))
	t.ok("the room says so", await t.until(func(): return "%s left." % cy.link.my_name in _chat()))
	# Its name.
	await t.press("Rename")
	_room()._name_edit.text = ""
	await t.type("Trench night")
	await t.key(KEY_ENTER)
	t.ok("the lobby gets another name", await t.until(func(): return bo.link.lobby_data(lobby.lobby, "mm_title") == "Trench night"))
	await t.key(KEY_ESCAPE)
	await t.wait(0.1)
	if t.hub.window.page != "":
		await t.key(KEY_ESCAPE)
	t.ok("Escape goes to the menu and stays in the lobby", t.hub.window.page == "" and lobby.lobby != 0)
	t.hub.open()
	await t.wait(0.2)
	t.ok("the menu's button leads back", t.hub.window.page == "room")


func _as_guest() -> void:
	await t.join_robot("door")
	t.open_window("room")
	var host: Node = t.robots[-1]
	var lobby: Node = t.me.lobby
	await t.wait(0.3)
	t.ok("a password is asked for", _room()._door.visible and not _room()._inside.visible)
	for word in ["wrong", "secret"]:
		_room()._door_edit.text = word
		await t.press("Join")
		await t.wait(0.5)
		if word == "wrong":
			t.ok("a wrong one is told", _room()._door.visible and "wrong" in _room()._door_text.text, _room()._door_text.text)
	t.ok("the right one lets in", _room()._inside.visible and lobby.my_seat() != "")
	t.ok("a guest has nothing of the host's", t.button("Rename") == null and t.button("Shuffle") == null)
	await _seat(lobby.seat_of(host.number))
	t.ok("and can't move or remove", t.button("Move") == null and t.button("Remove") == null)
	await t.key(KEY_ESCAPE)
	await _seat("e2")
	t.ok("a guest takes a seat", await t.until(func(): return lobby.my_seat() == "e2"))
	await t.press("Ready")
	t.ok("and is ready", await t.until(func(): return host.lobby.is_ready(t.me.number)))
	await t.press("Not ready")
	t.ok("or not", await t.until(func(): return not host.lobby.is_ready(t.me.number)))
	if _room()._words_now().values().any(func(w): return w != ""):      # once those panels are there
		await t.press("Ready")
		host.lobby.set_map_word("MADE UP SAND")
		t.ok("what changes after that is said", await t.until(func(): return _room()._banner.visible, 12.0))
		await t.press("All right")
		t.ok("until it was read", not _room()._banner.visible)
	# The host moves this player, then goes: nobody may be back on the seat they once asked for.
	host.lobby.seats.e2 = 0
	host.lobby.seats.w2 = t.me.number
	host.lobby._put("seats", host.lobby._seats_text())
	await t.until(func(): return lobby.my_seat() == "w2")
	t.ok("being moved is told", await t.until(func(): return "You sit at West 2 now." in _chat()), _chat())
	host.lobby.leave()
	t.ok("a new host is told", await t.until(func(): return "You are the host now." in _chat()))
	await t.wait(0.5)
	t.ok("who sits where stays", lobby.my_seat() == "w2", lobby.my_seat())
	t.ok("and can do what a host can", t.button("Rename") != null and t.button("Start") != null)
