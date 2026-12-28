extends RefCounted

static func spread(cls, suppression: float, speed: float, settled: float, _crouch: float, _lying: bool, _mounted: bool, _stagger: float, wildness: float, _side_rank: float, _rested := 1.0) -> float:
	return 0.02 * cls.spread * (3.0 - 2.0 * clampf(settled / cls.settle_time, 0.0, 1.0)) * wildness * (1.0 + suppression + speed * 0.5)
