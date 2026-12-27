extends RefCounted
# dmm-lobby-mods-not-for-release
#
# Asks Steam for the modded lobbies, through the game's own line to it. The game lets searches wait for each other by the
# name of who asks, so ours never takes the place of the game's own. Reading what a hundred strangers wrote
# takes a while, so it goes on for a moment in each frame and tells when it is done.
# It reads only. Nothing here joins, opens or changes a lobby.

signal found(rows: Array)            # the whole list, each time it is read
signal failed(why: String)           # the list from before stays right

const WHO := "dmm_modded"            # our name in the queue of searches
const LABEL := "dmm_modded"
const WORLDWIDE := 3
const NEEDS := {
	"core/net_lobby.gd": ["link"],
	"core/steam_link.gd": ["on", "ask_lobbies", "lobby_data", "member_count"],
	"core/build_stamp.gd": ["label"],
}
# Only for more to tell. The list works without them.
const NICE := {"core/lobby_door.gd": ["listed_lock", "listed_out"], "core/steam_link.gd": ["answers_lost"]}
const CHANGED := "This version of Defilade changed how lobbies are found, so there is no list until Modded Multiplayer is updated."
const NO_ANSWER := "Steam didn't answer. Refresh to try again."
const CUT_OFF := "Steam isn't connected. Check your internet connection, or go online in Steam if it is in offline mode."
const BUDGET_US := 2000              # reading takes at most so long in a frame
const FIRST_US := 8000               # and so long while there is no list to look at yet

var searching := false
var asked_at := 0                    # milliseconds, for "Steam takes its time"

var _hub
var _rules
var _words := {}                     # part -> its panel with `words_of`, or null
var _told
var _compare
var _to_read: Array = []
var _first := true
var _rows: Array = []
var _number := 0                     # of the search, so that an answer to an older one is thrown away
var _mine := {}
var _gone = null                     # what an update of the game took away, looked up at the first search
var _build := ""
var _door
var _has := {}
var _known := {}                     # lobby -> [text of its mods, what told.gd read]: most lists stay the same from look to look


func setup(hub, rules) -> void:
	_hub = hub
	_rules = rules
	for name in ["settings", "maps"]:
		var panel = hub.panel(name)
		_words[name] = panel if panel.has_method("words_of") else null
	var told = hub.told
	_told = told if is_instance_valid(told) and told.has_method("read") else null
	var compare = hub.part("compare")
	_compare = compare if compare is Script and _can(compare, "compare") else null


## What an update of the game took away. With anything in it there is no list.
func missing() -> Array:
	return _hub.line.missing(NEEDS)


## Whether Steam runs here but has no connection. An empty answer doesn't tell that from no lobbies. If the question itself
## is gone, we believe in a connection, because this may only keep somebody from hosting when it is certain.
func is_cut_off() -> bool:
	var link = _link()
	var steam = link.get("api") if link != null else null
	return is_instance_valid(steam) and steam.has_method("loggedOn") and steam.loggedOn() == false


## Asks once. Without effect while an earlier search is under way. `mine` are our own mods, as compare.gd takes them.
func look(mine: Dictionary) -> void:
	if searching:
		return
	var link = _link()
	if link == null:
		failed.emit(_hub.line.why_not())
		return
	if _gone == null:
		_gone = missing()
		if not _gone.is_empty():
			push_warning("The list of modded lobbies needs: " + ", ".join(PackedStringArray(_gone)))
	if not _gone.is_empty():
		failed.emit(CHANGED)
		return
	if is_cut_off():
		failed.emit(CUT_OFF)
		return
	searching = true
	_mine = mine
	asked_at = Time.get_ticks_msec()
	_number += 1
	_prepare(link)
	var lost: int = int(link.answers_lost) if _has.answers_lost else 0
	link.ask_lobbies(WHO, [["str", "game", LABEL], ["dist", WORLDWIDE], ["count", _rules.MOST]], _on_answer.bind(_number, lost))


## Forgets a search that is under way, when the page closes.
func stop() -> void:
	_first = true
	_number += 1
	searching = false
	_to_read = []


