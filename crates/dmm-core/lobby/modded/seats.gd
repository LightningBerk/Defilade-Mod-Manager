extends RefCounted
# Who sits where in our lobby: the sides with their armies and places, the players' colours, and moving
# somebody. All of it is the game's own data, so people without the manager see the same. The room asks
# here and never the game itself. AI players are in settings.gd, because each kind of game has its own.

const NEEDS := {
	"core/net_lobby.gd": ["lobby", "link", "seats", "members", "state", "seats_now", "side_of", "seat_of", "take_seat", "name_of",
		"i_am_owner", "rts", "hunt", "royale", "front_game"],
}
## What only one thing here needs. Without them that one thing is off, and the rest goes on.
const MOVE_NEEDS := ["_put", "_seats_text", "_arbitrate", "_honoured", "changed"]
const COLOUR_NEEDS := ["colours_offered", "my_colour", "_worn_but", "_settle_colours", "_read_members", "changed"]

const MOST_PLACES := 40              # more seats than any kind of game has
const AGAIN := 1.5                   # seconds until Steam has surely passed on that a wish was taken back

var problem := ""

var _watched                         # the game's own way to notice that a host has gone away, while it looks at our page
var _watched_before = null
var _page: Control

var _hub
var _line
var _wish := ""                      # a seat to ask for once the older wish is gone
var _wish_in := 0.0


func setup(hub) -> void:
	_hub = hub
	_line = hub.line
	var gone: Array = _line.missing(NEEDS)
	if not gone.is_empty():
		problem = ", ".join(PackedStringArray(gone))
	else:
		_line.changed.connect(_looked)


func _lb():
	if problem != "" or _line.number() == 0:
		return null
	var lb = _line.raw()
	return lb if is_instance_valid(lb) and int(lb.lobby) != 0 else null


## The sides in the order the game has them: [{"side", "name", "army", "note", "seats"}], and each seat
## {"seat", "place", "id", "colour"}. `id` is 0 for one without a person.
func sides() -> Array:
	if problem != "":
		return _plain_sides()
	var lb = _lb()
	if lb == null:
		return []
	var out := []
	var at := {}
	var count := 0
	for s in lb.seats_now():
		count += 1
		if count > MOST_PLACES:
			break
		var seat := str(s)
		var side := int(lb.side_of(seat))
		if not at.has(side):
			at[side] = out.size()
			out.append({"side": side, "name": "", "army": "", "note": "", "seats": []})
		var places: Array = out[at[side]].seats
		places.append({"seat": seat, "place": places.size() + 1, "id": int(lb.seats.get(seat, 0)), "colour": _colour_of(lb, seat)})
	var armies := _armies(lb)
	for one in out:
		one.name = _side_name(lb, one.side, out.size())
		if one.side < armies.size():
			one.army = str(armies[one.side])
	if out.size() == 1 and _is_defended(lb):
		out.append({"side": 1, "name": "East", "army": "", "note": "The AI attacks from this side, in waves.", "seats": []})
	return out


# All seats as one list, from what the line knows, when an update changed what the sides are made of.
func _plain_sides() -> Array:
	var on := {}
	for person in _line.people():
		on[person.seat] = person.id
	var places := []
	for seat in _line.seats().slice(0, MOST_PLACES):
		places.append({"seat": seat, "place": places.size() + 1, "id": on.get(seat, 0), "colour": Color.TRANSPARENT})
	return [{"side": 0, "name": "Seats", "army": "", "note": "", "seats": places}] if not places.is_empty() else []


func seat_of(id: int) -> String:
	if problem != "":
		for person in _line.people():
			if person.id == id:
				return person.seat
	var lb = _lb()
	return str(lb.seat_of(id)) if lb != null and id != 0 else ""


## "West 2", for sentences.
func words_for(seat: String) -> String:
	for side in sides():
		for one in side.seats:
			if one.seat == seat:
				return side.name if side.seats.size() == 1 else "%s %d" % [side.name, one.place]
	return ""


