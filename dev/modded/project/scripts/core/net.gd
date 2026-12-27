extends Node
# Stands in for the match's connection. There is no real one: how far everybody is stands in the lobby.

enum Stage { OFF, CONNECTING, LOADING, READY, LIVE }

static var session = null
static var role := 0                         # 1 host, 2 joined
var stage := 0
var host := 0                                # whose match it is
var last_reason := ""
var last_status := ""
var clients := {}
var bind_ip := ""
var _address := ""
var _peer = null

func is_client() -> bool:
	return role == 2

func is_host() -> bool:
	return role == 1

func has_live_clients() -> bool:
	return role == 1 and not clients.is_empty()

func steam_client_of(number: int) -> bool:
	return role == 2 and number != 0 and host == number

func stop() -> void:
	host = 0
	role = 0
	stage = 0
	clients.clear()
