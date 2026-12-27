extends Node
# dmm-lobby-mods-not-for-release
#
# Modded Multiplayer, from START until everybody is back in the room. The game starts, joins and ends
# the match by itself, exactly as from its own page. This only notices where it stands: our window
# steps aside when the game's menu goes, and the room is there again when the menu comes back.
#
# It keeps nothing of the game's. What it may ask the game to do is in `go_in`, `own_page`, `_close_page`, `_process`
# (reopening) and `_tidy`, each with one of the game's own functions or switches.

const NEEDS := {
	"core/net_lobby.gd": ["lobby", "link", "state", "host_id", "owner_id", "members", "listing", "ready_to_join", "joinable_now", "reopen", "name_of", "status"],
	"core/steam_link.gd": ["member_data", "set_member_data"],
	"core/net.gd": ["role", "session", "stage", "last_reason", "last_status", "steam_client_of"],
	"core/net_game.gd": ["in_match"],
	"core/mp_split.gd": ["i", "active", "child_pid", "owner_joining"],
	"ui/tester_menu.gd": ["_on_lobby", "_close_lobby", "_on_lobby_btn"],
}
const OFF := 0                       # `role` in the game's net.gd: no connection
const CLIENT := 2
const LIVE := 4                      # `stage` there: in the match
const STUCK := 4.0                   # seconds with the menu up until a match that is gone counts as over
const MOST := 160                    # letters of what the game gives as a reason
const AWAY := "dmm_in"               # beside our player in the lobby: "1" as long as a battle or its end is on this PC's screen
const MODS_THEN := {                 # by what `coming_in` in main.gd says
	"ask": "Answer the question about its mods first, or they go off for everybody when you join.",
	"no": "You said no to its mods. They go off for everybody if you join.",
	"lacks": "You don't have all of its mods. They go off for everybody if you join.",
	"yes": "You said yes to its mods, so they stay on when you join.",
}

signal changed

var broken := ""                     # what an update of the game took away. Then nothing here does anything

var _hub
var _step := "open"
var _text := ""
var _warn := false
var _since := 0.0
var _clock := 0.0
var _number := 0
var _was_menu := true
var _was_in := false                 # the match ran on this PC since its last START
var _tried := false                  # this PC was on its way into a match
var _own_page := false
var _stuck_since := -1.0
var _due := false                    # the room has to come back, as soon as there is a menu to put it over
var _looked := false
var _away := false                   # what the others read about us
var _untidy := false                 # out of a lobby of ours, and not looked yet at what that left behind


func setup(hub) -> void:
	_hub = hub
	name = "Match"
	process_mode = Node.PROCESS_MODE_ALWAYS


func let_go() -> void:
	var lb = _lobby()
	if _away and broken == "" and lb != null and _hub.line.number() != 0:
		lb.link.set_member_data(lb.lobby, AWAY, "")
	_away = false
	if _untidy and broken == "":
		_tidy(_menu())
	set_process(false)


## For the room. `step`: "open" (no match), "building" (the map is made, nobody can go in), "joining" (this PC is on its
## way), "can_go_in", or "in". `text` is what is waited for, `since` how many seconds.
func state() -> Dictionary:
	return {"step": _step, "text": _text, "warn": _warn, "since": _clock - _since}


## Numbers of those who still have the last match on their screen, although the lobby is open again. Only for whoever has
## the manager: the others can't tell us, so nothing is known about them.
func not_back() -> Array:
	var lb = _lobby()
	if broken != "" or lb == null or _hub.line.number() == 0 or str(lb.state) != "open":
		return []
	return lb.members.keys().filter(func(id): return int(id) != int(lb.link.my_id) and str(lb.link.member_data(lb.lobby, int(id), AWAY)) == "1")


## JOIN THE MATCH, for whoever left it, came late or didn't get in.
func go_in() -> void:
	var lb = _lobby()
	if broken == "" and lb != null and _step == "can_go_in" and lb.joinable_now() == true:
		lb.ready_to_join.emit()


## The game's own page for this lobby, for as long as the player stays on it.
func own_page(on: bool) -> void:
	_own_page = false
	var menu = _menu()
	if broken != "" or menu == null:
		return
	if on:
		_hub.step_aside()
		menu._on_lobby_btn()
		_own_page = menu._on_lobby == true
	elif menu._on_lobby == true:
		menu._close_lobby()


func _process(seconds: float) -> void:
	if broken != "":
		return
	if not _looked and _hub.line.number() != 0:
		# Not before the first lobby of ours: until then nothing here is needed.
		_looked = true
		var gone: Array = _hub.line.missing(NEEDS)
		if not gone.is_empty():
			broken = str(gone[0])
			push_warning("Modded Multiplayer, matches: needs " + ", ".join(PackedStringArray(gone)))
			_say("open", "This version of Defilade changed how matches begin. Start from its own multiplayer page until this is updated.", true)
			return
	_clock += minf(seconds, 1.0)     # building a map stops the window, and nobody waited in that time
	var lb = _lobby()
	var number: int = _hub.line.number() if lb != null else 0
	if number != _number:
		_untidy = number == 0
		_number = number
		_was_in = false
		_tried = false
		_stuck_since = -1.0
		_own_page = false
		_due = false
		_away = false                # in a new lobby nothing stands beside us yet
	var menu = _menu()
	if number == 0:
		if _untidy:
			_tidy(menu)
		_was_menu = menu != null
		_say("open", "")
		return
	_find_step(lb, menu)
	if _away != (menu == null):
		_away = menu == null
		lb.link.set_member_data(lb.lobby, AWAY, "1" if _away else "")
	if menu == null:
		if _was_menu:
			_hub.step_aside()
		_was_menu = false
		return
	if not _was_menu:
		_due = true
	_was_menu = true
	if menu._on_lobby != true:
		_own_page = false
	elif not _own_page:
		# It lies under our room and would be left there with its list open.
		_close_page(menu)
		_due = true
	if _due and _hub.show_room(_text if _warn else "") == true:
		_due = false


