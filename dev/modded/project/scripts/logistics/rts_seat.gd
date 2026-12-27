extends RefCounted
# Stands in for the computer players of a skirmish.

static var on := true

static func ids() -> Array:
	return ["made_a", "made_b"]

static func known(id: String) -> String:
	return id if id in ids() else ids()[0]

static func in_mode(id: String, _infantry: bool, _lay := Vector2i(2, 1)) -> String:
	return id

static func word(id: String) -> String:
	return "STEADY" if id == "made_a" else "HASTY"
