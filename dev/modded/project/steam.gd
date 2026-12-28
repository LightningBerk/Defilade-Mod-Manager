extends RefCounted
# A made-up Steam, as far as lobbies go. It has the names and signals of GodotSteam, which is open source, so
# that whatever talks to that can talk to this. All copies of the game that share a folder are on the same
# Steam: several programs, or several of these in one program.
#
# It behaves like the real one where that has tripped somebody up before, as far as Valve's documentation says:
# - answers come later and only through run_callbacks,
# - a new search cancels the one before, and full or closed lobbies aren't in the answer,
# - of a lobby one isn't in, only its own texts can be read, as they were at the last search. Never its owner,
#   never what stands beside its players,
# - only the owner writes the lobby's texts, and a text over 8,192 bytes is refused,
# - what one writes is there at once for oneself and later for the others, all of one moment together,
# - whoever crashes stays in the lobby for a while.
#
# What goes wrong is set in `faults` for this copy, or with `set_faults` for all of them:
#   delay_ms, list_ms      how long everything, and a search, takes
#   no_list                a search is never answered
#   empty_list             a search finds nothing
#   offline                nothing goes out or comes in
#   join                   every try to join is answered with this number (2 gone, 3 not allowed, 4 full, 10 blocked)
#   no_join                a try to join is never answered
#   create                 the same for opening a lobby (2 failed, 3 no connection)
#   no_create              opening a lobby is never answered
#   no_names               names of others never arrive

signal lobby_created(result: int, lobby: int)
signal lobby_joined(lobby: int, permissions: int, locked: bool, response: int)
signal lobby_match_list(lobbies: Array)
signal lobby_chat_update(lobby: int, changed: int, maker: int, state: int)
signal lobby_data_update(success: int, lobby: int, member: int)
signal join_requested(lobby: int, friend: int)
signal lobby_invite(inviter: int, lobby: int, game: int)
signal persona_state_change(steam_id: int, flags: int)
signal lobby_message(lobby: int, user: int, message: String, chat_type: int)
signal get_ticket_for_web_api(auth_ticket: int, result: int, ticket_size: int, ticket_buffer: PackedByteArray)
signal overlay_toggled(active: bool, user_initiated: bool, app_id: int)

const FIRST_PLAYER := 76561198000000000      # as long as real ones, so that whoever puts one into JSON notices
const FIRST_LOBBY := 109775240917155840    # as Steam numbers them. The manager takes no other
const MOST_TEXT := 8192
const MOST_KEY := 255
const MOST_CHAT := 4096
const LISTED := 50
const GONE_AFTER := 8.0                      # seconds without a sign of life
const PUBLIC := 2
const INVISIBLE := 3
const FRIENDS_ONLY := 1
const NOTHING := {}

var faults := {}
var folder := ""
var me := 0
var friends := []                            # numbers of players who are this one's friends
var invites := []                            # lobbies for which the window with friends was opened
var asked_for := []                          # lobbies whose texts were asked for on their own
var asked := 0                               # searches, to see whether somebody asks too often

var _name := ""
var _rng := RandomNumberGenerator.new()
var _due := []                               # [when, Callable]
var _filters := []
var _search := 0
var _in := {}                                # lobby -> how it looks here
var _seen := {}                              # lobby -> its texts at the last search
var _coming := []                            # [when, lobby, how it looked]
var _known := {}                             # lobby -> the newest state that is on its way or here
var _out := []                               # [lobby, member or 0, key, text], goes out with the next run_callbacks
var _mine := []                              # the same behind the state in which it went out
var _named := {}
var _alive_at := 0.0
var _all_faults := {}
var _faults_at := 0


func setup(shared: String, number: int, called: String) -> void:
	folder = shared
	me = number if number >= FIRST_PLAYER else FIRST_PLAYER + number
	_name = called
	_rng.randomize()
	DirAccess.make_dir_recursive_absolute(folder.path_join("lobbies"))
	DirAccess.make_dir_recursive_absolute(folder.path_join("people"))
	_write("people/%d" % me, {"name": called, "alive": _now()})


## For everybody on this Steam, also in other programs.
func set_faults(to: Dictionary) -> void:
	_write("faults", to)
	_all_faults = to


