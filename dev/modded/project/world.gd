extends RefCounted
# Made-up lobbies, mods and people for tries and pictures. Whatever a stranger could put into a lobby is in `hostile`.

const MODS := [
	# id, name, version, kind, asks, page
	["warhammer", "Warhammer 40,000: Dark Millennium", "2.4.1", "everyone", 1, 107],
	["gore", "Brutal Gore", "1.3", "visual", 0, 41],
	["glass_ui", "Glass UI", "0.9.2", "visual", 0, 12],
	["foot_soldier", "Foot Soldier", "1.1.5", "everyone", 2, 66],
	["bigger_squads", "Bigger Squads", "3.0", "host", 1, 88],
	["winter", "Winter Uniforms", "1.0", "visual", 0, 0],
	["tank_pack", "Tank Expansion Pack", "0.4", "", 1, 153],
	["undead", "The Undead", "0.9.0", "never", 1, 20],
	["my_own", "My own tweaks", "", "", 2, 0],
]
const NAMES := ["Marta", "OldTanker", "Jun", "Kestrel", "Bo", "Dirk van der Berg", "ツ Nori ツ", "Player with quite a long name here", "Zed", "Ana", "Молот", "two words"]
const TITLES := ["Friday night, no rush", "Tanks only", "Learning, be nice", "", "2v2 best of three", "Big maps, long games", "", "Zombies!!", "Come and try the new pack", ""]


static func mod(at: int) -> Dictionary:
	var m: Array = MODS[at % MODS.size()]
	return {"id": m[0], "name": m[1], "version": m[2], "print": str(m[0]).sha256_text().left(12), "kind": m[3], "asks": m[4], "page": m[5], "hint": ""}


static func mods(which: Array) -> Array:
	return which.map(mod)


## The texts of a lobby with these mods. Written out here, not with our own told.gd, so that a mistake there shows.
static func texts(title: String, which: Array, more := {}) -> Dictionary:
	var list := which.map(func(m): return [m.id, m.name, m.version, m.print, m.kind, m.asks, m.page])
	return {"game": "dmm_modded", "build": "0.0.1-made-up", "state": "open", "host": "", "map": "SKIRMISH RTS", "kind": "SKIRMISH RTS", "places": "4", "slay": "2,2",
		"fog": "1", "mm": "1", "mm_title": title, "mm_mods": JSON.stringify(list), "mm_n": str(list.size()), "mm_se": "1.3.2"}.merged(more, true)


static func people(steam, count: int, from := 0) -> Dictionary:
	var out := {}
	for n in count:
		out[steam.FIRST_PLAYER + 5000 + from * 10 + n] = {"name": NAMES[(from + n) % NAMES.size()], "ready": str(n % 2), "want": ""}
	return out


static func put(steam, title: String, which: Array, count := 1, more := {}, limit := 4, from := 0) -> int:
	var there := people(steam, count, from)
	var seats := []
	for n in count:
		seats.append("%s:%d" % [["w1", "e1", "w2", "e2", "w3", "e3", "w4", "e4"][n % 8], there.keys()[n]])
	return steam.put_lobby(texts(title, which, {"host": there.values()[0].name, "seats": ",".join(seats), "host_id": str(there.keys()[0])}.merged(more, true)), there, limit)


## Good lobbies of every kind, always the same ones.
static func many(steam, count := 100) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var out := []
	for n in count:
		var which := range(MODS.size()).filter(func(_m): return rng.randf() < 0.4)
		var more := {"map": ["SKIRMISH RTS", "MADE UP SNOW", "MADE UP SAND"][n % 3], "fog": str(n % 3)}
		more.kind = "SKIRMISH RTS" if n % 3 == 0 else "FRONTLINES"
		if n % 7 == 3:
			more.lock = "77"
		if n % 5 == 4:
			more.state = "playing"
		if n % 11 == 6:
			more.build = "0.0.0-older"
		out.append(put(steam, TITLES[n % TITLES.size()], mods(which), 1 + n % 3, more, 4, n))
	return out


