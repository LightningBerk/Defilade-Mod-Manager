extends Node
# Modded Multiplayer's lobbies, through the game's own lobby. One of ours is an ordinary lobby of the game that carries
# another label, so neither list shows the other's. Everything else stays the game's: who gets in, seats, settings, map,
# START and joining a match. Nothing here goes around any of it, and a lobby that wasn't opened here is never relabelled.
# After an update of the game, `missing` says what is no longer there. Then `problem` is set and nothing is touched.

signal changed                       # anybody or anything in our lobby
signal entered                       # we are in one of our lobbies now: opened, joined or invited
signal left(why: String)             # "" if the player wanted it
signal failed(why: String)           # opening or joining didn't work

const LABEL := "dmm_modded"
const VERSION := "1"
const NO_NAME := "a player"          # as the game says it
const CUT_OFF := "Steam isn't connected. Check your internet connection, or go online in Steam if it is in offline mode."
const MOST_TITLE := 40
const MOST_LINES := 100
const NO_ANSWER := 20.0              # seconds until opening counts as failed
const JOIN_ANSWER := 20.0            # and joining
const LOST := 60.0                   # after that, no answer will come any more
const LOOK_EVERY := 0.5
const NEEDS := {
	"core/net_lobby.gd": ["link", "lobby", "owner_id", "host_id", "seats", "members", "state", "status", "changed", "failed", "_on_created", "_making", "_put",
		"host", "join", "leave", "seats_now", "take_seat", "seat_of", "set_ready", "is_ready", "can_start", "start", "invite", "say", "in_lobby", "name_of", "joinable_now"],
	"core/steam_link.gd": ["on", "my_id", "lobby_created", "lobby_message", "lobby_data"],
	"core/lobby_door.gd": ["lets_sit", "at_door", "wrong", "knocking", "knock", "known", "locked", "set_password", "kick", "kicked"],
}

var problem := ""
var rests := Callable()              # why modded lobbies rest at the moment, "" if they don't. See hub.gd

var _lb: Node                        # the game's lobby
var _link: Node                      # its line to Steam
var _door: Script
var _scripts := {}
var _get_game: Callable
var _rules                           # consent.gd: which letters nobody can see

var _ours := 0
var _owner := 0
var _opening := {}                   # what the lobby is to carry, while Steam opens it
var _late := false                   # given up, but Steam may still answer
var _asked = null                    # the game's own note of our wish, while it waits for Steam
var _wait := 0.0
var _joining := 0
var _join_wait := 0.0
var _wanted := false                 # leaving was the player's wish
var _lost := false                   # out of our lobby, and nobody has heard it yet
var _unlabelled := 0                 # a lobby that isn't ours any more, although we are still in it
var _lines := []
var _count := 0
var _next := 0.0
var _looking := false
var _opened := 0                     # the lobby that this PC opened last


func setup(get_game: Callable, rules = null) -> void:
	_get_game = get_game
	_rules = rules
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(seconds: float) -> void:
	if _wait > 0.0 and _is_another_wanted():
		_forget_opening()
	if _wait > 0.0:
		_wait -= seconds
		if _wait <= 0.0:
			if _late:
				_late = false        # it won't come any more
			elif not _opening.is_empty():
				_opening = {}
				_late = true
				_wait = LOST - NO_ANSWER
				failed.emit("Steam didn't answer. Try again in a minute.")
	if _joining != 0:
		_join_wait -= seconds
		if _join_wait <= 0.0:
			stop_joining()
			failed.emit("Steam didn't answer. Try again, or choose another lobby.")
	_next -= seconds
	if _next <= 0.0:
		_next = LOOK_EVERY
		if find():
			_look()


## Finds the game's lobby. False while there is none, for example without Steam.
func find() -> bool:
	if problem != "":
		return false
	if is_instance_valid(_lb) and is_instance_valid(_link):
		return _link.on == true
	_lb = null
	_link = null
	var script := script_of("core/net_lobby.gd")
	var lb = script.get("i") if script != null else null
	if not is_instance_valid(lb) or not is_instance_valid(lb.get("link")):
		return false
	var gone := missing(NEEDS)
	if not gone.is_empty():
		problem = "This version of Defilade changed its lobbies, so Modded Multiplayer is off until it's updated."
		push_warning("Modded Multiplayer needs: " + ", ".join(PackedStringArray(gone)))
		return false
	_lb = lb
	_link = lb.link
	_door = script_of("core/lobby_door.gd")
	_lb.changed.connect(_look)
	_lb.failed.connect(_on_failed)
	# Behind the game's own function, which has to have made the lobby before ours gives it a label.
	_link.lobby_created.connect(_on_created)
	_link.lobby_message.connect(_on_message)
	return _link.on == true


