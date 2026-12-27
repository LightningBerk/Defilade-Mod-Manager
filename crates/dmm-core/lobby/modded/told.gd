extends RefCounted
# dmm-lobby-mods-not-for-release
#
# What a modded lobby tells players about its mods before they join: written by its owner, read by the
# server browser. Knows neither Steam nor the game nor a window. docs/modded-lobby-data.md has the format.
#
# Anybody can write a lobby like ours. So everything that is read here is a claim by a stranger: it is
# checked, cut and only ever shown in plain labels. Nothing is loaded, opened or downloaded because of it.

const VERSION := "1"
const FORMAT := "mm"
const MODS := "mm_mods"
const COUNT := "mm_n"
const LOADER := "mm_se"
const BY := "mm_by"
const KEYS := [FORMAT, MODS, COUNT, LOADER, BY]

const MOST_BYTES := 7000             # Steam takes 8,192 for one value
const MOST_READ := 8192
const MOST_MODS := 200
const MOST_COUNT := 9999
const NAME := 60
const SHORT_NAME := 24
const FIELDS := 7
const ADDRESS := "(?i)://|www\\.|discord\\.|\\bdot\\s?com\\b|[a-z0-9-]\\.(com|net|org|gg|io|ru|cn|me|tv|xyz|info|shop|store|top|site|online|link|app|dev|co|cc|to|ly|gl|be)(?![a-z0-9])"

var rules                            # consent.gd: what a good mod and plain text are

var _address := RegEx.create_from_string(ADDRESS)


func _init(consent: GDScript) -> void:
	rules = consent


# --- Writing ----------------------------------------------------------------------------------

## What the lobby's owner writes, key -> text. `mods` are those that run here, in load order, without the
## ones that the player keeps to themselves: nobody is told of those, not even that there are any.
func marks(mods: Array, loader := "", by := 0) -> Dictionary:
	return {FORMAT: VERSION, MODS: pack(mods), COUNT: str(mini(mods.size(), MOST_COUNT)), LOADER: rules.plain(loader, 16), BY: str(by)}


## If the list gets too long, names are cut, then versions go, then the names of mods that joining
## players don't need, then all names. After that mods go, those that nobody needs first. The number at the end says how many.
func pack(mods: Array) -> String:
	var good := mods.filter(rules.can_show)
	var entries := []
	for less in 5:
		entries = good.map(func(m): return JSON.stringify(_entry(m, less)))
		if good.size() <= MOST_MODS and _size(entries) <= MOST_BYTES:
			return _joined(entries, mods.size() - good.size())
	var room := MOST_BYTES - 8       # for the brackets and the number
	var some := 0
	var kept := {}
	for needed in [true, false]:
		for n in good.size():
			var size: int = entries[n].to_utf8_buffer().size() + 1
			if needs(good[n]) == needed and size <= room and some < MOST_MODS:
				room -= size
				some += 1
				kept[n] = true
	var out := range(good.size()).filter(func(n): return kept.has(n)).map(func(n): return entries[n])
	return _joined(out, mods.size() - out.size())


func _entry(m: Dictionary, less: int) -> Array:
	var name := str(m.get("name", ""))
	if less >= 1:
		name = name.left(SHORT_NAME)
	if less >= 4 or (less >= 3 and not needs(m)):
		name = ""
	return [m.id, name, m.version if less < 2 else "", m.print, m.kind, m.asks, m.page]


static func _joined(entries: Array, more: int) -> String:
	return "[" + ",".join(PackedStringArray(entries + [str(mini(more, MOST_COUNT))] if more > 0 else entries)) + "]"


static func _size(entries: Array) -> int:
	return ",".join(PackedStringArray(entries)).to_utf8_buffer().size() + 8


# --- Reading ----------------------------------------------------------------------------------

## All of a lobby at once. `get_text`: key -> text. The browser uses a Shelf instead, which takes its time.
##   ok      it says something about its mods in a way that we understand
##   newer   it was made with a newer version of this format. Its list isn't read then
##   mods    [{id, name, version, print, kind, asks, page, hint}], as consent.gd has them
##   more    how many the list doesn't name, for want of room
##   bad     how many entries made no sense and were left out
##   count   how many mods in all
##   loader  the version of DefiladeSE there
##   by      the Steam number of the player whose mods these are, 0 if it isn't said
func read(get_text: Callable) -> Dictionary:
	var reading := Reading.new(self, _texts(get_text))
	while not reading.step():
		pass
	return reading.found


static func _texts(get_text: Callable) -> Array:
	return KEYS.map(func(key): return str(get_text.call(key)))