## What a test puts there: a lobby with players who have no program behind them. `data` may hold anything.
func put_lobby(data: Dictionary, people := {}, limit := 4, kind := PUBLIC, id := 0) -> int:
	if id == 0:
		id = FIRST_LOBBY + _rng.randi()
	if people.is_empty():
		people = {FIRST_PLAYER + 1000 + _rng.randi() % 1000000: {}}
	for one in people:
		_write("people/%d" % one, {"name": people[one].get("name", "Player %d" % (one % 1000)), "puppet": true})
	_write("lobbies/%d" % id, {"owner": people.keys()[0], "kind": kind, "limit": limit, "joinable": true, "members": people.keys(),
		"data": data, "beside": people.duplicate(true), "chat": [], "said": 0, "rev": 1})
	return id


## Changes a lobby behind everybody's back, as a player on another PC would. `change` gets its state.
func alter(id: int, change: Callable) -> void:
	_change(id, func(l: Dictionary) -> bool:
		change.call(l)
		return true)


func state_of(id: int) -> Dictionary:
	return _read("lobbies/%d" % id)


func all_lobbies() -> Array:
	return Array(DirAccess.get_files_at(folder.path_join("lobbies"))).filter(func(f): return f.is_valid_int()).map(func(f): return int(f))


# --- What GodotSteam has -------------------------------------------------------------------------

func isSteamRunning() -> bool:
	return true


func loggedOn() -> bool:
	return not _fault("offline", false)


func steamInitEx(_app := 0, _embed := false) -> Dictionary:
	return {"status": 0, "verbal": "Steam is made up"}


func initRelayNetworkAccess() -> void:
	pass


func getSteamID() -> int:
	return me


func getPersonaName() -> String:
	return _name


func getFriendPersonaName(id: int) -> String:
	if id == me:
		return _name
	if not _named.has(id):
		_named[id] = ""
		_later(_fault("delay_ms", 60), func() -> void:
			if not _fault("no_names", false):
				_named[id] = _read("people/%d" % id).get("name", "[unknown]")
				persona_state_change.emit(id, 1))
	return _named[id] if _named[id] != "" else "[unknown]"


func requestUserInformation(_id: int, _only_name: bool) -> bool:
	return true


func getFriendRelationship(id: int) -> int:
	return 3 if id in friends else 0


func getFriendCount(_flags: int) -> int:
	return friends.size()


func getFriendByIndex(at: int, _flags: int) -> int:
	return friends[at] if at < friends.size() else 0


## Empty for somebody who isn't playing. Without a lobby that one can see, GodotSteam gives a text there. So it does for a full one.
func getFriendGamePlayed(id: int) -> Dictionary:
	if _read("people/%d" % id).is_empty():
		return {}
	var there = "No valid lobby"
	for one in all_lobbies():
		var l := state_of(one)
		if l.get("kind", INVISIBLE) in [PUBLIC, FRIENDS_ONLY] and id in l.members and l.members.size() < l.limit:
			there = one
	return {"id": 0, "ip": "0.0.0.0", "game_port": 0, "query_port": 0, "lobby": there}


func isOverlayEnabled() -> bool:
	return true


func setPlayedWith(_id: int) -> void:
	pass


func getServerRealTime() -> int:
	return int(Time.get_unix_time_from_system())


func activateGameOverlayInviteDialog(lobby: int) -> void:
	invites.append(lobby)


## Somebody accepts an invitation in Steam's own window.
func accept_invite(lobby: int, from: int) -> void:
	join_requested.emit(lobby, from)


func createLobby(kind: int, most: int) -> void:
	if _fault("no_create", false):
		return
	var fault: int = _fault("create", 0)
	_later(_fault("delay_ms", 60) * 2, func() -> void:
		if fault != 0 or _fault("offline", false):
			lobby_created.emit(fault if fault != 0 else 3, 0)
			return
		var id := FIRST_LOBBY + _rng.randi()
		var made := {"owner": me, "kind": kind, "limit": most, "joinable": true, "members": [me], "data": {}, "beside": {me: {}}, "chat": [], "said": 0, "rev": 1}
		_write("lobbies/%d" % id, made)
		_in[id] = made.duplicate(true)
		_known[id] = 1
		lobby_created.emit(1, id)
		lobby_joined.emit(id, 0, false, 1))


