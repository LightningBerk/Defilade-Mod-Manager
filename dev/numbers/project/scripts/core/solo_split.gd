extends Node

# A battle in a process of its own, as far as DefiladeSE looks at it.
const ENV := "STAND_IN_BATTLE"
static var on := true
static var is_child := OS.get_environment(ENV) != ""
static var i = null
var child_pid := 0

func joined() -> bool:
	return child_pid > 0

func start() -> void:
	OS.set_environment(ENV, "1")
	child_pid = OS.create_process(OS.get_executable_path(), ["--headless"])
	OS.unset_environment(ENV)
	i = self
