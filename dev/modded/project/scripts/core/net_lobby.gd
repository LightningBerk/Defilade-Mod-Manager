extends Node
# Stands in for the game's lobby: the names that others use, with the simplest behaviour that will do, in our
# words. The owner's copy shares out the seats and writes the lobby's texts, everybody writes only beside
# themselves. It shows whether our side is right, not how the real game reacts.

signal changed
signal list_changed
signal starting
signal ready_to_join
signal failed(why: String)

const DOOR := preload("res://scripts/core/lobby_door.gd")
const QUICK := preload("res://scripts/core/quick_match.gd")
const STAMP := preload("res://scripts/core/build_stamp.gd")
const GAMES := preload("res://scripts/core/lobby_games.gd")
const SEATS: Array[String] = ["w1", "w2", "e1", "e2", "w3", "e3", "w4", "e4", "w5", "e5", "x1", "x2", "y1", "y2"]
const KEY_FRONT_SEATS := "flay"
const MAX_MEMBERS := 4
const KEPT_LINES := 8
const NO_WAY_IN := {2: "Made-up Steam: that lobby is gone.", 3: "Made-up Steam: nobody is let in there.", 4: "Made-up Steam: no place left there.", 10: "Made-up Steam: that lobby is closed to you."}

static var i = null
static var front_three_on := true
var link: Node = null
var lobby := 0
var owner_id := 0
var host_id := 0
var seats := {}
var members := {}
var colours := {}
var state := "open"
var lines := []
var status := ""
var public := true
var door := {}
var games := []
var other_games := []
var listing := false
var quick = null
var hosting := {}
var _pending := 0
var _makes := 0
var _honoured := {}                             # who -> the seat they asked for last, so that each wish counts once
var _wait := 0.0


func setup(with: Node) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	link = with
	for seat in SEATS:
		seats[seat] = 0
	link.lobby_created.connect(_on_created)
	link.lobby_joined.connect(_came_in)
	link.lobby_chat_update.connect(_people_moved)
	link.lobby_data_update.connect(_texts_moved)
	link.lobby_message.connect(_on_message)
	link.join_requested.connect(func(id: int, _friend: int) -> void: join(id))
	link.persona_state_change.connect(func(_id: int, _what: int) -> void: _look_at_people())


func on() -> bool:
	return link != null and link.on


func in_lobby() -> bool:
	return lobby != 0


func i_am_owner() -> bool:
	return lobby != 0 and owner_id == link.my_id


func i_am_host() -> bool:
	return lobby != 0 and host_id == link.my_id


# --- In and out ----------------------------------------------------------------------------------

func host(is_public := true) -> void:
	if not on() or lobby != 0:
		return
	public = is_public
	_makes += 1
	status = "Making up a lobby"
	changed.emit()
	link.create_lobby(is_public, MAX_MEMBERS)


func join(id: int) -> void:
	if not on() or id == 0:
		return
	if lobby != 0:
		leave()
	_pending = id
	status = "On the way in"
	changed.emit()
	link.join_lobby(id)


func leave() -> void:
	if lobby != 0:
		link.leave_lobby(lobby)
	_pending = 0
	_empty_all()
	status = ""
	changed.emit()


func _making() -> bool:
	return _makes > 0


func _on_created(result: int, id: int) -> void:
	_makes = maxi(_makes - 1, 0)
	if result != 1:
		status = "No lobby came from the made-up Steam (answer %d)." % result
		failed.emit(status)
		changed.emit()
		return
	if lobby != 0 and lobby != id:
		link.leave_lobby(id)
		return
	lobby = id
	owner_id = link.my_id
	state = "open"
	status = ""
	_put("game", "defilade")
	_put("build", STAMP.label())
	_put("host", link.my_name)
	_put("state", "open")
	_put("map", GAMES.first_front())
	link.set_member_data(lobby, "want", "w1")
	link.set_member_data(lobby, "ready", "1")
	_look_at_people()
	_share_seats()


