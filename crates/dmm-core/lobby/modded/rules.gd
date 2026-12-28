extends RefCounted
# The settings of a match: which game, which rules, tickets, teams, armies, bots, fog, army cap and
# the waves of Defend. It knows no window. Everything it changes is one of the game's own words in
# the lobby, and wherever the game has a function for a change, that function does it. So a player
# without the manager has the same match, and what depends on a setting (seats, the first map, how
# many may join) stays the game's business.
#
# What we add is only the way there: any value at once instead of stepping through all of them, and
# numbers between the game's own steps where the game takes any number.

# Without these there is no page at all.
const NEEDS := {
	"core/net_lobby.gd": ["lobby", "state", "seats", "i_am_owner", "map_word", "set_map_word", "rts",
		"front_game", "sandbox", "seats_now", "side_members", "fog_level", "rts_data", "set_rts_data",
		"fit_members", "_arbitrate", "owner_id", "members", "seat_of"],
	"core/lobby_games.gd": ["games", "soon_games", "shown", "game", "game_of", "listed", "next_game",
		"fronts", "first_front", "is_front_word", "front_generated", "_roll_first", "FRONTLINES", "KEY_FRONT", "KEY_SOON"],
	"modes/rts_lobby.gd": ["rules", "lines", "tickets", "layout", "set_layout", "three", "armies",
		"step_army", "infantry", "igen", "WORD", "KEY_RULES", "KEY_TICKETS", "KEY_LAYOUT", "KEY_ARMIES",
		"KEY_GROUND", "KEY_SIZE", "KEY_GEN", "KEY_IGEN", "KEY_BOTS"],
	"core/match_seats.gd": ["LAYOUTS", "word", "seats", "seat_side", "from_text", "to_text"],
	"core/faction.gd": ["NAME"],
	"ui/step_way.gd": ["way"],
}
# Without one of these only its own rows are missing, and `missing` names them.
const MORE := {
	"supply lines": {"logistics/supply_lines.gd": ["offered"]},
	"infantry": {"modes/infantry_mode.gd": ["WORD"]},
	"conquest": {"modes/rts_conquest.gd": ["off", "front_off", "start_tickets"],
		"core/net_lobby.gd": ["conquest", "set_conquest", "assault"]},
	"frontlines infantry": {"modes/front_infantry.gd": ["enabled", "of_lobby", "KEY"],
		"core/lobby_games.gd": ["step_front_mode"]},
	"frontlines teams": {"core/net_lobby.gd": ["front_seats", "step_front_seats", "front_three_on", "KEY_FRONT_SEATS"]},
	"defend": {"modes/front_defend.gd": ["of_lobby", "LOBBY_WORD"],
		"modes/front_defend_setup.gd": ["of_lobby", "CHOICES", "LOBBY_ROWS", "label", "value", "note", "text", "KEY"]},
	"bots": {"logistics/rts_seat.gd": ["on", "ids", "word", "known", "in_mode"],
		"modes/rts_lobby.gd": ["bots", "_put_bots"]},
	"frontlines bots": {"logistics/front_bots.gd": ["on", "bots", "_put", "KEY", "AI_KEY", "commander",
		"step_commander", "commander_word", "POLICY"]},
	"ai supply": {"logistics/ai_supply.gd": ["STEPS", "KEY", "word", "of_lobby", "lobby_shown"]},
	"ai general": {"logistics/ai_general_pick.gd": ["ids", "KEY", "word", "of_lobby", "lobby_shown"]},
	"army cap": {"logistics/army_cap.gd": ["SIZES", "KEY", "lobby_shown", "lobby_auto", "of_lobby",
		"size_of_lobby", "lobby_word", "lobby_warn", "SKIRMISH"]},
	"skirmish cap": {"logistics/skirmish_cap.gd": ["enabled", "KEY", "AUTO", "choice_of", "word", "lobby_forces"]},
	"search and destroy bots": {"core/net_lobby.gd": ["hunt", "ai_seats"]},
	"search and destroy teams": {"modes/hunt_slots.gd": ["LAYOUT_ORDER", "layout_word"],
		"core/net_lobby.gd": ["hunt", "hunt_layout", "_set_layout"]},
	"black fog": {"ui/black_fog.gd": ["off"]},
	"runs on": {"core/lobby_host.gd": ["offered", "busy", "can_run", "seated", "by_hand", "value", "KEY_PICK"]},
	"maps": {"world/map_gen.gd": ["from_code"], "ui/map_gen_preview.gd": ["let_go"]},
}

const HUNT := "SEARCH AND DESTROY"
const LEAST_TICKETS := 20
const MOST_TICKETS := 9999
const TICKETS := [0, 20, 100, 200, 400, 1000]   # one line of buttons. Any other number can be typed beside them
const SHORT_WAYS := [20, 1000]        # Conquest with these is one press away
const LEAST_CAP := 10
const MOST_CAP := 200                # the game takes no more from a lobby
# Dials of Defend that are in the lobby's words and count in the match, but not on the game's page.
const QUIET_DIALS := ["grow", "room", "hq", "supply", "men", "fob"]
const MOST_WORD := 4000              # letters of one text in a set-up. The waves of Defend are the longest

const NAMES := {
	"SKIRMISH RTS": "Skirmish", "FRONTLINES": "Frontlines", "INFANTRY": "Infantry", "DEFEND": "Defend",
	"SANDBOX": "Sandbox", "SQUADS": "Squads", "SEARCH AND DESTROY": "Search and Destroy",
}
const ABOUT := {
	"SKIRMISH RTS": "Build a base and an army on one battlefield.",
	"FRONTLINES": "The long war for a whole region.",
	"INFANTRY": "Men on foot in a city or a village. No tanks, no aircraft.",
	"DEFEND": "Together against waves that grow.",
	"SANDBOX": "The battle that you set up on Defilade's own Sandbox page.",
}
const SIDES := ["West", "East"]

var problem := ""                    # why there is no page. Then nothing here does anything
var lacks: PackedStringArray = []    # rows that an update of the game took away

var _line
var _s := {}                         # file -> script
var _off := {}                       # names in MORE that can't be used


