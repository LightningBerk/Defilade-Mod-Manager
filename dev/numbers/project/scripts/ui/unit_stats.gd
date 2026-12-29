extends RefCounted

static func hit_chance(spread: float, d: float, _cap := Vector3.ZERO) -> float:
	return minf(1.0, 0.5 / (spread * maxf(d, 1.0)))

# A card as the game has it, with made-up numbers.
static func of_kind(kind: int, faction: int, grade: int, _downs := 0, _cap := Vector3.ZERO, _sf := false) -> Dictionary:
	var made = load("res://scripts/units/soldier_class.gd").make(kind)
	var cone: GDScript = load("res://scripts/units/aim_cone.gd")
	var ask := func(fear: float, speed: float) -> float: return cone.spread(made, fear, speed, made.settle_time, 0.0, false, false, 0.0, 1.0, 1.0)
	return {"kind": kind, "faction": faction, "grade": grade, "weapon": {"damage": made.damage, "rpm": 60.0 / made.fire_interval},
		"cone": {"aim": 1.0, "settled": ask.call(0.0, 0.0), "pinned": ask.call(1.0, 0.0), "walking": ask.call(0.0, 2.0), "hit": {"settled": hit_chance(ask.call(0.0, 0.0), 30.0)}},
		"move": {"walk": 2.0}, "kit": [{"n": "2", "word": "KAZOOS", "note": "heard from 7 m"}, {"n": "", "word": "WHISTLES", "note": ""}]}
