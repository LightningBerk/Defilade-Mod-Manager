extends RefCounted
# dmm-lobby-mods-not-for-release
#
# What a lobby tells others about its mods. Only the frame so far.

var _rules


func _init(consent_rules) -> void:
	_rules = consent_rules
