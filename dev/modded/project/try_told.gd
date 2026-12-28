extends RefCounted
# Tries what a lobby tells about its mods (lobby/modded/told.gd): honest lists of any length, lists from other
# versions, and lists by somebody who means harm.

var told
var _t: Node

class Line:
	var id := 7
	var boss := 1
	var steam := {}
	var writes := 0
	var late := false                # Steam hasn't given back yet what was written
	func number() -> int: return id
	func owner_number() -> int: return boss
	func me() -> int: return 1
	func data(key: String) -> String: return "" if late else steam.get(key, "")
	func put(key: String, value: String) -> void:
		steam[key] = value
		writes += 1

func run(t: Node) -> void:
	_t = t
	told = t.api.load_script("modded_told.gd").new(t.api.load_script("consent.gd"))
	there_and_back()
	long_lists()
	versions()
	broken()
	advertising()
	words()
	quiet()
	not_nothing()
	teller()
	at_random()

func ok(what: String, good: bool) -> void:
	_t.ok(what, good)

func mod(id: String, kind := "everyone", name := "", asks := 1) -> Dictionary:
	return {"id": id, "name": name if name != "" else id.capitalize(), "version": "1.0", "print": id.sha256_text().left(12), "kind": kind, "asks": asks, "page": 107, "hint": ""}

func many(n: int, kind := "everyone", name := "A mod with quite a long name, number %d") -> Array:
	return range(n).map(func(i): return mod("somebodys_mod_%d" % i, kind, name % i if "%d" in name else name))

func text(value: Variant, version := "1", count := "0") -> Dictionary:
	return {"mm": version, "mm_mods": value if value is String else JSON.stringify(value), "mm_n": count, "mm_se": "1.3.2"}

func read(marks: Dictionary) -> Dictionary:
	return told.read(func(key): return marks.get(key, ""))

func ids(found: Dictionary) -> Array:
	return found.mods.map(func(m): return m.id)

func there_and_back() -> void:
	var mods := [mod("b_first", "host"), mod("a", ""), mod("c", "visual", "Größe 战争 «é»"), mod("d", "never"), mod("e", "reload")]
	var found := read(told.marks(mods, "1.3.2"))
	ok("a list comes back as it was, in load order", found.mods == mods and found.ok and found.count == 5 and found.more == 0 and found.bad == 0 and found.loader == "1.3.2")
	found = read(told.marks([]))
	ok("a lobby without mods says so", found.ok and found.count == 0 and told.gaps(found) == "" and told.line(found) == "No mods listed")
	found = read({})
	ok("a lobby that says nothing isn't one without mods", not found.ok and told.gaps(found) != "")
	found = read(told.marks([mod("a"), mod("bad\u202eid"), mod("c")]))
	ok("a mod whose id can't be shown is counted", ids(found) == ["a", "c"] and found.more == 1 and found.count == 3)

func long_lists() -> void:
	for n in [1, 20, 50, 80, 120, 200, 201, 1500]:
		var mods := many(n)
		var marks: Dictionary = told.marks(mods)
		var found := read(marks)
		ok("%d mods: %d named, %d bytes" % [n, found.mods.size(), marks.mm_mods.to_utf8_buffer().size()], marks.mm_mods.to_utf8_buffer().size() <= 7000 and found.ok and found.bad == 0 and found.count == n and found.mods.size() + found.more == n)
	ok("50 mods with long names all keep a name", read(told.marks(many(50))).mods.all(func(m): return m.name.begins_with("A mod with")))
	var wide := read(told.marks(many(45, "everyone", "战".repeat(60))))
	ok("names in Chinese take three times the room and are cut first", wide.mods.size() == 45 and wide.mods[0].name.length() == 24 and wide.mods[0].name.ends_with("…"))
	var found := read(told.marks(many(150, "visual") + [mod("needed_1"), mod("needed_2", "")]))
	ok("what players need is named even at the end of a long list", ids(found).slice(-2) == ["needed_1", "needed_2"])

func versions() -> void:
	var entry := ["a", "A", "1", "0123456789ab", "everyone", 1, 5]
	ok("a small addition to the format is read", ids(read(text([entry + ["new", {"x": 1}]], "1.4"))) == ["a"])
	var found := read(text([entry], "2", "3"))
	ok("a newer format is named and not guessed at", found.newer and found.mods.is_empty() and found.count == 3 and "newer" in told.gaps(found))
	var other := entry.duplicate()
	other[4] = "from_the_future"
	ok("a label that we don't know counts as not tested", read(text([other])).mods[0].kind == "")
	for v in ["", "0", "-1", "x", "1x", " ", "9".repeat(17)]:
		ok("version %s is none" % v.left(3), not read(text([entry], v)).ok and not read(text([entry], v)).newer)

