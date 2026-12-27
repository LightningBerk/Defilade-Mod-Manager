extends RefCounted
# The panel with the map, on a made-up map maker: choosing, codes from strangers, comparing, saved maps, guests.

const GEN := preload("res://scripts/world/map_gen.gd")
const PREVIEW := preload("res://scripts/ui/map_gen_preview.gd")
const GAMES := preload("res://scripts/core/lobby_games.gd")
const BOOK := "user://dmm_multiplayer/maps.json"

var t: Node
var panel: Control
var holder: Control


func run(main: Node) -> void:
	t = main
	DirAccess.remove_absolute(BOOK)
	_book(t.hub.part("maps_book"))
	await _host()
	await _guest()
	_lists()


# --- Saved maps and codes, without a window ----------------------------------------------------------

func _book(script) -> void:
	for text in ["W2-1C4T-R1H1W1-F-4ZK2", "  w2-1c4t-r1h1w1-f-4zk2 ", "try this: W2-1C4T-R1H1W1-F-4ZK2!", "CODE  W2-1C4T-R1H1W1-F-4ZK2\nWinter"]:
		t.ok("a code is found in '%s'" % text.left(14), script.code_in(text) == "W2-1C4T-R1H1W1-F-4ZK2")
	var bad := ["", "hello", "W2", "W2-", "W9-1C4T", "res://W2-1C4T", "W2-" + "A".repeat(300), "[b]W2[/b]", "W2-1C4T-" + "1-".repeat(4000), "\u202eW2", "-W2-1C4T", "\u0000\u0001"]
	bad.erase("res://W2-1C4T")
	t.ok("nothing else counts as one", bad.all(func(b): return script.code_in(b) == ""), str(bad.filter(func(b): return script.code_in(b) != "")))
	t.ok("a lobby's value has to be a code alone", script.only_code("see W2-1C4T-R1") == "" and script.only_code(null) == "" and script.only_code(["W2-1C4T"]) == "")
	t.ok("names lose what can't be seen", script.clean_name("a\u202eb\n\u200bc" + "x".repeat(90)) == "abc" + "x".repeat(29))
	var file := "user://try/maps.json"
	DirAccess.make_dir_recursive_absolute("user://try")
	var one = script.new()
	one.open(file)
	t.ok("a map is kept", one.keep("W2-111", "Mine") and one.has("W2-111"))
	one.was_played("W2-222")
	var two = script.new()
	two.open(file)
	t.ok("and is there after a restart", two.kept == [{"code": "W2-111", "name": "Mine"}] and two.played.size() == 1, str(two.kept))
	for n in 80:
		two.keep("W2-%d" % (1000 + n))
		two.was_played("W2-%d" % (1000 + n))
	two.keep("W2-7777")
	t.ok("there is an end to them, and it says so", two.kept.size() == 60 and two.played.size() == 12 and "room for" in two.trouble)
	for text in ["{", "[]", "7", "\"x\"", ""]:
		_write(file, text)
		one.open(file)
		t.ok("a damaged file (%s) is kept beside it" % text, one.kept.is_empty() and one.trouble != "" and FileAccess.get_file_as_string(file + ".damaged") == text)
	_write(file, JSON.stringify({"kept": [{"code": "res://x"}, 5, null, {"code": "W2-111", "name": {}}, {"code": "W2-111"}, {"name": "x"}], "played": "no"}))
	one.open(file)
	t.ok("only codes come out of it", one.kept == [{"code": "W2-111", "name": ""}] and one.played.is_empty(), str(one.kept))
	_write(file, " ".repeat(70000))
	one.open(file)
	one.keep("W2-5")
	t.ok("a huge one is neither read nor written over", FileAccess.get_file_as_string(file).length() == 70000)


func _write(file: String, text: String) -> void:
	var to := FileAccess.open(file, FileAccess.WRITE)
	to.store_string(text)
	to.close()


# --- The owner's panel -------------------------------------------------------------------------------

