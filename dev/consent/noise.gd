extends SceneTree
# What a stranger writes beside their player is read several times a second, and what the PC that runs a match says even
# in every frame. Godot writes a line into the log for each number that is far too large. So a few thousand letters could
# fill a disk in an evening. This counts those lines, and how long reading takes. Needs nothing from the game.
#   godot --headless --path dev/consent --script noise.gd

const PARTS := "../../crates/dmm-core/lobby/"
const NINES := "9999999999999999999"

class Counter extends Logger:
	var lines := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor: bool, _type: int, _traces: Array[ScriptBacktrace]) -> void:
		lines += 1
	func _log_message(_message: String, error: bool) -> void:
		lines += int(error)

class Line:                          # two PCs in a lobby. The other one is a stranger's
	var data := {}
	var on := "open"
	func lobby() -> int: return 77
	func number() -> int: return 77
	func me() -> int: return 1
	func owner() -> int: return 2
	func next_host() -> int: return 2
	func host() -> int: return 2
	func phase() -> String: return on
	func people() -> Array: return [{"id": 1, "name": "Me"}, {"id": 2, "name": "Stranger"}]
	func mark_of(who: int, key: String) -> String: return data.get(key, "") if who == 2 else ""
	func set_mark(_key: String, _value: String) -> void: pass

class Asking extends Node:
	var line
	var consent

var count := Counter.new()
var failed := 0


func _init() -> void:
	OS.add_logger(count)
	var rules := part("consent.gd")
	var marks := {
		"mods": {rules.HAS: rules.RULES, rules.MODS: "[" + ",".join(PackedStringArray(range(1000).map(func(_n): return "1e999"))) + "]"},
		"mods with letter 0": {rules.HAS: rules.RULES, rules.MODS: "[\"" + "\\u0000".repeat(1300) + "\"]"},
		"mods in pieces": {rules.HAS: rules.RULES, rules.MODS: "[\"a\"1e999"},
		"how many more": {rules.HAS: rules.RULES, rules.MODS: "[" + "9".repeat(4000) + "]"},
		"whose PC": {rules.HAS: rules.RULES, rules.MODS: "[]", rules.HOST: NINES + "9"},
		"rules": {rules.HAS: "9".repeat(4000)},
		"answers from chat": {rules.HAS: rules.RULES, rules.MODS: "[]", rules.CHAT: "x;" + ",".join(PackedStringArray(range(80).map(func(_n): return NINES + "9=y")))},
		"manager": {rules.HAS: rules.RULES, rules.MODS: "[]", rules.APP: "0.6.2-test.%s9 0123456789abcdef ok" % NINES},
	}
	for what: String in marks:
		var consent = rules.new()
		consent.app = "0.6.2 0123456789abcdef ok"
		consent.line = Line.new()
		consent.set_mods([{"id": "a", "name": "A", "version": "1", "print": "0123456789ab", "kind": "host", "asks": 1, "page": 0, "hint": ""}])
		consent.line.data = marks[what]
		quiet(what, func():
			for n in 40:
				consent.tick(n * 0.25)
				consent.people())
	var main = part("main.gd").new()
	main._asking = Asking.new()
	main._asking.line = Line.new()
	main._asking.consent = rules.new()
	main._asking.line.on = "playing"
	var said := {
		"what the host says": "good[" + ",".join(PackedStringArray(range(1000).map(func(_n): return "1e999"))) + "]",
		"what the host says, long": "good[" + ",".join(PackedStringArray(range(900).map(func(n): return "\"#%d\"" % n))) + "]",
		"what the host says, odd": "good[[],{},null,1,true,[\"#1\"]]",
	}
	for what: String in said:
		main._asking.line.data = {main.OUTCOME: said[what]}
		quiet(what, func():
			for n in 600:            # a second with ten players
				"#1" in main._host_list())
	ok("and a real one is read", said.values().size() == 3 and heard(main, "good[\"army\",\"#76561198000000001\"]") == ["army", "#76561198000000001"])
	ok("nothing from anything else", heard(main, "bad[\"army\"]").is_empty() and heard(main, "good").is_empty() and heard(main, "good[").is_empty())
	main._asking.free()
	main.free()
	OS.remove_logger(count)
	print("All good" if failed == 0 else "%d failed" % failed)
	quit(1 if failed > 0 else 0)


func heard(main, text: String) -> Array:
	main._asking.line.data = {main.OUTCOME: text}
	return main._host_list()


func quiet(what: String, do: Callable) -> void:
	var before := count.lines
	var from := Time.get_ticks_msec()
	do.call()
	var took := Time.get_ticks_msec() - from
	ok("%s: %d lines in the log, %d ms" % [what, count.lines - before, took], count.lines == before and took < 100)


func ok(what: String, good: bool) -> void:
	failed += int(not good)
	print(("ok      " if good else "FAILED  ") + what)


func part(name: String) -> GDScript:
	var made := GDScript.new()
	made.source_code = FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join(PARTS + name))
	made.reload()
	return made
