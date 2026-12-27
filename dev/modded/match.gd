extends SceneTree
# dmm-lobby-mods-not-for-release
#
# Tries crates/dmm-core/lobby/modded/match.gd with several made-up PCs in one lobby: every way a match
# starts, ends and is left, and random evenings. After each step our window has to be where the player
# expects it, and after each evening the game has to be as it was without us.
#   godot --headless --script dev/modded/match.gd [-- <number of evenings> <seed>]

const STEP := 0.1

class Steam:                         # what everybody sees of the one lobby
	var number := 0
	var owner := 0
	var host := 0
	var state := "open"
	var people := []
	var marks := {}                  # [who, key] -> text, gone when they leave

class Session:
	var stage := 0
	var last_reason := ""
	var last_status := ""
	var to := 0
	func steam_client_of(id: int) -> bool:
		return to == id and id != 0

class Net:                           # the game's net.gd, as far as it is asked
	var role := 0
	var session := Session.new()

class Split:
	var i = null
	var owner_joining := false

class Link extends Node:
	var my_id := 0
	var steam: Steam
	func member_data(_lobby: int, who: int, key: String) -> String: return steam.marks.get([who, key], "")
	func set_member_data(_lobby: int, key: String, value: String) -> void: steam.marks[[my_id, key]] = value

class Lobby extends Node:
	signal ready_to_join
	var steam: Steam
	var pc
	var status := ""
	var link := Link.new()
	var listing := false
	var lobby: int:
		get: return steam.number if link.my_id in steam.people else 0
	var owner_id: int:
		get: return steam.owner
	var host_id: int:
		get: return steam.host
	var state: String:
		get: return steam.state
	var members: Dictionary:
		get:
			var out := {}
			for p in steam.people:
				out[p] = {}
			return out
	func _init() -> void:
		add_child(link)
	func name_of(id: int) -> String: return "Player %d" % id
	func joinable_now() -> bool: return lobby != 0 and host_id != link.my_id and state in ["ready", "playing"]
	func reopen() -> void:
		if steam.owner == link.my_id: steam.state = "open"

class Menu extends Control:
	var _on_lobby := false
	var times_closed := 0
	func _on_lobby_btn() -> void: _on_lobby = true
	func _close_lobby() -> void:
		_on_lobby = false
		times_closed += 1

class NetGame extends Node:
	var inside := false
	func in_match() -> bool: return inside

class Game extends Node:
	var tester_menu = null
	var net_game := NetGame.new()
	func _init() -> void: add_child(net_game)

class Look:
	func plain(text: String, most: int) -> String: return text.left(most)

class Line:
	var pc
	func raw(): return pc.lobby
	func game(): return pc.game
	func number() -> int: return pc.lobby.lobby
	func missing(_needs: Dictionary) -> Array: return []
	func script_of(path: String): return {"core/net.gd": pc.net, "core/mp_split.gd": pc.split}.get(path)

class Frame extends CanvasLayer:
	var page := "":
		set(to):
			page = to
			visible = to != ""

class Main:
	var how := ""
	func coming_in() -> String: return how

class Hub:
	var main := Main.new()
	var line := Line.new()
	var look := Look.new()
	var window := Frame.new()
	var notes := []
	var refuses := 0                 # how often the menu isn't ready to be covered yet
	func show_room(note := "") -> bool:
		if refuses > 0:
			refuses -= 1
			return false
		window.page = "room"
		notes.append(note)
		return true
	func step_aside() -> void: window.page = ""

