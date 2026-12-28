extends RefCounted
# What there is to say about each mod: from DefiladeSE, which runs them, and from the file that Defilade
# Mod Management leaves beside this script. Other mods can write to that file, so it is only ever shown.

const RULES := 1
const MOST := 400
# Our own helpers, until that file says which ones are there.
const HELPERS := ["dmm_live", "dmm_closing", "dmm_keys", "dmm_names", "dmm_numbers", "dmm_developer", "dmm_snapshots", "dmm_lobby", "dmm_inspector"]

var _se: Node
var _api
var _facts := {}
var _changed_at := -1
var _by_id := {}

func setup(se: Node, api) -> void:
	_se = se
	_api = api

# True if the manager has written something new.
func read() -> bool:
	var file: String = _api.resolve_path("facts.json")
	var at := FileAccess.get_modified_time(file) if FileAccess.file_exists(file) else 0
	if at == _changed_at:
		return false
	var json := JSON.new()
	if at != 0 and json.parse(FileAccess.get_file_as_string(file)) != OK:
		return false # It is being written. The next look finds it whole.
	_changed_at = at
	_facts = json.data if at != 0 and json.data is Dictionary and json.data.get("rules") == RULES else {}
	_by_id = {}
	for m in list_of(_facts, "mods").slice(0, MOST):
		# Of two copies, the one that is on counts, and then the one in the mods folder.
		if m is Dictionary and m.get("id") is String:
			var known = _by_id.get(m.id)
			if known == null or _rank(m) > _rank(known):
				_by_id[m.id] = m
	return true

static func _rank(m: Dictionary) -> int:
	return (2 if m.get("on") == true else 0) + (1 if m.get("active_folder") == true else 0)

static func list_of(from, key: String) -> Array:
	var found = from.get(key) if from is Dictionary else null
	return found if found is Array else []

static func part_of(from, key: String) -> Dictionary:
	var found = from.get(key) if from is Dictionary else null
	return found if found is Dictionary else {}

func is_told() -> bool:
	return not _facts.is_empty()

func told_at() -> int:
	return int(_facts.get("at", 0))

# Names of the mods that use a key, as far as the manager could read it.
func users_of(key: String) -> Array:
	return list_of(_facts.get("keys"), key)

# Every mod, those that DefiladeSE knows first, in the order in which they start.
func all() -> Array:
	var hidden := list_of(_facts, "helpers") if is_told() else HELPERS
	var out := []
	var place := 0
	for id in _se.mod_order:
		var record = _se.mods.get(id)
		if not record is Dictionary or id in hidden:
			continue
		var m := _entry(str(id), part_of(_by_id, str(id)), part_of(record, "manifest"))
		m.state = {"loaded": "running", "error": "failed"}.get(str(record.get("status")), "off")
		m.on = m.state != "off"
		m.known = true
		if m.on:
			place += 1
			m.place = place
		if m.state == "failed":
			m.merge(why(str(record.get("error", ""))), true)
		out.append(m)
	for id in _by_id:
		if not _se.mods.has(id) and not id in hidden:
			out.append(_entry(id, _by_id[id], {}))
	for m in out:
		m.places = place
		m.number = out.find(m) + 1
		m.warning = _warning(m)
	return out

func _entry(id: String, facts: Dictionary, manifest: Dictionary) -> Dictionary:
	# DefiladeSE fills in what a mod doesn't say, and the manager leaves it open.
	var say := func(key: String, filled: String) -> String:
		if not facts.is_empty():
			return str(facts.get(key, ""))
		var said := str(manifest.get(key, ""))
		return "" if said == filled else said
	var name_of := str(manifest.get("name", facts.get("name", id)))
	return {"id": id, "name": name_of if name_of.strip_edges() != "" else id, "version": say.call("version", "0.1.0"),
			"author": say.call("author", "Unknown"), "description": say.call("description", ""), "facts": facts,
			"state": "off", "on": false, "known": false, "place": 0, "short": "", "long": "", "help": ""}

# What a player should have a look at, in a few words, or "".
func _warning(m: Dictionary) -> String:
	if m.state == "failed":
		return m.short
	var problem = m.facts.get("problem")
	if problem is String and problem != "":
		return "Can't be read"
	if m.state != "running":
		return ""
	for clash in list_of(m.facts, "clashes"):
		if clash is Dictionary and clash.get("loud") == true and _runs(str(clash.get("with"))):
			return "Clashes with %s" % clash.get("name", "another mod")
	if is_partly(m.id):
		return "Part of it waits for the next start"
	return ""