## Whether somebody surely has no manager. Everybody who has it leaves a mark beside themselves (consent.gd). While this
## PC has left none, nobody can tell.
func is_without_manager(id: int) -> bool:
	var lb = _line.raw()
	if _line.number() == 0 or not is_instance_valid(lb) or not is_instance_valid(lb.link):
		return false
	var mark: String = _hub.consent_rules.HAS
	return str(lb.link.member_data(lb.lobby, _line.me(), mark)) != "" and str(lb.link.member_data(lb.lobby, id, mark)) == ""


## What is wrong with somebody's manager, as `app_problem` in consent.gd says it. "" if it's as new as ours and the same,
## and null while that can't be told: they have none, or ours has said nothing yet.
func manager_problem(id: int) -> Variant:
	var lb = _line.raw()
	if _line.number() == 0 or not is_instance_valid(lb) or not is_instance_valid(lb.link):
		return null
	var rules: Script = _hub.consent_rules
	var says := func(who: int, key: String) -> String: return str(lb.link.member_data(lb.lobby, who, key))
	var ours: String = says.call(_line.me(), rules.APP)
	if ours == "" or says.call(id, rules.HAS) == "":
		return null
	return rules.app_problem(ours, says.call(id, rules.APP))


# --- Whether the host is there -------------------------------------------------------------------

## The game notes in its list when a host hasn't touched the lobby for long. It only sees that on its own page, so while
## ours shows it looks at ours.
func watch(page: Control) -> void:
	var lb = _line.raw()
	var away = lb.get("host_away") if is_instance_valid(lb) else null
	if _watched != null or not is_instance_valid(away) or not "page" in away:
		return
	_watched = away
	_watched_before = away.page
	away.page = page
	_page = page


func unwatch() -> void:
	if is_instance_valid(_watched):
		_watched.page = _watched_before if is_instance_valid(_watched_before) else null
	_watched = null
	_watched_before = null
	_page = null


# --- Taking a seat -------------------------------------------------------------------------------

func take(seat: String) -> void:
	if problem != "":
		_line.take_seat(seat)
		return
	var lb = _lb()
	# The seat can have gone in the moment in which it was pressed.
	if lb == null or not lb.seats_now().has(seat):
		return
	_wish = ""
	# The owner's game follows a wish once. Whoever was moved away from the seat they had asked for has to
	# take the old wish back first, or asking for the same seat again changes nothing.
	if str(lb.link.member_data(lb.lobby, _line.me(), "want")) == seat and str(lb.seat_of(_line.me())) != seat:
		if lb.i_am_owner():
			_forget_wish(lb, _line.me())
		else:
			lb.link.set_member_data(lb.lobby, "want", "")
			_wish = seat
			_wish_in = AGAIN
			return
	lb.take_seat(seat)


## From the page, in every frame while it is open.
func tick(delta: float) -> void:
	# The game's own page is made anew when something changes, and puts itself there.
	if is_instance_valid(_watched) and _watched.page != _page:
		_watched_before = _watched.page
		_watched.page = _page
	if _wish == "":
		return
	_wish_in -= delta
	if _wish_in > 0.0:
		return
	var seat := _wish
	_wish = ""
	var lb = _lb()
	if lb != null and lb.seats_now().has(seat):
		lb.take_seat(seat)


# Whenever something in the lobby has changed, also while the room isn't on the screen. The owner's PC forgets a wish
# that was taken back. All others note which wishes are old: whoever becomes the owner would follow them once more, and
# people would be back on seats from which the last host had moved them.
func _looked() -> void:
	var lb = _lb()
	if lb == null or not "_honoured" in lb or not lb._honoured is Dictionary:
		return
	for id in lb.members:
		var want := str(lb.members[id].get("want", ""))
		if want == "":
			lb._honoured.erase(id)
		elif not lb.i_am_owner():
			lb._honoured[id] = want


