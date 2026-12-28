extends RefCounted
# Stands in for the game's list of what can be played. Made-up fronts, so that no list of the game's is here.

const FRONTLINES := "FRONTLINES"
const SKIRMISH := "SKIRMISH RTS"
const RTS := preload("res://scripts/modes/rts_lobby.gd")
const CITY := preload("res://scripts/modes/infantry_mode.gd")
const WAY := preload("res://scripts/ui/step_way.gd")
const KEY_FRONT := "fmap"
const KEY_SOON := "soon"
const DEFEND := preload("res://scripts/modes/front_defend.gd")
const LATER := "MADE UP LATER"              # a game that is only announced
const MAP_DOOR := {"WORD": "MADE UP GENERATOR"}
const GEN_AUTUMN := "MADE UP AUTUMN"
const OTHER := "MADE UP HOLDOUT"             # a mode that ours don't know, with a row of its own

static func games() -> Array[String]:
	return [FRONTLINES, SKIRMISH, CITY.WORD, DEFEND.LOBBY_WORD, OTHER, LATER] as Array[String]

static func soon_games() -> Array[String]:
	return [LATER] as Array[String]

static func soon(_lobby) -> String:
	return ""

static func fronts() -> Array[String]:
	return ["MADE UP SNOW", "MADE UP SAND", MAP_DOOR.WORD] as Array[String]

static func first_front() -> String:
	return fronts()[0]

static func is_front_word(word: String) -> bool:
	return word in fronts()

static func game_of(word: String) -> String:
	return FRONTLINES if is_front_word(word) else word

static func game(lobby) -> String:
	return game_of(lobby.map_word())

static func listed(map: String, kind: String) -> String:
	return DEFEND.LOBBY_WORD if is_front_word(map) and kind == "defend" else game_of(map)

static func shown(lobby) -> String:
	return listed(lobby.map_word(), lobby.rts_data("fmode"))

static func next_game(lobby) -> void:
	var to: String = games()[posmod(games().find(shown(lobby)) + WAY.way, games().size())]
	lobby.set_map_word(first_front() if to in [FRONTLINES, DEFEND.LOBBY_WORD] else to, true)
	lobby.set_rts_data("fmode", "defend" if to == DEFEND.LOBBY_WORD else "")
	_roll_first(lobby)

static func step_front_mode(lobby) -> void:
	lobby.set_rts_data("fmode", "" if lobby.rts_data("fmode") == "infantry" else "infantry")

static func map_name(lobby) -> String:
	return lobby.map_word().capitalize()

static func seats_of(lobby) -> Array[String]:
	var lay := Vector2i(2, lobby.front_seats())
	if not lobby.front_game():
		lay = RTS.layout(lobby)
	# Defend has one side only
	return RTS.PLACES.seats(1 if shown(lobby) == DEFEND.LOBBY_WORD else lay.x, lay.y)

# --- The map -------------------------------------------------------------------------------------

static func fronts_of(_lobby) -> Array[String]:
	return fronts()

static func front_generated(lobby) -> bool:
	return lobby.map_word() == MAP_DOOR.WORD

static func generated(lobby) -> bool:
	return front_generated(lobby) or (RTS.infantry(lobby) and RTS.gen(lobby) != null) or (lobby.rts() and RTS.ground(lobby) == 0)

static func map_line(lobby) -> String:
	return "Nothing is known about %s." % map_name(lobby)

static func map_rows(lobby) -> Array:
	return [["WAVES", str(int(lobby.rts_data("made_waves"))), func(): lobby.set_rts_data("made_waves", str(posmod(int(lobby.rts_data("made_waves")) + WAY.way, 4)))]] if lobby.map_word() == OTHER else []

static func infantry_rules(_lobby) -> Array:
	return []

static func picture(_lobby) -> String:
	return ""

static func generators() -> Array:
	return [GEN_AUTUMN, "MADE UP CLASSIC"]

static func generator_of(s) -> String:
	return GEN_AUTUMN if s.autumn_v2 else "MADE UP CLASSIC"

static func step_generator(lobby) -> void:
	var s = RTS.gen(lobby).duplicate()
	if WAY.way % 2 != 0:
		s.autumn_v2 = not s.autumn_v2
	s.fit()
	load("res://scripts/ui/map_gen_preview.gd").roll(lobby, s)

static func _roll_first(lobby) -> void:
	if (front_generated(lobby) or RTS.infantry(lobby) or (lobby.rts() and RTS.ground(lobby) == 0)) and RTS.want(lobby) == null:
		load("res://scripts/ui/map_gen_preview.gd").roll(lobby, RTS.first(lobby))