func joinLobby(id: int) -> void:
	if _fault("no_join", false):
		return
	_later(_fault("delay_ms", 60) * 2, func() -> void:
		var answer: int = _fault("join", 0)
		if _fault("offline", false):
			answer = 5
		if answer == 0:
			answer = _let_in(id)
		if answer == 1:
			var now := state_of(id)
			_in[id] = now
			_known[id] = now.rev
		lobby_joined.emit(id, 0, false, answer))


func leaveLobby(id: int) -> void:
	if not _in.has(id):
		return
	_send()
	_in.erase(id)
	_known.erase(id)
	_coming = _coming.filter(func(c): return c[1] != id)
	_mine = _mine.filter(func(m): return m[1] != id)
	_take_out(id, me, 2)


func setLobbyData(id: int, key: String, value: String) -> bool:
	if not _in.has(id) or _in[id].owner != me or key.length() > MOST_KEY or value.to_utf8_buffer().size() >= MOST_TEXT:
		return false
	_in[id].data[key] = value
	_out.append([id, 0, key, value])
	return true


func getLobbyData(id: int, key: String) -> String:
	if _in.has(id):
		return _in[id].data.get(key, "")
	return _seen.get(id, NOTHING).get("data", NOTHING).get(key, "")


func setLobbyMemberData(id: int, key: String, value: String) -> void:
	if _in.has(id) and key.length() <= MOST_KEY and value.to_utf8_buffer().size() < MOST_TEXT:
		_in[id].beside.get_or_add(me, {})[key] = value
		_out.append([id, me, key, value])


func getLobbyMemberData(id: int, member: int, key: String) -> String:
	return _in.get(id, NOTHING).get("beside", NOTHING).get(member, NOTHING).get(key, "")


func setLobbyJoinable(id: int, yes: bool) -> bool:
	return _as_owner(id, "joinable", yes)


func setLobbyMemberLimit(id: int, most: int) -> bool:
	return _as_owner(id, "limit", most)


func setLobbyType(id: int, kind: int) -> bool:
	return _as_owner(id, "kind", kind)


func getNumLobbyMembers(id: int) -> int:
	return _in[id].members.size() if _in.has(id) else int(_seen.get(id, NOTHING).get("count", 0))


## Without being in the lobby, Steam doesn't say who is.
func getLobbyMemberByIndex(id: int, at: int) -> int:
	return _in[id].members[at] if _in.has(id) and at < _in[id].members.size() else 0


func getLobbyMemberLimit(id: int) -> int:
	return int(_in[id].limit) if _in.has(id) else int(_seen.get(id, NOTHING).get("limit", 0))


func getLobbyOwner(id: int) -> int:
	return int(_in[id].owner) if _in.has(id) else 0


func sendLobbyChatMsg(id: int, text: String) -> bool:
	if not _in.has(id) or text.is_empty() or text.to_utf8_buffer().size() > MOST_CHAT or _fault("offline", false):
		return false
	_change(id, func(l: Dictionary) -> bool:
		l.said += 1
		l.chat.append([l.said, me, text])
		if l.chat.size() > 100:
			l.chat.pop_front()
		return true)
	return true


func requestLobbyData(id: int) -> bool:
	asked_for.append(id)
	_later(_fault("delay_ms", 60), func() -> void:
		var now := state_of(id)
		if not now.is_empty() and not _in.has(id):
			_seen[id] = {"data": now.data, "count": now.members.size(), "limit": now.limit}
		lobby_data_update.emit(int(not now.is_empty()), id, id))
	return true


func addRequestLobbyListStringFilter(key: String, value: String, how: int) -> void:
	_filters.append(func(l: Dictionary) -> bool: return (str(l.data.get(key, "")) == value) == (how == 0))


func addRequestLobbyListNumericalFilter(key: String, value: int, how: int) -> void:
	_filters.append(func(l: Dictionary) -> bool:
		if not l.data.has(key):
			return false
		var has := int(l.data[key])
		match how:
			-2: return has <= value
			-1: return has < value
			0: return has == value
			1: return has > value
			2: return has >= value
		return has != value)


