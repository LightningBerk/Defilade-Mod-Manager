extends RefCounted
# dmm-lobby-mods-not-for-release
#
# The player's saved set-ups, the one of their last match, and what they last wrote when opening a lobby. They are in one
# file of our own on this PC. A set-up is a few of a lobby's texts (rules.gd says which) and never holds a password or
# anything about people. Nothing in the file is trusted: a mod can write there, and it can be damaged.

const FILE := "user://dmm_multiplayer/setups.json"
const VERSION := 1
const MOST := 50
const MOST_NAME := 40
const MOST_BYTES := 1000000
const MARK := "dmm-match-1:"
const MOST_TEXT := 8000

var problem := ""                    # why nothing can be saved, "" if it can

var _rules
var _file := FILE
var _list := []                      # [{"name", "words"}], the newest first
var _last := {}
var _begin := {"title": "", "public": true}
var _text_size := 0                  # one of SIZES in window.gd


func setup(rules, file := FILE) -> void:
	_rules = rules
	_file = file
	_read()


## [{"name", "words", "says"}], the newest first.
func all() -> Array:
	return _list.map(func(one): return {"name": one.name, "words": one.words.duplicate(), "says": _rules.words_for(one.words)})


## The set-up of the last match, {} if there was none.
func last() -> Dictionary:
	return _last.duplicate()


## {"title", "public"} as last time.
func begin() -> Dictionary:
	return _begin.duplicate()


func set_begin(title: String, public: bool) -> void:
	var now := {"title": title.strip_edges().left(MOST_NAME), "public": public}
	if now != _begin:
		_begin = now
		_write()


func text_size() -> int:
	return _text_size


func set_text_size(n: int) -> void:
	_text_size = n
	_write()


func set_last(words: Dictionary) -> void:
	words = _rules.clean(words)
	if not words.is_empty() and words != _last:
		_last = words
		_write()


func has(name: String) -> bool:
	return _at(name) >= 0


## Under a name that is there already it takes that one's place. Gives back why it didn't work, or "".
func save(name: String, words: Dictionary) -> String:
	name = name.strip_edges().left(MOST_NAME)
	words = _rules.clean(words)
	if name == "":
		return "Give it a name first."
	if words.is_empty():
		return "There is nothing to save yet."
	var at := _at(name)
	if at < 0 and _list.size() >= MOST:
		return "You have %d saved set-ups. Delete one first." % MOST
	var before := _list.duplicate()
	if at >= 0:
		_list.remove_at(at)
	_list.push_front({"name": name, "words": words})
	var why := _write()
	if why != "":
		_list = before
	return why


func remove(name: String) -> String:
	var at := _at(name)
	if at < 0:
		return ""
	var was: Dictionary = _list[at]
	_list.remove_at(at)
	var why := _write()
	if why != "":
		_list.insert(at, was)
	return why


## For a message to a friend: what it is in words, and all of it behind a mark. "" if there is none of this name.
func as_text(name: String) -> String:
	var at := _at(name)
	if at < 0:
		return ""
	var one: Dictionary = _list[at]
	return "%s (%s) %s%s" % [one.name, _rules.words_for(one.words), MARK, Marshalls.utf8_to_base64(JSON.stringify({"n": one.name, "w": one.words}))]


## {"name", "words", "why"} from such a message, whatever stands around it. It comes from a stranger, so only texts
## that a lobby can have anyway get through, and nothing in it is opened or loaded.
func from_text(text: String) -> Dictionary:
	var out := {"name": "", "words": {}, "why": "This set-up is damaged. Ask for it once more."}
	if text.length() > MOST_TEXT:
		return out
	var found := RegEx.create_from_string(MARK + "([A-Za-z0-9+/]+={0,2})").search(text)
	if found == null or found.get_string(1).length() % 4 != 0:
		return out
	var json := JSON.new()
	if json.parse(Marshalls.base64_to_raw(found.get_string(1)).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return out
	out.words = _rules.clean(json.data.get("w"))
	if out.words.has("map"):
		out.name = str(json.data.get("n", "")).left(MOST_NAME)
		out.why = ""
	return out


## This name, or with a number behind it if it's taken.
func free_name(name: String) -> String:
	name = name.strip_edges().left(MOST_NAME - 4)
	if name == "":
		name = "From a friend"
	var out := name
	var n := 2
	while has(out):
		out = "%s %d" % [name, n]
		n += 1
	return out


func _at(name: String) -> int:
	name = name.strip_edges().to_lower()
	for i in _list.size():
		if _list[i].name.to_lower() == name:
			return i
	return -1


func _read() -> void:
	_list = []
	_last = {}
	problem = ""
	if not FileAccess.file_exists(_file):
		return
	var from := FileAccess.open(_file, FileAccess.READ)
	if from == null:
		problem = "Your saved set-ups can't be read (%s), so nothing is saved now." % error_string(FileAccess.get_open_error())
		return
	var text := from.get_as_text() if from.get_length() <= MOST_BYTES else ""
	from.close()
	var json := JSON.new()
	var got = json.data if json.parse(text) == OK else null
	if not got is Dictionary:
		# Kept beside it, so that nothing the player made is lost.
		DirAccess.rename_absolute(_file, _file + ".damaged")
		return
	if int(got.get("v", 0) if got.get("v") is float else 0) > VERSION:
		problem = "Your saved set-ups are from a newer version, so nothing is saved now."
	var list = got.get("list")
	for one in list if list is Array else []:
		if _list.size() < MOST and one is Dictionary and one.get("name") is String:
			var name: String = one.name.strip_edges().left(MOST_NAME)
			var words: Dictionary = _rules.clean(one.get("words"))
			if name != "" and not words.is_empty() and _at(name) < 0:
				_list.append({"name": name, "words": words})
	_last = _rules.clean(got.get("last"))
	if got.get("text") is float:
		_text_size = clampi(int(got.text), 0, 9)
	var begin_with = got.get("begin")
	if begin_with is Dictionary:
		if begin_with.get("title") is String:
			_begin.title = begin_with.title.strip_edges().left(MOST_NAME)
		if begin_with.get("public") is bool:
			_begin.public = begin_with.public


func _write() -> String:
	if problem != "":
		return problem
	if _rules.problem != "":
		return _rules.problem                 # it couldn't say what belongs in there, and we would write less than there was
	DirAccess.make_dir_recursive_absolute(_file.get_base_dir())
	var out := FileAccess.open(_file + ".tmp", FileAccess.WRITE)
	if out == null:
		return "This couldn't be saved: %s." % error_string(FileAccess.get_open_error())
	out.store_string(JSON.stringify({"v": VERSION, "list": _list, "last": _last, "begin": _begin, "text": _text_size}, "\t"))
	var well := out.get_error() == OK
	out.close()
	if not well or DirAccess.rename_absolute(_file + ".tmp", _file) != OK:
		return "This couldn't be saved. Is the disk full?"
	return ""
