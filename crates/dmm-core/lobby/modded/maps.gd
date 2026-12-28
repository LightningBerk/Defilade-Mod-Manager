extends MarginContainer
# dmm-lobby-mods-not-for-release
#
# The room's panel for the map: which one, how large, what the map generator puts on it, its code, several to compare,
# and those a player keeps. For everybody but the lobby's owner it only shows.
#
# The lobby holds only what the game itself wrote there: every change goes through the game's own settings, its own
# check and its own drawing. So everybody in the match has the same map, with or without us.
#
# For other parts: words_of(get) for a lobby in a list, picture(get, wide) for its details.

const NEEDS := {
	"core/lobby_games.gd": ["FRONTLINES", "KEY_FRONT", "game", "games", "game_of", "fronts_of", "front_generated", "generated", "map_rows", "map_name", "map_line",
		"infantry_rules", "picture", "generators", "generator_of", "step_generator", "_roll_first", "GEN_AUTUMN", "MAP_DOOR"],
	"modes/rts_lobby.gd": ["WORD", "KEY_GROUND", "KEY_SIZE", "KEY_GEN", "KEY_IGEN", "ground", "grounds", "size", "gen", "want", "infantry"],
	"modes/sandbox_ground.gd": ["Ground", "NAME", "NOTE", "PICTURE", "sizes", "first_size", "size_words", "id_of", "from_id", "offered"],
	"modes/infantry_mode.gd": ["WORD", "map_name"],
	"modes/front_infantry.gd": ["of_lobby", "small"],
	"world/map_gen.gd": ["Settings", "Biome", "from_code", "front_for", "check", "laid_for", "name_of", "fresh_seed", "DICE_ROLL", "SIZE_CROP", "_map_rect_of"],
	"world/city_gen.gd": ["on"],
	"world/infantry_city.gd": ["across_km"],
	"ui/map_gen_preview.gd": ["PICTURE_W", "roll", "rolling", "holds", "_free", "_tasks", "_keep", "_landed", "_cache"],
	"ui/map_picture.gd": ["paint"],
	"ui/step_way.gd": ["way"],
	"core/lobby_host.gd": ["busy"],
}

# What can be set on a map of the country. `of` are the words for 0, 1, 2 and so on, or how high a number goes.
const LAND := [
	{"key": "size", "label": "Size", "of": ["Small", "Medium", "Large"], "tip": "How far it is across. Large maps need a stronger PC and longer matches."},
	{"key": "biome", "label": "Season", "of": ["Winter", "Autumn", "Desert"], "tip": "Snow, autumn fields or desert."},
	{"key": "ground", "label": "Ground", "of": ["Realistic", "Classic"], "tip": "How the snow looks. It changes nothing in the battle."},
	{"key": "time", "label": "Light", "of": ["Day", "Dusk"], "tip": "The time of day. The land stays the same."},
	{"key": "cities", "label": "Cities", "of": 2, "tip": "Cities take a lot of room, so there are fewer towns beside them."},
	{"key": "industrial", "label": "Industry", "of": 2, "tip": "Towns with halls, tanks and silos. They take as much room as a city."},
	{"key": "towns", "label": "Towns", "of": 8, "tip": "Small towns with a few streets."},
	{"key": "rivers", "label": "Rivers", "of": ["None", "One", "Two"], "tip": "Vehicles only cross at bridges."},
	{"key": "lakes", "label": "Lakes", "of": ["None", "One", "Two"], "tip": "Nobody gets through a lake."},
	{"key": "high", "label": "Hills", "of": ["None", "Some", "Many"], "tip": "High ground with steep sides and a few ways up."},
	{"key": "woods", "label": "Woods", "of": ["Few", "Some", "Many"], "tip": "Woods hide men and stop vehicles."},
	{"key": "starts", "label": "Starts", "of": ["Facing", "Across", "Any"],
		"tip": "The starting places. Facing: opposite each other. Across: in opposite corners. Any: where the dice put them."},
]
# The map for the next match in the same lobby
const AFTER := [["same", "Same map"], ["new", "New one"], ["saved", "Next saved"]]
# The city of the game's infantry mode
const CITY := [
	{"key": "size", "label": "Size", "of": ["Small", "Medium", "Large"], "tip": "How far it is across. The larger one is all city and can be slow on a weaker PC."},
	{"key": "biome", "label": "Season", "of": ["Winter", "Autumn", "Desert"], "tip": "Snow, autumn or desert."},
	{"key": "ring", "label": "Edge", "of": ["Open", "Sea", "Cliffs"], "tip": "What lies around the city."},
	{"key": "city_rivers", "label": "Rivers", "of": ["None", "One", "Two"], "tip": "Down the sides of the city. Only with an open edge."},
	{"key": "parks", "label": "Parks", "of": ["Few", "Some", "Many"], "tip": "Open green places between the houses."},
	{"key": "works", "label": "Industry", "of": ["None", "Some", "More"], "tip": "Factories at the sides of the city."},
	{"key": "outskirts", "label": "Outskirts", "of": ["Few", "Some", "Many"], "tip": "Old houses around the city."},
]
# Rows of the game that LAND and CITY stand for. All its others are shown as the game has them.
const OURS := ["Map", "Size", "Biome", "Edge", "River", "Parks", "Industry", "Outskirts", "New map", "Generator"]

# What else ours read of a map's settings
const MADE_OF := ["seed", "urban", "autumn_v2", "valleys", "borgo", "mall"]
const CHANGED := "An update of the game changed how maps are chosen. The host can still choose one on the game's own lobby page."

const GENERATED := "Generated map"
const MANY := 6                      # maps to compare
const THROWS := 16                   # dice for one map, as many as the game takes
const REST_MS := 90                  # between two pieces of work, so that the menu goes on moving
const KEEP_DRAWN := 40
const FIRST_MAP := 0.4               # seconds until a mode without a map gets one
const BIG := 1024

const TABS := [["land", "Settings"], ["many", "Compare"], ["kept", "Saved"]]

static var _drawer = null
static var _words := {}

var hub
var book
var game := {}                       # name of a script of the game -> the script
var off := ""                        # why this part can't run

var _lb = null
var _tab := "land"
var _asked := ""                     # a code somebody typed, until its map is there
var _note := ""
var _note_warns := false
var _many: Array = []                # [{settings, code, shot}]
var _many_from := ""                 # the recipe they were made from
var _many_wild := false
var _shown := {}                     # piece -> what it showed last, so that only what changed is built
var _phase := ""
var _phase_of := 0                   # the lobby that `_phase` is about
var _built := false
var _fitting_soon := false
var _waits := false

