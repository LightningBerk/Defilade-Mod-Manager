extends RefCounted
# Stands in for the drawing of a map: a few lines and spots by the dice.

static func paint(front, s, wide: int, _large: bool, _laid: Array, _rect: Rect2) -> Image:
	var out := Image.create(wide, wide, false, Image.FORMAT_RGB8)
	out.fill([Color(0.85, 0.88, 0.9), Color(0.6, 0.6, 0.4), Color(0.8, 0.7, 0.5)][s.biome])
	var rng := RandomNumberGenerator.new()
	rng.seed = front.seed
	for n in s.rivers:
		out.fill_rect(Rect2i(0, rng.randi_range(0, wide), wide, maxi(wide / 40, 2)), Color(0.3, 0.45, 0.7))
	for n in s.towns + s.cities * 4:
		out.fill_rect(Rect2i(rng.randi_range(0, wide), rng.randi_range(0, wide), wide / 16, wide / 16), Color(0.3, 0.3, 0.3))
	return out
