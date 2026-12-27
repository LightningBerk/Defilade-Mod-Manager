extends RefCounted
# Stands in for the rules with flags and tickets.

static var off := false
static var front_off := false

static func start_tickets(_config, _half: float) -> int:
	return 100
