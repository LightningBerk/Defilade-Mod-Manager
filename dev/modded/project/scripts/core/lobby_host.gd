extends RefCounted
# Stands in for the choice of whose PC runs the match. It is always the owner's, as in the newest game.

static func offered(_lobby) -> bool:
	return false

static func chosen(lobby) -> int:
	return lobby.owner_id

static func is_host(lobby) -> bool:
	return lobby.lobby != 0 and lobby.host_id == lobby.link.my_id

static func busy(_lobby) -> String:
	return ""
