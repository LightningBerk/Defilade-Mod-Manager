extends RefCounted
# What the list of modded lobbies holds: it cleans what strangers wrote, filters, sorts and keeps the
# player's choices. It knows neither Steam nor the game nor a window, so it can be tried alone.
#
# A row: {id, title, host, game, mode, rules, map, detail, code, people, places, state, locked, removed, same_game, newer,
#   mods, more, count, loader, fit, friends}
#   mods   the records that told.gd reads, or null if the list can't be read
#   more   how many mods the lobby had no room to name, count: how many it says there are
#   fit    what compare.gd says about these mods and ours, or {} without it: state, word, speaks and more
#   found  all that told.gd read, for the view of the mods
#   gone     Steam no longer lists it, and its line only stays while the pointer is over the list
#   note     what is wrong with the list of mods although it can be read, as told.gd says it, or ""
#   friends  names of the player's Steam friends in it, as Steam itself says. No lobby can claim that

const MOST := 100                    # as many as we ask Steam for
const TITLE := 40
const NAME := 32
const LINE := 60
const MOST_PLACES := 64
const STATES := ["open", "starting", "ready", "playing"]
const SORTS := ["best", "title", "game", "people", "mods"]
# So many letters of what the player types. More would only make the search slow.
const TYPED := 60
const GUESS := 4                      # letters from which on a typing mistake is forgiven
const MOST_GUESSED := 5000            # words that are compared for that at most, for all that was typed together
const MOST_NEAR := 12                 # similar words that count at most. Each is looked for in every lobby

# How well the lobby's mods fit ours. The order is the order in the list.
enum Fit {READY, TURN_ON, GET, UNKNOWN}

# Set from outside: consent.gd's `plain`, which makes a stranger's text fit for a label.
var plain := Callable()

var typed := ""
var guessed := {}                     # word that was typed -> similar ones that lobbies have, if nothing else was found
var game := ""                       # "" for all
var mod := ""                        # the id of a mod that has to be in it, "" for any
var mod_name := ""
var only_open := true
var no_locked := false
var only_ready := false
var sort := "best"
var down := false


# --- What strangers wrote ------------------------------------------------------------------------

## `texts` are the lobby's own texts by our names, `seen` what this PC knows: people, locked, removed, same_game.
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
		"gone": false,
		"locked": seen.get("locked", false) == true,
		"removed": seen.get("removed", false) == true,
		"same_game": seen.get("same_game", true) == true,
		"newer": seen.get("newer", false) == true,
		"mods": seen.get("mods"),
		"more": clampi(int(seen.get("more", 0)), 0, 9999),
		"count": clampi(int(seen.get("count", 0)), 0, 9999),
		"loader": _line(seen.get("loader", ""), 16),
		"fit": seen.get("fit", {}),
		"found": seen.get("found", {}),
		"friends": seen.get("friends", []).map(func(n): return _line(n, NAME)).map(func(n): return n if not n in ["", "[unknown]"] else "a friend"),
		"note": str(seen.get("note", "")),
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
	return {"none": Fit.READY, "same": Fit.READY, "load": Fit.TURN_ON, "get": Fit.GET}.get(str(r.fit.get("state", "")), Fit.UNKNOWN)


## Why the player can't get in, or "". Everything else is advice and never keeps anybody out.
static func barred(r: Dictionary) -> String:
	if r.get("gone", false):
		return "The list no longer has this lobby. It may be full or closed."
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
	guessed = {}
	var words := _words()
	var out := rows.filter(func(r): return _passes(r, words))
	if out.is_empty() and not words.is_empty():
		guessed = _similar(rows)
		words = _words()
		if not guessed.is_empty():
			out = rows.filter(func(r): return _passes(r, words))
		if out.is_empty():
			guessed = {}
	# Sorted by keys that are worked out once, not for each comparison.
	var keyed := out.map(func(r): return [_key(r), r])
	keyed.sort_custom(func(a, b): return _before(a, b))
	return keyed.map(func(k): return k[1])


# For each word that was typed what counts as finding it. "40k" finds "40,000" and "40000", too.
func _words() -> Array:
	var out := []
	for w in typed.left(TYPED).to_lower().split(" ", false):
		var any := [w]
		var bare := _bare(w)
		if bare != w and bare != "":
			any.append(bare)
		if w.length() > 1 and w.ends_with("k") and w.trim_suffix("k").is_valid_int():
			any.append(w.trim_suffix("k") + "000")
		any.append_array(guessed.get(w, []))
		out.append(any)
	return out


static func _bare(text: String) -> String:
	return text.replace(",", "").replace(".", "").replace("'", "").replace("-", "")


# All that can be searched in a lobby, worked out once for each time it is read.
static func _text_of(r: Dictionary) -> String:
	if not r.has("text"):
		var all := PackedStringArray([r.title, r.host, r.game, r.mode, r.map, r.rules] + r.friends)
		if r.mods is Array:
			for m in r.mods:
				all.append(str(m.name))
				all.append(str(m.id))
		var text := " ".join(all).to_lower()
		r.text = text + " " + _bare(text)
	return r.text


# For words that are in no lobby at all: those there that differ from them by one letter. A search that finds nothing
# because of the filters isn't a typing mistake.
func _similar(rows: Array) -> Dictionary:
	var texts := rows.map(_text_of)
	var wrong := {}
	for one in _words():
		if one[0].length() >= GUESS and not texts.any(func(text): return one.any(func(x): return x in text)):
			wrong[one[0]] = {}
	if wrong.is_empty():
		return {}
	var looked := {}
	# Strangers write these texts, so there is an end to it, whatever stands in them.
	for text in texts:
		for x in text.split(" ", false):
			if x.length() < GUESS - 1 or looked.has(x):
				continue
			looked[x] = true
			for w in wrong:
				if x[0] == w[0] and wrong[w].size() < MOST_NEAR and _is_near(w, x):
					wrong[w][x] = true
			if looked.size() >= MOST_GUESSED:
				break
		if looked.size() >= MOST_GUESSED:
			break
	var out := {}
	for w in wrong:
		if not wrong[w].is_empty():
			out[w] = wrong[w].keys()
	return out


