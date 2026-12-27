extends RefCounted
# Stands in for holding out together against waves.

const LOBBY_WORD := "DEFEND"

static func of_lobby(lb) -> bool:
	return lb.rts_data("fmode") == "defend"