func broken() -> void:
	var good := ["a", "A", "1", "0123456789ab", "", 1, 5]
	for bad in [null, 5, [], ["a"], [1, 2, 3, 4, 5, 6, 7], ["", "A", "1", "0123456789ab", "", 1, 5], ["b", "B", "1", "short", "", 1, 5], ["b", "B", "1", "zzzzzzzzzzzz", "", 1, 5],
			["b", null, "1", "0123456789ab", "", 1, 5], ["b", "B", "1", "0123456789ab", "", "1", 5], ["b\nc", "B", "1", "0123456789ab", "", 1, 5], ["b".repeat(101), "B", "1", "0123456789ab", "", 1, 5], good]:
		var found := read(text([good, bad, ["z"] + good.slice(1)]))
		ok("a bad entry takes only itself out: " + JSON.stringify(bad).left(30), ids(found) == ["a", "z"] and found.bad == 1 and found.count == 3)
	for bad in ["", "[", "{}", "5", "null", "[" .repeat(8000), "[1", "[" + "1,".repeat(4000) + "1]", "[\"" + "x".repeat(9000) + "\"]"]:
		var found := read(text(bad))
		ok("no list at all: " + bad.left(12), found.mods.is_empty() and (not found.ok or found.count >= 0))
	var found := read(text([["a", "A", "1", "0123456789ab", "", 1e12, -1e12], 1e12], "1", "99999999999999999999"))
	ok("huge numbers are cut", found.mods[0].asks == 3 and found.mods[0].page == 0 and found.more == 9999 and found.count == 10000)
	ok("a lobby can't count fewer than it names", read(text([good, 4], "1", "1")).count == 5)
	ok("a negative number is none", read(text([good, -4], "1", "-5")).count == 1)

func advertising() -> void:
	for name in ["Free skins at http://evil.example", "www.evil.example", "evil.com", "Join discord.gg/abc", "EVIL.RU now", "go to evil.shop/x"]:
		ok("not shown: " + name, read(text([["cool_mod", name, "1", "0123456789ab", "", 1, 5]])).mods[0].name == "cool_mod")
	for name in ["Warhammer 40.000", "No FOB Limit v1.2", "Mr. Tom's tanks", "Army.command", "A.I. Commander", "T.O.W."]:
		ok("shown: " + name, read(text([["cool_mod", name, "1", "0123456789ab", "", 1, 5]])).mods[0].name == name)
	ok("nor if the id is an address too", read(text([["evil.com", "evil.com", "1", "0123456789ab", "", 1, 5]])).mods[0].name == "Mod without a name")
	var m: Dictionary = read(text([["x", "a\u202eb\n[b]c[/b]" + "\u0301".repeat(50), "1\n2", "0123456789ab", "", 1, 5]])).mods[0]
	ok("no tricks with letters", not "\n" in m.name and not "\u202e" in m.name and m.name.length() < 20 and m.version == "1 2")

func words() -> void:
	var found := read(told.marks([mod("look", "visual"), mod("host", "host"), mod("tanks"), mod("planes", "")]))
	ok("needed ones first: " + told.line(found, 2), told.line(found, 2) == "Tanks, Planes and 2 more")
	ok("all of them: " + told.line(found, 4), told.line(found, 4) == "Tanks, Planes, Look and Host")
	ok("one", told.line(read(told.marks([mod("tanks")]))) == "Tanks")
	ok("only a number", told.line(read(text("[", "1", "12"))) == "12 mods" and told.line(read(text("[", "1", "1"))) == "1 mod")
	ok("each kind has words", ["visual", "host", "everyone", "reload", "never", ""].all(func(k): return told.kind_words(mod("a", k)) != ""))
	ok("what is missing", told.gaps(read(told.marks(many(300)))).ends_with("more mods aren't named here."))

