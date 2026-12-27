extends RefCounted
# Stands in for the password door and for removing somebody. The password itself is never in the lobby.

const PW_MAX := 24


static func proof(salt: String, id: int, word: String) -> String:
	return ("made up %s %s %d" % [salt, word, id]).md5_text()


static func _ids(text: String) -> Array:
	return Array(text.split(",", false)).map(func(part): return int(part))


static func locked(lobby) -> bool:
	return lobby.lobby != 0 and lobby._word("lock") != ""


static func kicked(lobby, id: int) -> bool:
	return id in _ids(lobby._word("kick"))


static func lets_sit(lobby, id: int) -> bool:
	return lobby.lobby == 0 or not kicked(lobby, id) and (not locked(lobby) or id == lobby.owner_id or id in _ids(lobby._word("in")))


static func at_door(lobby) -> bool:
	return lobby.lobby != 0 and lobby.owner_id != lobby.link.my_id and locked(lobby) and not lets_sit(lobby, lobby.link.my_id)


static func wrong(lobby) -> bool:
	var mine: String = lobby.link.member_data(lobby.lobby, lobby.link.my_id, "knock")
	return at_door(lobby) and mine != "" and mine in lobby._word("nope").split(",", false)


static func knocking(lobby) -> bool:
	return at_door(lobby) and lobby.link.member_data(lobby.lobby, lobby.link.my_id, "knock") != "" and not wrong(lobby)


static func knock(lobby, word: String) -> void:
	word = word.strip_edges().left(PW_MAX)
	if at_door(lobby) and word != "":
		lobby.link.set_member_data(lobby.lobby, "knock", proof(lobby._word("lock"), lobby.link.my_id, word))
		lobby.changed.emit()


static func known(lobby) -> bool:
	return locked(lobby) and lobby.door.get("word", "") != ""


static func set_password(lobby, word: String) -> void:
	if not lobby.i_am_owner():
		return
	word = word.strip_edges().left(PW_MAX)
	var inside: Array = lobby.members.keys().filter(func(id): return lets_sit(lobby, id))
	lobby.door = {"word": word}
	lobby._put("in", ",".join(inside.map(func(id): return str(id))) if word != "" else "")
	lobby._put("nope", "")
	lobby._put("lock", str(randi()) if word != "" else "")
	lobby.changed.emit()


static func kick(lobby, id: int) -> void:
	if lobby.i_am_owner() and id != lobby.owner_id and not kicked(lobby, id):
		lobby._put("kick", (lobby._word("kick") + ",%d" % id).trim_prefix(","))
		lobby._share_seats()
		lobby.changed.emit()


## The owner looks at who has knocked.
static func judge(lobby) -> void:
	if not locked(lobby) or lobby.door.get("word", "") == "":
		return
	for id in lobby.members:
		var said: String = lobby.link.member_data(lobby.lobby, id, "knock")
		if said == "" or lets_sit(lobby, id) or kicked(lobby, id):
			continue
		if said == proof(lobby._word("lock"), id, lobby.door.word):
			lobby._put("in", (lobby._word("in") + ",%d" % id).trim_prefix(","))
		elif not said in lobby._word("nope").split(",", false):
			lobby._put("nope", (lobby._word("nope") + "," + said).trim_prefix(","))


static func listed_lock(link, id: int) -> bool:
	return link.lobby_data(id, "lock") != ""


static func listed_out(link, id: int) -> bool:
	return link.my_id in _ids(link.lobby_data(id, "kick"))