var _why: Label
var _shot: Control
var _name: Label
var _line: Label
var _roll: Button
var _big: Button
var _big_waits := false              # pressed while a map was being drawn. Whatever is chosen after that ends it
var _star: Button
var _code_row: Control
var _code: LineEdit
var _use: Button
var _note_label: Label
var _tabs: HFlowContainer
var _body: VBoxContainer
var _tip: Label
var _sides: BoxContainer
var _left: BoxContainer              # the picture and what is said about it
var _wide := 300.0                   # of the picture on the left
var _tile := 166.0                   # of a map to compare, three in a row


# ---------------------------------------------------------------- what the room calls

func setup(with) -> void:
	hub = with
	book = hub.part("maps_book").new()
	book.open()
	var gone: Array = hub.line.missing(NEEDS)
	if not gone.is_empty():
		off = CHANGED
		return
	for name in NEEDS:
		game[name.get_file().get_basename()] = hub.line.script_of(name)
	hub.line.changed.connect(_follow_match)
	# A setting that got another name would be left out without a word
	var s = game.map_gen.Settings.new()
	for name in (LAND + CITY).map(func(row): return row.key) + MADE_OF:
		if not name in s:
			off = CHANGED


func opened(_arg = null) -> void:
	_lb = hub.line.raw()
	_shown = {}
	refresh()
	# Closing let go of the maps to compare, so there are six new ones
	if _built and off == "" and is_instance_valid(_lb) and _tab == "many" and _many.is_empty():
		_start_many()


func closed() -> void:
	_drop_many()
	if is_instance_valid(_drawer):
		_drawer.forget(self)
	_asked = ""
	_note = ""
	_big_waits = false


func refresh() -> void:
	_lb = hub.line.raw()
	if not _built:
		_build()
	if off != "" or not is_instance_valid(_lb) or hub.line.number() == 0:
		return
	_follow_match()
	_first_map()
	_after_landing()
	_show_left()
	_show_tabs()
	_show_body()


# ---------------------------------------------------------------- for other parts

## What a lobby in a list says about its map. `get` takes a key and gives the text. Never draws, never fails.
func words_of(get: Callable) -> Dictionary:
	var out := {"map": "", "detail": "", "code": ""}
	if off != "":
		return out
	var word := _text(get, "map", 60)
	var kind: String = game.lobby_games.game_of(word)
	var code := ""
	if kind == game.lobby_games.FRONTLINES:
		if word != String(game.lobby_games.MAP_DOOR.WORD):
			out.map = _said(word)
			return out
		code = _text(get, game.rts_lobby.KEY_GEN, 60)
	elif kind == game.rts_lobby.WORD:
		var g: int = game.sandbox_ground.from_id(_text(get, game.rts_lobby.KEY_GROUND, 30))
		if g >= 0 and g != game.sandbox_ground.Ground.GENERATED and game.sandbox_ground.offered(g):
			out.map = _said(String(game.sandbox_ground.NAME[g]))
			var size := _text(get, game.rts_lobby.KEY_SIZE, 4)
			out.detail = _size_said(g, int(size) if size.is_valid_int() else game.sandbox_ground.first_size(g))
			return out
		code = _text(get, game.rts_lobby.KEY_GEN, 60)
	elif kind == game.infantry_mode.WORD:
		code = _text(get, game.rts_lobby.KEY_IGEN, 60)
	else:
		# The game's other modes say it themselves, but only for a word that the game knows
		if word in game.lobby_games.games():
			var listed := Listed.new(word, get)
			out.map = _own_name(listed)
			out.detail = String(game.lobby_games.map_line(listed)).left(100).trim_suffix(".")
		return out
	code = hub.part("maps_book").only_code(code)
	out.map = GENERATED
	if code == "":
		return out
	if not _words.has(code):
		if _words.size() > 400:
			_words.clear()
		var s = game.map_gen.from_code(code)
		_words[code] = {} if s == null else {"map": _said(game.infantry_mode.map_name(s)) if s.urban else GENERATED,
			"detail": _summary(s), "code": s.code()}
	out.merge(_words[code], true)
	return out


# What the game calls the map of a mode that has one of its own. A mode that the game has no such name for gives its
# internal word, which says nothing to players.
func _own_name(lb) -> String:
	var name := String(game.lobby_games.map_name(lb))
	return _said(name) if name.to_lower() != String(lb.map_word()).to_lower() else ""


## The picture of a listed lobby's map. It comes a moment later, and only while it is on the screen.
func picture(get: Callable, wide := 260.0) -> Control:
	var out := Shot.new()
	out.fit(wide)
	if off != "":
		return out
	var says := words_of(get)
	if says.code != "":
		out.ask(_the_drawer(), says.code)
	else:
		out.show_texture(_game_picture(_text(get, "map", 60), game.sandbox_ground.from_id(_text(get, game.rts_lobby.KEY_GROUND, 30))))
	return out


static func _text(get: Callable, key: String, most: int) -> String:
	var got = get.call(key)
	return got if got is String and got.length() <= most else ""


# The game writes its names in capitals.
static func _said(text: String) -> String:
	return text.to_lower().capitalize() if text.length() < 60 else ""


func _size_said(g: int, size: int) -> String:
	var parts: PackedStringArray = String(game.sandbox_ground.size_words(g, size)).split("  ", false)
	if parts.is_empty():
		return ""
	return _first_big(parts[0]) + (", %s m" % parts[1].to_int() if parts.size() > 1 else "")


static func _first_big(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1).to_lower()


func _summary(s, far := true) -> String:
	if s.urban:
		return String(s.summary()).replace(" · ", ", ")
	var out := PackedStringArray([["Winter", "Autumn", "Desert"][clampi(s.biome, 0, 2)]] + ([_km(s)] if far else []))
	for one in [["cities", "city", "cities"], ["industrial", "industrial town", "industrial towns"], ["towns", "town", "towns"],
			["rivers", "river", "rivers"]] + ([["lakes", "lake", "lakes"]] if s.autumn_v2 else []):
		var n: int = s.get(one[0])
		if n > 0:
			out.append("%d %s" % [n, one[1] if n == 1 else one[2]])
	if s.time == 1:
		out.append("dusk")
	return ", ".join(out)


func _km(s) -> String:
	var km: float = game.infantry_city.across_km(s.size) if s.urban else 2.8 * float(game.map_gen.SIZE_CROP[clampi(s.size, 0, 2)])
	return "%.1f km" % km


# ---------------------------------------------------------------- what the lobby has now

func _kind() -> String:
	var g: String = game.lobby_games.game(_lb)
	if g == game.lobby_games.FRONTLINES:
		return "front"
	if g == game.rts_lobby.WORD:
		return "skirmish"
	return "city" if g == game.infantry_mode.WORD else "other"


## Why the map can't be changed on this PC right now, or "".
func _shut() -> String:
	if not hub.line.i_am_owner():
		return "%s chooses the map." % _host()
	if String(game.lobby_host.busy(_lb)) != "" or hub.line.phase() != "open":
		return "The map can be changed again after the match."
	return ""


func _host() -> String:
	for one in hub.line.people():
		if one.owner and str(one.name) != "":
			return hub.look.plain(one.name, 40)
	return "The host"


