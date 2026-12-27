extends RefCounted
# Stands in for how much the computer players are sent.

const KEY := "ssup"
const STEPS := [50, 100, 200]

static func word(pct: int) -> String:
	return "%d%%" % pct

static func of_lobby(lb) -> int:
	return int(lb.rts_data(KEY)) if int(lb.rts_data(KEY)) in STEPS else 100

static func lobby_shown(lb) -> bool:
	return not load("res://scripts/modes/rts_lobby.gd").bots(lb).is_empty()