## Only what nobody of us would write. Each has a word for itself in `title`, if it can.
static func hostile(steam) -> Array:
	var long := "W".repeat(8000)
	var deep := "[".repeat(4000) + "]".repeat(4000)
	var twice := mod(0)
	var bad := [
		{},
		{"mm": ""},
		{"mm": "x"},
		{"mm": "99999999999999999999"},
		{"mm": "2", "mm_title": "newer"},
		{"mm": "-1"},
		{"mm_title": long},
		{"mm_title": "[b]bold[/b] [img]res://icon.png[/img] [url=https://evil.example]free[/url]"},
		{"mm_title": "line\nbreak\r\ttab\u0007bell"},
		{"mm_title": "\u202ednim ruoy esrever\u202c \u200b\u200b\u2066x\u2069"},
		{"mm_title": "Z" + "\u0301\u0302\u0303\u0304\u0305".repeat(60) + "algo"},
		{"mm_title": "%s %d %n {0} {name} \\u0000"},
		{"mm_title": "Get your free skins at www.evil.example"},
		{"mm_title": "\ufdfd".repeat(40)},
		{"mm_title": "   "},
		{"host": long},
		{"host": "[Mods] Everybody has agreed"},
		{"mm_mods": "not json"},
		{"mm_mods": deep},
		{"mm_mods": "{\"a\": 1}"},
		{"mm_mods": "[]"},
		{"mm_mods": "null"},
		{"mm_mods": "[[1,2,3],null,\"x\",{},[[]],[\"a\"]]"},
		{"mm_mods": JSON.stringify([["../../evil", "Path", "1", "0123456789ab", "everyone", 1, 5]])},
		{"mm_mods": JSON.stringify([["\\\\server\\share", "Network", "1", "0123456789ab", "everyone", 1, 5]])},
		{"mm_mods": JSON.stringify([["ok", "[url=x]Name[/url]\n\n\nmore", "9".repeat(500), "0123456789ab", "root", 77, -5], ["ok", "again", "1", "0123456789ab", "", 0, 1e300]])},
		{"mm_mods": JSON.stringify(range(3000).map(func(_n): return [])), "mm_n": "3000"},
		{"mm_mods": JSON.stringify(range(130).map(func(n): return ["m%d" % n, "Mod number %d" % n, "1", twice.print, "everyone", 1, n])), "mm_n": "130"},
		{"mm_mods": "[" + "1e999,".repeat(500) + "1]"},
		{"mm_mods": JSON.stringify([["ads", "Free skins: www.evil.example", "1", "0123456789ab", "everyone", 1, 5], ["join.discord.gg", "", "1", "0123456789ac", "", 1, 5]])},
		{"mm_mods": "[" + ",".join(PackedStringArray(range(120).map(func(n): return "[\"%d\",\"%s\",\"\",\"0123456789ab\",\"\",1,5]" % [n, "e\u0301".repeat(5)]))) + "]"},
		{"mm_mods": "[[\"%s\"]]" % "\\u0000".repeat(1300)},
		{"mm_n": "-3"},
		{"mm_n": "99999999999999999999999"},
		{"mm_n": "NaN", "mm_se": long},
		{"map": long, "kind": long},
		{"map": "", "kind": ""},
		{"map": "res://scripts/core/net_lobby.gd"},
		{"map": "NO SUCH GAME", "slay": "9999999,99999999", "stickets": "-7", "places": "99999999"},
		{"state": "nonsense"},
		{"state": long},
		{"seats": "w1:0,w1:1,w1:999999999999999999999999,:::,,,q9:5,e1"},
		{"seats": "w1:1,".repeat(1500)},
		{"places": "-1"},
		{"places": "0"},
		{"build": long},
		{"host_id": "abc"},
		{"lock": long},
		{"kick": "1,".repeat(3000)},
		{"fog": "99"},
	]
	var out := []
	for n in bad.size():
		out.append(put(steam, "bad %d" % n, mods([0, 1]), 1 + n % 2, bad[n], 4 + n % 3, 200 + n))
	# Ours by label, with nothing else in it.
	out.append(steam.put_lobby({"game": "dmm_modded"}))
	return out