func _runs(id: String) -> bool:
	return part_of(_se.mods, id).get("status") == "loaded"

# What DefiladeSE noted when a mod didn't start, for players: in few words, whole, and what helps.
func why(error: String) -> Dictionary:
	var last := error.get_slice(": ", error.get_slice_count(": ") - 1)
	if error.begins_with("Missing or inactive dependency"):
		var needed := part_of(_se.mods, last)
		var facts := part_of(_by_id, last)
		var called := str(part_of(needed, "manifest").get("name", facts.get("name", last)))
		var there := not needed.is_empty() or not facts.is_empty()
		return {"short": "Didn't start: needs %s" % called, "needs": last,
				"long": "It didn't start, because it needs %s, which %s." % [called, "isn't running" if there else "isn't installed"],
				"help": "Turn on %s first. Then turn this one on again." % called if there else \
						"Add %s in the mod manager. Then turn this one on again. Defilade can stay open." % called}
	if error.begins_with("Failed to mount pack"):
		return {"short": "Didn't start: a file is damaged", "long": "It didn't start, because its file %s can't be opened." % last,
				"help": "Download the mod again."}
	if error.begins_with("Failed to compile "):
		return {"short": "Didn't start: a script can't be read",
				"long": "It didn't start, because its script %s can't be read." % error.trim_prefix("Failed to compile "),
				"help": "A restart won't change that. Look for a newer version of the mod."}
	return {"short": "Didn't start", "long": "It didn't start.", "help": error if error != "" else "DefiladeSE didn't say why."}

# --- Turning on and off ---

# The helper that loads mods into the running game and takes them out, or null.
func _live():
	var live = part_of(_se.mods, "dmm_live").get("instance")
	return live if is_instance_valid(live) and live.has_method("turn") else null

func is_partly(id: String) -> bool:
	var live = _live()
	return live != null and live.is_partly(id)

# Why no mod can be turned on or off right now, or "".
func why_not_now() -> String:
	var live = _live()
	return live.why_not_now() if live != null else "The helper \"Load now\" isn't running. Switch it on in the F9 menu to turn mods on and off here."

# Why this one can't, or "".
func why_not(m: Dictionary) -> String:
	if not m.known:
		return "Turn it on in the mod manager's window. Defilade can stay open."
	return why_not_now()

# Returns why it didn't work, or "".
func turn(m: Dictionary, on: bool) -> String:
	var no := why_not(m)
	return no if no != "" else await _live().turn(m.id, on)

# What the check of its files found that the player hasn't accepted in the manager yet.
func not_accepted(m: Dictionary) -> Array:
	var check := part_of(m.facts, "check")
	if check.is_empty() or check.get("accepted") == true:
		return []
	return list_of(check, "found").filter(func(f): return f is Dictionary and f.get("asks") == true)

func in_battle() -> bool:
	return _api.is_in_match()

func in_lobby() -> bool:
	var live = _live()
	return live != null and live.has_method("_in_lobby") and live._changed() == "" and live._in_lobby()

# --- Settings ---

# Those that a running mod has registered.
func settings(id: String) -> Array:
	return list_of(_se.registered_settings, id).filter(func(s): return s is Dictionary and s.get("key") is String)

func value_of(id: String, spec: Dictionary):
	return _se.get_setting(id, spec.key, spec.get("default"))

func put(id: String, key: String, value) -> void:
	_se.set_setting(id, key, value)

# --- The list as text ---

# In the form that the manager's window reads, so a friend can paste it there.
func as_text() -> String:
	var clean := func(text, most: int) -> String:
		var one := str(text).replace("|", "/").replace("`", "'").replace("\"", "'").replace("\n", " ").left(most).strip_edges()
		return one if one != "" else "?"
	var lines := []
	for m in all():
		if m.on:
			var page = m.facts.get("page")
			lines.append("%d. %s | %s | %s | %s" % [lines.size() + 1, clean.call(m.name, 80), clean.call(m.version, 80), clean.call(m.id, 100),
					"nexusmods.com/defilade/mods/%d" % int(page) if page is float else "no link"])
	var count := "1 mod" if lines.size() == 1 else "%d mods" % lines.size()
	return "```\nDefilade mod list \"My mods\": %s, in load order\nNeeds DefiladeSE %s: nexusmods.com/defilade/mods/3\n%s\nTo use it, copy all of this and choose Preset, Paste a list in Defilade Mod Management (nexusmods.com/defilade/mods/208)\n```" % [
			count, clean.call(_se.get("SE_VERSION"), 20), "\n".join(lines)]