# A lobby that is only listed. It answers what the game's own functions ask a lobby, from the few
# texts that Steam tells about it. All of that comes from strangers.
class Listed extends RefCounted:
	var read: Callable
	var long_number := RegEx.create_from_string("[0-9]{10}")
	var tickets := ""                # its key. Godot finds a number in any text, also one that is too large
	var seats := {}
	var lobby := 0

	# Godot writes a line into the log for each number that is far too large, at every look at the list.
	func rts_data(key: String) -> String:
		var text := String(read.call(key)).left(MOST_WORD)
		if long_number.search(text) != null or (key == tickets and not text.is_valid_int()):
			return ""
		return text

	func map_word() -> String:
		return rts_data("map")

	func i_am_owner() -> bool:
		return false


func setup(hub) -> void:
	_line = hub.line
	_s = {}
	_off = {}
	lacks = []
	var gone: Array = _line.missing(NEEDS)
	problem = "" if gone.is_empty() else "Defilade changed its lobby, so the match can't be set here until this is updated."
	if problem != "":
		push_warning("Modded Multiplayer's settings need: " + ", ".join(PackedStringArray(gone)))
		return
	for file: String in NEEDS:
		_s[file] = _line.script_of(file)
	for name: String in MORE:
		gone = _line.missing(MORE[name])
		if not gone.is_empty():
			_off[name] = true
			lacks.append("%s (%s)" % [name, gone[0]])
		for file: String in MORE[name]:
			if not _s.has(file):
				_s[file] = _line.script_of(file)


func _with(name: String) -> bool:
	return not _off.has(name)


func _games() -> Script:
	return _s["core/lobby_games.gd"]


func _rts() -> Script:
	return _s["modes/rts_lobby.gd"]


func _seats() -> Script:
	return _s["core/match_seats.gd"]


func _lobby():
	return _line.raw() if problem == "" and _line.number() != 0 else null


## Why nothing can be changed at the moment, or "".
func why_not() -> String:
	if problem != "":
		return problem
	var lb = _lobby()
	if lb == null:
		return "You aren't in a lobby."
	if not lb.i_am_owner():
		return "Only the host changes the match."
	if String(lb.state) != "open":
		return "The match has started."
	return String(_s["core/lobby_host.gd"].busy(lb)) if _with("runs on") else ""


# --- What is set -------------------------------------------------------------------------------

## Everything that can be set in this lobby, in the order in which people decide it. Each row has
## `key`, `part` ("game", "sides", "rules", "waves"), `label`, `now` (id), `shown` (in words) and:
##   choices   [{"id", "text", "off": why it can't be chosen or ""}]
##   number    [least, most, unit], where a number of one's own works as well
##   acts      [{"id", "text"}], things to do instead of values
##   note      a sentence about what is chosen
##   more      true for what most people leave alone
func rows() -> Array:
	var lb = _lobby()
	if lb == null:
		return []
	var out := [_row_game(lb)]
	if out[0].locked:
		return out
	var game := String(_games().shown(lb))
	if lb.sandbox():
		out[0].note = "It uses the battle from Defilade's own Sandbox page. Set it up there before you start."
	if lb.rts():
		_rows_rts(lb, out)
	elif lb.front_game():
		_rows_front(lb, out)
	elif not lb.sandbox():
		if _with("search and destroy teams") and lb.hunt():
			_row_hunt_teams(lb, out)
		if _hunt(lb):
			_row_bots(lb, out)
		out[0].note = "Everything else about it is set on Defilade's own lobby page."
	_row_fog(lb, out)
	_row_cap(lb, out)
	_row_runs(lb, out)
	return out


func row(key: String) -> Dictionary:
	for r in rows():
		if r.key == key:
			return r
	return {}


func _row(key: String, part: String, label: String, now, shown: String, choices := [], note := "") -> Dictionary:
	return {"key": key, "part": part, "label": label, "now": str(now), "shown": shown, "choices": choices,
		"number": [], "acts": [], "note": note, "more": false, "locked": false}


func _choice(id, text: String, off := "") -> Dictionary:
	return {"id": str(id), "text": text, "off": off}


## The name of a game as we write it.
static func called(word: String) -> String:
	return NAMES.get(word, word.left(1) + word.substr(1).to_lower())


# Only names that Defilade itself has now, because the word can come from a stranger's lobby.
func _name_of(game: String) -> String:
	if _with("infantry") and game == String(_s["modes/infantry_mode.gd"].WORD):
		return "Infantry"
	return called(game) if NAMES.has(game) or _games().games().has(game) else "Another game"


func _row_game(lb) -> Dictionary:
	var now := String(_games().shown(lb))
	var soon: Array = _games().soon_games()
	var choices := []
	for word: String in _games().games():
		choices.append(_choice(word, _name_of(word), "Defilade hasn't opened this one yet." if soon.has(word) else ""))
	var out := _row("game", "game", "Game", now, _name_of(now), choices,
		ABOUT.get("INFANTRY" if _name_of(now) == "Infantry" else now, ""))
	if soon.has(now):
		out.note = "Defilade hasn't opened this one yet. Choose another."
		out.locked = true
	return out


func _rows_rts(lb, out: Array) -> void:
	var infantry: bool = _rts().infantry(lb)
	var push: bool = _is_breakthrough(lb)
	var conquest := _is_conquest(lb)
	var tickets := int(_rts().tickets(lb))
	var with := [_choice("conquest", "Conquest")]
	for n in SHORT_WAYS:
		with.append(_choice("conquest:%d" % n, "Conquest %d" % n))
	var fought := "conquest:%d" % tickets if tickets in SHORT_WAYS else "conquest"
	var said := "Conquest" + (" %d" % tickets if tickets > 0 else "")
	if push:
		out.append(_row("rules", "game", "Mode", "push", "Breakthrough", [], "It comes with the map. Choose another map for Conquest."))
	elif infantry:
		out.append(_row("rules", "game", "Mode", fought, said, with, "Infantry is always played for tickets."))
	elif _with("conquest") and not _s["modes/rts_conquest.gd"].off:
		var now := "supply" if _rts().lines(lb) else (fought if conquest else "legacy")
		var choices := with + [_choice("legacy", "Legacy")]
		if _with("supply lines") and _s["logistics/supply_lines.gd"].offered():
			choices.append(_choice("supply", "Supply lines"))
		var about := {
			"conquest": "Hold more flags than the others. Their tickets run down, and so do yours for every man you lose.",
			"legacy": "No tickets. Take the enemy's base.",
			"supply": "Conquest, and flags only count with a way back to your base.",
		}
		out.append(_row("rules", "game", "Mode", now, said if now == fought else _text_of(choices, now), choices,
			about[now.get_slice(":", 0)]))
	if conquest and _with("conquest"):
		_row_tickets(lb, out)
	_row_teams(lb, out, push)
	if not _rts().three(lb):
		var armies: Array = _rts().armies(lb)
		for side in 2:
			var choices := []
			for i in _s["core/faction.gd"].NAME.size():
				choices.append(_choice(i, _army(i)))
			out.append(_row(["west", "east"][side], "sides", SIDES[side], int(armies[side]), _army(armies[side]), choices))
	_row_bots(lb, out)