func _open() -> void:
	panel = t.hub.panel("maps")
	if holder == null:
		var layer := CanvasLayer.new()
		layer.layer = 120
		t.add_child(layer)
		holder = MarginContainer.new()
		holder.position = Vector2(20, 20)
		holder.size = Vector2(980, 780)
		layer.add_child(holder)
		t.hub.line.changed.connect(func(): if panel.is_inside_tree(): panel.refresh())
	if panel.get_parent() != holder:
		if panel.get_parent() != null:
			panel.get_parent().remove_child(panel)
		holder.add_child(panel)
	panel.show()
	panel.opened()
	await t.wait(0.1)


func _by(key: String) -> BaseButton:
	for b in panel.find_children("*", "BaseButton", true, false):
		if String(b.get_meta("key", "")) == key and b.is_visible_in_tree():
			return b
	return null


func _press(key: String) -> bool:
	var b := _by(key)
	if b == null or b.disabled:
		return false
	b.pressed.emit()
	await t.wait(0.05)
	return true


# The larger picture, if it is open
func _large() -> Control:
	for b in panel.get_children():
		if b is Button and b.top_level and not b.is_queued_for_deletion():
			return b
	return null


func _still() -> void:
	await t.until(func(): return not PREVIEW.rolling())
	await t.wait(0.05)


