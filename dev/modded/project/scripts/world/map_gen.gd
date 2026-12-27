extends RefCounted
# Stands in for the game's map maker. Its codes only look alike: a letter for the season, the size, U
# for a city, then one digit for each setting, then the dice. Every fifth throw has a "fault".

enum Biome { WINTER, AUTUMN, DESERT }

const DICE_ROLL := 7
const SIZE_CROP := [0.4, 0.6, 0.8]
const DIGITS := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const COUNTRY := ["time", "ground", "cities", "industrial", "towns", "rivers", "lakes", "high", "woods", "starts", "autumn_v2"]
const TOWN := ["ring", "city_rivers", "parks", "works", "outskirts"]

static var asked := 0                        # how many maps were laid out, for tries

class Settings extends RefCounted:
	var seed := 1
	var size := 1
	var biome := 0
	var ground := 0
	var time := 0
	var cities := 0
	var industrial := 0
	var towns := 3
	var rivers := 1
	var lakes := 0
	var high := 1
	var woods := 1
	var starts := 0
	var ring := 0
	var city_rivers := 0
	var parks := 1
	var works := 1
	var outskirts := 1
	var urban := false
	var autumn_v2 := false
	var valleys := false
	var borgo := false
	var mall := 0

	func duplicate() -> Settings:
		var out := Settings.new()
		for one in ["seed", "size", "biome", "urban"] + COUNTRY + TOWN:
			out.set(one, get(one))
		return out

	## Made up: every city takes the room of two towns, and small maps have less room.
	func fit() -> void:
		size = clampi(size, 0, 2)
		cities = clampi(cities, 0, mini(2, size + 1))
		industrial = clampi(industrial, 0, mini(2, size + 1 - cities))
		towns = clampi(towns, 0, 4 + size * 2 - 2 * (cities + industrial))
		rivers = clampi(rivers, 0, mini(2, size + 1))
		lakes = clampi(lakes, 0, 2) if autumn_v2 else 0
		if autumn_v2:
			biome = 1
		if ring != 0:
			city_rivers = 0

	func code() -> String:
		var out: String = ["W", "A", "D"][biome] + str(size + 1) + ("U-" if urban else "-")
		for one in TOWN if urban else COUNTRY:
			out += str(int(get(one)))
		var left := seed
		var dice := ""
		while left > 0:
			dice = DIGITS[left % 36] + dice
			left /= 36
		return out + "-" + dice

	func summary() -> String:
		return "made up · size %d" % size

	func has_basins() -> bool:
		return false

	func survey() -> void:
		pass


static func from_code(text: String) -> Settings:
	var parts := text.split("-")
	var out := Settings.new()
	if parts[0].length() < 2:
		return null
	out.urban = parts[0].ends_with("U")
	var keys: Array = TOWN if out.urban else COUNTRY
	if parts.size() != 3 or not parts[0][1].is_valid_int() or  parts[1].length() != keys.size() or not parts[1].is_valid_int():
		return null
	out.biome = maxi("WAD".find(parts[0][0]), 0)
	out.size = int(parts[0][1]) - 1
	for n in keys.size():
		out.set(keys[n], int(parts[1][n]))
	out.seed = 0
	for letter in parts[2].left(5):
		out.seed = out.seed * 36 + DIGITS.find(letter)
	out.fit()
	return out


static func fresh_seed() -> int:
	return randi_range(1, 60000000)


static func front_for(s: Settings) -> Dictionary:
	asked += 1
	return {"seed": s.seed}


static func check(front: Dictionary, _s: Settings, _all := false) -> Array:
	return ["made-up fault"] if front.seed % 5 == 0 else []


static func laid_for(_front, _s: Settings) -> Array:
	return [1]


static func _map_rect_of(_front, _s: Settings) -> Rect2:
	return Rect2(0, 0, 1, 1)


static func name_of(front: Dictionary) -> String:
	return "MADE UP TOWN %d" % (front.seed % 1000)
