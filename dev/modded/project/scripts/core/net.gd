extends Node
# Stands in for the match's connection. There is no real one: how far everybody is stands in the lobby.

enum Stage { OFF, CONNECTING, LOADING, READY, LIVE }

static var session = null
static var role := 0                         # 1 host, 2 joined
var stage := 0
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

func stop() -> void:
	role = 0
	stage = 0
	clients.clear()