# Breakthrough is part of the map's code. While a new map is drawn the old code still counts.
func _is_breakthrough(lb) -> bool:
	if not _rts().infantry(lb):
		return false
	var city = _rts().igen(lb)
	return city != null and "attacker" in city and int(city.attacker) >= 0


# 1 is the game's own number for it, in all versions we have read. A listed lobby has no `rts`.
func _is_conquest(lb) -> bool:
	return int(_rts().rules(lb)) == _conquest_number()


func _conquest_number() -> int:
	var config = _line.script_of("core/match_config.gd")
	var names = config.get_script_constant_map().get("RtsRules") if config != null else null
	return int(names.get("CONQUEST", 1)) if names is Dictionary else 1


func _army(i) -> String:
	var names: Array = _s["core/faction.gd"].NAME
	return called(String(names[clampi(int(i), 0, names.size() - 1)]))


func _text_of(choices: Array, id) -> String:
	for c in choices:
		if c.id == str(id):
			return c.text
	return str(id)


func _row_tickets(lb, out: Array) -> void:
	var now := int(_rts().tickets(lb))
	var choices := []
	for n in TICKETS:
		choices.append(_choice(n, "Usual" if n == 0 else str(n)))
	var row := _row("tickets", "game", "Tickets", now, "Usual" if now <= 0 else str(now), choices)
	row.number = [LEAST_TICKETS, MOST_TICKETS, ""]
	if now <= 0:
		row.note = "150 a side, unless an update of Defilade changes it." if not _rts().infantry(lb) \
			else "More on a larger map: Defilade decides."
	elif now < 100:
		row.note = "A short match: every man lost costs his side one of these %d." % now
	elif now >= 1000:
		row.note = "A long match. Losing flags empties any number in the same time, so what grows is how many men each side can lose."
	else:
		row.note = "For each side. Every man lost costs one, a lost base 25. Flags drain the rest."
	out.append(row)


func _row_teams(lb, out: Array, push: bool) -> void:
	var now: Vector2i = _rts().layout(lb)
	var game = _line.script_of("core/game.gd")
	var three: bool = game == null or not "three_sides_on" in game or bool(game.three_sides_on)
	var choices := []
	for lay: Vector2i in _seats().LAYOUTS:
		var off := ""
		if lay.x > 2 and not three:
			off = "This version of Defilade has only two sides."
		elif lay.x > 2 and push:
			off = "Breakthrough has only two sides."
		choices.append(_choice(_seats().to_text(lay), _teams(lay), off))
	choices.sort_custom(func(a, b): return _size_of(a.id) < _size_of(b.id))
	var row := _row("teams", "game", "Teams", _seats().to_text(now), _teams(now), choices)
	if now.x > 3:
		row.note = "%d players, everybody for themselves." % now.x
	elif now.x == 3:
		row.note = "Blue, Red and Rebels, each against the other two."
	out.append(row)


func _row_hunt_teams(lb, out: Array) -> void:
	var slots: Script = _s["modes/hunt_slots.gd"]
	var now: Vector2i = lb.hunt_layout()
	var all: Array = slots.LAYOUT_ORDER.duplicate()      # the game's own list can't be sorted
	all.sort_custom(func(a, b): return a.x * 100 + a.y < b.x * 100 + b.y)
	var choices := []
	for lay: Vector2i in all:
		choices.append(_choice("%d,%d" % [lay.x, lay.y], String(slots.layout_word(lay.x, lay.y))))
	out.append(_row("teams", "game", "Teams", "%d,%d" % [now.x, now.y], String(slots.layout_word(now.x, now.y)), choices))


func _teams(lay: Vector2i) -> String:
	return "Free for all" if lay.x > 3 and lay.y == 1 else String(_seats().word(lay.x, lay.y))


# Two sides first, then by how many can play.
func _size_of(id: String) -> int:
	var lay: Vector2i = _seats().from_text(id)
	return lay.x * 100 + lay.y


func _row_bots(lb, out: Array) -> void:
	if not _can_bots(lb):
		if _with("ai general") and lb.rts() and _s["logistics/ai_general_pick.gd"].lobby_shown(lb):
			var pick: Script = _s["logistics/ai_general_pick.gd"]
			var choices := []
			for id in pick.ids():
				choices.append(_choice(id, called(pick.word(id))))
			out.append(_row("general", "sides", "AI general", pick.of_lobby(lb), called(pick.word(pick.of_lobby(lb))), choices))
		return
	var held := bots()
	var kinds := {}
	for seat in held:
		kinds[held[seat]] = true
	var choices := []
	for kind in bot_kinds():
		choices.append(_choice(kind.id, kind.name))
	var now: String = kinds.keys()[0] if kinds.size() == 1 else ""
	var shown := "None" if held.is_empty() else ("%d, %s" % [held.size(), _text_of(choices, now) if now != "" else "mixed"])
	var row := _row("bots", "sides", "Bots", now, shown, choices if not held.is_empty() and choices.size() > 1 else [])
	var free: bool = not _free_seats(lb).is_empty()
	if free or not held.is_empty():
		row.acts.append({"id": "against", "text": "Play against bots"})
	if free:
		row.acts.append({"id": "fill", "text": "Fill every seat"})
	if not held.is_empty():
		row.acts.append({"id": "none", "text": "No bots"})
	if not free and held.is_empty():
		row.note = "Every seat is taken, so there is no room for one."
	elif not free:
		row.note = "No seat is free for anybody who joins. Take a bot out to make room."
	elif held.is_empty():
		row.note = "An empty seat stays empty."
	out.append(row)
	if lb.rts() and _with("ai supply") and _s["logistics/ai_supply.gd"].lobby_shown(lb):
		var supply: Script = _s["logistics/ai_supply.gd"]
		var steps := []
		for pct in supply.STEPS:
			steps.append(_choice(pct, "%d%%" % pct))
		var now_pct := int(supply.of_lobby(lb))
		var r := _row("supply", "sides", "Supply for bots", now_pct, "%d%%" % now_pct, steps,
			"The same as you get." if now_pct == 100 else ("Easier: they get less than you." if now_pct < 100 else "Harder: they get more than you."))
		out.append(r)


