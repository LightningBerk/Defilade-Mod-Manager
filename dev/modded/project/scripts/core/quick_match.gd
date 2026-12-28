extends RefCounted
# Stands in for quick matches. A lobby is one if it says so.

static func is_room(lobby) -> bool:
	return lobby != null and lobby.lobby != 0 and lobby.link.lobby_data(lobby.lobby, "quick") == "1"