func addRequestLobbyListNearValueFilter(_key: String, _value: int) -> void:
	pass


func addRequestLobbyListFilterSlotsAvailable(free: int) -> void:
	_filters.append(func(l: Dictionary) -> bool: return l.limit - l.members.size() >= free)


func addRequestLobbyListDistanceFilter(_how: int) -> void:
	pass


func addRequestLobbyListResultCountFilter(most: int) -> void:
	_filters.append(most)


func requestLobbyList() -> void:
	var filters := _filters
	_filters = []
	_search += 1
	asked += 1
	var mine := _search
	if _fault("no_list", false):
		return
	_later(_fault("list_ms", 250), func() -> void:
		if mine != _search:
			return
		lobby_match_list.emit([] if _fault("offline", false) or _fault("empty_list", false) else _find(filters)))


func getLocalPingLocation() -> Dictionary:
	return {"age": 1.0, "location": _name.md5_buffer()}


func convertPingLocationToString(place: PackedByteArray) -> String:
	return place.hex_encode()


func parsePingLocationString(text: String) -> Dictionary:
	var right := text.length() == 32 and text.is_valid_hex_number()
	return {"success": right, "location": text.hex_decode() if right else PackedByteArray()}


func estimatePingTimeBetweenTwoLocations(a: PackedByteArray, b: PackedByteArray) -> int:
	return -1 if a.is_empty() or b.is_empty() else absi(a[0] - b[0]) + 8


func run_callbacks() -> void:
	var now := _now()
	if Time.get_ticks_msec() - _faults_at > 200:
		_faults_at = Time.get_ticks_msec()
		_all_faults = _read("faults")
	if now - _alive_at > 1.0:
		_alive_at = now
		_write("people/%d" % me, {"name": _name, "alive": now})
		_look_for_dead(now)
	if not _fault("offline", false):
		_send()
		for id in _in.keys():
			_look_at(id)
	# One look at the clock for both, or what falls due between two looks is in neither list and its answer never comes.
	var tick := Time.get_ticks_msec()
	var due := _due.filter(func(d): return d[0] <= tick)
	_due = _due.filter(func(d): return d[0] > tick)
	for one in due:
		one[1].call()
	while not _coming.is_empty() and _coming[0][0] <= Time.get_ticks_msec():
		var one: Array = _coming.pop_front()
		if _in.has(one[1]):
			_arrive(one[1], one[2])


# --- Inside --------------------------------------------------------------------------------------

func _find(filters: Array) -> Array:
	var most := LISTED
	var found := []
	for id in all_lobbies():
		var l := state_of(id)
		if l.is_empty() or not l.kind in [PUBLIC, INVISIBLE] or not l.joinable or l.members.size() >= l.limit:
			continue
		if filters.all(func(f): return f is int or f.call(l)):
			found.append([id, l])
	for f in filters:
		if f is int:
			most = f
	found = found.slice(0, most)
	for one in found:
		_seen[one[0]] = {"data": one[1].data, "count": one[1].members.size(), "limit": one[1].limit}
	return found.map(func(one): return one[0])


func _let_in(id: int) -> int:
	var answer := [2]
	_change(id, func(l: Dictionary) -> bool:
		if me in l.members:
			answer[0] = 1
			return false
		if not l.joinable:
			answer[0] = 3
			return false
		if l.members.size() >= l.limit:
			answer[0] = 4
			return false
		l.members.append(me)
		l.beside[me] = {}
		answer[0] = 1
		return true)
	return answer[0]


func _take_out(id: int, who: int, how: int) -> void:
	_change(id, func(l: Dictionary) -> bool:
		if not who in l.members:
			return false
		l.members.erase(who)
		l.beside.erase(who)
		l["how"] = l.get("how", {})
		l.how[who] = how
		if l.owner == who and not l.members.is_empty():
			l.owner = l.members[0]
		return true)


func _look_for_dead(now: float) -> void:
	for id in _in:
		for who in _in[id].members:
			if who == me:
				continue
			var person := _read("people/%d" % who)
			if not person.is_empty() and not person.get("puppet", false) and now - person.alive > GONE_AFTER:
				_take_out(id, who, 4)