func _rows_front(lb, out: Array) -> void:
	var defend := _is_defend(lb)
	var infantry: bool = _with("frontlines infantry") and _s["modes/front_infantry.gd"].of_lobby(lb)
	if not defend and _with("frontlines infantry") and _s["modes/front_infantry.gd"].enabled:
		var now := "infantry" if infantry else "whole"
		out.append(_row("front", "game", "Mode", now, "Infantry" if infantry else "Everything",
			[_choice("whole", "Everything"), _choice("infantry", "Infantry")],
			"In the cities, without heavy weapons and aircraft. Only on small maps." if infantry
			else "Tanks, artillery and aircraft."))
	if _front_rules(lb):
		var cq: bool = lb.conquest()
		out.append(_row("cq", "game", "Rules", int(cq), "Conquest" if cq else "Frontlines",
			[_choice(0, "Frontlines"), _choice(1, "Conquest")], "The towns are flags, and tickets decide." if cq else ""))
	if _with("frontlines teams") and lb.front_three_on:
		var n := int(lb.front_seats())
		out.append(_row("seats", "game", "Defenders" if defend else "Teams", n, str(n) if defend else "%dv%d" % [n, n],
			[_choice(2, "2" if defend else "2v2"), _choice(3, "3" if defend else "3v3")]))
	if defend:
		_rows_waves(lb, out)
		return
	_row_bots(lb, out)
	if _with("frontlines bots") and _s["logistics/front_bots.gd"].POLICY.live():
		var fb: Script = _s["logistics/front_bots.gd"]
		var now := String(fb.commander(lb))
		var r := _row("commander", "sides", "AI commander", now, called(fb.commander_word(lb)),
			[_choice(fb.POLICY.ID, "Echelon"), _choice(fb.POLICY.CLASSIC, "Classic")])
		r.more = true
		out.append(r)


func _is_defend(lb) -> bool:
	return _with("defend") and lb.front_game() and _s["modes/front_defend.gd"].of_lobby(lb)


# On the drawn country maps only. The game asks the same before it shows this.
func _front_rules(lb) -> bool:
	if not _with("conquest") or _is_defend(lb):
		return false
	var cq: Script = _s["modes/rts_conquest.gd"]
	return not cq.off and not cq.front_off and not lb.assault() and not _games().front_generated(lb)


func _rows_waves(lb, out: Array) -> void:
	var book: Script = _s["modes/front_defend_setup.gd"]
	var plan = book.of_lobby(lb)
	if plan == null:
		return
	for key: String in book.LOBBY_ROWS + QUIET_DIALS:
		if not book.CHOICES.has(key) or not plan.v.has(key):
			continue
		var was = plan.v[key]
		var choices := []
		for n in book.CHOICES[key]:
			plan.v[key] = n
			choices.append(_choice(n, _calm(plan.value(key))))
		plan.v[key] = was
		var r := _row("wave:" + key, "waves", book.label(key), was, _calm(plan.value(key)), choices, plan.note(key))
		r.more = key in QUIET_DIALS
		out.append(r)


# "2 IFVS FULL" -> "2 IFVs full". Words with small letters stay as they are.
static func _calm(text: String) -> String:
	if text != text.to_upper() or text in ["HQ", "FOB"]:
		return text
	var words := text.to_lower().split(" ")
	for i in words.size():
		words[i] = {"ifv": "IFV", "ifvs": "IFVs", "hq": "HQ", "fob": "FOB", "ai": "AI"}.get(words[i], words[i])
	text = " ".join(words)
	return text if text.begins_with("x") else text.left(1).to_upper() + text.substr(1)


func _row_fog(lb, out: Array) -> void:
	var now := int(lb.fog_level())
	var choices := [_choice(1, "On"), _choice(0, "Off")]
	if _with("black fog") and not _s["ui/black_fog.gd"].off:
		choices.append(_choice(2, "Black"))
	var about := ["Everybody sees everything.", "You see enemies only where your men look.",
		"Ground that nobody has seen yet is black."]
	out.append(_row("fog", "rules", "Fog of war", now, _text_of(choices, now), choices, about[clampi(now, 0, 2)]))


func _skirmish_cap(lb) -> bool:
	return lb.rts() and _with("skirmish cap") and _s["logistics/skirmish_cap.gd"].enabled


func _row_cap(lb, out: Array) -> void:
	if not _with("army cap") or not _s["logistics/army_cap.gd"].lobby_shown(lb):
		return
	var cap: Script = _s["logistics/army_cap.gd"]
	var choices := [_choice(0, "Off")]
	var now := 0
	var each := 0
	if _skirmish_cap(lb):
		var sk: Script = _s["logistics/skirmish_cap.gd"]
		now = int(sk.choice_of(lb))
		choices.append(_choice(sk.AUTO, "Automatic"))
		each = now if now > 0 else 0
	else:
		choices.append(_choice(1, "Automatic"))
		each = int(cap.size_of_lobby(lb))
		now = 0 if not cap.of_lobby(lb) else (each if each > 0 else 1)
	for n in cap.SIZES:
		choices.append(_choice(n, str(n)))
	var r := _row("cap", "rules", "Army cap", now, "%d each" % each if each > 0 else _text_of(choices, now), choices)
	if _skirmish_cap(lb):
		r.number = [LEAST_CAP, MOST_CAP, "each"]
	r.note = "As many men as anybody can pay for. Big armies slow down everybody's PC, the host's most." if now == 0 \
		else ("Defilade works it out from the number of players: %s." % String(cap.lobby_word(lb)).to_lower() if each == 0
		else "At most this many men and vehicles for each player.")
	r.more = now == 0
	out.append(r)


