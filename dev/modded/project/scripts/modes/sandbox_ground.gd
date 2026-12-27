extends RefCounted
# Stands in for the grounds of a skirmish. Three made-up ones, the last of them not for players yet.

enum Ground { GENERATED, FIELD, SOON }

const NAME := ["GENERATED", "MADE UP FIELD", "NOT YET"]
const NOTE := ["", "A field that nobody has seen.", ""]
const PICTURE := ["", "", ""]
const ID := ["generated", "field", "soon"]

static func offered(g: int) -> bool:
	return g != Ground.SOON

static func id_of(g: int) -> String:
	return ID[g]

static func from_id(id: String) -> int:
	return ID.find(id)

static func sizes(g: int) -> Array:
	return ["SHORT", "WIDE"] if g == Ground.FIELD else []

static func first_size(_g: int) -> int:
	return 0

static func size_words(g: int, size: int) -> String:
	return "%s  %d M" % [sizes(g)[size], 300 + size * 300] if size >= 0 and size < sizes(g).size() else ""