# Whether `x` begins with what was typed, apart from one letter that is wrong, missing, too many, or changed places.
static func _is_near(w: String, x: String) -> bool:
	var i := 0
	while i < w.length() and i < x.length() and w[i] == x[i]:
		i += 1
	if x.substr(i + 1).begins_with(w.substr(i + 1)) or x.substr(i).begins_with(w.substr(i + 1)) or x.substr(i + 1).begins_with(w.substr(i)):
		return true
	return i + 1 < w.length() and i + 1 < x.length() and w[i] == x[i + 1] and w[i + 1] == x[i] and x.substr(i + 2).begins_with(w.substr(i + 2))


# `but`: "game" or "mod", a filter that is left out.
func _passes(r: Dictionary, words: Array, but := "") -> bool:
	if (only_open and not is_open(r)) or (no_locked and r.locked) or (only_ready and fit_of(r) != Fit.READY):
		return false
	if (game != "" and but != "game" and r.game != game) or (mod != "" and but != "mod" and not has_mod(r, mod)):
		return false
	if words.is_empty():
		return true
	var all := _text_of(r)
	return words.all(func(any): return any.any(func(w): return w in all))


static func has_mod(r: Dictionary, id: String) -> bool:
	return r.mods is Array and r.mods.any(func(m): return str(m.id) == id)


# Smaller comes first. The lobby's number at the end keeps equal ones from changing places at each look.
func _key(r: Dictionary) -> Array:
	var name: String = r.title.to_lower()
	match sort:
		"title":
			return [name, r.id]
		"game":
			return [r.game.to_lower(), r.mode.to_lower(), r.map.to_lower(), name, r.id]
		"people":
			return [-r.people, name, r.id]
		"mods":
			return [fit_of(r), str(r.fit.get("word", "")), name, r.id]
	return [0 if is_open(r) else 1, 0 if not r.friends.is_empty() else 1, 1 if r.locked else 0, fit_of(r), -r.people, name, r.id]


func _before(a: Array, b: Array) -> bool:
	for i in a[0].size():
		if a[0][i] != b[0][i]:
			return (a[0][i] > b[0][i]) if down and i < a[0].size() - 1 else (a[0][i] < b[0][i])
	return false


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


## The games that can be chosen: [{id, name, count}] by name. `count` is how many lobbies would be left, so nobody
## chooses an empty list. The chosen one stays in it when its last lobby closes.
func games(rows: Array) -> Array:
	var out := {}
	var words := _words()
	for r in rows:
		if r.game != "" and _passes(r, words, "game"):
			_count(out, r.game, r.game)
	if game != "" and not out.has(game):
		out[game] = {"id": game, "name": game, "count": 0}
	return _by_name(out.values())


## The same for the mods that lobbies name, the most common first.
func mods(rows: Array) -> Array:
	var out := {}
	var words := _words()
	for r in rows:
		if not r.mods is Array or not _passes(r, words, "mod"):
			continue
		var here := {}               # a list can name a mod twice
		for m in r.mods:
			if not here.has(m.id):
				here[m.id] = true
				_count(out, str(m.id), _name_of(m))
	if mod != "" and not out.has(mod):
		out[mod] = {"id": mod, "name": mod_name, "count": 0}
	var all := _by_name(out.values())
	var keyed := all.map(func(m): return [[-m.count, m.name.to_lower(), m.id], m])
	keyed.sort_custom(func(a, b): return a[0] < b[0])
	return keyed.map(func(k): return k[1])


static func _count(all: Dictionary, id: String, name: String) -> void:
	if not all.has(id):
		all[id] = {"id": id, "name": name, "count": 0}
	all[id].count += 1


static func _by_name(all: Array) -> Array:
	all.sort_custom(func(a, b): return [a.name.to_lower(), a.id] < [b.name.to_lower(), b.id])
	return all


## The names of up to `most` of a lobby's mods, those first that matter to this player: what was searched for, then what
## is missing here, then the rest. For every line at every look, so it reads no more than it has to.
func named(r: Dictionary, most: int) -> Array:
	if not r.mods is Array:
		return []
	var rows = r.get("fit", {}).get("rows")
	var all: Array = r.mods
	if rows is Array and not rows.is_empty():
		# In that order already. At the end stands what only this PC has.
		all = []
		for one in rows:
			if one.state != "extra":
				all.append(one.mod)
	var words := _words()
	if mod == "" and words.is_empty():
		return all.slice(0, most).map(_name_of)
	var first := []
	var rest := []
	for m in all:
		var low := _name_of(m).to_lower()
		low += " " + _bare(low)
		if str(m.id) == mod or words.any(func(any): return any.any(func(w): return w in low)):
			first.append(m)
			if first.size() == most:
				break
		elif rest.size() < most:
			rest.append(m)
	return (first + rest).slice(0, most).map(_name_of)


static func _name_of(m: Dictionary) -> String:
	return str(m.name) if str(m.name) != "" else str(m.id)


func is_filtered() -> bool:
	return typed.strip_edges() != "" or game != "" or mod != "" or only_open or no_locked or only_ready


func show_all() -> void:
	typed = ""
	game = ""
	mod = ""
	mod_name = ""
	only_open = false
	no_locked = false
	only_ready = false


# --- What stays for the next time -----------------------------------------------------------------

## What was typed isn't kept, and neither is the mod: an empty list the next day would be a riddle.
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