func _on_answer(ids: Array, number: int, lost: int) -> void:
	if number != _number:
		return
	var link = _link()
	if ids.is_empty() and is_cut_off():
		searching = false
		failed.emit(CUT_OFF)
		return
	# The game gives an empty list, too, when Steam said nothing. That is something else than no lobbies.
	if link == null or (ids.is_empty() and _has.answers_lost and int(link.answers_lost) > lost):
		searching = false
		failed.emit(NO_ANSWER if link != null else _hub.line.why_not())
		return
	_rows = []
	_to_read = ids.slice(0, _rules.MOST)
	if _to_read.is_empty():
		_done()


## Each frame while the page is open.
func tick() -> void:
	if _to_read.is_empty():
		return
	var link = _link()
	if link == null:
		stop()
		failed.emit(_hub.line.why_not())
		return
	var until := Time.get_ticks_usec() + (FIRST_US if _first else BUDGET_US)
	while not _to_read.is_empty() and Time.get_ticks_usec() < until:
		var r := _row(link, int(_to_read.pop_back()))
		_compare_one(r, _mine)
		_rows.append(r)
	if _to_read.is_empty():
		_done()


func _done() -> void:
	searching = false
	_first = false
	# Lists of lobbies that are gone needn't be remembered.
	var here := {}
	for r in _rows:
		if _known.has(r.id):
			here[r.id] = _known[r.id]
	_known = here
	found.emit(_rows)


func _row(link, id: int) -> Dictionary:
	var get := text_of(id)
	var texts := {"title": get.call("mm_title"), "host": get.call("host"), "state": get.call("state"), "places": get.call("places")}
	for part in _words:
		if _words[part] != null:
			var said = _words[part].words_of(get)
			if said is Dictionary:
				texts.merge(said)
	var seen := {"people": link.member_count(id), "same_game": get.call("build") == _build, "newer": str(get.call("mm")).get_slice(".", 0) not in ["", "1"]}
	if _has.listed_lock:
		seen.locked = _door.listed_lock(link, id) == true
	if _has.listed_out:
		seen.removed = _door.listed_out(link, id) == true
	var mods := _mods(id, get)
	seen.found = mods
	if mods.get("ok", false):
		# Entries that make no sense are left out there. They count as mods that aren't named, or a lobby would seem to need less than it does.
		seen.merge({"mods": mods.mods, "more": maxi(mods.get("more", 0), mods.get("count", 0) - mods.mods.size()), "count": mods.get("count", 0), "loader": mods.get("loader", "")})
	elif mods.has("count"):
		seen.count = mods.count
	return _rules.row(id, texts, seen)


## What a lobby says under a key, for the parts that read the game's own words in it.
func text_of(id: int) -> Callable:
	return func(key: String) -> String:
		var link = _link()
		return str(link.lobby_data(id, key)) if link != null else ""


func _mods(id: int, get: Callable) -> Dictionary:
	if _told == null:
		return {}
	var raw: String = get.call("mm_mods") + "|" + get.call("mm_n") + "|" + get.call("mm_se") + "|" + get.call("mm")
	var before: Array = _known.get(id, ["", {}])
	if before[0] == raw:
		return before[1]
	var read = _told.read(get)
	var out: Dictionary = read if read is Dictionary else {}
	_known[id] = [raw, out]
	return out


## Works out anew how each lobby's mods fit ours, for when ours have changed.
func compare_all(rows: Array, mine: Dictionary) -> void:
	_mine = mine
	for r in rows:
		_compare_one(r, mine)


func _compare_one(r: Dictionary, mine: Dictionary) -> void:
	r.fit = {}
	if _compare != null:
		var said = _compare.compare(r.mods, mine, r.more)
		if said is Dictionary:
			r.fit = said


# --- The game's line to Steam ----------------------------------------------------------------------

func _link():
	# line.gd looks for the game's lobby now and then. Whoever opens the page before that needn't wait for it.
	if not _hub.line.find():
		return null
	var lb = _hub.line.raw()
	if not is_instance_valid(lb) or not is_instance_valid(lb.get("link")) or lb.link.on != true:
		return null
	return lb.link


# What can be told besides, looked up once a search: a missing name only costs that one thing.
func _prepare(link) -> void:
	_door = _hub.line.script_of("core/lobby_door.gd")
	for name in NICE["core/lobby_door.gd"]:
		_has[name] = _door is Script and _can(_door, name)
	_has.answers_lost = "answers_lost" in link
	var stamp = _hub.line.script_of("core/build_stamp.gd")
	_build = str(stamp.label()) if stamp is Script else ""


static func _can(script: Script, name: String) -> bool:
	return script.get_script_method_list().any(func(m): return m.name == name)
