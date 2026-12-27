extends Node
# Stands in for how the game gets from a lobby into a match and back. The host builds the map, says so in the lobby, the
# others come in, and the match runs until `finish`.

const NET := preload("res://scripts/core/net.gd")
var game = null
var lobby = null
var build_s := 0.6                           # how long the host builds the map
var _left := 0.0
var _inside := false
var fails := ""                              # why the next map doesn't come up

func setup(of: Node, with: Node) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	game = of
	lobby = with
	lobby.starting.connect(_lobby_starting)
	lobby.ready_to_join.connect(_lobby_ready)

func _lobby_starting() -> void:
	if lobby.i_am_owner():
		NET.role = 1
		NET.session.stage = NET.Stage.LOADING
		_left = build_s
		game.enter_match()

func _lobby_ready() -> void:
	NET.role = 2
	NET.session.host = lobby.host_id
	NET.session.stage = NET.Stage.LIVE
	_inside = true
	game.enter_match()

func _process(seconds: float) -> void:
	if _left > 0.0:
		_left -= seconds
		if _left <= 0.0 and fails != "":
			lobby.reopen()
			lobby.status = fails
			fails = ""
			_back()
		elif _left <= 0.0:
			NET.session.stage = NET.Stage.LIVE
			_inside = true
			lobby.ready_to_join_now()
			lobby.playing_now()
	# The host's match is over, or its PC has gone: everybody else is thrown back to the menu.
	if _inside and NET.role == 2 and (lobby.lobby == 0 or lobby.state == "open" or not lobby.members.has(lobby.host_id)):
		_back()

func in_match() -> bool:
	return _inside

## Out of the match, while the others go on.
func walk_out() -> void:
	_back()

## The match is over. The host's lobby opens again.
func finish() -> void:
	if NET.role == 1:
		lobby.reopen()
	_back()

func _back() -> void:
	_inside = false
	NET.session.stop()
	NET.session.last_reason = ""
	game.leave_match()