class PC:
	var id := 0
	var steam: Steam
	var lobby := Lobby.new()
	var net := Net.new()
	var split := Split.new()
	var game := Game.new()
	var hub := Hub.new()
	var part

	func _init(of: Steam, number: int, root: Node, script: GDScript) -> void:
		id = number
		steam = of
		lobby.steam = of
		lobby.link.my_id = number
		lobby.link.steam = of
		hub.line.pc = self
		for n in [lobby, game, hub.window]:
			root.add_child(n)
		menu_up()
		lobby.ready_to_join.connect(connect_to_host)
		part = script.new()
		root.add_child(part)
		part.setup(hub)

	func menu_up() -> void:
		menu_down()
		game.tester_menu = Menu.new()
		game.add_child(game.tester_menu)

	func menu_down() -> void:
		if is_instance_valid(game.tester_menu):
			game.tester_menu.free()
		game.tester_menu = null

	func start() -> void:
		steam.host = id
		steam.state = "starting"
		menu_down()

	func map_up() -> void:           # the host is in
		net.role = 1
		net.session.stage = 4
		steam.state = "ready"

	func connect_to_host() -> void:
		net.role = 2
		net.session.to = steam.host
		net.session.stage = 1
		net.session.last_reason = ""
		net.session.last_status = "Connecting"

	func get_in() -> void:
		menu_down()
		game.net_game.inside = true
		net.session.stage = 4

	func close(why: String) -> void: # the connection ends, and with it the match on this PC
		net.role = 0
		net.session.stage = 0
		net.session.to = 0
		net.session.last_reason = why
		game.net_game.inside = false
		if not is_instance_valid(game.tester_menu):
			menu_up()

	func enter() -> void:
		steam.people.append(id)
		if steam.people.size() == 1:
			steam.number += 1
			steam.owner = id
			steam.host = 0
			steam.state = "open"
		hub.window.page = "room"

	func leave() -> void:
		steam.people.erase(id)
		for key in steam.marks.keys():
			if key[0] == id:
				steam.marks.erase(key)
		if steam.owner == id:
			steam.owner = steam.people[0] if not steam.people.is_empty() else 0
		hub.window.page = ""   # the room has nothing to show any more

	func let_go() -> void:
		part.let_go()
		part.free()
		for n in [lobby, game, hub.window]:
			if is_instance_valid(n):
				n.free()

var script_of_part: GDScript
var steam: Steam
var pcs := []
var checks := 0
var bad := 0
var story := []


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	script_of_part = GDScript.new()
	script_of_part.source_code = FileAccess.get_file_as_string((get_script() as Script).resource_path.get_base_dir().path_join("../../crates/dmm-core/lobby/modded/match.gd"))
	if script_of_part.reload() != OK:
		quit(1)
		return
	for way in get_method_list():
		if way.name.begins_with("way_"):
			begin(3)
			story = [way.name]
			call(way.name)
			end()
	var given := OS.get_cmdline_user_args()
	var evenings := int(given[0]) if given.size() > 0 else 200
	var first := int(given[1]) if given.size() > 1 else 1
	for n in evenings:
		seed(first + n)
		evening(first + n)
	print("%d checks, %d FAILED" % [checks, bad])
	quit(1 if bad > 0 else 0)


func check(what: String, good: bool) -> void:
	checks += 1
	if not good:
		bad += 1
		print("FAILED  %s: %s" % [" > ".join(story.slice(-12)), what])


func begin(count: int) -> void:
	steam = Steam.new()
	pcs = range(count).map(func(n): return PC.new(steam, n + 1, root, script_of_part))
	for pc in pcs:
		pc.hub.window.page = ""


func end() -> void:
	for pc in pcs:
		pc.part.let_go()
		check("PC %d: nothing of ours hears the game" % pc.id, pc.lobby.ready_to_join.get_connections().size() == 1)
		pc.let_go()
		pc.hub.line.pc = null        # or neither is ever freed


func pass_time(seconds := STEP) -> void:
	for n in maxi(1, int(seconds / STEP)):
		for pc in pcs:
			pc.part._process(STEP)


func all_in() -> void:
	for pc in pcs:
		pc.enter()
	pass_time()


func play(last := 3) -> void:
	pcs[0].start()
	pass_time()
	pcs[0].map_up()
	for pc in pcs.slice(1, last):
		pc.connect_to_host()
	pass_time()
	for pc in pcs.slice(1, last):
		pc.get_in()
	steam.state = "playing"
	pass_time()


func step(n: int) -> String: return pcs[n].part.state().step
func text(n: int) -> String: return pcs[n].part.state().text
func shown(n: int) -> bool: return pcs[n].hub.window.visible


func way_whole_match_and_again() -> void:
	all_in()
	for round_no in 3:
		pcs[0].start()
		pass_time()
		check("the host's window is out of the way", not shown(0))
		check("the others wait in the room", shown(1) and step(1) == "building" and "Player 1's game" in text(1))
		pcs[0].map_up()
		pcs[1].connect_to_host()
		pcs[2].connect_to_host()
		pass_time()
		check("on the way in", step(1) == "joining" and shown(1))
		pcs[1].get_in()
		pcs[2].get_in()
		steam.state = "playing"
		pass_time()
		check("nothing of ours over the match", not shown(0) and not shown(1) and not shown(2))
		pcs[0].close("")
		steam.state = "open"
		pcs[1].close("The host closed the game.")
		pass_time()
		check("the host reads who still has the end on the screen", pcs[0].part.not_back() == [pcs[2].id] and pcs[2].part.not_back().is_empty())
		pcs[2].close("The host closed the game.")
		pass_time()
		check("until they are back", pcs[0].part.not_back().is_empty())
		for n in 3:
			check("PC %d is back in the room" % n, shown(n) and step(n) == "open" and text(n) == "The match is over.")
			check("PC %d: no reproach" % n, not pcs[n].part.state().warn)