func _row_runs(lb, out: Array) -> void:
	if not _with("runs on") or not _s["core/lobby_host.gd"].offered(lb):
		return
	var host: Script = _s["core/lobby_host.gd"]
	var choices := [_choice("", "Automatic")]
	for id in host.seated(lb):
		if host.can_run(lb, id):
			choices.append(_choice(id, "%s's PC" % lb.name_of(id)))
	var now := int(host.by_hand(lb))
	var r := _row("runs", "rules", "Runs on", "" if now == 0 else str(now), called(String(host.value(lb))), choices)
	r.more = true
	out.append(r)


# --- Changing it -------------------------------------------------------------------------------

## Sets one row to one of its choices, to a number of one's own, or does one of its `acts`.
## Gives back why it didn't work, or "".
func change(key: String, to) -> String:
	var why := why_not()
	if why != "":
		return why
	var lb = _lobby()
	var r := row(key)
	if r.is_empty():
		return "This can't be set in this game."
	var id := str(to).strip_edges()
	if id == r.now:
		return ""
	if r.acts.any(func(a): return a.id == id):
		return _act(lb, id)
	var picked: Array = r.choices.filter(func(c): return c.id == id)
	if picked.is_empty():
		if r.number.is_empty() or not id.is_valid_int() or id.length() > 9:
			return "%s can't be \"%s\"." % [r.label, id.left(20)]
		if int(id) < r.number[0] or int(id) > r.number[1]:
			return "%s: a number from %d to %d." % [r.label, r.number[0], r.number[1]]
		id = str(int(id))
	elif picked[0].off != "":
		return picked[0].off
	var sat := _sitting(lb)
	_do(lb, key, id, r)
	_people_first(lb, sat)
	if key == "bots":
		return ""
	# The game's own functions have the last word. Say so if they thought otherwise.
	var after := row(key)
	return "" if after.get("now", "") == id else "Defilade didn't take that for %s." % r.label


func _sitting(lb) -> Array:
	return lb.members.keys().filter(func(id): return String(lb.seat_of(id)) != "")


# With fewer seats than before, the game leaves the bots where they are and people without a seat. People matter more: as
# many bots go as people have lost theirs, and the game gives them the seats that are free then.
func _people_first(lb, sat: Array) -> void:
	var lost := sat.filter(func(id): return lb.members.has(id) and String(lb.seat_of(id)) == "").size()
	var held := bots()
	if lost == 0 or held.is_empty():
		return
	for seat in held.keys().slice(-lost):
		held.erase(seat)
	_put_bots(lb, held)


func _do(lb, key: String, id: String, r: Dictionary) -> void:
	match key:
		"game":
			var ring: Array = _games().games()
			_jump(ring.size(), ring.find(r.now), ring.find(id), func(): _games().next_game(lb))
		"rules":
			# Legacy has no tickets. A number left behind would come back with the next Conquest. Between Conquest and
			# supply lines a number of one's own stays, unless it is one that has a button of its own.
			var had := String(lb.rts_data(_rts().KEY_TICKETS))
			var n := id.get_slice(":", 1) if id.contains(":") else ""
			if n == "" and (id == "supply" or (id == "conquest" and r.now == "supply" and not int(had) in SHORT_WAYS)):
				n = had
			if had != n:
				lb.set_rts_data(_rts().KEY_TICKETS, n)
			if r.now != "push" and not _rts().infantry(lb):
				lb.set_rts_data(_rts().KEY_RULES, id.get_slice(":", 0))
		"tickets":
			lb.set_rts_data(_rts().KEY_TICKETS, id)
		"teams" when not lb.rts():
			lb._set_layout(int(id.get_slice(",", 0)), int(id.get_slice(",", 1)))
		"teams":
			_rts().set_layout(lb, _seats().from_text(id))
		"west", "east":
			_jump(r.choices.size(), int(r.now), int(id), func(): _rts().step_army(lb, int(key == "east")))
		"bots":
			for seat in bots():
				set_bot(seat, id)
		"general":
			lb.set_rts_data(_s["logistics/ai_general_pick.gd"].KEY, id)
		"supply":
			lb.set_rts_data(_s["logistics/ai_supply.gd"].KEY, id)
		"front":
			_games().step_front_mode(lb)
			if row("front").get("now", "") != id:      # in some versions Defend is a third step in there
				_games().step_front_mode(lb)
		"cq":
			lb.set_conquest(id == "1")
		"seats":
			lb.step_front_seats()
		"commander":
			_s["logistics/front_bots.gd"].step_commander(lb)
		"fog":
			lb.set_rts_data("fog", id)
		"cap":
			_put_cap(lb, id)
		"runs":
			lb.set_rts_data(_s["core/lobby_host.gd"].KEY_PICK, id)
		_:
			if key.begins_with("wave:"):
				var book: Script = _s["modes/front_defend_setup.gd"]
				var plan = book.of_lobby(lb)
				plan.v[key.trim_prefix("wave:")] = int(id)
				lb.set_rts_data(book.KEY, plan.text())


# The game walks through its values with one function, which looks up how far to go in a variable.
# So one call can take us straight to any of them, with everything the game does besides. The variable
# goes back at once: the game's own arrows count on it.
func _jump(count: int, from: int, to: int, step: Callable) -> void:
	if to < 0 or from == to or count < 1:
		return
	if from < 0:                         # an unknown value steps to the first one
		step.call()
		from = 0
		if to == 0:
			return
	var stride: Script = _s["ui/step_way.gd"]
	var was = stride.way
	stride.way = posmod(to - from, count)
	step.call()
	stride.way = was


