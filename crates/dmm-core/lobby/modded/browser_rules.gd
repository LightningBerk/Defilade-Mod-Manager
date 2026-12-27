extends RefCounted
# dmm-lobby-mods-not-for-release
#
# What the list of modded lobbies holds: it cleans what strangers wrote, filters, sorts and keeps the
# player's choices. It knows neither Steam nor the game nor a window, so it can be tried alone.
#
# A row: {id, title, host, game, mode, rules, map, detail, code, people, places, state, locked, removed, same_game, newer,
#   delay, mods, more, count, loader, fit}
#   mods   the records that told.gd reads, or null if the list can't be read
#   more   how many mods the lobby had no room to name, count: how many it says there are
#   fit    the sum that compare.gd makes of these mods and ours, or {} without it
#   found, compared   all that told.gd read and compare.gd said, for the view of the mods
#   delay  milliseconds to the host, or -1 if Steam can't tell

const MOST := 100                    # as many as we ask Steam for
const TITLE := 40
const NAME := 32
const LINE := 60
const MOST_PLACES := 64
const STATES := ["open", "starting", "ready", "playing"]
const SORTS := ["best", "title", "game", "people", "mods", "delay"]
# So many letters of what the player types. More would only make the search slow.
const TYPED := 60

# How well the lobby's mods fit ours. The order is the order in the list.
enum Fit {READY, TURN_ON, GET, UNKNOWN}

# Set from outside: consent.gd's `plain`, which makes a stranger's text fit for a label.
var plain := Callable()

var typed := ""
var game := ""                       # "" for all
var only_open := true
var no_locked := false
var only_ready := false
var sort := "best"
var down := false


# --- What strangers wrote ------------------------------------------------------------------------

## `texts` are the lobby's own texts by our names, `seen` what this PC knows: people, locked, removed, same_game, delay.
func row(id: int, texts: Dictionary, seen: Dictionary) -> Dictionary:
	var host := _line(texts.get("host", ""), NAME)
	var state := str(texts.get("state", "open"))
	var people := clampi(int(seen.get("people", 0)), 0, MOST_PLACES)
	var out := {
		"id": id,
		"host": host if host != "" else "A player",
		"title": _line(texts.get("title", ""), TITLE),
		"game": _line(texts.get("game", ""), LINE),
		"mode": _line(texts.get("mode", ""), LINE),
		"rules": _line(texts.get("rules", ""), LINE),
		"map": _line(texts.get("map", ""), LINE),
		"detail": _line(texts.get("detail", ""), LINE),
		"code": _line(texts.get("code", ""), LINE),
		"people": people,
		"places": number(texts.get("places", ""), MOST_PLACES),
		"state": state if state in STATES else "open",
		"locked": seen.get("locked", false) == true,
		"removed": seen.get("removed", false) == true,
		"same_game": seen.get("same_game", true) == true,
		"delay": clampi(int(seen.get("delay", -1)), -1, 9999),
		"newer": seen.get("newer", false) == true,
		"mods": seen.get("mods"),
		"more": clampi(int(seen.get("more", 0)), 0, 9999),
		"count": clampi(int(seen.get("count", 0)), 0, 9999),
		"loader": _line(seen.get("loader", ""), 16),
		"fit": seen.get("fit", {}),
		"found": seen.get("found", {}),
		"compared": {},
	}
	if out.title == "":
		out.title = "%s's lobby" % out.host
	return out


## A number out of a stranger's text. 0 if it isn't one, never more than `most`.
static func number(text: Variant, most: int) -> int:
	var t := str(text)
	return clampi(int(t), 0, most) if t.length() <= 6 and t.is_valid_int() else 0


func _line(text: Variant, most: int) -> String:
	return str(plain.call(text, most)) if plain.is_valid() else str(text).left(most)


# --- What fits -------------------------------------------------------------------------------------

static func fit_of(r: Dictionary) -> int:
	if not r.mods is Array or not r.fit.has("ready"):
		return Fit.UNKNOWN
	if r.fit.ready:
		return Fit.READY
	return Fit.GET if int(r.fit.get("get", 0)) + int(r.fit.get("change", 0)) + int(r.fit.get("unknown", 0)) > 0 else Fit.TURN_ON


## Why the player can't get in, or "". Everything else is advice and never keeps anybody out.
static func barred(r: Dictionary) -> String:
	if r.removed:
		return "The host removed you from this lobby."
	if not r.same_game:
		return "This lobby runs another version of Defilade."
	return ""