func _can() -> bool:
	return _shut() == "" and not game.map_gen_preview.holds()


# The settings that are wanted: those of the map that is being drawn, or else of the one that is there.
func _want():
	return game.rts_lobby.want(_lb) if game.lobby_games.generated(_lb) or game.map_gen_preview.rolling() else null


func _there() -> String:
	if not game.lobby_games.generated(_lb):
		return ""
	var s = game.rts_lobby.gen(_lb)
	return s.code() if s != null else ""


func _small_only() -> bool:
	return _kind() == "front" and game.front_infantry.of_lobby(_lb)


# Whoever changed the mode without the game's own button may have left it without a map. Not at once: a saved set-up
# writes the mode first and its map right after it.
func _first_map() -> void:
	if not _lacks_map() or _waits:
		return
	_waits = true
	# The panel may be behind another tab, and the match needs its map all the same
	await hub.get_tree().create_timer(FIRST_MAP, true, false, true).timeout
	_waits = false
	if is_instance_valid(_lb) and hub.line.number() != 0 and _lacks_map():
		game.lobby_games._roll_first(_lb)


func _lacks_map() -> bool:
	return _kind() != "other" and _can() and not game.map_gen_preview.rolling() and _want() == null


# Matches come and go while the lobby's page is closed, so this hears it from the lobby itself.
func _follow_match() -> void:
	_lb = hub.line.raw()
	if off != "" or not is_instance_valid(_lb):
		return
	var number: int = hub.line.number()
	var phase: String = hub.line.phase()
	if number != _phase_of:
		_phase = ""
		_phase_of = number
	if phase == _phase:
		return
	var was := _phase
	_phase = phase
	if phase == "playing" and _there() != "":
		book.was_played(_there())
	elif was == "playing" and phase == "open" and book.after != "same":
		_move_on(number)


# The match is over. The game may still be busy with it, so this waits a little for its turn.
func _move_on(number: int) -> void:
	var before := _there()
	for n in 20:
		await hub.get_tree().create_timer(0.5, true, false, true).timeout
		# Whoever chose another map meanwhile, or left, has decided
		if hub.line.number() != number or hub.line.phase() != "open" or not hub.line.i_am_owner() or _there() != before:
			return
		if _can() and not game.map_gen_preview.rolling():
			next_round(book.after)
			refresh()
			return


# ---------------------------------------------------------------- changing it

func _choose(s) -> void:
	_big_waits = false
	if s == null or not _can():
		return
	if _small_only():
		s = game.front_infantry.small(s)
	s.fit()
	_note = ""
	game.map_gen_preview.roll(_lb, s)
	refresh()


func _new_map() -> void:
	var s = _want()
	if s == null:
		return
	s = s.duplicate()
	s.seed = game.map_gen.fresh_seed()
	_asked = ""
	_choose(s)


func _choose_ground(id) -> void:
	_big_waits = false
	if not _can():
		return
	_note = ""
	_asked = ""
	if _kind() == "front":
		_lb.set_rts_data(game.lobby_games.KEY_FRONT, id)
		_lb.set_map_word(id, false)
	else:
		_lb.set_rts_data(game.rts_lobby.KEY_GROUND, game.sandbox_ground.id_of(id))
		_lb.set_rts_data(game.rts_lobby.KEY_SIZE, str(game.sandbox_ground.first_size(id)))
	game.lobby_games._roll_first(_lb)
	refresh()


func _choose_size(n: int) -> void:
	if _can():
		_lb.set_rts_data(game.rts_lobby.KEY_SIZE, str(n))
		refresh()


func _choose_generator(n: int) -> void:
	_big_waits = false
	if not _can():
		return
	var all: Array = game.lobby_games.generators()
	var now := all.find(game.lobby_games.generator_of(_want()))
	var size: int = _want().size
	game.step_way.way = posmod(n - now, all.size())
	if game.step_way.way != 0:
		game.lobby_games.step_generator(_lb)
	game.step_way.way = 1
	# Each kind of land has settings of its own to begin with. The size that somebody chose stays.
	var s = _want()
	if s != null and s.size != size and game.map_gen_preview.rolling():
		_choose(_with(s, "size", size))
	refresh()


# One of the game's own rows, a step on or back.
func _step(row: Callable, by: int) -> void:
	_big_waits = false
	if not _can() or not row.is_valid():
		return
	game.step_way.way = by
	row.call()
	game.step_way.way = 1
	refresh()


## A code that somebody typed, pasted or kept. The answer is for the player, "" if it is taken.
func use_code(text: String) -> String:
	_big_waits = false
	_note = ""
	if not _can():
		return _shut()
	var code: String = hub.part("maps_book").code_in(text)
	if code == "":
		return "There is no map code in that. One looks like W2-1C4T-R1H1W1-F-4ZK2."
	var s = game.map_gen.from_code(code)
	if s == null:
		return "This version of the game can't make a map from %s." % code
	var kind := _kind()
	if kind == "other":
		return "This game mode has maps of its own."
	if kind == "city" and not s.urban:
		return "That is a map of the country. The infantry mode is played in a city."
	if kind != "city" and s.urban and not s.valleys:
		return "That is a city for the infantry mode. Choose that mode first."
	if _small_only() and s.size != 0:
		return "Infantry on Frontlines is played on small maps, and this one is larger."
	if kind == "skirmish" and game.rts_lobby.ground(_lb) != game.sandbox_ground.Ground.GENERATED:
		_lb.set_rts_data(game.rts_lobby.KEY_GROUND, game.sandbox_ground.id_of(game.sandbox_ground.Ground.GENERATED))
	elif kind == "front" and not game.lobby_games.front_generated(_lb):
		var word := String(game.lobby_games.MAP_DOOR.WORD)
		_lb.set_rts_data(game.lobby_games.KEY_FRONT, word)
		_lb.set_map_word(word, false)
	_note = ""
	_asked = s.code()
	game.map_gen_preview.roll(_lb, s)
	if s.code() != code and _note == "":
		_say("The game reads %s as %s." % [code, s.code()], false)
	refresh()
	return ""


## The map for another match in the same lobby: "same", "new" (another with the same settings) or "saved" (the next of
## the saved ones that fits the game mode). "" if it is taken, or why not.
func next_round(how: String) -> String:
	if how == "same":
		return ""
	_lb = hub.line.raw()
	if off != "" or not is_instance_valid(_lb):
		return off if off != "" else "You aren't in a lobby."
	if not _can():
		return _shut() if _shut() != "" else "The game is still drawing. Try again in a moment."
	if how == "new":
		if _want() == null:
			return "This map is always the same. Choose the map generator for new ones."
		_new_map()
		return ""
	var fits := _fitting(book.kept)
	if fits.is_empty():
		return "None of your saved maps fits this game mode."
	var at := -1
	for n in fits.size():
		if fits[n][0].code == _there():
			at = n
	return use_code(fits[(at + 1) % fits.size()][0].code)


