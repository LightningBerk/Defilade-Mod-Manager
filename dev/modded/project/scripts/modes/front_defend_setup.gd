extends RefCounted
# Stands in for the plan of the waves: a few dials with made-up values.

const KEY := "fdsetup"
const CHOICES := {"prep": [60, 300], "first": [1, 2, 3], "warn": [0, 1], "room": [10, 20]}
const LOBBY_ROWS := ["prep", "first", "warn"]
var v := {"prep": 60, "first": 2, "warn": 0, "room": 20}

static func of_lobby(lb):
	var out = new()
	var said = JSON.parse_string(lb.rts_data(KEY)) if lb.rts_data(KEY) != "" else null
	for key in said if said is Dictionary else {}:
		if CHOICES.has(key) and int(said[key]) in CHOICES[key]:
			out.v[key] = int(said[key])
	return out

static func label(key: String) -> String:
	return {"prep": "Made-up start", "first": "Made-up size", "warn": "Made-up warning", "room": "Made-up room"}[key]

func value(key: String) -> String:
	return ["IN TIME", "FOR THE HQ"][v.warn] if key == "warn" else "%d MADE UP" % v[key]

func note(key: String) -> String:
	return "A made-up sentence about it." if key == "prep" else ""

func text() -> String:
	return JSON.stringify(v)
