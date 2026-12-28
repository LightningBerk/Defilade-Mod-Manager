extends RefCounted
# What somebody new could press by mistake, and what tells them where they are: after a double click, with Enter pressed
# once more, alone in a lobby of their own, back in the menu. And larger text, in a small window too.

const WORLD := preload("res://world.gd")
var t: Node


func run(main: Node) -> void:
	t = main
	t.set_mods(WORLD.mods([0, 1]))
	await t.until(func(): return t.button("Modded multiplayer") != null)
	t.ok("in the menu the button only has its name", t.button("Modded multiplayer").text == "MODDED MULTIPLAYER")
	await t.press("Modded multiplayer")
	await t.wait(0.3)
	await t.press("Host a lobby")
	await t.wait(0.3)
	t.button("Create").grab_focus()
	await t.key(KEY_ENTER)
	t.ok("the room opens", await t.until(func(): return t.hub.window.page == "room"))
	await t.wait(0.4)
	_focus("a second Enter wouldn't leave the lobby", "INVITE FRIENDS")
	t.ok("Leave isn't at the end, where Create was", _foot().back() != "LEAVE" and _foot().find("LEAVE") == 1, str(_foot()))
	await t.press("Mods")
	t.ok("one's own mods are what others need", await t.until(func(): return "Others need these too" in t.words()) and not "You would need" in t.words(), t.words())
	t.ok("alone, one reads what to do", "Others find this lobby in the list" in t.words() and "Invite friends or add bots" in t.words())
	t.ok("a match against nobody can be started all the same", t.button("Start") != null and not t.button("Start").disabled)
	await t.wait(1.1)
	await _double("Main menu")
	t.ok("a button that has been there for a while hears a double click", t.hub.window.page == "")
	t.ok("the menu says that we are still in a lobby", await t.until(func(): return t.button("Modded multiplayer") != null and "IN A LOBBY" in t.button("Modded multiplayer").text))
	await t.press("Modded multiplayer")
	await _double("Leave")
	t.ok("one that has just come doesn't hear the second half of it", t.hub.window.page == "room" and t.me.lobby.lobby != 0)
	await t.press("+ Bot")
	await t.wait(0.3)
	var room = t.hub.window.page_of("room")
	await t.press(room._ai_kinds()[0].name)
	t.ok("with a bot, Start is the way on", await t.until(func(): return _main() == "START") and _foot().back() == "START", str(_foot()))
	await _sizes()
	await t.press("Leave")
	await t.until(func(): return t.hub.window.page == "browser")
	await t.to_menu()
	t.ok("after leaving the menu says it no more", await t.until(func(): return t.button("Modded multiplayer") != null and t.button("Modded multiplayer").text == "MODDED MULTIPLAYER"))
	await _one_side()
	await _as_guest()
	await _host_goes()


# The host leaves just before one presses Ready. Start comes to that place, and nobody may start a match by that.
func _host_goes() -> void:
	t.hub.line.leave()
	await t.until(func(): return t.me.lobby.lobby == 0)
	await t.to_menu()
	var host: Node = t.robot("Olga")
	host.open_modded(WORLD.texts("Late evening", WORLD.mods([1])))
	await t.until(func(): return host.lobby.lobby != 0)
	t.hub.line.join(host.lobby.lobby)
	await t.until(func(): return t.hub.window.page == "room")
	var other: Node = t.robot("Ole")
	other.lobby.join(host.lobby.lobby)
	await t.until(func(): return other.lobby.lobby != 0)
	other.lobby.take_seat("e1")
	await t.until(func(): return other.lobby.my_seat() == "e1")
	other.lobby.set_ready(true)
	await t.wait(0.5)
	_focus("before that one is on Ready", "READY")
	var spot: Vector2 = t.button("Ready").get_global_rect().get_center()
	host.lobby.leave()
	t.ok("Start comes when the host has gone", await t.until(func(): return t.button("Start") != null and not t.button("Start").disabled))
	t.ok("in the place of Ready", t.button("Start").get_global_rect().has_point(spot))
	await t.press("Start")
	t.ok("a click for Ready doesn't start the match, and says why", t.me.lobby.state == "open" and "has just changed" in t.words(), t.me.lobby.state)
	await t.key(KEY_ENTER)
	await t.wait(0.3)
	t.ok("neither does Enter", t.me.lobby.state == "open", t.me.lobby.state)
	if t.hub.window.page == "":
		await t.press("Modded multiplayer")
	other.lobby.leave()
	t.ok("nobody claims to know who finds this lobby", await t.until(func(): return "Nobody else is here any more" in t.words()), t.words())


