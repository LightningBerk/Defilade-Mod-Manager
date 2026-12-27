extends Node
# Stands in for the part that runs a solo battle in a process of its own. Here it never does.

static var i = null
static var on := false
static var is_child := false
var child_pid := 0
var port := 0
var nonce := ""
