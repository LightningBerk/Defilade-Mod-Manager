extends Control
# dmm-lobby-mods-not-for-release
#
# The page between the list and a lobby, for a lobby whose mods differ from the ones here. It says
# what is different and what comes of it, hands the lobby's mods to the manager if the player wants
# that, and ticks off what has arrived. JOIN is always there: this only advises, and
# joining agrees to nothing. The question about mods comes inside the lobby as always (asking.gd).
# Everything about the lobby was written by a stranger and is shown as plain text.

const EVERY := 0.5

var _hub
var _compare
var _view                            # mods_view.gd
var _lobby := {}                     # the row of the list
var _fit := {}
var _seen := ""
var _next := 0.0
var _on_the_way := 0
var _sent := ""                      # the mods that the manager was handed
var _copied := ""                    # "" if they are in the clipboard too, or why not
var _is_taken := false
var _was_short := false              # something was missing when this was opened
var _is_short := false               # something is missing now
var _is_gone := false
var _about: Label
var _say: Label
var _next_step: Label


func setup(hub) -> void:
	_hub = hub
	_compare = hub.part("compare")
	var look = hub.look
	var all: VBoxContainer = look.column(10)
	all.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(all)
	_about = look.paragraph("", 2, 14, look.SOFT)
	all.add_child(_about)
	_say = look.paragraph("", 6, 15, look.INK)
	all.add_child(_say)
	_next_step = look.paragraph("", 4, 15, look.ACCENT)
	all.add_child(_next_step)
	all.add_child(look.gap(2))
	var scroll: ScrollContainer = look.scroll()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	all.add_child(scroll)
	_view = hub.part("mods_view").new()
	_view.setup(hub)
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_view)


## `lobby`: a row of the list, {id, title, host, map, mode, people, places, locked, mods, more}.
func opened(lobby) -> void:
	_lobby = lobby if lobby is Dictionary else {}
	_seen = ""
	_sent = ""
	_copied = ""
	_is_taken = false
	_is_gone = false
	_next = 0.0
	_look()
	_was_short = _short() > 0
	# Whoever pressed JOIN in the list with a key mustn't be on "Join anyway" with the next one.
	_hub.window.focus_main.call_deferred()


func closed() -> void:
	_catchup_do(func(c): c.aim(0))
	_lobby = {}


func title() -> String:
	return _name().substr(0, 1).to_upper() + _name().substr(1)


func back() -> bool:
	if _hub.line.joining() != 0:
		_hub.line.stop_joining()
		return true
	return false


## What the player is here for is at the foot, so the keyboard begins there.
func wants_foot() -> bool:
	return true


## The list was read again. Whoever has it hands the newer row over.
func update(lobby: Dictionary) -> void:
	if not _lobby.is_empty() and lobby.get("id") == _lobby.id:
		_is_gone = false
		_lobby = lobby
		_look()


## The lobby isn't in the list any more. A full one isn't listed either, so nothing is certain.
func gone() -> void:
	if not _lobby.is_empty() and not _is_gone:
		_is_gone = true
		_seen = ""
		_look()


func refresh() -> void:
	_look()


func foot() -> Array:
	var short := _short()
	var out := []
	if short > 0 and _can_hand_over() and not (_is_taken and not _has_changed()):
		out.append({"text": "Get them first" if _sent == "" else "Send the new list" if _has_changed() else "Send the list again", "press": _hand_over, "main": _sent == "" or _has_changed(), "off": ""})
	if _hub.line.joining() != 0:
		return [{"text": "Joining ...", "press": _join, "main": true, "off": "On the way into the lobby. Back stops it."}]
	out.append({"text": "Join" if short == 0 else "Join anyway", "press": _join, "main": short == 0 or not (_can_hand_over() or _is_taken), "off": _barred()})
	return out


func _process(seconds: float) -> void:
	if _lobby.is_empty() or not is_visible_in_tree():
		return
	if _on_the_way != _hub.line.joining():
		_on_the_way = _hub.line.joining()
		_hub.window.redraw_foot()
	_next -= seconds
	if _next <= 0.0:
		_next = EVERY
		_look()


func _join() -> void:
	var id: int = _lobby.get("id", 0)
	if id != 0 and _hub.line.joining() == 0:
		_hub.line.join(id)


# How many of the lobby's mods aren't on here as they are there.
func _short() -> int:
	return _fit.missing.size() + _fit.other.size() + _fit.off.size() if not _fit.is_empty() else 0


# ---- With the manager ----

func _catchup_do(what: Callable) -> Variant:
	var catchup = _hub.catchup() if _hub.has_method("catchup") else null
	return what.call(catchup) if is_instance_valid(catchup) else null


# Not for something that DefiladeSE's own menu turns on: the manager has nothing to do there.
func _can_hand_over() -> bool:
	return _fit.rows.any(_is_for_manager) and _catchup_do(func(_c): return true) == true


