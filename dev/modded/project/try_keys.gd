extends RefCounted
# Everything without a mouse: whatever can be used on a page is reached with Tab or the arrows, the focus is never lost,
# and the keys never reach the menu below.

const WORLD := preload("res://world.gd")
const PAGES := [["browser", "some"], ["create", "plain"], ["room", "host"], ["room", "guest"], ["join", "missing"]]
var t: Node


func run(main: Node) -> void:
	t = main
	await t.until(func(): return t.button("Modded multiplayer") != null)
	for one in PAGES:
		var states = load("res://states.gd").new()
		states.main = t
		await states.go(one[0], one[1])
		await t.wait(0.6)
		await _round("%s/%s" % one)
		if t.me.lobby.lobby != 0:
			t.hub.line.leave()
		for robot in t.robots:
			robot.lobby.leave()
		await t.wait(0.3)


func _round(where: String) -> void:
	var there: Array = t.usable(t.hub.window).filter(func(c): return c.focus_mode == Control.FOCUS_ALL and not (c is BaseButton and c.disabled))
	var reached := {}
	var lost := 0
	for key in [KEY_TAB, KEY_DOWN, KEY_RIGHT, KEY_TAB, KEY_UP, KEY_LEFT]:
		for n in there.size() + 4:
			await t.key(key)
			var now: Control = t.get_viewport().gui_get_focus_owner()
			if now == null or not t.hub.window.is_ancestor_of(now):
				lost += 1
				there[0].grab_focus()
			else:
				reached[now] = true
	var missed := there.filter(func(c): return is_instance_valid(c) and not reached.has(c)).map(func(c): return t.text_of(c).left(30))
	t.ok("%s: all %d things are reached with the keys" % [where, there.size()], missed.is_empty(), str(missed))
	t.ok("%s: the focus stays in the window" % where, lost == 0, str(lost))
	t.ok("%s: the window is still there" % where, t.hub.window.page != "" and not t.game.tester_menu.visible, t.hub.window.page)
