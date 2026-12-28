extends RefCounted
# Stands in for Frontlines with infantry only.

const KEY := "fmode"
static var enabled := true

static func of_lobby(lb) -> bool:
	return lb.rts_data(KEY) == "infantry" or lb.rts_data("made_infantry") == "1"

static func small(s) -> RefCounted:
	var out = s.duplicate()
	out.size = 0
	return out