static func _is_for_manager(row: Dictionary) -> bool:
	return row.state in ["missing", "other"] or row.state == "off" and not row.have.in_menu


# Mods that the player hasn't pressed the button for. The others went on changing theirs.
func _has_changed() -> bool:
	return _sent != "" and _sent != _wanted_code()


func _wanted_code() -> String:
	return JSON.stringify(_lobby.get("mods").map(func(m): return [m.id, m.print])) if _lobby.get("mods") is Array else ""


# The whole list, not only what is missing, so that the preset in the manager is the lobby's.
func _hand_over() -> void:
	var name := "Lobby %s" % _name()
	_copied = str(_catchup_do(func(c): return c.ask_for(_lobby.mods, name, int(_lobby.get("more", 0)))))
	_sent = _wanted_code()
	_is_taken = false
	_seen = ""
	_look()


# ---- What it shows ----

func _name() -> String:
	var title: String = _hub.look.plain(_lobby.get("title", ""), 40)
	var host: String = _hub.look.plain(_lobby.get("host", ""), 32)
	return title if title != "" else "of %s" % host if host != "" else "without a name"


func _look() -> void:
	if _lobby.is_empty():
		return
	_fit = _compare.compare(_lobby.get("mods"), _hub.mine(), int(_lobby.get("more", 0)))
	# The same version with other files can't be seen in a list, so the manager is told.
	var same_version: Array = _fit.rows.filter(func(r): return r.state == "other" and r.have.version == r.mod.version).map(func(r): return r.mod.id)
	_catchup_do(func(c): c.aim(int(_lobby.id), same_version))
	if _sent != "" and not _is_taken:
		_is_taken = _catchup_do(func(c): return c.is_taken()) == true
	var now := JSON.stringify([_fit.rows, _fit.state, _lobby, _is_taken, _is_gone, _sent])
	if now == _seen:
		return
	var was_short := _seen != "" and _is_short
	_seen = now
	_is_short = _short() > 0
	_about.text = _facts()
	_about.visible = _about.text != ""
	_say.text = _what_it_means()
	_next_step.text = _what_to_do()
	_next_step.visible = _next_step.text != ""
	_view.visible = _fit.state != "unknown"      # the line above says it all then
	var found = _lobby.get("found")
	_view.show_mods(found if found is Dictionary and not found.is_empty() else {"mods": _lobby.mods if _lobby.get("mods") is Array else [], "more": _fit.more, "ok": _lobby.get("mods") is Array}, _fit)
	_hub.window.redraw_foot()
	# They are in the manager or a browser then, and would wait for nothing.
	if was_short and _short() == 0 and not get_window().has_focus():
		get_window().request_attention()


func _facts() -> String:
	var out := PackedStringArray()
	if _name() == _hub.look.plain(_lobby.get("title", ""), 40) and str(_lobby.get("host", "")) != "":
		out.append("Hosted by %s" % _hub.look.plain(_lobby.host, 32))
	for key in ["mode", "rules", "map"]:
		var text: String = _hub.look.plain(_lobby.get(key, ""), 48)
		if text != "":
			out.append(text)
	if int(_lobby.get("people", 0)) > 0 and int(_lobby.get("places", 0)) > 0:
		out.append("%d of %d players" % [_lobby.people, _lobby.places])
	if _lobby.get("locked") == true:
		out.append("asks for a password")
	if _short() > 0:
		out.append(str(_fit.word))   # as the list says it
	return "  ·  ".join(out)


# Whether `mine` is a DefiladeSE from before `theirs`. Not if either can't be read.
func _is_older(mine: String, theirs: Variant) -> bool:
	var a: Array = _hub.consent_rules._version(mine)
	var b: Array = _hub.consent_rules._version(str(theirs))
	return not a.is_empty() and not b.is_empty() and a < b


# What happens if they join as things are now. The two kinds of mods come to different ends.
func _what_it_means() -> String:
	var now := _state_of_lobby()
	# The choice that the buttons at the foot give, before what comes of it.
	if now == "" and not _is_gone and _sent == "" and _short() > 0 and _can_hand_over():
		now = "Get the mod first, or join without it." if _short() == 1 else "Get the mods first, or join without them."
	return now + " " + _about_mods() if now != "" and not _is_gone else _about_mods()


# What has happened to the lobby itself. Getting mods takes a while, and it goes on meanwhile.
func _state_of_lobby() -> String:
	var barred := _barred()
	if barred != "":
		return barred
	if _lobby.get("state", "open") in ["starting", "ready", "playing"]:
		return "The battle has begun. You can still go into the lobby."
	if int(_lobby.get("places", 0)) > 0 and int(_lobby.get("people", 0)) >= int(_lobby.places):
		return "All places are taken at the moment. You can still try."
	return ""