func _fitting(list: Array) -> Array:
	var out := []
	for one in list:
		var s = game.map_gen.from_code(one.code)
		if s != null and s.urban == (_kind() == "city") and (not _small_only() or s.size == 0):
			out.append([one, s])
	return out


# The game checks each map and takes another one nearby if something is wrong with it. Whoever typed a code should know.
func _after_landing() -> void:
	if _asked == "" or game.map_gen_preview.rolling():
		return
	var there := _there()
	if there != "" and there != _asked:
		_say("The game found a fault in that map, such as a town without a road. This is the nearest one without.", true)
	_asked = ""


func _say(text: String, warns: bool) -> void:
	_note = text
	_note_warns = warns


# ---------------------------------------------------------------- what can be set

## [{key, label, tip, values: [{text, on, to, why}]}] for these settings. `to` are the settings after choosing it, or
## null with the reason in `why`. The game's own `fit` decides what goes together, so nothing of that is repeated here.
func choices(s) -> Array:
	var out := []
	if s == null or s.valleys or s.borgo or s.mall > 0:
		return out
	for row in CITY if s.urban else LAND:
		if s.urban and not game.city_gen.on(s) and row.key in ["city_rivers", "parks", "works", "outskirts"]:
			continue
		if row.key == "lakes" and not s.autumn_v2:
			continue
		if row.key == "ground" and s.biome != game.map_gen.Biome.WINTER:
			continue
		if row.key == "woods" and s.biome == game.map_gen.Biome.DESERT:
			continue
		if row.key == "biome" and s.autumn_v2:
			continue
		var names := []
		if row.of is Array:
			names = row.of
		else:
			for n in row.of + 1:
				names.append(str(n))
		var values := []
		for n in names.size():
			var one := {"text": names[n], "on": s.get(row.key) == n, "to": null, "why": ""}
			var to = _with(s, row.key, n)
			if _small_only() and row.key == "size" and n > 0:
				one.why = "Infantry on Frontlines is played on small maps."
			elif to.get(row.key) == n:
				one.to = to
			else:
				one.why = _why_not(s, row.key, n)
			if one.why == "never":
				continue
			values.append(one)
		if values.size() > 1:
			out.append({"key": row.key, "label": "Mountains" if row.key == "high" and s.autumn_v2 else row.label, "tip": row.tip, "values": values})
	return out


static func _with(s, key: String, n: int):
	var to = s.duplicate()
	to.set(key, n)
	to.fit()
	return to


func _why_not(s, key: String, n: int) -> String:
	if key == "city_rivers":
		return "Only with an open edge."
	var larger = s.duplicate()
	larger.size = 2
	larger.set(key, n)
	larger.fit()
	if larger.get(key) == n:
		var empty = s.duplicate()
		empty.set("cities", 0 if key != "cities" else n)
		empty.set("industrial", 0 if key != "industrial" else n)
		empty.set(key, n)
		empty.fit()
		if empty.get(key) == n:
			return "No room beside the cities. Take one out, or choose a larger map."
		return "Only on a larger map."
	var alone = s.duplicate()
	alone.size = 2
	alone.cities = 0
	alone.industrial = 0
	alone.set(key, n)
	alone.fit()
	return "No room beside the cities." if alone.get(key) == n else "never"


# Other settings by the dice, for "Surprise me". Size stays: it decides how long a match takes and who can run it.
func _wild_from(s):
	var to = s.duplicate()
	for row in CITY if s.urban else LAND:
		if row.key in ["size", "ground", "time"] or (row.key == "biome" and s.autumn_v2):
			continue
		var most: int = row.of.size() - 1 if row.of is Array else row.of
		to.set(row.key, randi_range(0, most))
	to.fit()
	return to


# ---------------------------------------------------------------- several maps at once

func _start_many(wild := false) -> void:
	_drop_many()
	var s = _want()
	if s == null:
		return
	_many_from = book.recipe(s.code())
	_many_wild = wild
	for n in MANY:
		var one = _wild_from(s) if wild else s.duplicate()
		one.seed = game.map_gen.fresh_seed()
		one.fit()
		_many.append({"settings": one, "code": "", "name": "", "tries": 0})
	_shown.erase("body")
	refresh()


func _drop_many() -> void:
	_many = []
	_many_from = ""


func _take(code: String) -> void:
	if not _can() or code == "":
		return
	_hand_over(code)
	var says := use_code(code)
	if says != "":
		_say(says, true)
	refresh()


# A picture that we have goes to the game, so that it doesn't draw the map again.
func _hand_over(code: String) -> void:
	var have = Drawer.drawn.get("%s|%d" % [code, game.map_gen_preview.PICTURE_W])
	if have == null or game.map_gen_preview._cache.has(code):
		return
	game.map_gen_preview._keep(code, {"texture": have.texture, "image": have.image, "name": have.name, "line": have.line, "problems": have.problems})
	game.map_gen_preview._landed[code] = code


func _the_drawer():
	if not is_instance_valid(_drawer):
		_drawer = Drawer.new()
		_drawer.game = game
		_drawer.name = "ModdedMaps"
		# It goes with the hub when the mod is switched off
		hub.add_child(_drawer)
	return _drawer


# ---------------------------------------------------------------- the panel