func _forget_wish(lb, id) -> void:
	if "_honoured" in lb and lb._honoured is Dictionary:
		lb._honoured.erase(id)


# --- Moving somebody -----------------------------------------------------------------------------

## Why the owner can't move people just now, or "".
func why_no_move() -> String:
	var lb = _lb()
	if lb == null:
		return "You aren't in a lobby."
	if not lb.i_am_owner():
		return "Only the host moves players."
	if _line.phase() != "open":
		return "Not while a match runs."
	if not _has(lb, MOVE_NEEDS):
		return "This version of the game doesn't allow it."
	return ""


## Puts a player on another seat. Whoever sits there gets theirs in exchange. The game has no button for
## it, but its owner's PC says who sits where anyway, so everybody's game follows.
func move(id: int, seat: String) -> String:
	var why := why_no_move()
	if why != "":
		return why
	var lb = _lb()
	if not lb.seats_now().has(seat) or not lb.seats.has(seat):
		return "That seat is gone."
	if not lb.members.has(id) or not _line.people().any(func(p): return p.id == id and not p.waits_at_door):
		return "That player has left."
	var from := str(lb.seat_of(id))
	if from == seat:
		return ""
	var there := int(lb.seats[seat])
	if there != 0 and from == "":
		return "Somebody sits there already."
	if from != "":
		lb.seats[from] = there
	lb.seats[seat] = id
	# In Search and Destroy the game never seats anybody where a bot is, so it wouldn't take that one out.
	if lb.hunt() and _has(lb, ["ai_seats"]) and lb.ai_seats().has(seat):
		lb._put("ai", ",".join(Array(lb.ai_seats()).filter(func(s): return s != seat)))
	for one in [id, there]:
		if one != 0 and lb.members.has(one):
			lb._honoured[one] = str(lb.members[one].get("want", ""))
	lb._put("seats", lb._seats_text())
	lb._arbitrate()
	lb.changed.emit()
	return ""


## Deals the people anew over the seats that people have now, so that no side gets fuller than before.
## `order` is only for tests.
func shuffle(order := []) -> String:
	var why := why_no_move()
	if why != "":
		return why
	var lb = _lb()
	var seats := []
	var people := []
	for seat in lb.seats_now():
		if int(lb.seats.get(seat, 0)) != 0:
			seats.append(seat)
			people.append(int(lb.seats[seat]))
	if people.size() < 2:
		return "There is nobody to swap with yet."
	var was := people.duplicate()
	if order.size() == people.size():
		people = order.duplicate()
	else:
		for _try in 20:              # nobody wants to press it and see nothing happen
			people.shuffle()
			if people != was:
				break
	for i in seats.size():
		lb.seats[seats[i]] = people[i]
		if lb.members.has(people[i]):
			lb._honoured[people[i]] = str(lb.members[people[i]].get("want", ""))
	lb._put("seats", lb._seats_text())
	lb._arbitrate()
	lb.changed.emit()
	return ""


## Which seat faces which, both ways, or {} where the sides aren't two of the same size.
func opposite() -> Dictionary:
	var all := sides()
	var out := {}
	if all.size() == 2 and not all[0].seats.is_empty() and all[0].seats.size() == all[1].seats.size():
		for i in all[0].seats.size():
			out[all[0].seats[i].seat] = all[1].seats[i].seat
			out[all[1].seats[i].seat] = all[0].seats[i].seat
	return out


## Everybody to the other side, for a rematch. `bots` moves those along: move_bots in rules.gd.
func swap_sides(bots: Callable) -> String:
	var why := why_no_move()
	if why != "":
		return why
	var lb = _lb()
	var to := opposite()
	if to.is_empty() or to.keys().any(func(seat): return not lb.seats.has(seat)):
		return "These sides can't be swapped."
	var put_bots: Callable = bots.call(to)
	var was: Dictionary = lb.seats.duplicate()
	for seat in to:
		var id := int(was[seat])
		lb.seats[to[seat]] = id
		if lb.members.has(id):
			lb._honoured[id] = str(lb.members[id].get("want", ""))
	lb._put("seats", lb._seats_text())
	put_bots.call()
	lb._arbitrate()
	lb.changed.emit()
	return ""