# --- Where it stands -----------------------------------------------------------------------------------

func _find_step(lb, menu) -> void:
	var net = _hub.line.script_of("core/net.gd")
	var s = net.session if net != null else null
	if not is_instance_valid(s):
		return
	var phase := str(lb.state)
	var host := int(lb.host_id)
	var me := int(lb.link.my_id)
	var linked: bool = net.role == CLIENT and s.steam_client_of(host) == true
	if menu == null:
		# With the lobby open it is something else, such as a battle alone.
		if phase != "open" and int(s.stage) == LIVE and (host == me or linked):
			_was_in = true
		elif phase == "starting" and host == me:
			_was_in = false
			_tried = true
		_say("in", "")
		return
	if _is_over(lb, phase, host, me, net):
		if _stuck_since < 0.0:
			_stuck_since = _clock
		elif _clock - _stuck_since > STUCK:
			_stuck_since = -1.0
			lb.reopen()
			return
	else:
		_stuck_since = -1.0
	match phase:
		"starting":
			_was_in = false
			_tried = true
			var whose := "Your game" if host == me else _name(lb, host) + "'s game"
			_say("building", whose + " is building the map." + ("" if host == me else " Yours joins by itself when it is up."))
		"ready", "playing" when host != me and lb.members.has(host):
			if linked:
				_tried = true
				_say("joining", _short(s.last_status) if str(s.last_status) != "" else "Connecting to %s ..." % _name(lb, host))
			elif _was_in:
				_can_go_in("You are out of the match. It is still running.")
			elif _tried and str(s.last_reason) != "":
				_can_go_in("You didn't get in: " + _short(s.last_reason), true)
			else:
				_can_go_in("The match is running.")
		"ready", "playing" when host != me:
			_say("open", "%s ran the match and has left the lobby." % _name(lb, host))
		_:
			_ended(lb, s, host, me)


# What going in would do to the mods of those who play. It only says so: whoever wants to can go in anyway.
func _can_go_in(text: String, warn := false) -> void:
	var how: String = _hub.main.coming_in() if _hub.main != null and _hub.main.has_method("coming_in") else ""
	if MODS_THEN.has(how):
		text += " " + MODS_THEN[how]
	_say("can_go_in", text, warn or how in ["no", "lacks"])


# The lobby is open again. What the player should know depends on whether they were in the match.
func _ended(lb, s, host: int, me: int) -> void:
	if _step == "open":
		return
	if not _tried and not _was_in:
		_say("open", "")
	elif _was_in:
		_say("open", "The match is over.")
	elif host != me and not lb.members.has(host):
		_say("open", "%s left before the match began." % _name(lb, host), true)
	elif host == me:
		_say("open", _short(lb.status) if str(lb.status) != "" else "The match didn't come up. Press START again.", true)
	elif str(s.last_reason) != "":
		_say("open", "The match didn't begin: " + _short(s.last_reason), true)
	else:
		_say("open", "The match didn't begin.", true)
	_was_in = false
	_tried = false


# The lobby can go on saying that a match runs although nobody runs it any more. Only its owner can end that.
func _is_over(lb, phase: String, host: int, me: int, net) -> bool:
	if not phase in ["ready", "playing"] or int(lb.owner_id) != me or net.role != OFF:
		return false
	if host != me:
		return not lb.members.has(host)
	var split = _hub.line.script_of("core/mp_split.gd")
	if split == null or split.owner_joining == true:
		return false
	return not is_instance_valid(split.i) or (split.i.active != true and int(split.i.child_pid) <= 0)


func _say(step: String, text: String, warn := false) -> void:
	if step == _step and text == _text and warn == _warn:
		return
	if step != _step:
		_since = _clock
	_step = step
	_text = text
	_warn = warn
	changed.emit()


# --- The game's menu ------------------------------------------------------------------------------------

func _lobby():
	var lb = _hub.line.raw()
	return lb if is_instance_valid(lb) and is_instance_valid(lb.link) else null


# The game's main menu, or null while there is none: a map is loaded or a battle runs.
func _menu():
	var game = _hub.line.game()
	if not is_instance_valid(game):
		return null
	var menu = game.get("tester_menu")
	if not is_instance_valid(menu) or menu.is_queued_for_deletion() or not menu.is_inside_tree():
		return null
	var net = game.get("net_game")
	return null if is_instance_valid(net) and net.in_match() == true else menu


# The game gives the focus to a button of its own as it closes its page, also while ours lies over it.
func _close_page(menu) -> void:
	var had := get_viewport().gui_get_focus_owner() if _hub.window.page != "" else null
	menu._close_lobby()
	if is_instance_valid(had) and had.is_visible_in_tree() and _hub.window.is_ancestor_of(had):
		had.grab_focus()


# When a lobby ends, the game's page for it begins to look for others every few seconds, also if it is closed. That would
# go on behind the main menu, and in between the searches of our own list.
func _tidy(menu) -> void:
	var lb = _hub.line.raw()
	if menu == null or not is_instance_valid(lb):
		return
	if int(lb.lobby) != 0 or menu._on_lobby == true:
		_untidy = false              # it is the game's business again
	elif lb.listing == true:
		lb.listing = false
		_untidy = false


# --- Words of others --------------------------------------------------------------------------------------

func _name(lb, id: int) -> String:
	var said: String = _hub.look.plain(str(lb.name_of(id)), 32)
	return said if said != "" else "The host"


func _short(text) -> String:
	return _hub.look.plain(str(text), MOST)