func _build() -> void:
	_built = true
	var look = hub.look
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if off != "":
		add_child(look.paragraph(off, 4, 15, look.WARN))
		return
	var scroll: ScrollContainer = look.scroll()
	add_child(scroll)
	_sides = BoxContainer.new()
	_sides.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sides.add_theme_constant_override("separation", 22)
	scroll.add_child(_sides)

	_left = BoxContainer.new()
	_left.add_theme_constant_override("separation", 6)
	_sides.add_child(_left)
	_shot = Shot.new()
	_shot.arrived.connect(func(_got): refresh.call_deferred())
	_left.add_child(_shot)
	var says_of := VBoxContainer.new()
	says_of.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	says_of.add_theme_constant_override("separation", 6)
	_left.add_child(says_of)
	# Right below the picture and with the one whose word changes last, so that no button moves away from under the
	# pointer while the words about the map get longer or shorter
	var acts := HFlowContainer.new()
	acts.add_theme_constant_override("h_separation", 8)
	acts.add_theme_constant_override("v_separation", 6)
	says_of.add_child(acts)
	_roll = _button("New map", _new_map, "Another map with the same settings")
	_big = _button("Enlarge", _show_big, "The picture as large as the window")
	_star = _button("Save map", _toggle_kept, "Keeps this map on your PC, for later matches")
	for b in [_roll, _big, _star]:
		acts.add_child(b)
	_name = look.label("", 20, look.INK)
	says_of.add_child(_name)
	_line = look.paragraph("", 3, 14, look.SOFT)
	says_of.add_child(_line)
	_code_row = VBoxContainer.new()
	says_of.add_child(_code_row)
	var line := HBoxContainer.new()
	_code_row.add_child(line)
	var says = look.label("Map code", 13, look.FAINT)
	says.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	says.size_flags_vertical = Control.SIZE_SHRINK_END
	line.add_child(says)
	_code = look.field("W2-1C4T-R1H1W1-F-4ZK2", 200)
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.select_all_on_focus = true
	_code.add_theme_stylebox_override("read_only", look.box(Color(1, 1, 1, 0.03), 9, 10))
	for state in ["normal", "focus"]:
		var style: StyleBox = _code.get_theme_stylebox(state).duplicate()
		style.content_margin_left = 9
		style.content_margin_right = 6
		_code.add_theme_stylebox_override(state, style)
	_code.add_theme_font_size_override("font_size", 14)
	_code.add_theme_color_override("font_uneditable_color", look.INK)
	_code.text_submitted.connect(func(_t): _use_typed())
	_code.text_changed.connect(func(_t): _show_use())
	_code.focus_exited.connect(func(): refresh.call_deferred())
	_code_row.add_child(_code)
	_use = _button("Copy", _copy_or_use, "")
	line.add_child(_use)
	_note_label = look.paragraph("", 4, 14, look.SOFT)
	says_of.add_child(_note_label)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	_sides.add_child(right)
	_why = look.label("", 14, look.SOFT)
	right.add_child(_why)
	_tabs = HFlowContainer.new()
	_tabs.add_theme_constant_override("h_separation", 6)
	_tabs.add_theme_constant_override("v_separation", 6)
	right.add_child(_tabs)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 9)
	right.add_child(_body)
	_tip = look.paragraph("", 2, 13, look.FAINT)
	_tip.custom_minimum_size.y = 36
	right.add_child(_tip)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	if _sides == null:
		return
	_sides.vertical = size.x < 560
	var wide := size.x - 20.0 if _sides.vertical else clampf(size.x * 0.36, 230.0, 400.0)
	_left.custom_minimum_size.x = wide
	# Above the settings the picture is small and its words stand beside it, so that some settings show without scrolling
	_left.vertical = not _sides.vertical
	_left.add_theme_constant_override("separation", 6 if _left.vertical else 16)
	_wide = wide if _left.vertical else clampf(wide * 0.42, 150.0, 220.0)
	var beside := size.x - 20.0 - (0.0 if _sides.vertical else wide + 22.0)
	_tile = clampf(floorf((beside - 18.0) / 3.0), 118.0, 230.0)
	_shot.fit(_wide)
	# Not at once: a window that is being pulled larger says so in every frame
	if _name.text != "" and not _fitting_soon:
		_fitting_soon = true
		(func():
			_fitting_soon = false
			if is_visible_in_tree():
				refresh()).call_deferred()


func _button(text: String, press: Callable, tip: String) -> Button:
	var b: Button = hub.look.chip(text)
	b.pressed.connect(press)
	_tip_for(b, tip)
	return b


func _tip_for(b: Control, tip: String) -> void:
	b.set_meta("tip", tip)
	var show := func():
		if is_instance_valid(_tip):
			_tip.text = b.get_meta("tip")
	b.focus_entered.connect(show)
	b.mouse_entered.connect(show)


func _changed(piece: String, now) -> bool:
	var h := hash(now)
	if _shown.get(piece) == h:
		return false
	_shown[piece] = h
	return true


func _show_left() -> void:
	var code := _there()
	var drawing: bool = game.map_gen_preview.rolling() and _want() != null
	var can := _can()
	var what := ""
	if code != "":
		what = String(game.map_gen_preview._cache.get(code, {}).get("name", ""))
		if what == "" and Drawer.drawn.has(_key(code)):
			what = String(Drawer.drawn[_key(code)].name)
		_shot.high(_wide)
		_shot.ask(_the_drawer(), code)
	elif not drawing:
		_shot.high(_wide * 9.0 / 16.0)
		_shot.show_texture(_game_picture(String(_lb.map_word()), game.rts_lobby.ground(_lb) if _kind() == "skirmish" else -1))
	elif _kind() == "other":
		what = _own_name(_lb)
	var words := words_of(hub.line.data)
	# Until its name is known it is called the same as in the list of lobbies
	_name.text = _said(what) if what != "" and _kind() != "city" else (GENERATED if drawing else String(words.map))
	_shot.modulate.a = 0.45 if drawing else 1.0
	var s = _want()
	if drawing:
		_line.text = "Drawing the map: %s ..." % _summary(s)
	elif s != null and code != "":
		_line.text = _summary(s) + "."
	elif words.map == GENERATED:
		_line.text = "The map isn't there yet."
	else:
		_line.text = String(game.lobby_games.map_line(_lb))
	_roll.visible = s != null and _shut() == ""
	_roll.disabled = not can
	_big.visible = code != "" or drawing
	_star.visible = code != ""
	_star.text = "SAVED" if book.has(code) else "SAVE MAP"
	_star.set_meta("tip", "Takes this map out of your saved ones" if book.has(code) else "Keeps this map on your PC, for later matches")
	_code_row.visible = code != "" or (_shut() == "" and _kind() != "other")
	_code.editable = _shut() == ""
	if not _code.has_focus() and _code.text != code:
		_code.text = code
	_show_use()
	_note_label.text = _note if _note != "" else book.trouble
	_note_label.visible = _note_label.text != ""
	_note_label.add_theme_color_override("font_color", hub.look.WARN if _note_warns or _note == "" else hub.look.SOFT)
	if _big_waits and not drawing:
		_big_waits = false
		if code != "" and is_visible_in_tree():
			_show_big.call_deferred()


func _show_use() -> void:
	var same := _there() != "" and _code.text.strip_edges().to_upper() == _there()
	_use.text = "COPY" if same else ("PASTE" if _code.text.strip_edges() == "" else "USE")
	_use.set_meta("tip", "Puts the code in your clipboard. Whoever has it gets the same map." if same else "Shows the map with this code")
	_use.disabled = not same and not _can()


func _copy_or_use() -> void:
	match _use.text:
		"COPY":
			DisplayServer.clipboard_set(_there())
			_say("Copied. Whoever has the code gets the same map, in this version of the game.", false)
			refresh()
		"PASTE":
			_code.text = DisplayServer.clipboard_get().left(200)
			_use_typed()
		_:
			_use_typed()


func _use_typed() -> void:
	var says := use_code(_code.text)
	if says == "":
		_code.release_focus()
	else:
		_say(says, true)
	refresh()


func _toggle_kept() -> void:
	var code := _there()
	if book.has(code):
		book.let_go(code)
	elif book.keep(code, _name.text):
		_say("Saved. You find it under Saved.", false)
	_note = "" if book.trouble != "" else _note
	refresh()