# A lobby that is being read, one mod at a time.
class Reading:
	var texts: Array
	var found := {"ok": false, "newer": false, "mods": [], "more": 0, "bad": 0, "count": 0, "loader": "", "by": 0}
	var _told
	var _list := []
	var _at := -1
	var _ids := {}

	func _init(told, what: Array) -> void:
		_told = told
		texts = what

	## True when there is nothing left to do.
	func step() -> bool:
		if _at < 0:
			_at = 0
			_begin()
		elif _at < _list.size():
			_take(_list[_at])
			_at += 1
		if _at < _list.size():
			return false
		_list = []
		# It may say any number. It never counts fewer than it names.
		found.count = maxi(found.count, found.mods.size() + found.more + found.bad)
		return true

	func _begin() -> void:
		var version: String = texts[0].get_slice(".", 0)
		if texts[0].length() > 16 or not version.is_valid_int() or int(version) < 1:
			return
		found.count = clampi(int(texts[2]), 0, MOST_COUNT) if texts[2].length() < 6 and texts[2].is_valid_int() else 0
		found.loader = _told.rules.plain(texts[3], 16)
		found.by = int(texts[4]) if texts[4].length() < 20 and texts[4].is_valid_int() and not texts[4].begins_with("-") else 0
		if int(version) > int(VERSION):
			found.newer = true
			return
		var json := JSON.new()
		# Godot writes a line into the log for each letter 0, and a lobby could hold a thousand.
		if texts[1].length() > MOST_READ or not texts[1].begins_with("[") or "\\u0000" in texts[1] or json.parse(texts[1]) != OK or not json.data is Array:
			return
		found.ok = true
		_list = json.data
		if not _list.is_empty() and _list.back() is float:
			found.more = int(clampf(_list.pop_back(), 0, MOST_COUNT))
		if _list.size() > MOST_MODS:
			found.more = mini(found.more + _list.size() - MOST_MODS, MOST_COUNT)
			_list.resize(MOST_MODS)

	func _take(entry: Variant) -> void:
		var m: Dictionary = _told.mod_from(entry)
		if m.is_empty() or _ids.has(m.id):
			found.bad += 1
			return
		_ids[m.id] = true
		found.mods.append(m)


## One mod of a list, or {} if it makes no sense. A newer version may put more behind it.
func mod_from(x: Variant) -> Dictionary:
	if not x is Array or x.size() < FIELDS or not range(5).all(func(i): return x[i] is String) or not x[5] is float or not x[6] is float:
		return {}
	# Before anything looks at each letter: ids can be long, and there can be many.
	if x[0].length() > 100 or x[3].length() != 12:
		return {}
	var m := {"id": x[0], "name": _name(x[1], x[0]), "version": rules.plain(x[2], 24), "print": x[3], "kind": x[4] if x[4] in rules.KINDS else "",
		"asks": int(clampf(x[5], 0, 3)), "page": int(clampf(x[6], 0, 1e7)), "hint": ""}
	return m if rules.can_show(m) else {}


# A list of mods in a public browser is a good place for advertising. Such a name isn't shown.
func _name(text: String, id: String) -> String:
	for name in [rules.plain(text, NAME), rules.plain(id, NAME)]:
		if name != "" and _address.search(name) == null:
			return name
	return "Mod without a name"