func _host() -> void:
	await t.host_with(1)
	var lb = t.me.lobby
	var other = t.robots[0].lobby
	await _open()
	t.ok("this part runs", panel.off == "", panel.off)
	# The lobby came without a map, so it gets one first
	await t.wait(0.5)
	await _still()
	lb.set_map_word("SKIRMISH RTS")
	lb.set_rts_data("sgen", "W2-00103101100-4ZK2")
	await t.wait(0.2)
	t.ok("the lobby's code stands there", panel._code.text == "W2-00103101100-4ZK2", panel._code.text)
	t.ok("in words, too", "3 towns" in panel._line.text and "1 city" in panel._line.text, panel._line.text)
	t.ok("its picture comes", await t.until(func(): return panel._shot.texture != null))
	t.ok("one press makes it large", await _press("size:Large"))
	t.ok("and it says that it is drawing", "Drawing" in panel._line.text, panel._line.text)
	await _still()
	t.ok("the lobby has it", lb.rts_data("sgen").begins_with("W3-"), lb.rts_data("sgen"))
	t.ok("the others have the same", await t.until(func(): return other.rts_data("sgen") == lb.rts_data("sgen")))
	await _press("size:Small")
	await _press("towns:2")
	await _press("rivers:Two")
	await _still()
	t.ok("fast presses add up, and what doesn't go together can't be pressed", lb.rts_data("sgen").begins_with("W1-00102101100"), lb.rts_data("sgen"))
	var no := _by("rivers:Two")
	t.ok("with the reason", no.disabled and "larger map" in String(no.get_meta("tip")), String(no.get_meta("tip")))
	await _press("size:Large")
	await _still()
	_by("woods:Many").grab_focus()
	await t.key(KEY_ENTER)
	await _still()
	var f: Control = t.get_viewport().gui_get_focus_owner()
	t.ok("the keyboard stays where it was", f != null and f.get_meta("key", "") == "woods:Many" and "Many" in t.text_of(f).capitalize(), str(f))
	await _press("generator:Realistic autumn")
	await _still()
	t.ok("another kind of land brings lakes", _by("lakes:Two") != null and _by("biome:Winter") == null)
	await _press("generator:%s" % "Made Up Classic")
	await _still()

	# The larger picture, pressed while the map is still being drawn, and with the mouse
	await _press("size:Medium")
	await _still()
	PREVIEW.takes_ms = 600
	var stood: Rect2 = panel._big.get_global_rect()
	await _press("size:Large")
	t.ok("Enlarge stays where it is while a map is drawn", panel._big.is_visible_in_tree() and panel._big.get_global_rect() == stood, "%s, %s" % [stood, panel._big.get_global_rect()])
	t.ok("a click on it then counts", await t.click(panel._big))
	t.ok("but waits for the new map", PREVIEW.rolling() and _large() == null)
	await _still()
	t.ok("and opens with it", await t.until(func(): return _large() != null) and panel._there()[1] == "3", panel._there())
	t.ok("without having moved", panel._big.get_global_rect() == stood, str(panel._big.get_global_rect()))
	await t.key(KEY_ESCAPE)
	t.ok("Escape closes it", await t.until(func(): return _large() == null))
	await _press("size:Medium")
	await t.click(panel._big)
	await _press("size:Large")
	await _still()
	await t.wait(0.1)
	t.ok("whoever chooses on doesn't get it in the way", _large() == null)
	PREVIEW.takes_ms = 150

	# Codes
	for text in ["", "hello", "W2-1-1-1", "[url=x]W2[/url]", "W2-" + "9".repeat(5000)]:
		var before: String = lb.rts_data("sgen")
		panel._code.text = text.left(200)
		panel._use_typed()
		await t.wait(0.05)
		t.ok("'%s' is refused in words" % text.left(10), panel._note != "" and lb.rts_data("sgen") == before and not PREVIEW.rolling(), panel._note)
	panel.use_code("nothing")
	t.ok("asked by another part, no old message stays", panel._note == "", panel._note)
	t.ok("a city isn't taken for a skirmish", "infantry mode" in panel.use_code("W1U-01111-ABC"))
	t.ok("a good code is", panel.use_code("look: a1-00001101100-abd") == "")
	await _still()
	t.ok("and is the map now", lb.rts_data("sgen") == "A1-00001101100-ABD", lb.rts_data("sgen"))
	t.ok("one with a fault is replaced", panel.use_code("A1-00001101100-5") == "")
	await _still()
	t.ok("and that is said", "nearest" in panel._note and lb.rts_data("sgen").ends_with("-6"), panel._note)

	# Comparing
	GEN.asked = 0
	await _press("many")
	t.ok("six maps come", await t.until(func(): return panel._many.size() == 6 and panel._many.all(func(m): return m.code != ""), 8.0))
	t.ok("none with a fault, all with these settings", panel._many.all(func(m): return m.code.begins_with("A1-00001101100-") and GEN.from_code(m.code).seed % 5 != 0))
	await t.wait(0.1)
	var third: String = panel._many[2].code
	t.ok("one of them is taken", await _press("many:2"))
	await _still()
	t.ok("and the lobby has it", lb.rts_data("sgen") == third)
	await _press("wild")
	t.ok("others by surprise come, too", await t.until(func(): return panel._many.all(func(m): return m.code != ""), 8.0))
	t.ok("with other settings but the same size", panel._many.all(func(m): return m.settings.size == 0) and panel._many.any(func(m): return not m.code.begins_with("A1-00001101100-")))
	await _press("wild")
	await _press("land")
	await _press("many")
	await _press("more")
	t.ok("changing one's mind quickly breaks nothing", await t.until(func(): return panel._many.size() == 6 and panel._many.all(func(m): return m.code != ""), 8.0))

	# Saved ones
	panel._toggle_kept()
	await _press("kept")
	t.ok("a saved map is listed", _by("Saved maps:%s" % third) != null)
	lb.set_rts_data("sgen", "W2-00003101100-ABD")
	await t.wait(0.2)
	t.ok("and taken from there", await _press("Saved maps:%s" % third))
	await _still()
	t.ok("so the lobby has it again", lb.rts_data("sgen") == third)
	t.ok("another match: a new one", panel.next_round("new") == "")
	await _still()
	t.ok("made from the same settings", lb.rts_data("sgen") != third and lb.rts_data("sgen").begins_with("A1-00001101100-"))
	t.ok("another match: a saved one", panel.next_round("saved") == "")
	await _still()
	t.ok("which it is", lb.rts_data("sgen") == third)

	# The next match
	await _press("land")
	t.ok("the next match can have a new map", await _press("after:New one") and panel.book.after == "new")
	var again = t.hub.part("maps_book").new()
	again.open()
	t.ok("which is remembered", again.after == "new")
	for n in 2:
		other.set_ready(true)
		await t.until(func(): return lb.is_ready(other.link.my_id))
		var played: String = lb.rts_data("sgen")
		t.ok("a match starts", lb.start() == "" and await t.until(func(): return lb.state == "playing"), lb.status)
		t.ok("and is noted", await t.until(func(): return panel.book.played.size() > 0 and panel.book.played[0].code == played))
		t.ok("with its map to the end", lb.rts_data("sgen") == played)
		t.game.net_game.finish()
		t.ok("after it there is another", await t.until(func(): return lb.state == "open" and not PREVIEW.rolling() and lb.rts_data("sgen") != played), lb.rts_data("sgen"))
		t.ok("a new one, or a saved one", lb.rts_data("sgen").begins_with("A1-00001101100-") if n == 0 else lb.rts_data("sgen") == third, lb.rts_data("sgen"))
		await _open()
		await _press("after:Next saved" if n == 0 else "after:Same map")
		await t.wait(0.3)

	# Fixed maps and other modes
	await _press("land")
	t.ok("a map of the game's", await _press("map:1") and lb.rts_data("sground") == "field")
	await _press("size:Wide, 600 m")
	t.ok("with its sizes", lb.rts_data("ssize") == "1", lb.rts_data("ssize"))
	t.ok("one that the game keeps back isn't offered", _by("map:2") == null)
	t.ok("no new map from it", panel.next_round("new") != "" and not panel._roll.visible)
	t.ok("a code leads back to the generator", panel.use_code("W2-00003101100-ABD") == "" and lb.rts_data("sground") == "generated")
	await _still()
	lb.set_map_word("MADE UP SNOW")
	await t.wait(0.1)
	t.ok("Frontlines: its maps", _by("map:MADE UP SAND") != null and await _press("map:MADE UP SAND") and lb.map_word() == "MADE UP SAND")
	lb.set_rts_data("made_infantry", "1")
	await _press("map:MADE UP GENERATOR")
	await _still()
	t.ok("with infantry only small ones", _by("size:Large").disabled and "small maps" in panel.use_code("W2-00003101100-ABD"))
	lb.set_map_word("MADE UP CITY FIGHT")
	await t.wait(0.1)
	await t.wait(0.5)
	await _still()
	t.ok("a mode without a map gets its first one", panel._there() != "", lb.rts_data("igen"))
	await _press("ring:Sea")
	await _still()
	t.ok("a city for infantry", lb.rts_data("igen").begins_with("W2U-10"), lb.rts_data("igen"))
	t.ok("whose rivers say why not", _by("city_rivers:One").disabled)
	lb.set_map_word(GAMES.OTHER)
	await t.wait(0.1)
	await _press("WAVES:-1")
	t.ok("a mode that we don't know keeps its own rows", lb.rts_data("made_waves") == "3", lb.rts_data("made_waves"))
	lb.set_map_word("SKIRMISH RTS")
	await t.wait(0.1)
	PREVIEW.shut = true
	panel.refresh()
	t.ok("while the game takes nothing, nothing can be pressed", _by("size:Large").disabled and panel._roll.disabled)
	PREVIEW.shut = false
	await _press("many")
	panel.closed()
	await t.wait(0.5)
	var laid: int = GEN.asked
	await t.wait(0.4)
	t.ok("closed, it draws nothing more", GEN.asked == laid)
	await _open()
	t.ok("open again, there are maps to compare", await t.until(func(): return _by("many:5") != null and not _by("many:5").disabled))
	await t.shot("maps-many")
	holder.size = Vector2(640, 600)
	await _press("land")
	await t.wait(0.3)
	t.ok("it fits into 640", panel.get_combined_minimum_size().x <= 640 and panel._sides.get_combined_minimum_size().x <= 640, str(panel._sides.get_combined_minimum_size()))
	await t.shot("maps-640")
	t.ok("the whole code can be read", panel._code.get_theme_font("font").get_string_size("W2-2C8T-R2L2H2W2-X-ZZZZZ", 0, -1, panel._code.get_theme_font_size("font_size")).x < panel._code.size.x - 16, str(panel._code.size.x))
	holder.size = Vector2(980, 780)
	lb.leave()
	await t.wait(0.2)
	panel.refresh()
	t.ok("without a lobby it stays quiet", panel.next_round("new") != "")


