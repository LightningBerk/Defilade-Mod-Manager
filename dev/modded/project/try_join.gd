extends RefCounted
# From a lobby in the list to its room, with mods that this PC doesn't have: the page before joining, with the real
# "Get missing mods" and the real question behind it. The manager's part is played here: it answers in files.

const WORLD := preload("res://world.gd")
const PAGE := "join"
var t: Node
var helper: Helper


# What hub.gd uses of the helper's main.gd.
class Helper:
	extends Node
	var _listed := {}
	var _resting := {}
	var _private := {}
	var _asking: Node
	var _catchup: Node


func file(name: String) -> Dictionary:
	var path: String = t.api.resolve_path(name)
	var read = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return read if read is Dictionary else {}


func answer(name: String, what: Dictionary) -> void:
	var out := FileAccess.open(t.api.resolve_path(name), FileAccess.WRITE)
	out.store_string(JSON.stringify(what))


# As main.gd does when the mods that run have changed.
func now_runs(mods: Array) -> void:
	helper._asking.set_mods(mods)
	t.hub.set_mods(mods, "1.3.2")


func says(text: String) -> bool:
	return await t.until(func(): return text in t.words())


## The parts of the helper that the page speaks to, as main.gd puts them together.
func with_helper(to: Node) -> Node:
	t = to
	# Tries run side by side with the same scripts. The files between game and manager are in our own folder.
	var own := OS.get_user_data_dir().path_join("helper")
	DirAccess.make_dir_recursive_absolute(own)
	for name in DirAccess.get_files_at(t.api.folder):
		DirAccess.copy_absolute(t.api.folder.path_join(name), own.path_join(name))
	t.api.folder = own
	helper = Helper.new()
	t.add_child(helper)
	helper._asking = t.api.load_script("asking.gd").new()
	helper._asking.setup(t.api)
	helper.add_child(helper._asking)
	helper._catchup = t.api.load_script("catchup.gd").new()
	helper._catchup.setup(t.api, helper._asking)
	helper.add_child(helper._catchup)
	t.hub.main = helper
	await t.get_tree().process_frame
	return helper