func _put_cap(lb, id: String) -> void:
	if _skirmish_cap(lb):
		# Behind the number stands when it was chosen, so that everybody's yes to it counts only once.
		lb.set_rts_data(_s["logistics/skirmish_cap.gd"].KEY, "%s/%d" % [id, Time.get_ticks_usec()])
	else:
		lb.set_rts_data(_s["logistics/army_cap.gd"].KEY, id)


# --- Bots --------------------------------------------------------------------------------------

func _hunt(lb) -> bool:
	return _with("search and destroy bots") and lb.hunt()


func _can_bots(lb) -> bool:
	if _hunt(lb):
		return true
	if not _with("bots") or not _s["logistics/rts_seat.gd"].on:
		return false
	if lb.rts():
		return true
	return _with("frontlines bots") and _s["logistics/front_bots.gd"].on(lb)


## What a bot can be, `[{"id", "name"}]`. In Frontlines there is only one kind.
func bot_kinds() -> Array:
	var lb = _lobby()
	if lb == null or not _can_bots(lb):
		return []
	if _hunt(lb):
		return [{"id": "ai", "name": "AI"}]
	var seat: Script = _s["logistics/rts_seat.gd"]
	if not lb.rts():
		var id := String(_s["logistics/front_bots.gd"].POLICY.first())
		return [{"id": id, "name": called(seat.word(id))}]
	var out := []
	for id: String in seat.ids():
		if String(seat.in_mode(id, _rts().infantry(lb), _rts().layout(lb))) == id:
			out.append({"id": id, "name": called(seat.word(id))})
	return out


## seat -> kind
func bots() -> Dictionary:
	var lb = _lobby()
	if lb != null and _hunt(lb):
		var ai := {}
		for seat in lb.ai_seats():
			ai[seat] = "ai"
		return ai
	if lb == null or not _can_bots(lb):
		return {}
	return (_rts() if lb.rts() else _s["logistics/front_bots.gd"]).bots(lb)


func bot_at(seat: String) -> String:
	return String(bots().get(seat, ""))


## Puts a bot into an empty seat, changes its kind, or takes it out with "".
func set_bot(seat: String, id: String) -> String:
	var why := why_not()
	if why != "":
		return why
	var lb = _lobby()
	if not _can_bots(lb):
		return "There are no bots in this game."
	if not lb.seats_now().has(seat):
		return "There is no such seat."
	if int(lb.seats.get(seat, 0)) != 0:
		return "Somebody sits there."
	if id != "" and not bot_kinds().any(func(k): return k.id == id):
		return "This bot isn't there in this game."
	var held := bots()
	if String(held.get(seat, "")) == id:
		return ""
	if id == "":
		held.erase(seat)
	else:
		held[seat] = id
	_put_bots(lb, held)
	return ""


func fill_bots(id := "") -> String:
	return _act(_lobby(), "fill", id) if why_not() == "" else why_not()


func clear_bots() -> String:
	return _act(_lobby(), "none") if why_not() == "" else why_not()


func _act(lb, what: String, id := "") -> String:
	var kinds := bot_kinds()
	if kinds.is_empty():
		return "There are no bots in this game."
	var held := {} if what == "none" else bots()
	if id == "":
		id = held.values()[0] if not held.is_empty() else kinds[0].id
	var mine := -1
	if what == "against":
		var me: Array = lb.seats_now().filter(func(s): return int(lb.seats.get(s, 0)) == int(lb.get("owner_id")))
		mine = int(_seats().seat_side(me[0])) if not me.is_empty() else 0
		held = held.duplicate()
		for seat in held.keys():
			if int(_seats().seat_side(seat)) == mine:
				held.erase(seat)
	if what != "none":
		for seat: String in _free_seats(lb):
			if int(_seats().seat_side(seat)) != mine:
				held[seat] = id
	_put_bots(lb, held)
	return ""


func _free_seats(lb) -> Array:
	var held := bots()
	return lb.seats_now().filter(func(s): return int(lb.seats.get(s, 0)) == 0 and not held.has(s))


## For seats.gd, when people change places: takes all bots out and gives back what puts them in again, each on the seat
## that `to` has for theirs. In between, because the game takes a bot out as soon as somebody sits down there.
func move_bots(to: Dictionary) -> Callable:
	var held := {}
	var now := bots()
	if now.is_empty():
		return func(): pass
	for seat in now:
		held[to.get(seat, seat)] = now[seat]
	_put_bots(_lobby(), {})
	return func(): _put_bots(_lobby(), held)


func _put_bots(lb, held: Dictionary) -> void:
	if _hunt(lb):
		# People come first, as in the other games, where the game sees to that itself.
		lb.set_rts_data("ai", ",".join(PackedStringArray(held.keys().filter(func(s): return int(lb.seats.get(s, 0)) == 0))))
	elif lb.rts():
		_rts()._put_bots(lb, held)
	else:
		_s["logistics/front_bots.gd"]._put(lb, held)
	lb._arbitrate()


# --- In a few words ----------------------------------------------------------------------------

## The match in one line, for the head of the room.
func summary() -> String:
	var lb = _lobby()
	if lb == null:
		return ""
	var w := _words(lb, int(lb.fog_level()))
	return " · ".join(([w.game, w.mode] + w.rules).filter(func(t): return t != ""))


## The same for a lobby that is only listed. `read` gives one of its texts by name.
## {"game", "mode", "rules"}: "Skirmish", "Conquest 1000", "2v2 · Black fog"
func words_of(read: Callable) -> Dictionary:
	if problem != "":
		return {"game": "", "mode": "", "rules": ""}
	var lb := Listed.new()
	lb.read = read
	lb.tickets = _rts().KEY_TICKETS
	var fog := lb.rts_data("fog")
	var out := _words(lb, int(fog) if fog in ["0", "2"] else 1)
	out.rules = " · ".join(out.rules)
	return out


