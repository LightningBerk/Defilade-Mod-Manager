extends Node
# The made-up game with the main menu and the lobbies of dev/modded, for the ways of play.mjs that go through Modded
# Multiplayer. Here with the real DefiladeSE and helper, and two programs on one made-up Steam. run.sh puts this into a
# copy of dev/modded/project. The host's copy opens a lobby from our own window's parts and agrees to everything. With
# DMM_ROLE=friend it opens none, but joins the player's lobby and says that it's ready.

const PC := preload("res://pc.gd")
const GAME := preload("res://game.gd")
const NET := preload("res://scripts/core/net.gd")
const NET_GAME := preload("res://scripts/core/net_game.gd")

var folder := OS.get_environment("DMM_STEAM")
var is_friend := OS.get_environment("DMM_ROLE") == "friend"
var is_host := OS.get_environment("DMM_ROLE") in ["host", "friend"]   # the copy that plays by itself
var se: Node
var me: Node
var opened := false
var told := ""

func _ready() -> void:
	name = "Stage"                   # "Main" is the game's own object, below
	me = PC.new()
	add_child(me)
	me.setup(folder.path_join("net"), 1 if is_host else 2, "Ana" if is_host else "Sam", true)
	for part in ["mp_split", "solo_split"]:
		var script = load("res://scripts/core/%s.gd" % part)
		script.i = script.new()
		add_child(script.i)
	var game := GAME.new()
	game.name = "Main"
	game.lobby = me.lobby
	get_tree().root.add_child.call_deferred(game)
	await get_tree().process_frame
	game.net_game = NET_GAME.new()
	game.net_game.setup(game, me.lobby)
	game.add_child(game.net_game)
	NET.session = NET.new()
	NET.session.name = "NetSession"
	game.net_game.add_child(NET.session)
	game.open_menu()
	if not is_host:
		var hands: Node = load("res://hands.gd").new()
		hands.folder = folder
		hands.say = me.lobby.say
		add_child(hands)
	var here := OS.get_executable_path().get_base_dir()
	if "DefiladeSE" in FileAccess.get_file_as_string(here.path_join("libsentry.windows.release.x86_64.dll")):
		var script := GDScript.new()
		script.source_code = FileAccess.get_file_as_string(here.path_join("mods/DefiladeSE/core/DefiladeSE.gd"))
		script.reload(false)
		se = script.new()
		se.name = "DefiladeSE"
		get_tree().root.add_child(se)
	var args := OS.get_cmdline_user_args()
	if "+connect_lobby" in args:
		await get_tree().create_timer(1.0).timeout
		me.lobby.join(int(args[args.find("+connect_lobby") + 1]))

func _process(_seconds: float) -> void:
	if not is_host or se == null or not se.mods.has("dmm_lobby") or not is_instance_valid(se.mods.dmm_lobby.instance):
		return
	var helper = se.mods.dmm_lobby.instance
	if helper._modded == null or helper._asking == null:
		return
	if is_friend:
		_come_along()
	elif not opened:
		opened = true
		helper._modded.line.open({"title": "Snow night", "public": true, "password": "", "words": {}})
	var consent = helper._asking.consent
	if consent.asks_me():
		consent.answer(true, consent.question)
	# What everybody agreed to, as the host's PC sees it.
	var now := "%s %d" % [consent.state(), me.lobby.members.size()]
	if now != told:
		told = now
		FileAccess.open(folder.path_join("host-runs.txt"), FileAccess.WRITE).store_string(now)

func _come_along() -> void:
	if me.lobby.lobby != 0:
		if not me.lobby.is_ready(me.number):
			me.lobby.set_ready(true)
	elif not opened:
		for id in me.steam.all_lobbies():
			opened = true
			me.lobby.join(id)
