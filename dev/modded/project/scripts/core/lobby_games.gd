extends RefCounted
# Stands in for the game's list of what can be played. Made-up fronts, so that no list of the game's is here.

const FRONTLINES := "FRONTLINES"
const SKIRMISH := "SKIRMISH RTS"

static func games() -> Array[String]:
	return [FRONTLINES, SKIRMISH] as Array[String]

static func soon_games() -> Array[String]:
	return [] as Array[String]

static func soon(_lobby) -> String:
	return ""

static func fronts() -> Array[String]:
	return ["MADE UP SNOW", "MADE UP SAND"] as Array[String]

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