func _words(lb, fog: int) -> Dictionary:
	var word := String(lb.map_word())
	var front: bool = _games().is_front_word(word)
	var fmode := String(lb.rts_data(_s["modes/front_infantry.gd"].KEY)) if _with("frontlines infantry") else ""
	var game := String(_games().listed(word, fmode))
	if front and game == word:
		game = String(_games().FRONTLINES)
	var soon := String(lb.rts_data(_games().KEY_SOON))
	if soon != "" and _games().soon_games().has(soon):
		game = soon
	var out := {"game": _name_of(game), "mode": "", "rules": []}
	if game == _rts().WORD or (_with("infantry") and game == _s["modes/infantry_mode.gd"].WORD):
		if _is_breakthrough(lb):
			out.mode = "Breakthrough"
		elif _is_conquest(lb):
			out.mode = "Supply lines" if _rts().lines(lb) else "Conquest"
			var n := int(_rts().tickets(lb))
			if n > 0:
				out.mode += " %d" % mini(n, 999999)
		else:
			out.mode = "Legacy"
		var lay: Vector2i = _rts().layout(lb)
		out.rules.append(_teams(lay))
		var armies: Array = _rts().armies(lb)
		if lay.x == 2 and armies.slice(0, 2) != [0, 1]:
			out.rules.append("%s against %s" % [_army(armies[0]), _army(armies[1])])
	elif front:
		if fmode == "infantry":
			out.mode = "Infantry"
		var three: bool = _with("frontlines teams") and lb.rts_data(_s["core/net_lobby.gd"].KEY_FRONT_SEATS) == "3"
		if game == _games().FRONTLINES:
			out.rules.append("3v3" if three else "2v2")
		else:
			out.rules.append("%d defenders" % (3 if three else 2))
	elif game == HUNT and _with("search and destroy teams"):
		# Five against five until somebody chooses
		var said := String(lb.rts_data("hlayout"))
		for lay: Vector2i in _s["modes/hunt_slots.gd"].LAYOUT_ORDER:
			if (said if said.contains(",") else "2,5") == "%d,%d" % [lay.x, lay.y]:
				out.rules.append(String(_s["modes/hunt_slots.gd"].layout_word(lay.x, lay.y)))
	var bots_key := ""
	if out.mode != "" and not front:
		bots_key = _rts().KEY_BOTS
	elif front and _with("frontlines bots"):
		bots_key = _s["logistics/front_bots.gd"].KEY
	var there: Array = []
	if bots_key != "" and front:
		there = _seats().seats(2, 3 if _with("frontlines teams") and lb.rts_data(_s["core/net_lobby.gd"].KEY_FRONT_SEATS) == "3" else 2)
	elif bots_key != "":
		var lay: Vector2i = _rts().layout(lb)
		there = _seats().seats(clampi(lay.x, 1, 6), clampi(lay.y, 1, 6))     # a listed lobby can claim any number
	var held := _bots_in(lb, bots_key, there)
	if held > 0:
		out.rules.append("1 bot" if held == 1 else "%d bots" % mini(held, 17))
	if fog == 0 and not game == "SANDBOX":
		out.rules.append("No fog")
	elif fog == 2:
		out.rules.append("Black fog")
	return out


# The game leaves bots in its text whose seat is gone or taken by a person, and doesn't count them either.
func _bots_in(lb, key: String, there: Array) -> int:
	if there.is_empty():
		return 0
	var taken := {}
	for part in lb.rts_data("seats").split(",", false).slice(0, 40):
		# Not read as a number: a huge one from a stranger's lobby would write into the log each time.
		if part.get_slice(":", 1).lstrip("0") != "":
			taken[part.get_slice(":", 0)] = true
	var found := {}
	for part in lb.rts_data(key).split(",", false).slice(0, 40):
		var seat: String = part.get_slice(":", 0)
		if there.has(seat) and not taken.has(seat):
			found[seat] = true
	return found.size()


# --- Saved set-ups -----------------------------------------------------------------------------

## The names of the lobby's texts that make up a set-up of this game. Nothing about people is among them.
func keys(game: String) -> Array:
	var rts := _rts()
	var out := ["fog"]
	var ground := [rts.KEY_GROUND, rts.KEY_SIZE, rts.KEY_GEN]
	if game == rts.WORD or _with("infantry") and game == _s["modes/infantry_mode.gd"].WORD:
		out.append_array(ground + [rts.KEY_IGEN, rts.KEY_RULES, rts.KEY_TICKETS, rts.KEY_LAYOUT, rts.KEY_ARMIES, rts.KEY_BOTS])
		for name in ["ai supply", "ai general", "skirmish cap"]:
			if _with(name):
				out.append(_s[MORE[name].keys()[0]].KEY)
	elif _is_front(game):
		out.append_array(ground + [_games().KEY_FRONT, "cq"])
		if _with("frontlines infantry"):
			out.append(_s["modes/front_infantry.gd"].KEY)
		if _with("frontlines teams"):
			out.append(_s["core/net_lobby.gd"].KEY_FRONT_SEATS)
		if _with("defend"):
			out.append(_s["modes/front_defend_setup.gd"].KEY)
		if _with("frontlines bots"):
			out.append_array([_s["logistics/front_bots.gd"].KEY, _s["logistics/front_bots.gd"].AI_KEY])
		if _with("army cap"):
			out.append(_s["logistics/army_cap.gd"].KEY)
	elif game == HUNT and _with("search and destroy teams"):
		out.append_array(["hlayout", "ai", "hground"])
	return out


func _is_front(game: String) -> bool:
	return game == String(_games().FRONTLINES) or _with("defend") and game == String(_s["modes/front_defend.gd"].LOBBY_WORD)


func _all_keys() -> Array:
	var out := keys(_rts().WORD)
	for key in keys(_games().FRONTLINES) + keys(HUNT):
		if not out.has(key):
			out.append(key)
	return out


## The whole match as plain texts, with the map.
func take() -> Dictionary:
	var lb = _lobby()
	if lb == null:
		return {}
	var out := {"map": String(lb.map_word())}
	for key: String in keys(String(_games().game_of(out.map))):
		var text := String(lb.rts_data(key))
		if text != "":
			out[key] = text
	return out