## Leaves the game's lobby as it is, and hears nothing of it any more.
func let_go() -> void:
	set_process(false)
	if is_instance_valid(_lb):
		_lb.changed.disconnect(_look)
		_lb.failed.disconnect(_on_failed)
	if is_instance_valid(_link):
		_link.lobby_created.disconnect(_on_created)
		_link.lobby_message.disconnect(_on_message)
		if not _opening.is_empty() and _asked is Array and not _is_another_wanted():
			_close_behind(_lb, _link, _asked, _wait)
	_lb = null
	_link = null
	_ours = 0
	problem = "off"


# We go while Steam still opens a lobby for us. The game would take it for a normal one, open to everybody, and the
# player wouldn't know of it. So this one answer is still heard, without us, and that lobby is left again. Only as long
# as the game waits for it, too: after that, or if the player asked for another one, it may be theirs.
static func _close_behind(lb: Node, link: Node, asked: Array, left: float) -> void:
	var from: int = Time.get_ticks_msec() - int((NO_ANSWER - left) * 1000)
	link.lobby_created.connect(func(result: int, id: int) -> void:
		if result != 1 or Time.get_ticks_msec() - from > NO_ANSWER * 1000 or not is_instance_valid(lb) or lb.lobby != id:
			return
		var others = lb.get("_makes")
		if link.lobby_data(id, "game") == "defilade" and others is Array and others.all(func(one): return is_same(one, asked)):
			lb._put("game", LABEL)
			lb.leave(), CONNECT_ONE_SHOT)


# --- The game's parts, for the few files that need them ---------------------------------------------------

func raw() -> Node:
	return _lb if is_instance_valid(_lb) else null


func game() -> Node:
	var g = _get_game.call() if _get_game.is_valid() else null
	return g if is_instance_valid(g) else null


## "core/net_lobby.gd", or null.
func script_of(path: String) -> Script:
	if not _scripts.has(path):
		var full := "res://scripts/" + path
		_scripts[path] = load(full) as Script if ResourceLoader.exists(full) else null
	return _scripts[path]


## Which of these names the game no longer has. {"core/net_lobby.gd": ["lobby", ...]}
func missing(needs: Dictionary) -> Array:
	var out := []
	for path in needs:
		var s := script_of(path)
		if s == null:
			out.append(path)
			continue
		var has := {}
		for list in [s.get_script_method_list(), s.get_script_property_list(), s.get_property_list(), s.get_script_signal_list()]:
			for x in list:
				has[str(x["name"])] = true
		has.merge(s.get_script_constant_map())
		for n in needs[path]:
			if not has.has(n):
				out.append(path + ": " + n)
	return out


# --- Opening, joining, leaving ----------------------------------------------------------------------------

## Why no lobby can be opened or joined now, or "".
func why_not() -> String:
	if _rests() != "":
		return _rests()
	if not find():
		return problem if problem != "" else "Steam isn't there. Start Steam, then start Defilade again."
	if is_cut_off():
		return CUT_OFF
	if not _opening.is_empty() or _late:
		return "Steam is still opening a lobby. Try again in a moment."
	if _lb.in_lobby():
		return "Leave the lobby you are in first."
	if _joining != 0:
		return "You are on the way into a lobby already."
	if _lb._making():
		return "The game is opening a lobby. Try again in a moment."
	return ""


## Whether Steam runs here but has no connection. If the question itself is gone, we believe in a connection, because
## this may only keep somebody from hosting when it is certain.
func is_cut_off() -> bool:
	var steam = _link.get("api") if find() else null
	return is_instance_valid(steam) and steam.has_method("loggedOn") and steam.loggedOn() == false


func _rests() -> String:
	return rests.call() if rests.is_valid() else ""


func busy() -> bool:
	return not _opening.is_empty() or _joining != 0


## {"title", "public": bool, "password", "words": {key: text}}. Then comes `entered` or `failed`.
func open(what: Dictionary) -> void:
	var why := why_not()
	if why != "":
		failed.emit(why)
		return
	_opening = what.duplicate(true)
	_opening["ours"] = true
	_wait = NO_ANSWER
	_asked = null
	_lb.host(what.get("public", true) == true)
	var asked = _lb.get("_makes")
	_asked = asked.back() if asked is Array and not asked.is_empty() else null
	# The game says nothing if it refuses, for example during a quick match.
	if not _opening.is_empty() and not _lb._making():
		_opening = {}
		_wait = 0.0
		failed.emit("Defilade can't open a lobby right now. Leave the quick match first.")


# Whether the player asked the game for another lobby after ours, on its own page or by a quick match. Nobody can tell
# then to which wish Steam's next answer belongs. The last wish counts, so what comes is left as the game made it.
func _is_another_wanted() -> bool:
	var asked = _lb.get("_makes") if is_instance_valid(_lb) else null
	return _asked != null and asked is Array and asked.any(func(one): return not is_same(one, _asked))