func way_guest_leaves_and_comes_back() -> void:
	all_in()
	play()
	pcs[1].close("Player 2 left the match.")
	pass_time()
	check("the room says it is running", shown(1) and step(1) == "can_go_in" and "still running" in text(1))
	pcs[1].part.go_in()
	pass_time()
	check("on the way in again", step(1) == "joining")
	pcs[1].get_in()
	pass_time()
	check("out of the way", not shown(1))


func way_late() -> void:
	pcs[0].enter()
	pcs[1].enter()
	pass_time()
	play(2)
	pcs[2].enter()
	pass_time()
	check("can go in", step(2) == "can_go_in" and text(2) == "The match is running.")
	var said := {}
	for how in ["ask", "no", "lacks", "yes"]:
		pcs[2].hub.main.how = how
		pass_time()
		said[text(2)] = true
		check("%s: they can go in and read what it does" % how, step(2) == "can_go_in" and "mods" in text(2) and pcs[2].part.state().warn == (how in ["no", "lacks"]))
	check("each in its own words", said.size() == 4)
	pcs[2].hub.main.how = ""
	pcs[0].close("")
	steam.state = "open"
	pass_time()
	check("no word about a match they weren't in", text(2) == "")


func way_doesnt_get_in() -> void:
	all_in()
	pcs[0].start()
	pass_time()
	pcs[0].map_up()
	pcs[1].connect_to_host()
	pass_time()
	pcs[1].close("Could not connect.")
	pass_time()
	check("says why, and lets them try again", step(1) == "can_go_in" and "Could not connect" in text(1) and pcs[1].part.state().warn)


func way_map_fails() -> void:
	all_in()
	pcs[0].start()
	pass_time()
	pcs[0].menu_up()
	steam.state = "open"
	pass_time()
	check("the host is back and hears it", shown(0) and "didn't come up" in text(0) and pcs[0].hub.notes == [text(0)])
	check("the others too", "didn't begin" in text(1))


func way_menu_not_ready_at_once() -> void:
	all_in()
	play()
	pcs[1].hub.refuses = 3
	pcs[1].close("left")
	pass_time()
	check("not there yet", not shown(1))
	pass_time(0.5)
	check("comes as soon as it can, once", shown(1) and pcs[1].hub.notes.size() == 1)
	pcs[1].hub.window.page = ""
	pass_time(0.5)
	check("and stays away once the player closed it", not shown(1))


func way_map_fails_with_a_reason() -> void:
	all_in()
	pcs[0].start()
	pass_time()
	pcs[0].lobby.status = "Not enough memory for this map."
	pcs[0].menu_up()
	steam.state = "open"
	pass_time()
	check("the game's own words", text(0) == "Not enough memory for this map.")


func way_host_gone_while_building() -> void:
	all_in()
	pcs[0].start()
	pass_time()
	pcs[0].leave()
	steam.state = "open"
	pass_time()
	check("the others hear who left", "Player 1 left before" in text(1))
	pcs[1].start()
	pass_time()
	pcs[1].map_up()
	pass_time()
	check("the next one can host", not shown(1) and step(2) == "can_go_in")


func way_host_gone_in_match() -> void:
	all_in()
	play()
	pcs[0].close("")
	pcs[0].leave()
	for n in [1, 2]:
		pcs[n].close("The host stopped answering.")
	pass_time()
	check("not offered a match that nobody runs", step(1) == "open" and step(2) == "open" and shown(1))
	pass_time(6.0)
	check("the lobby is open again", steam.state == "open")
	pcs[1].start()
	pass_time()
	check("and goes on", step(2) == "building" and "Player 2" in text(2))


func way_own_page() -> void:
	all_in()
	pcs[1].game.tester_menu._on_lobby = true
	pcs[1].hub.window.page = ""
	pass_time()
	check("our room instead of the game's page", shown(1) and not pcs[1].game.tester_menu._on_lobby)
	pcs[1].part.own_page(true)
	pass_time()
	check("the game's page if the player asked for it", not shown(1) and pcs[1].game.tester_menu._on_lobby)
	pcs[1].game.tester_menu._close_lobby()
	pass_time()
	pcs[1].game.tester_menu._on_lobby = true
	pass_time()
	check("asked for once", shown(1))


