extends "res://help.gd"
## Radio in its made-up game, for dev/music/with-radio.mjs: runs until it is told to quit. Each line that
## is added to orders.txt in the player's folder is one order: battle, menu, end, quit.


func test_run() -> void:
	start_radio()
	var done := 0
	while true:
		await wait(0.1)
		var orders := FileAccess.get_file_as_string("user://orders.txt").split("\n", false)
		while done < orders.size():
			match orders[done]:
				"battle": game.begin(true)
				"menu": game.begin(false)
				"end": game.match_over = true
				"quit": return
			done += 1
