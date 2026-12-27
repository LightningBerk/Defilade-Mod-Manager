extends RefCounted
# Stands in for the game's list of what can be played. Made-up fronts, so that no list of the game's is here.

const FRONTLINES := "FRONTLINES"
const SKIRMISH := "SKIRMISH RTS"
const RTS := preload("res://scripts/modes/rts_lobby.gd")
const CITY := preload("res://scripts/modes/infantry_mode.gd")
const WAY := preload("res://scripts/ui/step_way.gd")
const KEY_FRONT := "fmap"
const MAP_DOOR := {"WORD": "MADE UP GENERATOR"}
const GEN_AUTUMN := "MADE UP AUTUMN"
const OTHER := "MADE UP HOLDOUT"             # a mode that ours don't know, with a row of its own

static func games() -> Array[String]:
	return [FRONTLINES, SKIRMISH, CITY.WORD, OTHER] as Array[String]

static func soon_games() -> Array[String]:
	return [] as Array[String]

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

static func map_name(lobby) -> String:
	return lobby.map_word().capitalize()

static func seats_of(lobby) -> Array[String]:
	var out: Array[String] = []
	var each := clampi(int(lobby._word("slay").get_slice(",", 1)), 0, 5) if lobby.rts() else 2
	for at in each if each > 0 else 2:
		out.append("w%d" % (at + 1))
	for at in each if each > 0 else 2:
		out.append("e%d" % (at + 1))
	return out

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
