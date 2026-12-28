extends Node
# Stands in for the game's line to Steam: the same names, in our words. What is behind it is steam.gd.

signal lobby_created(result: int, lobby: int)
signal lobby_joined(lobby: int, permissions: int, locked: bool, response: int)
signal lobby_match_list(lobbies: Array)
signal lobby_chat_update(lobby: int, changed: int, maker: int, state: int)
signal lobby_data_update(success: int, lobby: int, member: int)
signal join_requested(lobby: int, friend: int)
signal persona_state_change(steam_id: int, flags: int)
signal lobby_message(lobby: int, user: int, message: String, chat_type: int)

const ENTER_OK := 1
const GIVE_UP := 20.0

static var i = null
var api = null
var on := false
var my_id := 0
var my_name := ""
var launch_lobby := 0
var give_up := GIVE_UP                       # shorter in tries
var answers_lost := 0                       # searches given up
var _asks := []                              # [{who, filters, done}], the first one is on its way
var _age := 0.0
var _asked := 0


func start() -> Dictionary:
	process_mode = Node.PROCESS_MODE_ALWAYS
	my_id = api.getSteamID()
	my_name = api.getPersonaName()
	for line in [lobby_created, lobby_joined, lobby_chat_update, lobby_data_update, join_requested, persona_state_change, lobby_message]:
		api.connect(line.get_name(), line.emit)
	api.lobby_match_list.connect(func(found: Array) -> void:
		_answer(found)
		lobby_match_list.emit(found))
	on = true
	return {"status": 0, "verbal": ""}


func _process(seconds: float) -> void:
	if not on:
		return
	api.run_callbacks()
	if not _asks.is_empty():
		_age += seconds
		if _age > give_up:
			answers_lost += 1
			_answer([])


## One search at a time. A newer one by the same asker takes the place of one that still waits.
func ask_lobbies(who: String, filters: Array, done: Callable) -> void:
	for at in range(_asks.size() - 1, 0, -1):
		if _asks[at].who == who:
			_asks.remove_at(at)
	_asks.append({"who": who, "filters": filters, "done": done})
	if _asks.size() == 1:
		_ask()


func asking(who: String) -> bool:
	return _asks.any(func(a): return a.who == who)


func _ask() -> void:
	_asked += 1
	_age = 0.0
	for f in _asks[0].filters:
		match f[0]:
			"str": api.addRequestLobbyListStringFilter(f[1], f[2], f[3] if f.size() > 3 else 0)
			"num": api.addRequestLobbyListNumericalFilter(f[1], f[2], f[3])
			"near": api.addRequestLobbyListNearValueFilter(f[1], f[2])
			"slots": api.addRequestLobbyListFilterSlotsAvailable(f[1])
			"dist": api.addRequestLobbyListDistanceFilter(f[1])
			"count": api.addRequestLobbyListResultCountFilter(f[1])
	api.requestLobbyList()


func _answer(found: Array) -> void:
	if _asks.is_empty():
		return
	var asked: Dictionary = _asks.pop_front()
	var before := _asked
	if asked.done.is_valid():
		asked.done.call(found)
	# Whoever got the answer may have asked again already.
	if not _asks.is_empty() and _asked == before:
		_ask()


func name_of(id: int) -> String:
	var called: String = api.getFriendPersonaName(id)
	return "" if called == "[unknown]" else called


func create_lobby(public: bool, most: int) -> void:
	api.createLobby(2 if public else 1, most)


func create_room(most: int) -> void:
	api.createLobby(3, most)


func join_lobby(id: int) -> void:
	api.joinLobby(id)


func leave_lobby(id: int) -> void:
	api.leaveLobby(id)


func lobby_data(id: int, key: String) -> String:
	return api.getLobbyData(id, key)


func set_lobby_data(id: int, key: String, value: String) -> void:
	api.setLobbyData(id, key, value)


func member_data(id: int, who: int, key: String) -> String:
	return api.getLobbyMemberData(id, who, key)


func set_member_data(id: int, key: String, value: String) -> void:
	api.setLobbyMemberData(id, key, value)


func set_joinable(id: int, yes: bool) -> void:
	api.setLobbyJoinable(id, yes)


func set_member_limit(id: int, most: int) -> void:
	api.setLobbyMemberLimit(id, most)


func member_limit(id: int) -> int:
	return api.getLobbyMemberLimit(id)


func member_count(id: int) -> int:
	return api.getNumLobbyMembers(id)


func members_of(id: int) -> Array[int]:
	var out: Array[int] = []
	for at in api.getNumLobbyMembers(id):
		out.append(api.getLobbyMemberByIndex(id, at))
	return out


func owner_of(id: int) -> int:
	return api.getLobbyOwner(id)


func blocked(_id: int) -> bool:
	return false


func server_time() -> int:
	return api.getServerRealTime()


func overlay_ready() -> bool:
	return true


func invite_dialog(id: int) -> void:
	api.activateGameOverlayInviteDialog(id)


func say_in_lobby(id: int, text: String) -> bool:
	return api.sendLobbyChatMsg(id, text)


func ping_place() -> String:
	return api.convertPingLocationToString(api.getLocalPingLocation().location)


func ping_between(a: String, b: String) -> int:
	return api.estimatePingTimeBetweenTwoLocations(api.parsePingLocationString(a).location, api.parsePingLocationString(b).location)