# Why nobody gets in, by the same rules as in the list.
func _barred() -> String:
	return _hub.part("browser_rules").barred({"removed": _lobby.get("removed") == true, "same_game": _lobby.get("same_game") != false})


func _about_mods() -> String:
	if _is_gone:
		return "The list no longer has this lobby. It may be full, playing or closed. You can still try."
	if _fit.state == "unknown" and _lobby.get("newer") == true:
		return "This lobby was opened with a newer version of Defilade Mod Management, so its mods can't be read here. You can join all the same, and see inside."
	if _fit.state == "unknown":
		return "What this lobby says about its mods can't be read, so nobody knows whether you have them. You can join all the same, and see inside."
	var out := PackedStringArray()
	if str(_lobby.get("note", "")) != "":
		out.append(_lobby.note)
	var lacking: Array = _fit.missing + _fit.other + _fit.off
	var waiting := lacking.filter(func(m): return m.asks == 1)
	# 2: nobody can tell from its files whether it holds back.
	var anyway := lacking.filter(func(m): return m.asks != 1)
	var runs := "may run" if anyway.any(func(m): return m.asks != 0) else "runs" if anyway.size() == 1 else "run"
	if not waiting.is_empty():
		out.append("%s only %s once every player has the same files. If you join without, %s off for everyone." % [_some(waiting), "runs" if waiting.size() == 1 else "run", "it stays" if waiting.size() == 1 else "they stay"])
	if not anyway.is_empty():
		# Whoever has another version isn't without it.
		var without := "the same files" if anyway.any(func(m): return m in _fit.other) else "it" if anyway.size() == 1 else "them"
		out.append("%s %s for the others all the same. Without %s, the match can go differently for you, or drop you." % [_some(anyway), runs, without])
	if not _fit.extra.is_empty():
		out.append("%s %s only on your PC and %s online too. To be sure that the match is the same for all, turn %s off with %s first." % [_some(_fit.extra), "is" if _fit.extra.size() == 1 else "are", "runs" if _fit.extra.size() == 1 else "run", "it" if _fit.extra.size() == 1 else "them", _menu_key()])
	if _fit.more > 0:
		out.append("The lobby has %d more %s on that it doesn't name." % [_fit.more, "mod" if _fit.more == 1 else "mods"])
	if _short() == 0 and _fit.extra.is_empty() and _fit.more == 0:
		out.append("You have everything that this lobby needs." if _was_short or not _fit.have.is_empty() else "You need nothing for this lobby.")
		if _fit.have.any(func(m): return m.asks in [1, 2]):
			out.append("Inside, everyone is asked about the mods.")
	if _fit.rows.any(func(r): return r.state in ["missing", "other", "off", "same"]) and _is_older(_hub.loader, _lobby.get("loader", "")):
		out.append("Your DefiladeSE is version %s, and the host has %s. Some mods may do less in your game then. Defilade Mod Management shows where to get the new one." % [_hub.loader, _lobby.loader])
	return " ".join(out)


func _what_to_do() -> String:
	if _short() == 0:
		return ""
	if not _fit.rows.any(_is_for_manager):
		return "%s already on this PC. Press %s: the list of mods there turns %s on, or says why %s couldn't start." % ["It is" if _short() == 1 else "They are", _menu_key(), "it" if _short() == 1 else "them", "it" if _short() == 1 else "they"]
	if _sent == "":
		var first := "This lobby asks for a password. Make sure that you know it before you get the mods. " if _lobby.get("locked") == true else ""
		return first.strip_edges() if _can_hand_over() else first + "Defilade Mod Management can get %s for you. Start Defilade with Play there." % ("it" if _fit.rows.filter(_is_for_manager).size() == 1 else "them")
	if _has_changed():
		return "The mods of this lobby have changed since. Send the new list to Defilade Mod Management. What you have already got stays."
	var mac := OS.get_name() == "macOS"
	if _is_taken:
		return "Defilade Mod Management has the list open. Switch to it with %s+Tab: it shows what to download and loads it into this game. This page notices when all is there." % ("Cmd" if mac else "Alt")
	if _copied != "":
		return "Open Defilade Mod Management. It takes the list from here by itself."
	return "Go to Defilade Mod Management, and open it if it is closed. If it doesn't show the list by itself, press %s+V there." % ("Cmd" if mac else "Ctrl")


func _menu_key() -> String:
	return OS.get_keycode_string(int(_hub.menu_key()) if _hub.has_method("menu_key") else KEY_F9)


func _some(mods: Array) -> String:
	var names := mods.map(func(m): return _hub.look.plain(m.name if m.name != "" else m.id, 40))
	if names.size() == 1:
		return names[0]
	if names.size() > 3:
		return "%s and %d more" % [", ".join(names.slice(0, 2)), names.size() - 2]
	return "%s and %s" % [", ".join(names.slice(0, -1)), names[-1]]