func run(to: Node) -> void:
	await with_helper(to)
	var hub = t.hub
	now_runs(WORLD.mods([1, 5]))

	var host: Node = t.robot("Marta")
	host.open_modded(WORLD.texts("Friday night", WORLD.mods([0, 1, 4]), {"host": "Marta"}))
	await t.until(func(): return host.lobby.lobby != 0 and host.link.lobby_data(host.lobby.lobby, "game") == "dmm_modded")
	var id: int = host.lobby.lobby
	await t.wait(0.3)
	t.me.steam.requestLobbyData(id)
	await t.wait(0.3)
	hub.open()
	hub.window.go(PAGE, t.row_of(id))
	t.ok("the page opens with the lobby's name", hub.window.page == PAGE and await says("Friday night"))
	t.ok("it names what is missing", "Warhammer 40,000: Dark Millennium" in t.words() and "You don't have it" in t.words())
	t.ok("in the list's words, with its host", "1 to get" in t.words() and "Hosted by Marta" in t.words(), t.words())
	t.ok("and what comes of it", "stays off for everyone" in t.words())
	t.ok("joining is possible all the same", t.button("Join anyway") != null)
	t.ok("the manager hears which lobby this is", await t.until(func(): return file("here.json").get("aim") == str(id)))

	t.button("Get them first").grab_focus()
	await t.key(KEY_ENTER)
	t.ok("the list goes to the manager by a press", await t.until(func(): return file("wanted.json").has("text")))
	var text := str(file("wanted.json").get("text", ""))
	t.ok("with all mods of the lobby", "Defilade mod list \"Lobby Friday night\": 3 mods" in text and "warhammer" in text and "bigger_squads" in text, text)
	t.ok("the player hears where to go", await says("Go to Defilade Mod Management") or await says("Open Defilade Mod Management"))
	t.ok("and can send it again", t.button("Send the list again") != null)
	t.ok("Enter once more only does that, it doesn't join", t.button("Send the list again").has_focus())
	answer("opened.json", {"number": file("wanted.json").get("number", 0)})
	t.ok("once the manager shows it, the page says so", await says("has the list open"))
	t.ok("and offers it no more", t.button("Send the list again") == null and t.button("Get them first") == null)

	# The host turns on another mod meanwhile, and the list of lobbies reads it.
	host.link.set_lobby_data(id, "mm_mods", WORLD.texts("", WORLD.mods([0, 1, 4, 6])).mm_mods)
	host.link.set_lobby_data(id, "mm_n", "4")
	await t.wait(0.3)
	t.me.steam.requestLobbyData(id)
	await t.wait(0.3)
	hub.window.page_of(PAGE).update(t.row_of(id))
	t.ok("another mod in the lobby is noticed", await says("have changed since") and "Tank Expansion Pack" in t.words())
	await t.wait(0.1)
	t.ok("and the new list can be sent", await t.press("Send the new list") and "tank_pack" in str(file("wanted.json").get("text", "")))
	hub.window.page_of(PAGE).update(t.row_of(id).merged({"state": "playing"}, true))
	t.ok("a battle that has begun meanwhile is told", await says("The battle has begun"))
	hub.window.page_of(PAGE).update(t.row_of(id).merged({"removed": true}, true))
	await t.wait(0.1)
	t.ok("whoever was removed hears it here, too", await says("The host removed you") and t.button("Join anyway").disabled)
	hub.window.page_of(PAGE).gone()
	t.ok("a lobby that isn't listed any more is named as that", await says("no longer has this lobby") and t.button("Join anyway") != null)
	hub.window.page_of(PAGE).update(t.row_of(id))

	# The manager loads one after the other. One of them has other files, one is only turned off.
	now_runs(WORLD.mods([1, 5, 0]))
	t.ok("one that has arrived is ticked off", await t.until(func(): return "You have these" in t.words() or "YOU HAVE THESE" in t.words()))
	var other := WORLD.mod(6)
	other.print = "ffffffffffff"
	now_runs(WORLD.mods([1, 5, 0]) + [other])
	t.ok("the same version with other files is no match", await says("other files"))
	t.ok("and the manager hears of it", await t.until(func(): return file("here.json").get("other_files") == ["tank_pack"]))
	helper._resting = {"tank_pack": {"name": "Tank Expansion Pack", "version": "0.4", "print": WORLD.mod(6).print}}
	now_runs(WORLD.mods([1, 5, 0]))
	t.ok("one that is turned off is no download", await t.until(func(): return "urned off" in t.words()))
	await t.shot("join-off")
	now_runs(WORLD.mods([1, 5, 0, 6]))
	t.ok("with everything there it says so", await says("You have everything that this lobby needs."))
	t.ok("and the button is just Join", t.button("Join") != null and t.button("Join").text.to_lower() == "join")
	await t.shot("join-all-there")
	t.ok("joining", await t.press("Join"))
	t.ok("leads into the lobby", await t.until(func(): return t.me.lobby.lobby == id))
	t.ok("and to its room", await t.until(func(): return hub.window.page == "room"))
	t.ok("the lobby isn't only chosen any more", await t.until(func(): return file("here.json").get("lobby") == str(id) and not file("here.json").has("aim")))
	hub.line.leave()
	await t.until(func(): return t.me.lobby.lobby == 0)

	# Back to the list without joining.
	hub.open()
	hub.window.go(PAGE, t.row_of(id))
	await t.wait(0.3)
	await t.key(KEY_ESCAPE)
	t.ok("Esc leads back to the list", hub.window.page == "browser")
	t.ok("and the manager forgets the lobby", await t.until(func(): return not file("here.json").has("aim")))

	# After a restart that the manager led to this lobby.
	answer("back.json", {"number": 7, "lobby": str(id), "seat": "", "join": true})
	t.ok("after a restart the chosen lobby is joined by itself", await t.until(func(): return t.me.lobby.lobby == id, 6.0))
	t.ok("and its room opens", await t.until(func(): return hub.window.page == "room"))

	# The question about mods over our room. Marta has the helper too: here she writes what hers would.
	var consent = helper._asking.consent
	host.link.set_member_data(id, "dmm", "2")
	host.link.set_member_data(id, "dmm_se", "1.3.2")
	host.link.set_member_data(id, "dmm_mods", consent.get_script().pack(WORLD.mods([0, 1, 4, 6])))
	now_runs(WORLD.mods([1, 5, 0]))
	t.ok("inside, the same mod is missing as on the page before", await t.until(func(): return consent.missing().map(func(m): return m.id) == ["tank_pack"], 8.0), str(consent.missing()))
	await t.wait(1.5)
	await t.shot("join-inside-missing")
	now_runs(WORLD.mods([1, 5, 0, 6]))
	t.ok("then everybody is asked", await t.until(func(): return consent.asks_me(), 8.0), consent.state())
	await t.wait(1.5)
	await t.shot("join-inside-asked")
	t.ok("agreeing", await t.press("Agree"))
	t.ok("is passed on", await t.until(func(): return host.link.member_data(id, t.me.number, "dmm_said").begins_with("y.")))
	host.link.set_member_data(id, "dmm_said", host.link.member_data(id, t.me.number, "dmm_said"))
	t.ok("and with both answers the mods may be on", await t.until(func(): return consent.state() == "yes", 8.0), consent.state())

	# Lobbies in which nobody gets a place, seen from the page.
	hub.line.leave()
	await t.until(func(): return t.me.lobby.lobby == 0)
	t.me.lobby.status = ""
	var full: int = WORLD.put(t.me.steam, "Full house", WORLD.mods([0]), 4, {}, 4)
	t.me.steam.requestLobbyData(full)
	await t.wait(0.3)
	hub.window.go(PAGE, t.row_of(full).merged({"loader": "1.4.0"}, true))
	t.ok("an older DefiladeSE here is named", await says("Your DefiladeSE is version 1.3.2, and the host has 1.4.0"))
	t.ok("and that it is full", "All places are taken" in t.words())
	await t.press("Join")
	t.ok("a full lobby: the page stays, and the game's own words say why", await t.until(func(): return hub.line.joining() == 0 and hub.window._news.text != "") and hub.window.page == PAGE, hub.window._news.text)
	await t.shot("join-full")
	hub.window.back()
	var many := range(60).map(func(n): return WORLD.mod(n).merged({"id": "m%d" % n, "name": "Mod number %d" % n, "kind": "everyone", "asks": n % 3}, true))
	var big: int = WORLD.put(t.me.steam, "Everything at once", many, 1)
	t.me.steam.requestLobbyData(big)
	await t.wait(0.3)
	hub.window.go(PAGE, t.row_of(big))
	t.ok("sixty mods to get, in the host's order", await says("(60)") and "Mod number 0" in t.words())
	await t.shot("join-sixty")
