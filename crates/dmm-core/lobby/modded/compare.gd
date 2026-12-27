extends RefCounted
# dmm-lobby-mods-not-for-release
#
# What a lobby's mods mean for this player: which ones are here, which are turned off, which have
# to be fetched first. Plain data in and out, for the list of lobbies, the page before joining and the
# room. It only ever advises: whoever wants to join without a mod can. What the lobby says comes from a
# stranger and has been cleaned by told.gd before it gets here.

const OLDER := "older"
const NEWER := "newer"


## This PC's mods for `compare`: id -> {id, name, version, print, kind, asks, page, hint, on, in_menu, runs_anyway, private}.
## `in_menu`: it is only off under DefiladeSE's own menu, or couldn't start, and that menu can turn it on. `running` as asking.gd gets
## them, `listed` everything in the mods folder and `resting` everything that is turned off in the
## manager, both as the manager writes them, and `private` the ids that the player keeps to themselves.
static func mine_of(running: Array, listed: Dictionary, resting: Dictionary, private: Dictionary) -> Dictionary:
	var out := {}
	for from in [resting, listed]:
		for id in from:
			var m = from[id]
			# Whatever left something behind is gone, and only counts until the next start.
			if m is Dictionary and m.get("left") != true:
				out[str(id)] = _own(str(id), m, false)
				out[str(id)].in_menu = is_same(from, listed)
	for m in running:
		# "scenario_box/gods_eye" is a part of a mod and no download.
		if not "/" in str(m.get("id", "")):
			out[str(m.id)] = _own(str(m.id), m, true)
	for id in out:
		out[id].private = private.has(id)
	return out


static func _own(id: String, m: Dictionary, on: bool) -> Dictionary:
	return {"id": id, "name": str(m.get("name", "")), "version": str(m.get("version", "")), "print": str(m.get("print", "")).left(12), "kind": str(m.get("kind", "")),
		"asks": int(m.get("asks", 2)), "page": int(m.get("page", 0)), "hint": "", "on": on, "in_menu": false, "runs_anyway": on and int(m.get("asks", 2)) == 0 and str(m.get("kind", "")) in ["everyone", ""]}


## Whether every player's PC needs this mod for it to do anything in the match. Not one that only changes
## what its owner sees or runs at the host, and not one that stays off online whatever anybody has.
static func is_needed(m: Dictionary) -> bool:
	return m.kind in ["everyone", ""] and m.asks != 3


## `theirs`: the lobby's mods, or null if they can't be read. `more`: how many it had no room to name.
##
## {state, word, speaks, rows, have, missing, other, off, free, extra, more}
## state: "none" no mods, "same" nothing to do, "load" only something to turn on, "get" something to
##   fetch, "unknown" the list can't be read
## word: a few words for a line in the list
## speaks: whether the page before joining has something to say
## rows: [{mod, state, have}] in the order in which they matter. state: "missing", "other", "off", "same", "free",
##   "extra". have: this PC's copy as in `mine`, {} if it isn't here
## have, missing, other, off, free, extra: the same mods, sorted by that. extra: what runs online only here,
##   whatever anybody answers
static func compare(theirs: Variant, mine: Dictionary, more := 0) -> Dictionary:
	var out := {"state": "unknown", "word": "Mods unknown", "speaks": true, "rows": [], "have": [], "missing": [], "other": [], "off": [], "free": [], "extra": [], "more": more}
	if not theirs is Array:
		return out
	var there := {}
	var sorted := {"missing": [], "other": [], "off": [], "same": [], "free": [], "extra": []}
	for m in theirs:
		there[m.id] = true
		var here = mine.get(m.id)
		var state := "missing"
		if not is_needed(m):
			state = "free"
		elif here != null and here.print != m.print:
			state = "other"
		elif here != null:
			state = "same" if here.on else "off"
		sorted[state].append({"mod": m, "state": state, "have": here if here != null else {}})
	for id in mine:
		if mine[id].runs_anyway and not mine[id].private and not there.has(id):
			sorted.extra.append({"mod": mine[id], "state": "extra", "have": mine[id]})
	# Mods are on there and not one of them can be named.
	if theirs.is_empty() and more > 0:
		return out
	for state in sorted:
		out.rows.append_array(sorted[state])
		out["have" if state == "same" else state] = sorted[state].map(func(r): return r.mod)
	out.state = "none" if theirs.is_empty() else "get" if not (out.missing.is_empty() and out.other.is_empty()) else "load" if not out.off.is_empty() else "same"
	out.word = _word(out)
	out.speaks = out.state in ["get", "load"] or not out.extra.is_empty() or more > 0
	return out


static func _word(fit: Dictionary) -> String:
	var parts := PackedStringArray()
	if not fit.missing.is_empty():
		parts.append("%d to get" % fit.missing.size())
	if not fit.other.is_empty():
		parts.append("%d other version%s" % [fit.other.size(), "" if fit.other.size() == 1 else "s"])
	if not fit.off.is_empty():
		parts.append("%d to turn on" % fit.off.size())
	if not parts.is_empty():
		return ", ".join(parts)
	if fit.state == "none":
		return "No mods"
	if fit.more > 0:
		return "You have those it names"
	if fit.have.is_empty():
		return "Nothing to get"
	return "You have it" if fit.have.size() == 1 else "You have all %d" % fit.have.size()


## "older" or "newer" if `mine` can be told to be that beside `theirs`, or "". Only numbers with dots:
## with anything else, nobody can say which comes first.
static func age(mine: String, theirs: String) -> String:
	var a := _numbers(mine)
	var b := _numbers(theirs)
	if a.is_empty() or b.is_empty():
		return ""
	for i in maxi(a.size(), b.size()):
		var one: int = a[i] if i < a.size() else 0
		var two: int = b[i] if i < b.size() else 0
		if one != two:
			return OLDER if one < two else NEWER
	return ""


static func _numbers(version: String) -> Array:
	var parts := version.strip_edges().trim_prefix("v").split(".")
	if version.length() > 24 or parts.size() > 5 or not Array(parts).all(func(p): return p.is_valid_int() and p.length() < 10 and not p[0] in "+-"):
		return []
	return Array(parts).map(func(p): return int(p))
