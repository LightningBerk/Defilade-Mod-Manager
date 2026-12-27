extends RefCounted
# dmm-lobby-mods-not-for-release
#
# Map codes and the maps a player keeps, as plain data. Knows neither the game nor a window.
# A code can come from anybody: a lobby, the clipboard, a file that was edited. So it is cut to letters and length
# here, and only then the game's own reader gets it.

const FILE := "user://dmm_multiplayer/maps.json"
const MOST_LETTERS := 40             # the longest code of the game has about 30
const MOST_TEXT := 4000              # of a pasted text, only this much is looked through
const MOST_KEPT := 60
const MOST_PLAYED := 12
const MOST_NAME := 32
const MOST_BYTES := 64 * 1024
const AFTER := ["same", "new", "saved"]

var kept: Array = []                 # [{code, name}], the newest first. name: the player's own, may be empty
var played: Array = []               # [{code}], the newest first
var after := "same"                  # the map for the next match in the same lobby, one of AFTER
var trouble := ""                    # why the file can't be written, for the player

var _file := FILE
var _locked := false                 # the file is there and can't be read: never write over it


## A code as the game writes it, or "" if the text holds none. Takes "CODE  W2-..." and whole sentences, too.
static func code_in(text: String) -> String:
	var rule := RegEx.create_from_string("(?<![0-9A-Z-])[WAD][1-3](?:U[SC]?)?(?:-[0-9A-Z]{1,12}){1,5}(?![0-9A-Z-])")
	var found := rule.search(text.left(MOST_TEXT).to_upper())
	if found == null or found.get_string().length() > MOST_LETTERS:
		return ""
	return found.get_string()


## The same for a value that has to be a code and nothing else, such as what a lobby says.
static func only_code(text) -> String:
	if not text is String or text.length() > MOST_LETTERS:
		return ""
	var code := code_in(text)
	return code if code == text.strip_edges().to_upper() else ""


## The code without its dice: two maps with the same one were made from the same settings.
static func recipe(code: String) -> String:
	return code.left(maxi(code.rfind("-"), 0))


static func clean_name(text) -> String:
	if not text is String:
		return ""
	var out := ""
	for letter in text.left(MOST_NAME * 4):
		var n: int = letter.unicode_at(0)
		# Control characters, invisible ones and those that turn the direction of writing
		if n < 32 or (n >= 0x7f and n < 0xa0) or n == 0xad or (n >= 0x200b and n <= 0x200f) or (n >= 0x2028 and n <= 0x202f) \
				or (n >= 0x2060 and n <= 0x206f) or n == 0xfeff or (n >= 0xe000 and n <= 0xf8ff) or n >= 0xe0000:
			continue
		out += letter
	return out.strip_edges().left(MOST_NAME).strip_edges()


func open(file := FILE) -> void:
	_file = file
	kept = []
	played = []
	after = "same"
	trouble = ""
	_locked = false
	if not FileAccess.file_exists(_file):
		return
	var from := FileAccess.open(_file, FileAccess.READ)
	if from == null or from.get_length() > MOST_BYTES:
		_locked = true
		trouble = "Your saved maps can't be read, so nothing new is saved."
		return
	var json := JSON.new()
	if json.parse(from.get_as_text()) != OK or not json.data is Dictionary:
		from.close()
		# Kept beside it, so that nothing a player saved is lost for good
		if DirAccess.rename_absolute(_file, _file + ".damaged") != OK:
			_locked = true
		trouble = "The file with your saved maps was damaged. It is kept as maps.json.damaged."
		return
	kept = _entries(json.data.get("kept"), MOST_KEPT)
	played = _entries(json.data.get("played"), MOST_PLAYED)
	if json.data.get("after") is String and json.data.after in AFTER:
		after = json.data.after


static func _entries(from, most: int) -> Array:
	var out := []
	var seen := {}
	if from is Array:
		for one in from.slice(0, most * 4):
			var code := only_code(one.get("code")) if one is Dictionary else ""
			if code == "" or seen.has(code) or out.size() >= most:
				continue
			seen[code] = true
			out.append({"code": code, "name": clean_name(one.get("name"))})
	return out


func has(code: String) -> bool:
	return _at(kept, code) >= 0


## False if there is no room or it can't be written. `trouble` says why.
func keep(code: String, name := "") -> bool:
	code = only_code(code)
	if code == "":
		return false
	var at := _at(kept, code)
	if at >= 0:
		kept[at].name = clean_name(name)
		return _write()
	if kept.size() >= MOST_KEPT:
		trouble = "There is room for %d saved maps. Take one out first." % MOST_KEPT
		return false
	kept.push_front({"code": code, "name": clean_name(name)})
	return _write()


func let_go(code: String) -> bool:
	var at := _at(kept, code)
	if at >= 0:
		kept.remove_at(at)
	return _write()


func was_played(code: String) -> void:
	code = only_code(code)
	if code == "" or (not played.is_empty() and played[0].code == code):
		return
	var at := _at(played, code)
	if at >= 0:
		played.remove_at(at)
	played.push_front({"code": code, "name": ""})
	played.resize(mini(played.size(), MOST_PLAYED))
	_write()


func set_after(how: String) -> void:
	if how in AFTER and how != after:
		after = how
		_write()


static func _at(list: Array, code: String) -> int:
	for n in list.size():
		if list[n].code == code:
			return n
	return -1


func _write() -> bool:
	if _locked:
		return false
	DirAccess.make_dir_recursive_absolute(_file.get_base_dir())
	var to := FileAccess.open(_file + ".new", FileAccess.WRITE)
	if to == null:
		trouble = "Your saved maps can't be written to the disk. They stay until you close the game."
		return false
	var fine := to.store_string(JSON.stringify({"version": 1, "kept": kept, "played": played, "after": after}, "\t"))
	to.flush()
	fine = fine and to.get_error() == OK
	to.close()
	if not fine or DirAccess.rename_absolute(_file + ".new", _file) != OK:
		trouble = "Your saved maps can't be written to the disk. They stay until you close the game."
		return false
	trouble = ""
	return true
