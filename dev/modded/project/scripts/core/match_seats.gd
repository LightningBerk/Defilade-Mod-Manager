extends RefCounted
# Stands in for how many sides there are and how many players each has.

const LAYOUTS: Array[Vector2i] = [Vector2i(2, 2), Vector2i(2, 1), Vector2i(2, 3), Vector2i(3, 1), Vector2i(6, 1)]
const LETTERS := "wexyzv"

static func from_text(text: String) -> Vector2i:
	var said := Vector2i(int(text.get_slice("x", 0)), int(text.get_slice("x", 1)))
	return said if said in LAYOUTS else LAYOUTS[0]

static func to_text(lay: Vector2i) -> String:
	return "%dx%d" % [lay.x, lay.y]

static func word(sides: int, each: int) -> String:
	return "v".join(PackedStringArray(range(sides).map(func(_side): return str(each))))

static func seats(sides: int, each: int) -> Array[String]:
	var out: Array[String] = []
	for side in sides:
		for place in each:
			out.append(LETTERS[side] + str(place + 1))
	return out

static func seat_side(seat: String) -> int:
	return LETTERS.find(seat.left(1))