func _show_tabs() -> void:
	var s = _want()
	var names := []
	for t in TABS:
		if t[0] == "land" or (_shut() == "" and _kind() != "other" and (t[0] == "kept" or s != null)):
			names.append(t)
	if names.size() == 1 or not names.any(func(t): return t[0] == _tab):
		_tab = "land"
	_why.text = _shut()
	_why.visible = _why.text != ""
	_tabs.visible = names.size() > 1
	if not _changed("tabs", [names, _tab]):
		return
	var had := _focused(_tabs)
	_empty(_tabs)
	for t in names:
		var b := _pick(t[1], t[0] == _tab, func(): _open_tab(t[0]))
		b.set_meta("key", t[0])
		_tabs.add_child(b)
	_focus(_tabs, had)


func _open_tab(name: String) -> void:
	_big_waits = false
	_tab = name
	if name == "many" and _want() != null and (_many.is_empty() or _many_from != book.recipe(_want().code())):
		_start_many(false)
	refresh()


func _show_body() -> void:
	match _tab:
		"many": _show_many()
		"kept": _show_kept()
		_: _show_land()


# ---- settings

func _show_land() -> void:
	var s = _want()
	var kind := _kind()
	var can := _can()
	var ask: Array = [_tab, _tile, kind, can, _shut(), book.recipe(s.code()) if s != null else "", String(_lb.map_word()), _small_only(),
		book.after, book.kept.size()]
	if kind == "skirmish":
		ask += [game.rts_lobby.ground(_lb), game.rts_lobby.size(_lb)]
	var extra := []
	if kind == "other" or s == null or s.urban:
		for row in game.lobby_games.map_rows(_lb) + game.lobby_games.infantry_rules(_lb):
			if kind == "other" or String(row[0]) not in OURS or (s != null and (s.borgo or s.mall > 0)):
				if not (kind in ["front", "skirmish"]):
					extra.append(row)
					ask += [row[0], row[1]]
	if not _changed("body", ask):
		return
	var had := _focused(_body)
	_empty(_body)
	if kind == "front" or kind == "skirmish":
		_add_grounds(kind)
	if kind != "other" and _shut() == "":
		var values := []
		for one in AFTER:
			var why := ""
			if one[0] == "new" and s == null:
				why = "Only with the map generator."
			elif one[0] == "saved" and _fitting(book.kept).is_empty():
				why = "None of your saved maps fits this game mode."
			values.append({"text": one[1], "on": book.after == one[0], "why": why, "press": func():
				book.set_after(one[0])
				refresh()})
		_add_row({"key": "after", "label": "Next match", "values": values,
			"tip": "The map after this match, in the same lobby. New one: made with the same settings. Next saved: your saved maps, one after the other."})
	if kind == "skirmish":
		var names: Array = game.sandbox_ground.sizes(game.rts_lobby.ground(_lb))
		if not names.is_empty():
			var values := []
			for n in names.size():
				values.append({"text": _size_said(game.rts_lobby.ground(_lb), n), "on": n == game.rts_lobby.size(_lb), "press": _choose_size.bind(n), "why": ""})
			_add_row({"key": "size", "label": "Size", "tip": "How far it is across.", "values": values})
	if s != null:
		if not s.urban and not _small_only():
			var all: Array = game.lobby_games.generators()
			if all.size() > 1:
				var values := []
				for n in all.size():
					values.append({"text": "Realistic autumn" if all[n] == game.lobby_games.GEN_AUTUMN else _said(all[n]),
						"on": all[n] == game.lobby_games.generator_of(s), "press": _choose_generator.bind(n), "why": ""})
				_add_row({"key": "generator", "label": "Land", "values": values,
					"tip": "Realistic autumn: farmland with lakes, mountains and small fields. Classic: winter, autumn or desert."})
		for row in choices(s):
			for v in row.values:
				v["press"] = _choose.bind(v.to)
			_add_row(row)
	for row in extra:
		_add_step(row)
	_focus(_body, had)


func _add_grounds(kind: String) -> void:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	var wide := clampf(_tile, 100.0, 134.0)
	var list: Array = game.lobby_games.fronts_of(_lb) if kind == "front" else game.rts_lobby.grounds()
	for g in list:
		var on: bool = String(_lb.map_word()) == g if kind == "front" else game.rts_lobby.ground(_lb) == g
		if not on and _shut() != "":
			continue
		var made: bool = g == String(game.lobby_games.MAP_DOOR.WORD) if kind == "front" else g == game.sandbox_ground.Ground.GENERATED
		var word := "Map generator" if made else _said(g if kind == "front" else String(game.sandbox_ground.NAME[g]))
		var tile := _pick("", on, _choose_ground.bind(g))
		tile.custom_minimum_size = Vector2(wide, wide * 0.7)
		tile.set_meta("key", "map:%s" % g)
		tile.disabled = not on and not _can()
		_tip_for(tile, "A new map every time, with the land you choose." if made else String(game.sandbox_ground.NOTE[g]) if kind == "skirmish" else word)
		var inside := VBoxContainer.new()
		inside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 5)
		inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inside.add_theme_constant_override("separation", 2)
		tile.add_child(inside)
		var shot := Shot.new()
		shot.fit(wide - 10, wide * 0.7 - 30)
		inside.add_child(shot)
		if made:
			shot.draw_dice(hub.look.SOFT)
		else:
			shot.show_texture(_game_picture(g if kind == "front" else game.rts_lobby.WORD, -1 if kind == "front" else g))
		var name = hub.look.label(word, 12, hub.look.INK)
		name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inside.add_child(name)
		flow.add_child(tile)
	_body.add_child(flow)


func _add_row(row: Dictionary) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	var label = hub.look.label(row.label, 14, hub.look.SOFT)
	label.custom_minimum_size.x = 76
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	label.custom_minimum_size.y = 30
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(label)
	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	line.add_child(flow)
	for v in row.values:
		if _shut() != "" and not v.on:
			continue
		var b := _pick(v.text, v.on, v.press)
		b.set_meta("key", "%s:%s" % [row.key, v.text])
		b.disabled = not v.on and (v.why != "" or not _can())
		_tip_for(b, v.why if v.why != "" else row.tip)
		flow.add_child(b)
	_body.add_child(line)


# A row that only the game knows: its value, and a step back or on.
func _add_step(row: Array) -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	var label = hub.look.label(_first_big(String(row[0])), 14, hub.look.SOFT)
	label.custom_minimum_size.x = 80
	line.add_child(label)
	var press: Callable = row[2] if row[2] is Callable else Callable()
	var steps := _shut() == "" and press.is_valid()
	for by in [-1, 0, 1]:
		if by == 0:
			var value = hub.look.label(_first_big(String(row[1])), 15, hub.look.INK)
			value.custom_minimum_size.x = 150
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if steps else HORIZONTAL_ALIGNMENT_LEFT
			line.add_child(value)
		elif steps:
			var b := _button("<" if by < 0 else ">", _step.bind(press, by), "")
			b.set_meta("key", "%s:%d" % [row[0], by])
			b.disabled = not _can()
			line.add_child(b)
	_body.add_child(line)


