extends SceneTree
# Tries compare.gd: what a lobby's mods mean for this player. Needs nothing from the game.
#   godot --headless --script dev/modded/compare.gd

var Compare: GDScript
var failed := 0

func _init() -> void:
	Compare = GDScript.new()
	Compare.source_code = FileAccess.get_file_as_string(get_script().resource_path.get_base_dir().path_join("../../crates/dmm-core/lobby/modded/compare.gd"))
	Compare.reload()
	states()
	own_mods()
	words()
	ages()
	fast()
	print("All good" if failed == 0 else "%d failed" % failed)
	quit(mini(failed, 1))

func check(what: String, is_now: Variant, should: Variant) -> void:
	var good: bool = typeof(is_now) == typeof(should) and is_now == should
	failed += 0 if good else 1
	print("ok      " + what if good else "FAILED  %s: %s instead of %s" % [what, is_now, should])

func mod(id: String, kind := "everyone", asks := 1, print := "", version := "1.0") -> Dictionary:
	return {"id": id, "name": id.capitalize(), "version": version, "print": (print if print != "" else id).sha256_text().left(12), "kind": kind, "asks": asks, "page": 0, "hint": ""}

func by_id(list: Array) -> Dictionary:
	var out := {}
	for m in list:
		out[m.id] = m
	return out

func ids(list: Array) -> Array:
	return list.map(func(m): return m.id)

func states() -> void:
	var running := [mod("tanks"), mod("rain", "", 0, "older rain", "0.9")]
	var mine: Dictionary = Compare.mine_of(running, by_id(running + [mod("snow")]), by_id([mod("mud")]), {})
	var fit: Dictionary = Compare.compare([mod("tanks"), mod("rain", "", 0), mod("snow"), mod("mud"), mod("guns"), mod("look", "visual"), mod("cheat", "host"), mod("zombies", "never"), mod("own", "", 3)], mine)
	check("the same files are here", ids(fit.have), ["tanks"])
	check("other files of one that is here", ids(fit.other), ["rain"])
	check("off under F9 or in the manager", ids(fit.off), ["snow", "mud"])
	check("not here at all", ids(fit.missing), ["guns"])
	check("what nobody else needs", ids(fit.free), ["look", "cheat", "zombies", "own"])
	check("what is to do comes first", fit.rows.map(func(r): return r.state), ["missing", "other", "off", "off", "same", "free", "free", "free", "free"])
	check("the version here is told", fit.rows[1].have.version, "0.9")
	check("something to get", [fit.state, fit.speaks], ["get", true])
	check("where to turn it on", [fit.rows[2].have.in_menu, fit.rows[3].have.in_menu], [true, false])
	fit = Compare.compare([mod("tanks"), mod("mud")], mine)
	check("only something to turn on", fit.state, "load")
	fit = Compare.compare([mod("tanks")], Compare.mine_of([mod("tanks")], {}, {}, {}))
	check("nothing to say", [fit.state, fit.speaks], ["same", false])
	fit = Compare.compare(null, mine)
	check("a list that can't be read", [fit.state, fit.speaks, fit.rows], ["unknown", true, []])
	check("no mods at all", Compare.compare([], {}).state, "none")
	check("too long to name them all", [Compare.compare([], {}, 3).state, Compare.compare([], {}, 3).speaks], ["unknown", true])

func own_mods() -> void:
	var mine: Dictionary = Compare.mine_of([mod("runs", "", 0), mod("asks", "", 1), mod("secret", "", 0), mod("sees", "visual", 0), mod("scenario_box/gods_eye", "host", 1)], {}, {}, {"secret": true})
	check("only what runs online here is worth a word", Compare.compare([], mine).extra.map(func(m): return m.name), ["Runs"])
	check("not if the lobby has it too", Compare.compare([mod("runs", "", 0)], mine).extra, [])
	check("a part of a mod is none", mine.has("scenario_box/gods_eye"), false)
	var left := mod("gone")
	left.left = true
	check("one that was taken out isn't here", Compare.mine_of([], {"gone": left, "odd": 5}, {}, {}), {})
	# The same id can lie in both folders. What the game loads counts.
	check("two copies", Compare.mine_of([], by_id([mod("twice", "", 1, "a")]), by_id([mod("twice", "", 1, "b")]), {}).twice.print, "a".sha256_text().left(12))

func words() -> void:
	var mine: Dictionary = Compare.mine_of([mod("a"), mod("b")], {}, by_id([mod("c")]), {})
	for pair in [
			[[mod("a")], "You have it"], [[mod("a"), mod("b")], "You have all 2"], [[mod("d"), mod("e")], "2 to get"], [[mod("c")], "1 to turn on"],
			[[mod("d"), mod("a", "", 1, "x"), mod("c")], "1 to get, 1 other version, 1 to turn on"], [[mod("v", "visual")], "Nothing to get"], [[], "No mods"], [null, "Mods unknown"]]:
		check(pair[1], Compare.compare(pair[0], mine).word, pair[1])
	check("not all named", Compare.compare([mod("a")], mine, 4).word, "You have those it names")

func ages() -> void:
	for t in [["1.2", "1.10", "older"], ["2", "1.9.9", "newer"], ["1.0", "1", ""], ["v1.1", "1.0", "newer"], ["1.0b", "1.1", ""], ["", "1", ""], ["-1", "1", ""], ["99999999999999999999", "1", ""]]:
		check("%s beside %s" % [t[0], t[1]], Compare.age(t[0], t[1]), t[2])

# The list asks this for every lobby.
func fast() -> void:
	var many := []
	for i in 60:
		many.append(mod("m%d" % i))
	var mine: Dictionary = Compare.mine_of(many.slice(0, 30), {}, by_id(many.slice(30, 40)), {})
	var from := Time.get_ticks_usec()
	for i in 100:
		Compare.compare(many, mine)
	var took := (Time.get_ticks_usec() - from) / 100.0
	print("        %d µs for a lobby with 60 mods" % took)
	check("100 lobbies don't hold up a frame for long", took < 1000.0, true)