func _send() -> void:
	if _out.is_empty():
		return
	var out := _out
	_out = []
	for id in _in:
		var of_it := out.filter(func(o): return o[0] == id)
		if of_it.is_empty():
			continue
		var rev := _change(id, func(l: Dictionary) -> bool:
			for o in of_it:
				if o[1] == 0 and l.owner == me:
					l.data[o[2]] = o[3]
				elif o[1] != 0 and me in l.members:
					l.beside.get_or_add(me, {})[o[2]] = o[3]
			return true)
		for o in of_it:
			_mine.append([rev] + o)
			# Steam tells the one who wrote it, too.
			_later(_fault("delay_ms", 60), func() -> void:
				if _in.has(id):
					lobby_data_update.emit(1, id, id if o[1] == 0 else me))


func _look_at(id: int) -> void:
	var now := state_of(id)
	if now.is_empty() or now.rev == _known.get(id, 0):
		return
	_known[id] = now.rev
	_coming.append([Time.get_ticks_msec() + int(_fault("delay_ms", 60)), id, now])


func _arrive(id: int, now: Dictionary) -> void:
	var was: Dictionary = _in[id]
	# What was written here after this state isn't taken back.
	_mine = _mine.filter(func(m): return m[1] != id or m[0] > now.rev)
	for m in _mine + _out.map(func(o): return [0] + o):
		if m[1] == id and (m[2] != 0 or now.owner == me):
			(now.data if m[2] == 0 else now.beside.get_or_add(me, {}))[m[3]] = m[4]
	_in[id] = now
	for who in now.members:
		if not who in was.members:
			lobby_chat_update.emit(id, who, who, 1)
	for who in was.members:
		if not who in now.members:
			lobby_chat_update.emit(id, who, who, now.get("how", {}).get(who, 2))
	if not _in.has(id):
		return
	if now.data != was.data or now.owner != was.owner:
		lobby_data_update.emit(1, id, id)
	for who in now.members:
		if _in.has(id) and now.beside.get(who, {}) != was.beside.get(who, {}):
			lobby_data_update.emit(1, id, who)
	for line in now.chat:
		if _in.has(id) and line[0] > was.said:
			lobby_message.emit(id, line[1], line[2], 1)


func _as_owner(id: int, what: String, value: Variant) -> bool:
	if not _in.has(id) or _in[id].owner != me:
		return false
	_in[id][what] = value
	_change(id, func(l: Dictionary) -> bool:
		l[what] = value
		return true)
	return true


## Changes a lobby for everybody, one at a time. Returns which state came out, 0 if there is no such lobby.
func _change(id: int, change: Callable) -> int:
	var lock := folder.path_join("lobbies/%d.lock" % id)
	var since := Time.get_ticks_msec()
	while DirAccess.make_dir_absolute(lock) != OK:
		if Time.get_ticks_msec() - since > 2000:
			break                                # whoever held it is gone
		OS.delay_usec(300)
	var l := state_of(id)
	var rev := 0
	if not l.is_empty():
		if change.call(l):
			l.rev += 1
			if l.members.is_empty():
				DirAccess.remove_absolute(folder.path_join("lobbies/%d" % id))
			else:
				_write("lobbies/%d" % id, l)
		rev = l.rev
	DirAccess.remove_absolute(lock)
	return rev


func _later(ms: int, what: Callable) -> void:
	_due.append([Time.get_ticks_msec() + ms, what])


func _fault(what: String, otherwise: Variant) -> Variant:
	return faults.get(what, _all_faults.get(what, otherwise))


func _now() -> float:
	return Time.get_unix_time_from_system()


func _read(file: String) -> Dictionary:
	var f := FileAccess.open(folder.path_join(file), FileAccess.READ)
	var got = f.get_var() if f != null else null
	return got if got is Dictionary else {}


func _write(file: String, what: Dictionary) -> void:
	var path := folder.path_join(file)
	var part := "%s.%d.part" % [path, get_instance_id()]
	var f := FileAccess.open(part, FileAccess.WRITE)
	f.store_var(what)
	f.close()
	DirAccess.rename_absolute(part, path)
