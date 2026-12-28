extends Node
# Made up for trying the mod inspector.

var _api

func _mod_init(api) -> void:
	_api = api
	api.register_setting("by_day", {"type": "int", "label": "Sight by day", "description": "In percent of the usual range.", "min": 100, "max": 300, "default": 140})
	api.register_setting("in_fog", {"type": "float", "label": "Sight in fog", "min": 0.5, "max": 3.0, "default": 1.2})
	api.register_setting("crews", {"type": "bool", "label": "Tank crews too", "default": true})
	api.register_setting("side", {"type": "choice", "label": "Who sees further", "options": ["Everyone", "My side", "The enemy"], "default": "Everyone"})
	api.register_setting("sign", {"type": "string", "label": "Text on the map", "default": "Sight"})
	api.register_setting("again", {"type": "action", "label": "Work it out again", "callback": func(_v): _api.set_setting("sign", "Pressed")})
	api.register_hotkey("rings", KEY_K, "Show sight rings", func(): pass)

func _process(_delta: float) -> void:
	if _api.is_online_mp():
		return
	for soldier in _api.get_soldiers():
		soldier.sight_range = 300.0
		soldier.sight_in_fog = 80.0
	for vehicle in _api.get_vehicles():
		vehicle.sight_range = 400.0