func way_normal_lobby_is_left_alone() -> void:
	# `number` is 0 for a lobby that isn't ours.
	var pc = pcs[0]
	pc.game.tester_menu._on_lobby = true
	pass_time()
	pc.menu_down()
	pass_time()
	pc.menu_up()
	pc.game.tester_menu._on_lobby = true
	pass_time()
	check("no window, no closed page", not shown(0) and pc.game.tester_menu._on_lobby and pc.hub.notes.is_empty())
	check("nothing written beside the player", steam.marks.is_empty())


func way_battle_alone_in_a_lobby() -> void:
	all_in()
	pcs[1].menu_down()
	pcs[1].net.role = 2
	pcs[1].net.session.stage = 4
	pass_time()
	check("out of the way", not shown(1))
	pcs[1].close("")
	pass_time()
	check("back, without a word about a match", shown(1) and text(1) == "" )


func way_no_searching_behind_the_menu() -> void:
	all_in()
	pcs[1].leave()
	pcs[1].lobby.listing = true      # the closed page notices that the lobby is gone
	pass_time(0.3)
	check("the game doesn't go on searching", not pcs[1].lobby.listing)
	pcs[1].game.tester_menu._on_lobby_btn()
	pcs[1].lobby.listing = true
	pass_time(0.3)
	check("on its own page it does", pcs[1].lobby.listing)
	pcs[2].leave()
	pcs[2].game.tester_menu._on_lobby = true
	pcs[2].lobby.listing = true
	pass_time(0.3)
	check("also when that opens as the lobby ends", pcs[2].lobby.listing)


func evening(number: int) -> void:
	begin(2 + randi() % 4)
	story = ["evening %d" % number]
	for n in 60:
		var pc = pcs.pick_random()
		var here: bool = pc.id in steam.people
		var up: bool = is_instance_valid(pc.game.tester_menu)
		var act: String = ["enter", "leave", "start", "map", "connect", "in", "out", "end", "crash", "page", "fail"].pick_random()
		match act:
			"enter" when not here: pc.enter()
			"leave" when here and up: pc.leave()
			"start" when here and up and steam.owner == pc.id and pc.net.role == 0: pc.start()
			"map" when steam.host == pc.id and steam.state == "starting" and here: pc.map_up()
			"connect" when here and up and pc.net.role == 0 and pc.lobby.joinable_now() and steam.host in steam.people: pc.part.go_in()
			"in" when here and pc.net.role == 2 and pc.net.session.stage == 1: pc.get_in()
			"out" when pc.net.role == 2: pc.close("left")
			"page" when here and up: pc.game.tester_menu._on_lobby = true
			"end", "fail" when steam.host == pc.id and here and not up:
				pc.close("")
				if steam.owner == pc.id: steam.state = "open"
				for other in pcs:
					if other.net.role == 2 and other.net.session.to == pc.id: other.close("The host closed the game.")
			"crash" when here:
				pc.leave()
				if pc.net.role == 1:
					for other in pcs:
						if other.net.role == 2 and other.net.session.to == pc.id: other.close("The host stopped answering.")
				pc.close("")
				pc.menu_up()
			_: continue
		story.append("%d %s" % [pc.id, act])
		var long := randf() < 0.3
		pass_time(6.0 if long else STEP)
		if long and not steam.people.is_empty():
			var owner = pcs[steam.owner - 1]
			check("the lobby is stuck in a match that is gone", steam.state in ["open", "starting"] or steam.host in steam.people or owner.net.role != 0 or not is_instance_valid(owner.game.tester_menu))
		pass_time()
		for p in pcs:
			look_at(p)
	end()


func look_at(p) -> void:
	var here: bool = p.id in steam.people
	var up: bool = is_instance_valid(p.game.tester_menu)
	var now: Dictionary = p.part.state()
	check("PC %d: our window lies over a match" % p.id, up or not p.hub.window.visible)
	check("PC %d: not in the room" % p.id, not here or not up or p.hub.window.visible)
	check("PC %d: the game's page is open under ours" % p.id, not here or not up or not p.game.tester_menu._on_lobby)
	check("PC %d: says %s without a lobby" % [p.id, now.step], here or now.step == "open")
	check("PC %d: the others read wrong whether we are back" % p.id, not here or steam.marks.get([p.id, "dmm_in"], "") == ("" if up else "1"))
	check("PC %d: sent into a match nobody runs" % p.id, now.step != "can_go_in" or (steam.host in steam.people and steam.state in ["ready", "playing"]))