# --- Everybody else --------------------------------------------------------------------------------

func _guest() -> void:
	await t.join_robot("guest")
	var host = t.robots[-1].lobby
	host.set_rts_data("sgen", "W2-00003101100-ABD")
	await _open()
	t.ok("a guest sees the map", await t.until(func(): return panel._code.text == "W2-00003101100-ABD") and await t.until(func(): return panel._shot.texture != null), panel._code.text)
	t.ok("and only what was chosen", _by("size:Medium") != null and _by("size:Large") == null and _by("many") == null)
	t.ok("reads who chooses it", panel._why.text == "Marta chooses the map.", panel._why.text)
	t.ok("and never the game's own word for a mode", panel._name.text.begins_with("Made Up Town") or panel._name.text == "Generated map", panel._name.text)
	t.ok("can't change it", not panel._code.editable and not panel._roll.visible and panel.use_code("W2-00003101100-ABE") != "" and panel.next_round("new") != "")
	panel._toggle_kept()
	t.ok("but can save it", panel.book.has("W2-00003101100-ABD"))
	host.set_rts_data("sgen", "D1-00003101100-ABD")
	t.ok("and sees it change", await t.until(func(): return "Desert" in panel._line.text), panel._line.text)
	host.set_rts_data("sgen", "")
	t.ok("without a map it says so", await t.until(func(): return panel._name.text == "Generated map" and "isn't there yet" in panel._line.text), panel._name.text + ": " + panel._line.text)
	for text in ["x", "[b]W2[/b]", "9".repeat(4000), "W2-99999999999-ZZZZZZ", "W2-00003101100-" + "\u202e", ""]:
		host.set_rts_data("sgen", text)
		host.set_rts_data("ssize", text)
		await t.wait(0.12)
	host.set_rts_data("sground", "../../x")
	host.set_map_word("\u0000[img]res://icon.png[/img]" + "Y".repeat(2000))
	await t.wait(0.2)
	t.ok("whatever the host writes, it goes on", panel._line.text.length() < 5000 and panel.is_visible_in_tree())
	await t.shot("maps-guest")
	panel.closed()


