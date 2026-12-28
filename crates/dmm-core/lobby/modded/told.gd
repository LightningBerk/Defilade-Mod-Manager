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
const SEATS := "seats"               # the game's own text: who sits where, "seat:Steam number,..."

const MOST_BYTES := 7000             # Steam takes 8,192 for one value
const MOST_READ := 8192
const MOST_MODS := 200
const MOST_COUNT := 9999
const NAME := 60
const SHORT_NAME := 24
const FIELDS := 7
const LARGE := "[\\[,:]\\s*+-?[0-9.]*(?:[0-9]{16}|[0-9.][eE])"
const QUOTED := "\"(?:[^\"\\\\]++|\\\\.)*+\""
const ADDRESS := "(?i)://|www\\.|discord\\.|\\bdot\\s?com\\b|[a-z0-9-]\\.(com|net|org|gg|io|ru|cn|me|tv|xyz|info|shop|store|top|site|online|link|app|dev|co|cc|to|ly|gl|be)(?![a-z0-9])"

var rules                            # consent.gd: what a good mod and plain text are

var _address := RegEx.create_from_string(ADDRESS)
var _large := RegEx.create_from_string(LARGE)
var _quoted := RegEx.create_from_string(QUOTED)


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
	if less >= 1 and name.length() > SHORT_NAME:
		name = name.left(SHORT_NAME - 1).strip_edges() + "…"
	if less >= 4 or (less >= 3 and not needs(m)):
		name = ""
	return [m.id, name, m.version if less < 2 else "", m.print, m.kind, m.asks, m.page]


static func _joined(entries: Array, more: int) -> String:
	return "[" + ",".join(PackedStringArray(entries + [str(mini(more, MOST_COUNT))] if more > 0 else entries)) + "]"


static func _size(entries: Array) -> int:
	return ",".join(PackedStringArray(entries)).to_utf8_buffer().size() + 8


# --- Reading ----------------------------------------------------------------------------------

## What a lobby says about its mods. `get_text`: key -> text. The worst that fits into a lobby takes about 4 ms, so keep the
## result while the texts stay the same.
##   ok      it says something about its mods in a way that we understand
##   newer   it was made with a newer version of this format. Its list isn't read then
##   mods    [{id, name, version, print, kind, asks, page, hint}], as consent.gd has them
##   more    how many `mods` doesn't have: there was no room for them, or their entries made no sense
##   bad     how many of those made no sense
##   count   how many mods in all
##   loader  the version of DefiladeSE there
##   by      the Steam number of the player whose mods these are, 0 if it isn't said
##   left    others sit in the lobby and that player doesn't. Nobody outside can see who owns it, so this is the only sign
##           there that the list is an old one
func read(get_text: Callable) -> Dictionary:
	var found := {"ok": false, "newer": false, "mods": [], "more": 0, "bad": 0, "count": 0, "loader": "", "by": 0, "left": false}
	var texts := {}
	for key in KEYS:
		texts[key] = str(get_text.call(key))
	var version: String = texts[FORMAT].get_slice(".", 0)
	if texts[FORMAT].length() > 16 or not version.is_valid_int() or int(version) < 1:
		return found
	found.count = clampi(_number(texts[COUNT], 5), 0, MOST_COUNT)
	found.loader = rules.plain(texts[LOADER], 16)
	found.by = maxi(_number(texts[BY], 19), 0)
	found.left = found.by != 0 and _sits_not(str(get_text.call(SEATS)), found.by)
	if int(version) > int(VERSION):
		found.newer = true
		return found
	var json := JSON.new()
	if not _is_quiet(texts[MODS]) or json.parse(texts[MODS]) != OK or not json.data is Array:
		return found
	found.ok = true
	var list: Array = json.data
	if not list.is_empty() and list.back() is float:
		found.more = int(clampf(list.pop_back(), 0, MOST_COUNT))
	if list.size() > MOST_MODS:
		found.more = mini(found.more + list.size() - MOST_MODS, MOST_COUNT)
		list.resize(MOST_MODS)
	var ids := {}
	for entry in list:
		var m := mod_from(entry)
		if m.is_empty() or ids.has(m.id):
			found.bad += 1
			continue
		ids[m.id] = true
		found.mods.append(m)
	# It may say any number. It never counts fewer than it names. Whoever compares only looks at `more`, so it has to have
	# everything that nobody can check, or a list that can't be read would look like one that asks for nothing.
	found.count = maxi(found.count, found.mods.size() + found.more + found.bad)
	found.more = found.count - found.mods.size()
	# Nothing to compare, or a lobby with nothing but nonsense would be one of which the player has everything.
	found.ok = found.count == 0 or not found.mods.is_empty()
	return found


static func _sits_not(seats: String, who: int) -> bool:
	var others := false
	for part in seats.left(MOST_READ).split(",", false, 64):
		var id := part.get_slice(":", 1)
		if id == str(who):
			return false
		others = others or (id != "0" and id.length() == 17 and id.is_valid_int())
	return others


static func _number(text: String, most: int) -> int:
	return int(text) if text.length() <= most and text.is_valid_int() else 0


# Godot writes a line into the log for each letter 0 and for each number that is far too large, and a lobby could hold a
# thousand of them. Our own lists have neither.
func _is_quiet(text: String) -> bool:
	if text.length() > MOST_READ or not text.begins_with("[") or "\\u0000" in text:
		return false
	return _large.search(text) == null or _large.search(_quoted.sub(text, "0", true)) == null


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
	var out: Dictionary = {"ok": true, "newer": false, "mods": [], "more": 0, "bad": 0, "count": 0, "loader": "", "by": 0, "left": false}.merged(found, true)
	if not out.mods is Array:
		out.mods = []
	out.count = maxi(out.count, out.mods.size() + maxi(out.more, out.bad))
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
	if found.mods.is_empty() and found.count > 0:
		return "The host lists %s, but the list can't be read." % ("1 mod" if found.count == 1 else "%d mods" % found.count)
	if not found.ok:
		return "This lobby doesn't say which mods it has."
	var missing: int = found.count - found.mods.size()
	return "" if missing <= 0 else "1 more mod isn't named here." if missing == 1 else "%d more mods aren't named here." % missing


## The same for the list and the page before joining, where nobody can see who owns a lobby. "" if there is nothing to say.
func gone(found: Dictionary) -> String:
	return "The player who listed these mods isn't on a seat there any more, so they may be off by now." \
		if found.get("left") == true and found.get("count", 0) > 0 else ""


## For the room, where the owner is known: Steam can make somebody the owner who doesn't have the manager. Nobody
## else may write into the lobby then, so the list stays the one of whoever had it before. "" if it's the owner's.
func stale(found: Dictionary, owner_number: int) -> String:
	return "This list is from the last host. The new one doesn't have Defilade Mod Management, so their mods aren't known." \
		if found.ok and found.by != 0 and owner_number != 0 and found.by != owner_number else ""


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
		var lobby: int = line.number()
		# Whoever searches in the moment a lobby opens would find it without its mods, so a new one doesn't wait.
		if _marks.is_empty() or (now < _next and lobby == _in):
			return
		_next = now + EVERY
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
