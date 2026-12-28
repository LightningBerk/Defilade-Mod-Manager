extends RefCounted
# Whether the mod manager on this PC is known to be the newest one. It looks that up itself and leaves the answer in a
# file here (`fresh.rs`). Without a good answer, Modded Multiplayer and the question about mods rest, and `rest_page.gd`
# says why (the user's wish, December 2026). The game's own multiplayer has nothing to do with it.

const FILE := "manager.json"
const AGAIN := "again.json"
const EVERY_MS := 500
## Seconds that a check counts. The manager repeats it about every 20 minutes while it is open.
const COUNTS := 3600.0
## Seconds after the game's start, or after "Try again", in which no answer only means that it is on its way.
const WAIT := 35.0
const MOST_BYTES := 4096

## "ok", "old" (an update is out), "unsure" (the check got no answer), "off" (the player turned checks off), "changed"
## (our files aren't as the manager wrote them), "gone" (the manager says nothing), "checking".
var state := "checking"
var version := "0.0.0"
var newer := {}                      # {version, site: "nexus" or "github", button: whether the manager can install it, steps: whether its button shows how to do it}

var _api
var _print := "0000000000000000"
var _next := 0
var _asked := 0                      # when the player pressed "Try again", or this began


func setup(api) -> void:
	_api = api
	_asked = Time.get_ticks_msec()
	look()


func is_ok() -> bool:
	return state == "ok"


## Often. Reads the file twice a second at most.
func look() -> void:
	var now := Time.get_ticks_msec()
	if now < _next:
		return
	_next = now + EVERY_MS
	state = _read((now - _asked) / 1000.0)


func _read(since: float) -> String:
	var waits := since < WAIT
	var file := FileAccess.open(_api.resolve_path(FILE), FileAccess.READ)
	var json := JSON.new()
	if file == null or file.get_length() > MOST_BYTES or json.parse(file.get_as_text()) != OK or not json.data is Dictionary or json.data.get("format") != 1.0:
		return "checking" if waits else "gone"
	var said: Dictionary = json.data
	version = str(said.get("version", "")).left(24)
	_print = str(said.get("print", "")).left(16)
	newer = said.newer if said.get("newer") is Dictionary else {}
	# The manager takes this file away when it has seen it. If it doesn't, nobody is there.
	if FileAccess.file_exists(_api.resolve_path(AGAIN)):
		return "checking" if waits else "gone"
	var now := str(said.get("state", ""))
	match now:
		"ok":
			var age := Time.get_unix_time_from_system() - float(said.get("checked", 0))
			return "ok" if age < COUNTS and age > -300.0 else "gone"
		"checking":
			return "checking" if waits else "unsure"
		"old", "off", "changed":
			return now
	# A moment, so that somebody who pressed the button sees that something happened.
	return "checking" if since < 2.0 else "unsure"


## Asks the manager to look again.
func again() -> void:
	var file := FileAccess.open(_api.resolve_path(AGAIN), FileAccess.WRITE)
	if file != null:
		file.store_string("{}")
		file.close()
	_asked = Time.get_ticks_msec()
	_next = 0
	look()


## What the others in a lobby get to read. See `app_problem` in consent.gd.
func mark() -> String:
	return "%s %s %s" % [version, _print, state if state in ["ok", "old", "changed", "checking"] else "unsure"]


## In a few words, for where a whole page would be too much. "" if nothing is wrong.
func short() -> String:
	match state:
		"ok": return ""
		"old": return "An update of the mod manager is out. Update it first."
		"checking": return "The mod manager is checking for updates. One moment."
		"off": return "The mod manager's update check is turned off."
		"changed": return "The mod manager's files in the game were changed."
		"gone": return "The mod manager doesn't answer."
	return "The mod manager couldn't check for updates."


## For the page: {title, text, steps: [text], again: whether trying again can help}.
func told() -> Dictionary:
	match state:
		"ok":
			return {"title": "Your mod manager is up to date", "text": "Modded lobbies are open to you again.", "steps": [], "again": false}
		"old":
			var to := _shown(str(newer.get("version", "?")))
			var steps := ["Leave the lobby if you are in one, and close Defilade.",
				"In the mod manager, press \"Update to %s\" at the bottom right. It installs the new version and starts again." % to if newer.get("button") is bool and newer.button
						else "In the mod manager, press \"Update to %s\" at the bottom right. It shows you the steps." % to if newer.get("steps") is bool and newer.steps
						else "In the mod manager, look for \"Version %s of this manager is out\" and press the button beside it. It leads you to the download." % to,
				"Press Play in the new version."]
			return {"title": "Update the mod manager first", "text": "Version %s is out, and you have %s." % [to, _shown(version)], "steps": steps, "again": true}
		"checking":
			return {"title": "Checking for updates", "text": "The mod manager is looking whether it is the newest version. This takes a few seconds.", "steps": [], "again": false}
		"off":
			return {"title": "The update check is turned off", "text": "So nobody knows whether your mod manager is the newest version.",
				"steps": ["In the mod manager, open Options.", "Turn on \"Look for updates by itself\".", "Come back here. It takes a few seconds."], "again": true}
		"changed":
			return {"title": "The manager's files were changed", "text": "The files that the mod manager put into the game aren't the ones it came with.",
				"steps": ["Close Defilade.", "Press Play in the mod manager. It puts its own files back.", "If this comes back, download the mod manager again from its own page."], "again": false}
		"gone":
			return {"title": "The mod manager doesn't answer", "text": "It has to be open while you play, because it checks for updates.",
				"steps": ["Open the mod manager and leave it open.", "Then try again."], "again": true}
	return {"title": "The update check didn't get through", "text": "The mod manager couldn't find out whether it is the newest version.",
		"steps": ["Check your internet connection.", "If you use a firewall, allow the mod manager to go online.", "Then try again. The website can also be down for a while."], "again": true}


static func _shown(text: String) -> String:
	return text.left(24) if text.is_valid_filename() else "?"
