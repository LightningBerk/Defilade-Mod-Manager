extends RefCounted
# The room as host and as guest: seats, moving, removing, chat, READY, a password, strangers' texts, a new host.

const DOOR := preload("res://scripts/core/lobby_door.gd")
const EVIL := "[b]x[/b]\n\u202eevil [img]res://x.png[/img]"

const WORLD := preload("res://world.gd")
var t: Node


func run(with: Node) -> void:
	t = with
	await _as_host()
	t.hub.line.leave()
	await t.wait(0.3)
	await _as_guest()
	t.hub.line.leave()
	await t.wait(0.3)
	await _many_sides()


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
	# Two change places just as the host presses: what is open afterwards is about whoever sits there now.
	await t.press("Show their chat")
	var there: String = bo.lobby.my_seat()
	for player in [bo, cy]:
		lobby.seats[at if player == bo else there] = player.number
	_room()._press_seat(at)
	var strip: Control = _room()._rows[at].strip
	for button in strip.get_children().filter(func(b): return "remove" in b.text.to_lower()):
		button.pressed.emit()
	t.ok("a press while two change places is about whoever sits there now", _room()._sure == bo.number, "%d, not %d" % [_room()._sure, bo.number])
	for player in [bo, cy]:
		lobby.seats[there if player == bo else at] = player.number
	_room()._let_go_of_all()
	_room().refresh()
	await _seat(at)
	# Removing takes two presses.
	await t.press("Remove")
	await t.wait(0.1)
	t.ok("removing asks once more", lobby.members.has(cy.number) and t.button("Really") != null)
	await t.press("Really")
	t.ok("and then they are out", await t.until(func(): return cy.lobby.lobby == 0))
	t.ok("the room says so", await t.until(func(): return "%s left." % cy.link.my_name in _chat()))
	# A password, set and taken away in the room.
	await t.press("Set a password")
	t.ok("the field stands where its button was", _room()._name_edit.has_focus() and t.button("Set a password") == null and t.button("Cancel") != null)
	await t.type("no")
	await t.key(KEY_ESCAPE)
	await t.wait(0.1)
	var on = t.get_viewport().gui_get_focus_owner()
	t.ok("one Esc closes it, on the button it began with", not _room()._name_edit.is_visible_in_tree() and on != null and t.text_of(on) == "SET A PASSWORD" and not t.hub.line.locked(), str(on))
	await t.press("Set a password")
	await t.type("open sesame")
	await t.key(KEY_ENTER)
	t.ok("the host sets a password", await t.until(func(): return t.hub.line.locked() and t.button("Remove password") != null) and "with a password" in _room()._about.text, _room()._about.text)
	t.ok("whoever is here stays", lobby.members.has(bo.number) and bo.lobby.lobby == lobby.lobby)
	await t.press("Remove password")
	t.ok("and takes it away", await t.until(func(): return not t.hub.line.locked() and t.button("Set a password") != null))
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


# Six sides share three armies, and the match tells two of one army apart by their names. So does the room.
func _many_sides() -> void:
	await t.host_with(0)
	t.open_window("room")
	t.me.lobby.set_rts_data("slay", "6x1")
	await t.wait(0.4)
	var armies: Array = _room()._cards.map(func(card): return card.aside.text)
	t.ok("no two sides have an army of the same name", armies == ["Northerners", "Southerners", "Islanders", "Northerners II", "Southerners II", "Fishermen"], str(armies))


func _as_guest() -> void:
	await t.join_robot("door")
	t.open_window("room")
	var host: Node = t.robots[-1]
	var lobby: Node = t.me.lobby
	await t.wait(0.3)
	t.ok("a password is asked for", _room()._door.visible and not _room()._inside.visible)
	t.ok("one can type it at once", _room()._door_edit.has_focus())
	for word in ["wrong", "secret"]:
		_room()._door_edit.text = word
		await t.press("Join")
		await t.wait(0.5)
		if word == "wrong":
			t.ok("a wrong one is told", _room()._door.visible and "wrong" in _room()._door_text.text, _room()._door_text.text)
	t.ok("the right one lets in", _room()._inside.visible and lobby.my_seat() != "")
	var now: Control = t.get_viewport().gui_get_focus_owner()
	t.ok("and the focus goes on to Ready", now != null and t.text_of(now) == "READY", t.text_of(now) if now != null else "nowhere")
	t.ok("a guest has nothing of the host's", t.button("Rename") == null and t.button("Shuffle") == null)
	await _seat(lobby.seat_of(host.number))
	t.ok("and can't move or remove", t.button("Move") == null and t.button("Remove") == null)
	await t.key(KEY_ESCAPE)
	await _seat("e2")
	t.ok("a guest takes a seat", await t.until(func(): return lobby.my_seat() == "e2"))
	await t.press("Ready")
	t.ok("and is ready", await t.until(func(): return host.lobby.is_ready(t.me.number)))
	await t.press("Cancel ready")
	t.ok("or not", await t.until(func(): return not host.lobby.is_ready(t.me.number)))
	await t.press("Ready")
	host.lobby.set_map_word("MADE UP SAND")
	t.ok("what changes after that is said", await t.until(func(): return _room()._banner.visible, 12.0))
	await t.press("All right")
	t.ok("until it was read", not _room()._banner.visible)
	# The host's mods.
	_host_mods(host, [1, 2])
	await t.until(func(): return _room()._quiet_for > 3.0 or _room()._changed_for < 0.0, 12.0)
	await _press_if_there("All right")
	_host_mods(host, [1, 6])
	var want := "Mods turned on: %s  ·  Mods turned off: %s" % [WORLD.mod(6).name, WORLD.mod(2).name]
	t.ok("other mods of the host are said to whoever is ready", await t.until(func(): return want in _room()._banner_text.text and _room()._banner.visible, 12.0), _room()._banner_text.text)
	t.ok("and in the chat", await t.until(func(): return WORLD.mod(6).name in _chat(), 12.0), _chat())
	t.ok("who stays ready", host.lobby.is_ready(t.me.number))
	await t.press("All right")
	host.link.set_lobby_data(lobby.lobby, "mm_mods", "[[")
	await t.wait(0.5)
	t.ok("a list that can't be read isn't mods that went", not _room()._banner.visible, _room()._banner_text.text)
	_host_mods(host, [1, 6])
	await t.wait(0.3)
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
	t.ok("the old password lets nobody in, which is said", t.hub.line.locked() and not t.hub.line.knows_password() and "lets nobody new in" in t.words())
	await t.press("Change password")
	await t.type("ours")
	await t.key(KEY_ENTER)
	t.ok("a new one mends that", await t.until(func(): return t.hub.line.knows_password() and not "lets nobody new in" in t.words()))


func _host_mods(host: Node, which: Array) -> void:
	var texts := WORLD.texts("", WORLD.mods(which))
	for key in ["mm_mods", "mm_n"]:
		host.link.set_lobby_data(host.lobby.lobby, key, texts[key])


func _press_if_there(words: String) -> void:
	if t.button(words) != null:
		await t.press(words)
