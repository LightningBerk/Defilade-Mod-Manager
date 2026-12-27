extends RefCounted
# Stands in for what names the game's version.

static var now := "0.0.1-made-up"

static func label() -> String:
	return now

static func version() -> String:
	return now