func _came_in(id: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != 1:
		if _pending == id:
			_pending = 0
			status = NO_WAY_IN.get(response, "Made-up Steam: getting in failed.")
			failed.emit(status)
			changed.emit()
		return
	if lobby == id or _makes > 0 and _pending != id:
		return
	if _pending != id:
		link.leave_lobby(id)                 # nobody wants it any more
		return
	_pending = 0
	lobby = id
	status = ""
	link.set_member_data(lobby, "ready", "0")
	_look_at_texts()
	_look_at_people()
	if not _thrown_out():
		changed.emit()


func _empty_all() -> void:
	lobby = 0
	owner_id = 0
	host_id = 0
	state = "open"
	members.clear()
	colours.clear()
	lines.clear()
	door = {}
	_honoured.clear()
	for seat in SEATS:
		seats[seat] = 0


func _thrown_out() -> bool:
	if i_am_owner() or not DOOR.kicked(self, link.my_id):
		return false
	var words := "%s has removed you." % name_of(owner_id)
	leave()
	status = words
	failed.emit(words)
	changed.emit()
	return true


# --- What Steam tells ----------------------------------------------------------------------------

func _people_moved(id: int, _who: int, _maker: int, _how: int) -> void:
	if id == lobby and id != 0:
		_look_at_texts()
		_look_at_people()
		_share_seats()
		changed.emit()


func _texts_moved(_success: int, id: int, _who: int) -> void:
	if id != lobby or id == 0:
		return
	var was := state
	_look_at_texts()
	if _thrown_out():
		return
	_look_at_people()
	_share_seats()
	if not i_am_owner() and state != was and DOOR.lets_sit(self, link.my_id):
		if state == "starting":
			starting.emit()
		if state in ["ready", "playing"] and not was in ["ready", "playing"]:
			ready_to_join.emit()
	changed.emit()


func _on_message(id: int, who: int, text: String, _kind: int) -> void:
	if id != lobby or not DOOR.lets_sit(self, who):
		return
	lines.append([name_of(who), text.left(120)])
	if lines.size() > KEPT_LINES:
		lines = lines.slice(-KEPT_LINES)
	changed.emit()


func _look_at_texts() -> void:
	owner_id = link.owner_of(lobby)
	state = _word("state") if _word("state") != "" else "open"
	host_id = int(_word("host_id"))
	for seat in SEATS:
		seats[seat] = 0
	for part in _word("seats").split(",", false):
		if seats.has(part.get_slice(":", 0)):
			seats[part.get_slice(":", 0)] = int(part.get_slice(":", 1))


func _look_at_people() -> void:
	if lobby == 0:
		return
	var now := {}
	for id in link.members_of(lobby):
		now[id] = {"name": link.name_of(id), "want": link.member_data(lobby, id, "want"), "ready": link.member_data(lobby, id, "ready"), "colour": ""}
	members = now
	changed.emit()


func _word(key: String) -> String:
	return "" if lobby == 0 else link.lobby_data(lobby, key)


func _put(key: String, value: String) -> void:
	link.set_lobby_data(lobby, key, value)
	if key == "map":
		link.set_lobby_data(lobby, "kind", GAMES.game_of(value))


# --- People and seats ----------------------------------------------------------------------------

func seats_now() -> Array[String]:
	return GAMES.seats_of(self)


func _arbitrate() -> void:
	_share_seats()


## The owner's copy: everybody who is in gets the seat they asked for, or the first free one.
func _share_seats() -> void:
	if not i_am_owner():
		return
	DOOR.judge(self)
	var before := seats.duplicate()
	var there := seats_now()
	for seat in SEATS:
		if seats[seat] != 0 and (not members.has(seats[seat]) or not seat in there or not DOOR.lets_sit(self, seats[seat])):
			seats[seat] = 0
	for id in members:
		if not DOOR.lets_sit(self, id):
			continue
		var want: String = members[id].want
		if want != "" and _honoured.get(id, "") != want:
			_honoured[id] = want
			if want in there and seats[want] == 0:
				if seat_of(id) != "":
					seats[seat_of(id)] = 0
				seats[want] = id
		if seat_of(id) == "":
			for seat in there:
				if seats[seat] == 0:
					seats[seat] = id
					break
	var text := _seats_text()
	if text != _word("seats"):
		_put("seats", text)
	if str(there.size()) != _word("places"):
		_put("places", str(there.size()))
		link.set_member_limit(lobby, maxi(MAX_MEMBERS, there.size()))
	if before != seats:
		changed.emit()


func _seats_text() -> String:
	return ",".join(SEATS.map(func(seat): return "%s:%d" % [seat, seats[seat]]))


func seat_of(id: int) -> String:
	for seat in SEATS:
		if id != 0 and seats[seat] == id:
			return seat
	return ""


func my_seat() -> String:
	return seat_of(link.my_id)


static func side_of(seat: String) -> int:
	return maxi("wexy".find(seat.left(1)), 0)


static func force_of(seat: String) -> int:
	return maxi(int(seat.substr(1)) - 1, 0)


func side_members(side: int) -> Array[int]:
	var out: Array[int] = []
	for seat in SEATS:
		if side_of(seat) == side and seats[seat] != 0:
			out.append(seats[seat])
	return out


func ai_seat(_seat: String) -> bool:
	return false


func take_seat(seat: String) -> void:
	if lobby != 0 and seat in seats_now() and seats[seat] == 0:
		_honoured.erase(link.my_id)
		link.set_member_data(lobby, "want", seat)
		_look_at_people()
		_share_seats()


func name_of(id: int) -> String:
	var called: String = members.get(id, {}).get("name", "")
	return called if called != "" else "a player"         # our room waits for more than this


func is_ready(id: int) -> bool:
	return id == owner_id or members.get(id, {}).get("ready", "") == "1"


func set_ready(yes: bool) -> void:
	if lobby != 0:
		link.set_member_data(lobby, "ready", "1" if yes else "0")
		_look_at_people()


func say(text: String) -> void:
	text = text.strip_edges().left(120)
	if lobby != 0 and text != "":
		link.say_in_lobby(lobby, text)


func invite() -> void:
	if lobby != 0:
		link.invite_dialog(lobby)


# --- What is played ------------------------------------------------------------------------------

func mode() -> String:
	var sides := {}
	for seat in SEATS:
		if seats[seat] != 0:
			sides[side_of(seat)] = true
	return "" if sides.is_empty() else ("PvP" if sides.size() > 1 else "CO-OP")


func map_word() -> String:
	return _word("map") if _word("map") != "" else GAMES.first_front()


func set_map_word(word: String, _defaults := true) -> void:
	if i_am_owner():
		_put("map", word)
		_share_seats()
		changed.emit()


func rts() -> bool:
	return map_word() == "SKIRMISH RTS"


func front_game() -> bool:
	return not rts()


func sandbox() -> bool:
	return false


func hunt() -> bool:
	return false


func ai_seats() -> PackedStringArray:
	return PackedStringArray()


func assault() -> bool:
	return false


func conquest() -> bool:
	return _word("cq") == "1"


func set_conquest(yes: bool) -> void:
	set_rts_data("cq", "1" if yes else "0")


func front_seats() -> int:
	return 3 if _word(KEY_FRONT_SEATS) == "3" else 2


func step_front_seats() -> void:
	set_rts_data(KEY_FRONT_SEATS, "2" if front_seats() == 3 else "3")


func royale() -> bool:
	return false


func ai_seats() -> PackedStringArray:
	return PackedStringArray()


func assault() -> bool:
	return false


func conquest() -> bool:
	return _word("cq") == "1"


func set_conquest(yes: bool) -> void:
	set_rts_data("cq", "1" if yes else "0")


func front_seats() -> int:
	return 3 if _word(KEY_FRONT_SEATS) == "3" else 2


func step_front_seats() -> void:
	set_rts_data(KEY_FRONT_SEATS, "2" if front_seats() == 3 else "3")


func fog_level() -> int:
	return int(_word("fog")) if _word("fog") != "" else 1


func step_fog() -> void:
	if i_am_owner():
		_put("fog", str((fog_level() + 1) % 3))
		changed.emit()


func rts_data(key: String) -> String:
	return _word(key)


func set_rts_data(key: String, value: String) -> void:
	if i_am_owner():
		_put(key, value)
		_share_seats()
		changed.emit()


func fit_members() -> void:
	_share_seats()


# --- The match -----------------------------------------------------------------------------------

func can_start() -> String:
	if lobby == 0:
		return "There is no lobby yet."
	if not i_am_owner():
		return "Starting is up to the owner."
	if my_seat() == "":
		return "You have no seat yet."
	for seat in SEATS:
		if seats[seat] != 0 and not is_ready(seats[seat]):
			return "%s has not said ready yet." % name_of(seats[seat])
	return ""


func start() -> String:
	var why := can_start()
	if why != "":
		return why
	host_id = owner_id
	_put("host_id", str(host_id))
	_put("state", "starting")
	state = "starting"
	starting.emit()
	changed.emit()
	return ""


func ready_to_join_now() -> void:
	_go_on("ready")


func playing_now() -> void:
	_go_on("playing")


func reopen() -> void:
	_go_on("open")


func _go_on(to: String) -> void:
	if i_am_owner():
		_put("state", to)
		state = to
		changed.emit()


func joinable_now() -> bool:
	return lobby != 0 and not i_am_host() and state in ["ready", "playing"] and host_id != 0 and DOOR.lets_sit(self, link.my_id)


# --- The game's own list -------------------------------------------------------------------------

func listed(id: int, key: String) -> String:
	return link.lobby_data(id, key)


func refresh_list() -> void:
	link.ask_lobbies("list", [["str", "game", "defilade"], ["str", "build", STAMP.label()], ["dist", 3], ["count", 50]], func(found: Array) -> void:
		games = found.map(func(id): return {"id": id, "host": link.lobby_data(id, "host"), "n": link.member_count(id), "state": link.lobby_data(id, "state")})
		list_changed.emit())


func _process(seconds: float) -> void:
	if listing and on():
		_wait -= seconds
		if _wait <= 0.0:
			_wait = 4.0
			refresh_list()