# ---- several to compare

func _show_many() -> void:
	var s = _want()
	if s == null:
		return
	var ready := _many.filter(func(m): return m.code != "").size()
	if not _changed("body", [_tab, _tile, _can(), _there(), _many_from == book.recipe(s.code()), _many.map(func(m): return [m.code, m.settings.seed])]):
		return
	var had := _focused(_body)
	_empty(_body)
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 8)
	top.add_theme_constant_override("v_separation", 6)
	_body.add_child(top)
	var more := _button("Six others", _start_many.bind(false), "Six new maps with the settings you chose")
	more.set_meta("key", "more")
	top.add_child(more)
	var wild := _button("Surprise me", _start_many.bind(true), "Six maps where the dice choose towns, rivers, woods and so on. The size stays.")
	wild.set_meta("key", "wild")
	top.add_child(wild)
	var says := "Drawing map %d of %d ..." % [ready + 1, _many.size()] if ready < _many.size() else ""
	if says == "" and not _many_wild and _many_from != book.recipe(s.code()):
		says = "These were made with other settings than the ones chosen now."
	top.add_child(hub.look.label(says, 14, hub.look.SOFT))
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for n in _many.size():
		var m: Dictionary = _many[n]
		grid.add_child(_map_tile(m.code, "many:%d" % n, _summary(m.settings, false) if _many_wild else "", m))
	_focus(_body, had)


# A map as a picture to press. `makes`: it isn't found yet, so the drawer throws the dice for it.
func _map_tile(code: String, key: String, line: String, makes = null, own_name := "") -> Button:
	var there := code != "" and code == _there()
	var tile := _pick("", there, _take.bind(code))
	tile.set_meta("key", key)
	tile.disabled = code == "" or not _can()
	tile.custom_minimum_size = Vector2(_tile, _tile + (48 if line != "" else 18))
	var inside := VBoxContainer.new()
	inside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	inside.add_theme_constant_override("separation", 1)
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(inside)
	var shot := Shot.new()
	shot.fit(_tile - 12)
	inside.add_child(shot)
	var name = hub.look.label(own_name, 13, hub.look.INK)
	var detail = hub.look.paragraph(line, 2, 11, hub.look.SOFT)
	for l in [name, detail]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.custom_minimum_size.x = _tile - 12
		inside.add_child(l)
	detail.visible = line != ""
	_tip_for(tile, "%s. %s" % [code, line if line != "" else "Press to take this map"] if code != "" else "")
	shot.arrived.connect(func(got):
		if is_instance_valid(name) and own_name == "":
			name.text = _said(String(got.name))
		if makes != null and makes.code == "":
			makes.code = got.code
			refresh.call_deferred())
	if code != "":
		shot.ask(_the_drawer(), code)
	elif makes != null:
		shot.ask(_the_drawer(), "", makes.settings)
	return tile


# ---- saved and played

func _show_kept() -> void:
	if not _changed("body", [_tab, _tile, _can(), _kind(), _small_only(), _there(), book.kept, book.played]):
		return
	var had := _focused(_body)
	_empty(_body)
	for part in [["Saved maps", book.kept, "Press Save map below a map that you like, and it is here for every later match."],
			["Played lately", book.played, "Generated maps that you play here are listed on their own."]]:
		_body.add_child(hub.look.heading(part[0]))
		var fits := _fitting(part[1])
		if fits.is_empty():
			var says: String = part[2] if part[1].is_empty() else "None of them fits this game mode. There are %d for others." % part[1].size()
			_body.add_child(hub.look.paragraph(says, 2, 14, hub.look.SOFT))
			continue
		var grid := HFlowContainer.new()
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		_body.add_child(grid)
		for one in fits:
			grid.add_child(_map_tile(one[0].code, "%s:%s" % [part[0], one[0].code], _summary(one[1]), null, one[0].name))
	_focus(_body, had)


# ---- the larger picture

func _show_big() -> void:
	# Pressed while a map is being drawn, it means that one, and opens once it is there
	if game.map_gen_preview.rolling():
		_big_waits = true
		return
	var code := _there()
	if code == "":
		return
	var back := Button.new()
	back.flat = true
	back.focus_mode = Control.FOCUS_ALL
	back.top_level = true
	back.z_index = 50
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.82)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(shade)
	var view := get_viewport_rect().size / get_canvas_transform().get_scale()      # the window can be drawn larger
	back.size = view
	var shot := Shot.new()
	var wide := minf(view.x, view.y) - 90.0
	shot.fit(wide)
	shot.position = Vector2((view.x - wide) / 2.0, 30)
	back.add_child(shot)
	var words = hub.look.label("%s.  Triangles are the starting places: blue for the first side, red for the second.  Press to close." % _line.text.trim_suffix("."), 14, hub.look.INK)
	words.position = Vector2(0, view.y - 46)
	words.size.x = view.x
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	back.add_child(words)
	var close := func():
		back.queue_free()
		if is_instance_valid(_big):
			_big.grab_focus()
	back.pressed.connect(close)
	back.gui_input.connect(func(e):
		if e.is_action_pressed("ui_cancel"):
			back.accept_event()
			close.call())
	add_child(back)
	back.grab_focus()
	if Drawer.drawn.has(_key(code)):
		shot.show_texture(Drawer.drawn[_key(code)].texture)
	shot.ask(_the_drawer(), code, null, BIG)


# ---- small things

func _key(code: String) -> String:
	return "%s|%d" % [code, game.map_gen_preview.PICTURE_W]


func _pick(text: String, on: bool, press: Callable) -> Button:
	var b: Button = hub.look.chip(text, on) if text != "" else hub.look.button("")
	if text == "":
		hub.look.light_chip(b, on)
	b.add_theme_stylebox_override("disabled", hub.look.box(Color(1, 1, 1, 0.025), 12, 7))
	b.pressed.connect(press)
	return b


func _game_picture(word: String, ground: int) -> Texture2D:
	var path := ""
	if ground >= 0 and ground < game.sandbox_ground.PICTURE.size():
		path = String(game.sandbox_ground.PICTURE[ground])
	else:
		path = String(game.lobby_games.picture(Listed.new(word)))
	return load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null


static func _empty(box: Node) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _focused(box: Node) -> String:
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return String(f.get_meta("key", "")) if f != null and box.is_ancestor_of(f) else ""


func _focus(box: Node, key: String) -> void:
	if key == "":
		return
	for b in box.find_children("*", "BaseButton", true, false):
		if String(b.get_meta("key", "")) == key and b.focus_mode != Control.FOCUS_NONE:
			b.grab_focus.call_deferred()
			return


# ---------------------------------------------------------------- a lobby that is only a word