func quiet() -> void:
	# Godot would write a line for each of these numbers. The first four are refused before it sees them.
	for raw in ["[1e999]", "[[\"a\",1e-999]]", "[" + "9".repeat(3000) + "]", "[{\"a\": 1E400}]"]:
		ok("no huge numbers: " + raw.left(20), not read(text(raw)).ok)
	var odd := mod("e", "", "x,1e999 and [9e9, \"12345678901234567890\" \\")
	ok("but such a name is fine", read(told.marks([odd])).mods[0].name == odd.name)
	# The most work that fits into a lobby.
	var entries := range(200).map(func(i): return ["%d" % i, "é\u0301".repeat(7), "", "0123456789ab", "", 1, 5])
	while JSON.stringify(entries).length() > 8192:
		entries.pop_back()
	var least := 1e9
	for worst in [text(entries), text("[" + ",9".repeat(4000) + "]"), text("[" + "\"\\".repeat(2700)), text("[" + ",".repeat(8000)), text("[" + ", ".repeat(4000)), text("[0," + ".".repeat(8000))]:
		least = 1e9
		for n in 3:
			var from := Time.get_ticks_usec()
			read(worst)
			least = minf(least, (Time.get_ticks_usec() - from) / 1000.0)
		ok("one of the worst lobbies takes %.1f ms" % least, least < 15)

func not_nothing() -> void:
	# A list that can't be read must never look like one that asks for nothing, or of which the player has everything.
	for odd in [text([["a"]]), text([5, 6]), text("[]", "1", "3")]:
		var found := read(odd)
		ok("nothing in it can be read: " + str(odd.mm_mods), not found.ok and found.mods.is_empty() and found.more == found.count and found.more > 0 and told.gaps(found).ends_with("can't be read."))
	ok("and an empty list is empty", read(text("[]")).more == 0 and told.gaps(read(text("[]"))) == "")
	ok("a list from another part counts them once", told.whole({"mods": [mod("a")], "more": 2, "bad": 2}).count == 3)

func teller() -> void:
	var line := Line.new()
	var t = told.Teller.new(told)
	t.tick(0.0, line)
	ok("nothing to say yet", line.writes == 0)
	t.set_mods([mod("a")], "1.3.2")
	t.tick(1.0, line)
	ok("a new lobby says it at once", line.steam == told.marks([mod("a")], "1.3.2", 1))
	var before := line.writes
	for n in 100:
		t.set_mods([mod("a")], "1.3.2")
		t.tick(1.0 + n * 0.1, line)
	ok("the same is written once", line.writes == before)
	for n in 5:
		t.set_mods(many(n + 2), "1.3.2")
		t.tick(20.0 + n * 0.6, line)
	ok("while mods still change, nothing is written", line.writes == before)
	for n in 5:
		t.tick(23.0 + n, line)
	ok("then only what is new", line.writes == before + 2 and line.steam.mm_n == "6")
	line.boss = 2
	t.set_mods([mod("mine")], "1.3.2")
	for n in 10:
		t.tick(40.0 + n, line)
	ok("only the owner writes", line.steam.mm_n == "6")
	line.id = 0
	line.steam = {}
	line.boss = 1
	t.tick(50.0, line)
	line.id = 7
	t.tick(50.01, line)
	ok("the next lobby says it in its first moment", line.steam.get("mm_n") == "1")
	line.boss = 1
	t.tick(60.0, line)
	ok("a new owner tells of their own mods", line.steam.mm_n == "1")
	line.id = 0
	line.steam = {}
	t.set_mods([mod("x")], "1.3.2")
	for n in 10:
		t.tick(70.0 + n, line)
	ok("nothing outside of our lobbies", line.steam.is_empty())
	line = Line.new()
	line.late = true
	t = told.Teller.new(told)
	t.set_mods([mod("a")])
	for n in 40:
		t.tick(100.0 + n * 0.1, line)
	ok("a slow Steam isn't asked over and over", line.writes == 4)
	line.late = false
	line.steam.erase("mm_mods")
	t.tick(110.0, line)
	ok("what got lost is written again", line.steam.has("mm_mods"))

func at_random() -> void:
	seed(4)
	var marks: Dictionary = told.marks([mod("a"), mod("b", "host", "Größe"), mod("c", "")], "1.3.2")
	var fine := true
	for n in 5000:
		var m := marks.duplicate()
		for k in randi_range(1, 4):
			var key: String = told.KEYS.pick_random()
			var t: String = m[key]
			var at := randi_range(0, t.length())
			m[key] = t.left(at) + ["", "[", "]", ",", "\"", "9", "null", "-", "{", "\\u0000", "é"].pick_random() + t.substr(at + randi_range(0, 3))
		var found := read(m)
		fine = fine and found.size() == 9 and found.count >= found.mods.size() and found.mods.all(func(x): return x.size() == 8 and x.name != "") and told.line(found) != ""
		told.gaps(found)
	ok("5000 lists with something broken in them", fine)