## What somebody else put together, with everything in it that `read` gives.
func whole(found: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": true, "newer": false, "mods": [], "more": 0, "bad": 0, "count": 0, "loader": "", "by": 0}.merged(found, true)
	if not out.mods is Array:
		out.mods = []
	out.count = maxi(out.count, out.mods.size() + out.more + out.bad)
	return out


# --- Saying -----------------------------------------------------------------------------------

## Whether players who join need this mod too, as far as anybody knows.
static func needs(m: Dictionary) -> bool:
	return m.kind == "everyone" or m.kind == ""


static func kind_words(m: Dictionary) -> String:
	match m.kind:
		"visual": return "Only changes how things look"
		"host": return "Only the host needs it"
		"everyone": return "Everyone needs it"
		"reload": return "Stays off for now"
		"never": return "Not made for online" if m.asks in [0, 3] else "Stays off online"
	return "Not tested online"


## One line for the browser, with at most `most` names. Those that everybody needs come first.
func line(found: Dictionary, most := 3) -> String:
	var names: Array = found.mods.filter(needs) + found.mods.filter(func(m): return not needs(m))
	names = names.slice(0, most).map(func(m): return m.name)
	var rest: int = found.count - names.size()
	if names.is_empty():
		return "No mods listed" if rest <= 0 else "1 mod" if rest == 1 else "%d mods" % rest
	if rest > 0:
		return "%s and %d more" % [", ".join(PackedStringArray(names)), rest]
	var last: String = names.pop_back()
	return last if names.is_empty() else "%s and %s" % [", ".join(PackedStringArray(names)), last]


## Why the list isn't whole, in words for the player, or "".
func gaps(found: Dictionary) -> String:
	if found.newer:
		return "This lobby was made with a newer version of Defilade Mod Management. Update yours to see its mods here."
	if not found.ok:
		return "This lobby doesn't say which mods it has."
	var missing: int = found.count - found.mods.size()
	return "" if missing <= 0 else "1 more mod isn't named here." if missing == 1 else "%d more mods aren't named here." % missing


## For the room, where the owner is known: Steam can make somebody the owner who doesn't have the manager. Nobody
## else may write into the lobby then, so the list stays the one of whoever had it before. "" if it's the owner's.
func stale(found: Dictionary, owner_number: int) -> String:
	return "This list is from the last host. The new one doesn't have Defilade Mod Management, so their mods aren't known." \
		if found.ok and found.by != 0 and owner_number != 0 and found.by != owner_number else ""


# --- For the browser --------------------------------------------------------------------------

## Reads many lobbies a little at a time, so that no list from strangers can make the menu stutter,
## and each only again when it says something else.
##   for id in list: shelf.want(id, func(key): return link.lobby_data(id, key))
##   shelf.keep(list)
##   every frame: if shelf.tick(): draw again
class Shelf:
	var _told
	var _done := {}                  # lobby -> Reading
	var _waiting := {}

	func _init(told) -> void:
		_told = told

	func want(lobby: int, get_text: Callable) -> void:
		var texts: Array = _told._texts(get_text)
		if _waiting.has(lobby) and _waiting[lobby].texts == texts:
			return
		_waiting.erase(lobby)
		if not _done.has(lobby) or _done[lobby].texts != texts:
			_waiting[lobby] = Reading.new(_told, texts)

	## What isn't in the list any more is forgotten.
	func keep(lobbies: Array) -> void:
		for shelf in [_done, _waiting]:
			for lobby in shelf.keys():
				if not lobbies.has(lobby):
					shelf.erase(lobby)

	## True if another lobby has been read.
	func tick(ms := 2.0) -> bool:
		var until := Time.get_ticks_usec() + int(ms * 1000)
		var news := false
		while not _waiting.is_empty():
			var lobby: int = _waiting.keys()[0]
			while not _waiting[lobby].step():
				if Time.get_ticks_usec() >= until:
					return news
			_done[lobby] = _waiting[lobby]
			_waiting.erase(lobby)
			news = true
			if Time.get_ticks_usec() >= until:
				break
		return news

	## What `read` gives, or {} while it hasn't been read yet. What it said before counts until then.
	func of(lobby: int) -> Dictionary:
		return _done[lobby].found if _done.has(lobby) else {}


# --- For the lobby's owner --------------------------------------------------------------------

## Keeps what the lobby says right while mods come and go and when Steam makes somebody else its owner.
## `line` is line.gd. Of it only number(), owner_number(), me(), data(key) and put(key, text) are used.
class Teller:
	const CALM := 1.0                # several mods are often turned on one after the other
	const EVERY := 0.5
	const AGAIN := 5.0               # Steam may take that long to give back what was written

	var _told
	var _marks := {}
	var _since := -1.0
	var _next := 0.0
	var _in := 0
	var _written := {}               # key -> when

	func _init(told) -> void:
		_told = told

	## Again whenever they change. Without the mods that the player keeps to themselves.
	func set_mods(mods: Array, loader := "") -> void:
		var now: Dictionary = _told.marks(mods, loader, int(_marks.get(BY, "0")))
		if now != _marks:
			_marks = now
			_since = -1.0
			_written = {}

	func tick(now: float, line) -> void:
		if _since < 0:
			_since = now
		if now < _next or _marks.is_empty():
			return
		_next = now + EVERY
		var lobby: int = line.number()
		if lobby == 0 or line.owner_number() != line.me():
			_in = 0
			return
		# Nobody has read a new lobby yet, so there is nothing to wait for.
		if lobby == _in and now - _since < CALM:
			return
		if lobby != _in:
			_written = {}
		_in = lobby
		_marks[BY] = str(line.me())
		for key in _marks:
			if line.data(key) != _marks[key] and now - _written.get(key, -AGAIN) >= AGAIN:
				_written[key] = now
				line.put(key, _marks[key])