# What the game's own functions for the map's name, line and picture ask of a lobby. `get` gives the lobby's texts.
class Listed extends RefCounted:
	var _word: String
	var _get: Callable

	func _init(word: String, get := Callable()) -> void:
		_word = word
		_get = get

	func map_word() -> String:
		return _word

	func rts_data(key: String) -> String:
		var got = _get.call(key) if _get.is_valid() else ""
		return got if got is String and got.length() <= 300 else ""

	func i_am_owner() -> bool:
		return false

	func hunt_ground() -> int:
		var got := rts_data("hground")
		return int(got) if got.length() < 4 and got.is_valid_int() else -1

	func royale_river() -> bool:
		return rts_data("rground") == "desertriver"

	func royale_desert() -> bool:
		return royale_river() or rts_data("rground") == "desert"


# ---------------------------------------------------------------- a picture that comes when it is drawn

class Shot extends TextureRect:
	signal arrived(got: Dictionary)

	var asked := ""
	var _dice := Color.TRANSPARENT

	func _init() -> void:
		expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	func fit(wide: float, high := 0.0) -> void:
		custom_minimum_size = Vector2(wide, high if high > 0.0 else wide)
		size = custom_minimum_size
		if high > 0.0:
			stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED

	func high(pixels: float) -> void:
		custom_minimum_size.y = pixels

	func show_texture(t: Texture2D) -> void:
		asked = ""
		texture = t
		queue_redraw()

	func draw_dice(colour: Color) -> void:
		_dice = colour
		queue_redraw()

	func ask(drawer, code: String, settings = null, wide := 0) -> void:
		var want := "%s|%d" % [code if code != "" else str(settings.seed), wide]
		if want == asked:
			return
		asked = want
		queue_redraw()
		drawer.want(self, code, settings, wide)

	func take(got: Dictionary) -> void:
		texture = got.texture
		queue_redraw()
		arrived.emit(got)

	func _draw() -> void:
		if texture != null:
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.05))
		if _dice.a > 0.0:
			var c := size / 2.0
			var r := size.y * 0.3
			draw_rect(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), _dice, false, 2.0, true)
			for p in [Vector2(-1, -1), Vector2(1, 1), Vector2.ZERO, Vector2(1, -1), Vector2(-1, 1)]:
				draw_circle(c + p * r * 0.5, r * 0.14, _dice)
		elif asked != "":
			# Three dots: it is on its way
			for n in [-1, 0, 1]:
				draw_circle(size / 2.0 + Vector2(n * 14.0, 0), 3.0, Color(1, 1, 1, 0.3))


# ---------------------------------------------------------------- drawing maps, one after the other

# The game's map maker keeps what it is working on in one place, so nothing else may use it meanwhile. Laying out a map
# goes in the main thread, one try at a time, as in the game. The picture is painted beside it.
class Drawer extends Node:
	static var drawn := {}           # "code|width" -> {code, texture, image, name, line, problems}

	var game := {}
	var _wants: Array = []           # [{who: WeakRef, code, settings, wide, tries, best}]
	var _task := -1
	var _now := {}
	var _next := 0

	func want(who: Control, code: String, settings, wide: int) -> void:
		if wide <= 0:
			wide = game.map_gen_preview.PICTURE_W
		_wants = _wants.filter(func(w): return w.who.get_ref() != who)
		var have = drawn.get("%s|%d" % [code, wide]) if code != "" else null
		if have != null:
			who.take.call_deferred(have)
			return
		_wants.append({"who": weakref(who), "code": code, "settings": settings, "wide": wide, "tries": 0, "best": {}})

	## Nothing more for what is inside this one.
	func forget(whole: Node) -> void:
		_wants = _wants.filter(func(w): return w.who.get_ref() != null and not whole.is_ancestor_of(w.who.get_ref()))

	func stop() -> void:
		_wants = []
		if _task >= 0:
			_end_task()
		_now = {}

	func _end_task() -> void:
		game.map_gen_preview._tasks.erase(_task)
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

	func _exit_tree() -> void:
		stop()

	func _process(_delta: float) -> void:
		if _task >= 0:
			if WorkerThreadPool.is_task_completed(_task):
				_end_task()
				_finish()
			return
		if _wants.is_empty() or Time.get_ticks_msec() < _next:
			return
		if game.map_gen_preview.rolling() or not game.map_gen_preview._free():
			return
		var at := -1
		for n in range(_wants.size() - 1, -1, -1):
			var who = _wants[n].who.get_ref()
			if who == null or who.is_queued_for_deletion():
				_wants.remove_at(n)
				at -= 1 if at > n else 0
			elif who.is_visible_in_tree():
				at = n
		if at < 0:
			return
		if _throw(_wants[at]):
			_wants.remove_at(at)
		_next = Time.get_ticks_msec() + REST_MS

	# One try. True if there is nothing more to do for this wish.
	func _throw(w: Dictionary) -> bool:
		var g = game.map_gen
		var s = w.settings.duplicate() if w.settings != null else g.from_code(w.code)
		if s == null:
			return true
		if w.settings != null:
			s.seed = ((w.settings.seed - 1 + w.tries * g.DICE_ROLL) % 60466175) + 1
		var front = g.front_for(s)
		var problems: Array = g.check(front, s, true)
		w.tries += 1
		if not problems.is_empty() and w.settings != null:
			if w.best.is_empty() or problems.size() < w.best.problems.size():
				w.best = {"front": front, "settings": s, "problems": problems}
			if w.tries < THROWS:
				return false
			front = w.best.front
			s = w.best.settings
			problems = w.best.problems
		var laid: Array = g.laid_for(front, s)
		if s.has_basins():
			s.survey()
		_now = {"who": w.who, "code": s.code(), "wide": w.wide, "front": front, "settings": s, "laid": laid, "rect": g._map_rect_of(front, s),
			"name": g.name_of(front), "line": s.summary(), "problems": problems}
		if laid.is_empty():
			_paint()
			_finish()
			return true
		_task = WorkerThreadPool.add_task(_paint, false, "a map to choose from")
		game.map_gen_preview._tasks.append(_task)
		return true

	func _paint() -> void:
		_now["image"] = game.map_picture.paint(_now.front, _now.settings, _now.wide, false, _now.laid, _now.rect)
		var fine: Image = _now.image.duplicate()
		fine.generate_mipmaps()
		_now["fine"] = fine

	func _finish() -> void:
		var out := {"code": _now.code, "texture": ImageTexture.create_from_image(_now.fine), "image": _now.image, "name": _now.name,
			"line": _now.line, "problems": _now.problems}
		var who = _now.who.get_ref()
		var key := "%s|%d" % [_now.code, _now.wide]
		_now = {}
		drawn.erase(key)
		drawn[key] = out
		while drawn.size() > KEEP_DRAWN:
			drawn.erase(drawn.keys()[0])
		if who != null and not who.is_queued_for_deletion():
			who.take(out)
