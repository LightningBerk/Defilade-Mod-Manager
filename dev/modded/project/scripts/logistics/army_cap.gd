extends RefCounted
# Stands in for the limit on how many each player leads.

const KEY := "acap"
const SIZES := [80, 160]
const SKIRMISH := preload("res://scripts/logistics/skirmish_cap.gd")

static func lobby_shown(_lb) -> bool:
	return true

static func lobby_auto(lb) -> bool:
	return lb.rts_data(KEY) == "1"

static func of_lobby(lb) -> bool:
	return not lb.rts_data(KEY) in ["", "0"]

static func size_of_lobby(lb) -> int:
	return int(lb.rts_data(KEY)) if int(lb.rts_data(KEY)) in SIZES else 0

static func lobby_word(_lb) -> String:
	return "AS MANY AS FIT"

static func lobby_warn(_lb) -> String:
	return ""
