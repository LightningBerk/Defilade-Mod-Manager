extends RefCounted

# The game loads this one late, so nobody else may.
const SHELLS := {1: 3}
static var _told := _tell()

static func _tell() -> bool:
	print("hull_ammo.gd was loaded")
	return true