# --- For the list of lobbies ---------------------------------------------------------------------

func _lists() -> void:
	var says := func(texts: Dictionary) -> Dictionary: return panel.words_of(func(key): return texts.get(key, ""))
	t.ok("a listed map in words", says.call({"map": "SKIRMISH RTS", "sgen": "W2-00103101100-4ZK2"}) == {"map": "Generated map", "detail": "Winter, 1.7 km, 1 city, 3 towns, 1 river", "code": "W2-00103101100-4ZK2"},
		str(says.call({"map": "SKIRMISH RTS", "sgen": "W2-00103101100-4ZK2"})))
	t.ok("one of the game's, with its size", says.call({"map": "SKIRMISH RTS", "sground": "field", "ssize": "1"}).detail == "Wide, 600 m")
	t.ok("one of Frontlines", says.call({"map": "MADE UP SNOW"}).map == "Made Up Snow", str(says.call({"map": "MADE UP SNOW"})))
	t.ok("a mode with a map of its own says something, too", says.call({"map": GAMES.OTHER}).map == "" and says.call({"map": GAMES.OTHER}).detail != "")
	var fine := true
	for map in ["SKIRMISH RTS", "MADE UP SNOW", "MADE UP GENERATOR", "MADE UP CITY FIGHT", GAMES.OTHER, "", "x".repeat(9000), "[url=a]b[/url]", "\u202e"]:
		for value in ["", "-1", "99999999999999999999", "W2-1C4T", "W0-00000000000-1", "é".repeat(8000), "field", "soon", "{}", "[b]", "W2U-99999-ZZZZZZZZZZZZ"]:
			var got: Dictionary = says.call({"map": map, "sground": value, "ssize": value, "sgen": value, "igen": value, "hground": value, "rground": value})
			fine = fine and str(got.map).length() < 60 and str(got.detail).length() < 120 and not "[" in str(got)
	t.ok("nothing strange comes out of strange lobbies", fine)
	var from := Time.get_ticks_usec()
	for n in 100:
		says.call({"map": "SKIRMISH RTS", "sgen": "W2-0010310110%d-4Z%d" % [n % 3, n]})
	var took := (Time.get_ticks_usec() - from) / 1000.0
	print("        100 lobbies in words: %.1f ms" % took)
	t.ok("a hundred of them are quick", took < 60.0, "%.1f ms" % took)
