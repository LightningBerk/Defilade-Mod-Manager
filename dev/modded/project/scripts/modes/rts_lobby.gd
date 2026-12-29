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
const KEY_RULES := "srules"
const KEY_TICKETS := "stickets"
const KEY_LAYOUT := "slay"
const KEY_ARMIES := "sarmies"
const KEY_BOTS := "sbot"
const PLACES := preload("res://scripts/core/match_seats.gd")
const WAY := preload("res://scripts/ui/step_way.gd")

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

# --- The rules -----------------------------------------------------------------------------------

static func rules(lb) -> int:
	return 0 if not infantry(lb) and lb.rts_data(KEY_RULES) == "legacy" else 1

static func lines(_lb) -> bool:
	return false

static func tickets(lb) -> int:
	return maxi(int(lb.rts_data(KEY_TICKETS)), 0)

static func layout(lb) -> Vector2i:
	return PLACES.from_text(lb.rts_data(KEY_LAYOUT))

static func set_layout(lb, to: Vector2i) -> void:
	lb.set_rts_data(KEY_LAYOUT, PLACES.to_text(to))

static func three(lb) -> bool:
	return layout(lb).x > 2

static func armies(lb) -> Array:
	if three(lb):
		return range(layout(lb).x).map(func(side): return side % 3)
	var said: PackedStringArray = lb.rts_data(KEY_ARMIES).split(",", false)
	return [int(said[0]) % 3, int(said[1]) % 3] if said.size() == 2 else [0, 1]

static func step_army(lb, side: int) -> void:
	var now := armies(lb)
	now[side] = posmod(now[side] + WAY.way, 3)
	lb.set_rts_data(KEY_ARMIES, "%d,%d" % now)

static func igen(lb):
	return GEN.from_code(lb.rts_data(KEY_IGEN))

static func bots(lb) -> Dictionary:
	var out := {}
	for part in lb.rts_data(KEY_BOTS).split(",", false):
		if lb.seats.get(part.get_slice(":", 0), 1) == 0 and part.get_slice(":", 0) in lb.seats_now():
			out[part.get_slice(":", 0)] = part.get_slice(":", 1)
	return out

static func _put_bots(lb, now: Dictionary) -> void:
	lb.set_rts_data(KEY_BOTS, ",".join(PackedStringArray(now.keys().map(func(seat): return "%s:%s" % [seat, now[seat]]))))