func _forget_opening() -> void:
	_opening = {}
	_late = false
	_wait = 0.0
	_asked = null


# The game has just made the lobby and called it one of its own. Steam sends all of a lobby's texts together a
# moment later, so with our label in the same call nobody ever sees it in the normal list.
func _on_created(result: int, id: int) -> void:
	if _opening.is_empty() and not _late:
		return
	if _is_another_wanted():
		_forget_opening()
		return
	var what := _opening
	var too_late := _late
	_forget_opening()
	if result != 1:
		if not too_late and not what.is_empty():
			failed.emit("Steam couldn't open a lobby (%d)." % result)
		return
	if _lb.lobby != id or _link.lobby_data(id, "game") != "defilade":
		if not too_late:
			failed.emit("Defilade didn't take the lobby.")
		return
	_lb._put("game", LABEL)
	if too_late:
		_lb.leave()
		return
	_opened = id
	_lb._put("mm", VERSION)
	_lb._put("mm_title", _short(what.get("title", "")))
	var words = what.get("words")
	for key in words if words is Dictionary else {}:
		_lb._put(str(key), str(words[key]))
	if str(what.get("password", "")) != "":
		_door.set_password(_lb, str(what["password"]))
	_look()


## Only for a lobby from our list. The game's rules decide whether it lets us in.
func join(id: int) -> void:
	var why := why_not()
	if why != "":
		failed.emit(why)
		return
	_joining = id
	_join_wait = JOIN_ANSWER
	_lb.join(id)
	# As above: refused without a word.
	if _joining == id and _lb.lobby != id and _lb.get("_pending") is int and _lb.get("_pending") != id:
		_joining = 0
		failed.emit("Defilade can't join a lobby right now. Leave the quick match first.")


## The lobby that we are on the way into, or 0.
func joining() -> int:
	return _joining


## The player doesn't want to wait any longer. If Steam still lets us in later, the game leaves again by itself.
func stop_joining() -> void:
	if _joining == 0:
		return
	var was := _joining
	_joining = 0
	# Only this one. The player may have taken somebody's invitation meanwhile.
	if is_instance_valid(_lb) and int(_lb.lobby) == 0 and _lb.get("_pending") in [was, null]:
		_lb.leave()


func leave() -> void:
	if number() == 0:
		return
	_wanted = true
	_lb.leave()
	_look()


func _on_failed(why: String) -> void:
	if _joining == 0 and _opening.is_empty():
		return
	_joining = 0
	_opening = {}
	_wait = 0.0
	failed.emit(why)


# That we are out, once for each lobby, and before anything is said about the next one.
func _tell_left() -> void:
	if not _lost:
		return
	_lost = false
	var why := str(_lb.status) if is_instance_valid(_lb) else ""
	if not _wanted and _unlabelled != 0 and is_instance_valid(_lb) and int(_lb.lobby) == _unlabelled:
		why = "This is no modded lobby any more. You are still in it: Multiplayer in the main menu shows it."
	_unlabelled = 0
	left.emit("" if _wanted else why if why != "" else "The lobby is closed, or you are no longer in it.")


# Something changed. Is it our lobby, a new one, or none any more?
func _look() -> void:
	if _looking or not is_instance_valid(_lb):
		return
	_looking = true
	var now := int(_lb.lobby)
	if now != 0 and _link.lobby_data(now, "game") != LABEL:
		now = 0
	if _ours != 0 and now != _ours:
		# Steam can lose its connection for a moment and then knows no texts, although the lobby is still there.
		if int(_lb.lobby) == _ours and _link.lobby_data(_ours, "game") == "":
			_looking = false
			return
		_unlabelled = _ours if int(_lb.lobby) == _ours else 0
		_ours = 0
		_owner = 0
		_lines = []
		# The game says why only after it has left. So the reason is read once it is done.
		_lost = true
		if _wanted:
			_tell_left()
		else:
			_tell_left.call_deferred()
	if int(_lb.lobby) != 0:
		_joining = 0
	var is_new := now != 0 and _ours == 0
	if is_new:
		_tell_left()
		_ours = now
		_wanted = false
		_lines = []
	_owner = int(_lb.owner_id)
	_looking = false
	if is_new:
		entered.emit()
	if _ours != 0:
		changed.emit()


# --- In the lobby -----------------------------------------------------------------------------------------

## Steam's number of our lobby. 0 in no lobby and in any other.
func number() -> int:
	return _ours if _ours != 0 and is_instance_valid(_lb) and int(_lb.lobby) == _ours else 0