# --- Colours -------------------------------------------------------------------------------------

## The colours a player can wear: [{"n", "name", "colour", "free", "mine"}], or [] where there are none.
func colours() -> Array:
	var lb = _lb()
	var paint = _line.script_of("core/player_colour.gd")
	if lb == null or paint == null or not _has(lb, COLOUR_NEEDS) or not _knows(paint, ["palette", "palette_word"]):
		return []
	var seat := str(lb.seat_of(_line.me()))
	if seat == "" or not lb.colours_offered():
		return []
	var most = paint.get_script_constant_map().get("PALETTE", 0)
	var worn: Dictionary = lb._worn_but(seat)
	var mine := int(lb.my_colour())
	var out := []
	for n in clampi(int(most), 0, 30):
		out.append({"n": n, "name": str(paint.palette_word(n)).capitalize(), "colour": paint.palette(n), "free": not worn.has(n), "mine": n == mine})
	return out


func set_colour(n: int) -> void:
	for one in colours():
		if one.n == n and one.free and not one.mine:
			var lb = _lb()
			lb.link.set_member_data(lb.lobby, "colour", str(n))
			lb._read_members()
			if lb.i_am_owner():
				lb._settle_colours()
			lb.changed.emit()


# --- From the game -------------------------------------------------------------------------------

func _colour_of(lb, seat: String) -> Color:
	if lb.royale():
		return Color.TRANSPARENT
	var roster = _line.script_of("ui/team_roster.gd")
	if roster != null and _knows(roster, ["seat_colour"]):
		if lb.has_method("_deal"):
			lb._deal()
		var got = roster.seat_colour(lb, seat)
		if got is Color:
			return got
	return Color.TRANSPARENT


func _side_name(lb, side: int, many: int) -> String:
	if lb.royale():
		return "Squad %d" % (side + 1)
	if lb.rts():
		var rts = _line.script_of("modes/rts_lobby.gd")
		if rts != null and _knows(rts, ["side_word"]):
			return _as_name(str(rts.side_word(lb, side)))
	if many > 2:
		return "Team %d" % (side + 1)
	return "West" if side == 0 else "East"


func _armies(lb) -> Array:
	if not lb.rts():
		return []
	var rts = _line.script_of("modes/rts_lobby.gd")
	var factions = _line.script_of("core/faction.gd")
	if rts == null or not _knows(rts, ["armies"]):
		return []
	var known: Dictionary = factions.get_script_constant_map() if factions != null else {}
	var out := []
	var had := []
	for kind in rts.armies(lb):
		# With more than two sides, the second one of an army has a name of its own in the match, too.
		var names = known.get("ALT_NAME" if out.size() >= 2 and kind in had else "NAME")
		if not names is Array:
			names = known.get("NAME")
		out.append(_as_name(str(names[kind])) if kind is int and names is Array and kind >= 0 and kind < names.size() else "")
		had.append(kind)
	return out


# "WEST II" keeps its number.
static func _as_name(text: String) -> String:
	var words := PackedStringArray()
	for word in text.split(" ", false):
		words.append(word if word.lstrip("IVX") == "" else word.capitalize())
	return " ".join(words)


func _is_defended(lb) -> bool:
	if not lb.front_game():
		return false
	var defend = _line.script_of("modes/front_defend.gd")
	return defend != null and _knows(defend, ["of_lobby"]) and defend.of_lobby(lb) == true


func _has(lb, names: Array) -> bool:
	return names.all(func(name): return name in lb or lb.has_method(name) or lb.has_signal(name))


func _knows(script: Script, names: Array) -> bool:
	var there := script.get_script_method_list().map(func(m): return m.name)
	return names.all(func(name): return there.has(name))
