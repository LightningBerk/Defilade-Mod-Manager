extends RefCounted
# Stands in for the part of the game's lobby that throws the dice for a map and draws it. The lobby gets the map a
# moment later, and until then `rolling` is true.

const RTS := preload("res://scripts/modes/rts_lobby.gd")
const GEN := preload("res://scripts/world/map_gen.gd")
const PICTURE_W := 384

static var takes_ms := 150                   # for one map
static var shut := false                     # as if too many buttons were pressed
static var _cache := {}
static var _landed := {}
static var _tasks: Array[int] = []
static var _wish = null
static var _turn := 0

static func roll(lb, s, _as_is := false) -> void:
	_wish = s.duplicate()
	_turn += 1
	var mine := _turn
	lb.changed.emit()
	await lb.get_tree().create_timer(takes_ms / 1000.0).timeout
	if mine != _turn or not is_instance_valid(lb):
		return
	while _wish.seed % 5 == 0:
		_wish.seed += 1
	var got = _wish
	_wish = null
	_keep(got.code(), {"name": GEN.name_of({"seed": got.seed})})
	RTS.take(lb, got)

static func rolling() -> bool:
	return _wish != null

static func holds() -> bool:
	return shut

static func _free() -> bool:
	return _tasks.is_empty()

static func _keep(code: String, what: Dictionary) -> void:
	_cache[code] = what
