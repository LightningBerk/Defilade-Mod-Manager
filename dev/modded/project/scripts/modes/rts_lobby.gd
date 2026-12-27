extends RefCounted
# Stands in for what a skirmish's lobby holds. So far the map; whoever needs more adds it.

const GEN := preload("res://scripts/world/map_gen.gd")
const GROUNDS := preload("res://scripts/modes/sandbox_ground.gd")
const CITY := preload("res://scripts/modes/infantry_mode.gd")
const WORD := "SKIRMISH RTS"
const KEY_GROUND := "sground"
const KEY_SIZE := "ssize"
const KEY_GEN := "sgen"
const KEY_IGEN := "igen"

static func grounds() -> Array:
	return range(GROUNDS.ID.size()).filter(func(g): return GROUNDS.offered(g))

static func ground(lb) -> int:
	return maxi(GROUNDS.from_id(lb.rts_data(KEY_GROUND)), 0)

static func size(lb) -> int:
	return int(lb.rts_data(KEY_SIZE).left(3))

static func infantry(lb) -> bool:
	return lb.map_word() == CITY.WORD

static func gen(lb):
	var s = GEN.from_code(lb.rts_data(KEY_IGEN if infantry(lb) else KEY_GEN))
	return s if s != null and s.urban == infantry(lb) else null

static func first(lb) -> RefCounted:
	var s = GEN.Settings.new()
	s.urban = infantry(lb)
	s.seed = 77
	return s

static func want(lb):
	var rolling = load("res://scripts/ui/map_gen_preview.gd")._wish
	return rolling if rolling != null else gen(lb)

static func take(lb, s) -> void:
	lb.set_rts_data(KEY_IGEN if s.urban else KEY_GEN, s.code())
