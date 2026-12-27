extends RefCounted
# Stands in for the same limit in a skirmish. Behind the number stands when it was chosen.

const KEY := "skcap"
const AUTO := -1
static var enabled := true

static func choice_of(lb) -> int:
	return int(lb.rts_data(KEY).get_slice("/", 0))

static func lobby_forces(_lb) -> Array:
	return [1, 1]

static func word(_choice: int, _forces: Array) -> String:
	return "AS MANY AS FIT"