# Two friends on the same side: they can start, but surely don't mean to.
func _one_side() -> void:
	await t.host_with(1)
	t.open_window("room")
	var friend: Node = t.robots[0]
	friend.lobby.set_ready(true)
	t.ok("both on one side: it says so, and forbids nothing", await t.until(func(): return "nobody is on the East side" in t.words()) and not t.button("Start").disabled, t.words())
	friend.lobby.set_ready(false)
	friend.lobby.take_seat("e1")
	await t.until(func(): return friend.lobby.my_seat() == "e1")
	friend.lobby.set_ready(true)
	t.ok("one on each side: everybody is ready", await t.until(func(): return "Everybody is ready." in t.words()), t.words())
	t.hub.line.leave()
	friend.lobby.leave()
	await t.until(func(): return t.hub.window.page != "room")
	await t.to_menu()


func _as_guest() -> void:
	await t.join_robot("guest")
	await t.until(func(): return t.hub.window.page == "room")
	await t.wait(0.4)
	_focus("as a guest one begins on Ready", "READY")
	await t.press("Ready")
	t.ok("and can take it back, in words that nobody takes for how things stand", await t.until(func(): return t.button("Cancel ready") != null))
	_focus("the focus stays on that button", "CANCEL READY")
	t.me.lobby.take_seat("w2")
	t.ok("a guest reads it, too, if everybody is on one side", await t.until(func(): return "but nobody is on the East side" in t.words()), t.words())
	await t.press("Cancel ready")
	t.ok("which works", await t.until(func(): return _main() == "READY"))


func _sizes() -> void:
	var window = t.hub.window
	var saved = t.hub.panel("settings").setups
	for size in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1024, 768), Vector2i(1920, 1080)]:
		t.get_window().size = size
		await t.wait(0.2)
		for n in window.SIZES.size():
			var room: Vector2 = t.get_viewport().get_visible_rect().size
			var foot: Rect2 = window._foot.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, window._foot.size)
			t.ok("%s, %s: the foot is in the window" % [size, window.SIZES[n][0]], foot.end.x <= room.x and foot.end.y <= room.y and foot.position.x >= 0, str([foot, room]))
			var column: Control = window._foot.get_parent()
			t.ok("%s, %s: nothing makes the page larger than the window" % [size, window.SIZES[n][0]], column.get_combined_minimum_size().x <= column.size.x + 1 and column.get_combined_minimum_size().y <= column.size.y + 1, str([column.get_combined_minimum_size(), column.size]))
			await t.press(window.SIZES[n][0])
			await t.wait(0.15)
	await t.press("Text: normal")
	var again = t.hub.part("setups").new()
	again.setup(saved._rules)
	t.ok("the size of text is kept", again.text_size() == 1, str(again.text_size()))
	await t.press("Text: large")
	await t.press("Text: largest")


func _foot() -> Array:
	return t.hub.window._foot.get_children().filter(func(b): return b is Button).map(func(b): return b.text)


func _main() -> String:
	var there: Array = t.stands_out()
	return t.text_of(there[0]) if there.size() == 1 else str(there.size())


func _focus(what: String, on: String) -> void:
	var now: Control = t.get_viewport().gui_get_focus_owner()
	t.ok(what, now != null and t.text_of(now) == on, t.text_of(now) if now != null else "nothing")


# The first click of it was for what stood there before.
func _double(text: String) -> void:
	var it: Button = t.button(text)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.double_click = down
		event.position = it.get_global_transform_with_canvas() * (it.size / 2)
		event.global_position = event.position
		t.get_viewport().push_input(event, true)
		await t.get_tree().process_frame