## Set-ups to begin with: [{"id", "name", "about", "words"}]. Only what this version of the game offers.
func picks() -> Array:
	if problem != "":
		return []
	var games := _games()
	var there: Array = games.games().filter(func(g): return not games.soon_games().has(g))
	var out := []
	var add := func(game: String, name: String, about: String, more: Dictionary) -> void:
		if there.has(game):
			var words := {"map": String(games.first_front()) if _is_front(game) else game}
			words.merge(more)
			out.append({"id": "%s %d" % [game, out.size()], "name": name, "about": about, "words": words})
	var rts := _rts()
	var skirmish := func(name: String, about: String, rule: String, tickets: String, teams: String, bots_too := false) -> void:
		var more := {rts.KEY_RULES: rule, rts.KEY_LAYOUT: teams}
		if tickets != "":
			more[rts.KEY_TICKETS] = tickets
		if bots_too:
			var kind: String = _s["logistics/rts_seat.gd"].ids()[0]
			more[rts.KEY_BOTS] = "e1:%s,e2:%s" % [kind, kind]
		add.call(rts.WORD, name, about, more)
	if _with("conquest") and not _s["modes/rts_conquest.gd"].off:
		skirmish.call("Conquest", "Hold the flags, with the usual tickets", "conquest", "", "2x2")
		skirmish.call("Conquest 20", "20 tickets a side: every man counts", "conquest", "20", "2x2")
		skirmish.call("Conquest 1000", "1000 tickets a side: room for heavy losses", "conquest", "1000", "2x2")
	skirmish.call("Legacy", "No tickets: take the enemy's base", "legacy", "", "2x2")
	if _with("bots") and _s["logistics/rts_seat.gd"].on and not _s["logistics/rts_seat.gd"].ids().is_empty():
		skirmish.call("Two against two bots", "You and a friend on one side", "conquest", "", "2x2", true)
	add.call(String(games.FRONTLINES), "Frontlines", _about(games.FRONTLINES), {})
	if _with("defend"):
		add.call(String(_s["modes/front_defend.gd"].LOBBY_WORD), "Defend together", _about("DEFEND"),
			{_s["modes/front_infantry.gd"].KEY: "defend"} if _with("frontlines infantry") else {})
	if _with("infantry"):
		add.call(String(_s["modes/infantry_mode.gd"].WORD), "Infantry", _about("INFANTRY"), {rts.KEY_LAYOUT: "2x2"})
	return out


static func _about(game: String) -> String:
	return String(ABOUT.get(game, "")).trim_suffix(".")


## A set-up in one line, such as "Skirmish · Conquest 1000 · 2v2".
func words_for(words: Dictionary) -> String:
	var w := words_of(func(key): return String(words.get(key, "")))
	return " · ".join([w.game, w.mode, w.rules].filter(func(t): return t != ""))


## Only what a set-up may hold. A file on the disk can be damaged, and people will send each other these.
func clean(words) -> Dictionary:
	var out := {}
	if words is Dictionary and problem == "":
		for key: String in ["map"] + _all_keys():
			var text = words.get(key)
			if text is String and text != "" and text.length() <= MOST_WORD and _fits(key, text):
				out[key] = text
	return out


# Whether the game can read this text without trouble. A friend's set-up can hold anything: a number that is far too
# large writes into everybody's log at each look at the lobby, gives a match that never ends, and waves in another shape
# than the game's own stop its lobby page.
func _fits(key: String, text: String) -> bool:
	if key == _rts().KEY_TICKETS:
		return _is_short(text) and int(text) <= MOST_TICKETS
	if _with("skirmish cap") and key == _s["logistics/skirmish_cap.gd"].KEY:
		return _is_short(text.get_slice("/", 0))     # the time behind it is replaced anyway
	for name in ["army cap", "ai supply"]:
		if _with(name) and key == _s[MORE[name].keys()[0]].KEY:
			return _is_short(text)
	if _with("defend") and key == _s["modes/front_defend_setup.gd"].KEY:
		return _is_plan(text)
	if key in [_rts().KEY_GEN, _rts().KEY_IGEN]:
		return true                              # a map's code. put() asks the game about it
	return RegEx.create_from_string("[0-9]{10}").search(text) == null


static func _is_short(number: String) -> bool:
	return number.is_valid_int() and number.length() <= 6


# The waves of Defend: numbers under "v", names in two lists, and a few single values.
static func _is_plan(text: String) -> bool:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return false
	for key in json.data:
		var part = json.data[key]
		if key == "v":
			if not part is Dictionary or not part.values().all(_is_small):
				return false
		elif part is Array:
			if not part.all(func(one): return one is String):
				return false
		elif not part is bool and not _is_small(part):
			return false
	return true


static func _is_small(n) -> bool:
	return n is float and absf(n) < 1e9


## Makes the lobby like that. Gives back why it isn't quite, or "".
func put(words: Dictionary) -> String:
	var why := why_not()
	if why != "":
		return why
	words = clean(words)
	var lb = _lobby()
	var word := String(words.get("map", ""))
	var game := String(_games().game_of(word))
	if word == "" or not _games().games().has(game) or _games().soon_games().has(game) \
			or (game == _games().FRONTLINES and not _games().fronts().has(word)):
		return "Defilade doesn't offer the game or the map of this set-up any more."
	if _with("maps"):
		_s["ui/map_gen_preview.gd"].let_go(lb)            # or a map still being drawn would land on top
		for key: String in [_rts().KEY_GEN, _rts().KEY_IGEN]:
			if words.has(key) and _s["world/map_gen.gd"].from_code(words[key]) == null:
				words.erase(key)
				why = "The map of this set-up isn't there any more, so Defilade draws another."
	if _with("skirmish cap"):
		var key: String = _s["logistics/skirmish_cap.gd"].KEY
		if words.has(key):
			words[key] = "%d/%d" % [int(words[key].get_slice("/", 0)), Time.get_ticks_usec()]
	if String(lb.rts_data(_games().KEY_SOON)) != "":
		lb.set_rts_data(_games().KEY_SOON, "")
	var sat := _sitting(lb)
	if String(lb.map_word()) != word:
		lb.set_map_word(word, true)
	for key: String in _all_keys():
		var text := String(words.get(key, "1" if key == "fog" else ""))
		if String(lb.rts_data(key)) != text:
			lb.set_rts_data(key, text)
	lb.fit_members()
	lb._arbitrate()
	if _hunt(lb) and not bots().is_empty():
		_put_bots(lb, bots())
	_people_first(lb, sat)
	_games()._roll_first(lb)
	return why