func me() -> int:
	return int(_link.my_id) if is_instance_valid(_link) else 0


func owner_number() -> int:
	return int(_lb.owner_id) if number() != 0 else 0


func i_am_owner() -> bool:
	return number() != 0 and int(_lb.owner_id) == me()


## [{"id", "name", "seat", "ready", "owner", "waits_at_door", "removed"}], the owner first. Names come from strangers.
func people() -> Array:
	var out := []
	for id in _lb.members if number() != 0 else {}:
		out.append({"id": int(id), "name": _name_of(id), "seat": str(_lb.seat_of(id)), "ready": _lb.is_ready(id) == true, "owner": int(id) == int(_lb.owner_id),
			"waits_at_door": _door.lets_sit(_lb, id) != true, "removed": _door.kicked(_lb, id) == true})
	out.sort_custom(func(a, b): return a.owner and not b.owner)
	return out


# A name of nothing but unseen letters counts as none. A line without a name would look like one of ours.
func _name_of(id: int) -> String:
	var said := str(_lb.name_of(id))
	return said if _rules == null or _rules.plain(said, 32) != "" else NO_NAME


## The names of the seats that the mode has now.
func seats() -> Array:
	return Array(_lb.seats_now()) if number() != 0 else []


func take_seat(seat: String) -> void:
	if number() != 0:
		_lb.take_seat(seat)


func set_ready(yes: bool) -> void:
	if number() != 0:
		_lb.set_ready(yes)


## "open", "starting", "ready" (the others can go in) or "playing". "" outside.
func phase() -> String:
	return str(_lb.state) if number() != 0 else ""


## Whether this player can go into the match that runs. How: match.gd.
func joinable() -> bool:
	return number() != 0 and _lb.joinable_now() == true


## What the game itself is waiting for or complains about.
func status() -> String:
	return str(_lb.status) if is_instance_valid(_lb) else ""


## The last lines of the chat: [{"n": running number, "id", "name", "text"}]. Texts come from strangers.
func lines() -> Array:
	return _lines if number() != 0 else []


func say(text: String) -> void:
	if number() != 0:
		_lb.say(text)


func _on_message(id: int, user: int, text: String, _kind: int) -> void:
	# The game leaves out whoever is still at the password door, and so do we.
	if number() == 0 or id != _ours or _door.lets_sit(_lb, user) != true:
		return
	_count += 1
	_lines.append({"n": _count, "id": user, "name": _name_of(user), "text": text.left(120)})
	if _lines.size() > MOST_LINES:
		_lines.pop_front()
	changed.emit()


## Whether strangers find it in the list. Null if another PC opened it, because only that one knows.
func is_public() -> Variant:
	return _lb.get("public") != false if _opened != 0 and _opened == number() else null


func invite() -> void:
	if number() != 0:
		_lb.invite()


## The game tells them, and keeps them out of this lobby. "" or why not.
func remove(id: int) -> String:
	if not i_am_owner() or phase() != "open" or id == me() or not _lb.members.has(id):
		return "Only the host can remove players, and only before the match."
	_door.kick(_lb, id)
	return "" if _door.kicked(_lb, id) == true else "Defilade didn't remove this player."


## "" , "wants" a password, "asks" (it was sent), or "wrong".
func at_door() -> String:
	if number() == 0 or _door.at_door(_lb) != true:
		return ""
	return "wrong" if _door.wrong(_lb) == true else "asks" if _door.knocking(_lb) == true else "wants"


func knock(password: String) -> void:
	if number() != 0:
		_door.knock(_lb, password)


## "" takes it away.
func set_password(password: String) -> void:
	if i_am_owner():
		_door.set_password(_lb, password)


func locked() -> bool:
	return number() != 0 and _door.locked(_lb) == true


## False after the lobby went to a new owner, who then can't let anybody in before setting another password.
func knows_password() -> bool:
	return number() != 0 and _door.known(_lb) == true


func can_start() -> String:
	if number() == 0:
		return "Not in a lobby."
	return _rests() if _rests() != "" else str(_lb.can_start())


## The game's own START. "" or why not.
func start() -> String:
	if number() == 0:
		return "Not in a lobby."
	return _rests() if _rests() != "" else str(_lb.start())


func title() -> String:
	return data("mm_title")


func set_title(text: String) -> void:
	put("mm_title", _short(text))


## A text of the lobby, which everybody can read. Not cached.
func data(key: String) -> String:
	return str(_link.lobby_data(_ours, key)) if number() != 0 else ""


## Only the owner can. Our label isn't up for change.
func put(key: String, text: String) -> void:
	if i_am_owner() and key != "game" and data(key) != text:
		_lb._put(key, text)


static func _short(text) -> String:
	return str(text).strip_edges().left(MOST_TITLE)