## Nobody has to search for these: they are open, have room and a game that fits.
static func is_open(r: Dictionary) -> bool:
	return r.state == "open" and barred(r) == "" and (r.places == 0 or r.people < r.places)


# --- The list --------------------------------------------------------------------------------------

## The rows to show, in their order.
func shown(rows: Array) -> Array:
	var words := typed.left(TYPED).to_lower().split(" ", false)
	var out := rows.filter(func(r): return _passes(r, words))
	# Sorted by keys that are worked out once, not for each comparison.
	var keyed := out.map(func(r): return [_key(r), r])
	keyed.sort_custom(func(a, b): return _before(a, b))
	return keyed.map(func(k): return k[1])


func _passes(r: Dictionary, words: PackedStringArray) -> bool:
	if (only_open and not is_open(r)) or (no_locked and r.locked) or (only_ready and fit_of(r) != Fit.READY) or (game != "" and r.game != game):
		return false
	if words.is_empty():
		return true
	var all := " ".join([r.title, r.host, r.game, r.mode, r.map, r.rules]).to_lower()
	if r.mods is Array:
		for m in r.mods:
			all += " " + str(m.name).to_lower() + " " + str(m.id).to_lower()
	for w in words:
		if not w in all:
			return false
	return true


# Smaller comes first. The lobby's number at the end keeps equal ones from changing places at each look.
func _key(r: Dictionary) -> Array:
	var far: int = r.delay if r.delay >= 0 else 100000
	var name: String = r.title.to_lower()
	match sort:
		"title":
			return [name, r.id]
		"game":
			return [r.game.to_lower(), r.mode.to_lower(), r.map.to_lower(), name, r.id]
		"people":
			return [-r.people, name, r.id]
		"mods":
			return [fit_of(r), _work(r), name, r.id]
		"delay":
			return [far, name, r.id]
	# Steam only estimates the delay, so small differences don't count.
	return [0 if is_open(r) else 1, 1 if r.locked else 0, fit_of(r), -r.people, far / 40, name, r.id]


func _before(a: Array, b: Array) -> bool:
	for i in a[0].size():
		if a[0][i] != b[0][i]:
			return (a[0][i] > b[0][i]) if down and i < a[0].size() - 1 else (a[0][i] < b[0][i])
	return false


static func _work(r: Dictionary) -> int:
	return int(r.fit.get("get", 0)) + int(r.fit.get("change", 0)) + int(r.fit.get("turn_on", 0))


## A click on the head of a column: the first sorts by it, the second turns it round, the third goes back to the best first.
func sort_by(by: String) -> void:
	if sort != by:
		sort = by if by in SORTS else "best"
		down = false
	elif not down:
		down = true
	else:
		sort = "best"
		down = false


## While the player is over the list, nothing may move away under the pointer. So what was there keeps its place,
## and what is new comes behind it. `was` are the numbers of the lobbies as they are on the screen.
static func held(now: Array, was: Array) -> Array:
	var by := {}
	for r in now:
		by[r.id] = r
	var out := []
	for id in was:
		if by.has(id):
			out.append(by[id])
			by.erase(id)
	for r in now:
		if by.has(r.id):
			out.append(r)
	return out


## The games there are, for the filter. The chosen one stays in it when its last lobby closes.
func games(rows: Array) -> Array:
	var out := {}
	for r in rows:
		if r.game != "":
			out[r.game] = true
	if game != "":
		out[game] = true
	var all := out.keys()
	all.sort()
	return all


func is_filtered() -> bool:
	return typed.strip_edges() != "" or game != "" or only_open or no_locked or only_ready


func show_all() -> void:
	typed = ""
	game = ""
	only_open = false
	no_locked = false
	only_ready = false


# --- What stays for the next time -----------------------------------------------------------------

## What was typed isn't kept: an empty list the next day would be a riddle.
func keep() -> Dictionary:
	return {"game": game, "only_open": only_open, "no_locked": no_locked, "only_ready": only_ready, "sort": sort, "down": down}


func take(kept: Variant) -> void:
	if not kept is Dictionary:
		return
	game = _line(kept.get("game", ""), LINE)
	only_open = _yes(kept, "only_open", true)
	no_locked = _yes(kept, "no_locked", false)
	only_ready = _yes(kept, "only_ready", false)
	sort = kept.sort if kept.get("sort") is String and kept.sort in SORTS else "best"
	down = _yes(kept, "down", false)


# Text compared with true would be an error, and somebody may have changed the file.
static func _yes(kept: Dictionary, name: String, usual: bool) -> bool:
	return kept[name] if kept.get(name) is bool else usual
