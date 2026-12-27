extends RefCounted
# dmm-lobby-mods-not-for-release
#
# This player's mods against a lobby's. Only the frame so far.


## {"running": [mod], "resting": [mod]}: what this player has, without what they keep to themselves.
static func mine_of(running: Array, _listed: Dictionary, _resting: Dictionary, _private: Dictionary) -> Dictionary:
	return {"running": running, "resting": []}
