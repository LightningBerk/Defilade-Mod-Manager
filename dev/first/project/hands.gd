extends Node
# The newcomer's hands and eyes, for play.mjs: reads what is visible and clicks on it, no more than somebody at the
# screen can. Orders come in me.txt, answers go into said.txt.

var folder := ""
var say: Callable                    # for a line in the lobby's chat
var last_order := ""

func _process(_seconds: float) -> void:
	var path := folder.path_join("me.txt")
	var order := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	if order == "" or order == last_order:
		return
	last_order = order
	var number := order.get_slice(" ", 0)
	var rest := order.substr(number.length() + 1)
	var said := {"number": int(number), "good": true}
	if rest == "look":
		var seen := []
		_visible_texts(get_tree().root, seen)
		said.seen = seen
	elif rest.begins_with("click "):
		said.good = await _click(rest.trim_prefix("click "))
	elif rest.begins_with("picture "):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(rest.trim_prefix("picture "))
	elif rest.begins_with("say "):
		say.call(rest.trim_prefix("say "))
	elif rest == "quit":
		get_tree().quit()
	elif rest.begins_with("key "):
		_key(OS.find_keycode_from_string(rest.trim_prefix("key ")))
	var file := folder.path_join("said.txt")
	FileAccess.open(file + ".tmp", FileAccess.WRITE).store_string(JSON.stringify(said))
	DirAccess.rename_absolute(file + ".tmp", file)

func _visible_texts(from: Node, into: Array) -> void:
	for node in from.get_children(true):
		if node is CanvasItem and not node.visible or node is CanvasLayer and not node.visible:
			continue
		if node is Button and node.text != "":
			into.append("[%s]%s" % [node.text, " (off)" if node.disabled else " (main)" if _stands_out(node) else ""])
		elif (node is Label or node is RichTextLabel) and node.text != "":
			into.append(node.text)
		_visible_texts(node, into)

# The one button in a bright colour, which people press without reading.
func _stands_out(button: Button) -> bool:
	var look := button.get_theme_stylebox("normal")
	return look is StyleBoxFlat and look.bg_color.get_luminance() > 0.4 and look.bg_color.a > 0.5

func _find(from: Node, text: String) -> Control:
	var found: Control = null
	for node in from.get_children(true):
		if node is CanvasItem and not node.visible or node is CanvasLayer and not node.visible:
			continue
		if node is Button and node.text.to_lower() == text.to_lower():
			found = node
		# A line of a list is a button with labels in it.
		if node is Label and node.text == text:
			found = _button_around(node, found)
		# What comes later lies above.
		var inside := _find(node, text)
		found = inside if inside != null else found
	return found

func _button_around(node: Node, or_else: Control) -> Control:
	while node is Control:
		if node is Button:
			return node
		node = node.get_parent()
	return or_else

# With the mouse, so that whatever lies over the button gets the click instead.
func _click(text: String) -> bool:
	var button := _find(get_tree().root, text)
	if button == null or button.disabled:
		return false
	# What has only just appeared is still finding its size and place. Nobody clicks that fast.
	var at := Transform2D()
	for i in 60:
		var now := button.get_global_transform_with_canvas()
		if i > 5 and now == at:
			break
		at = now
		await get_tree().process_frame
		if not is_instance_valid(button) or not button.is_visible_in_tree():
			return false
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at * (button.size / 2)
		event.global_position = event.position
		event.pressed = down
		Input.parse_input_event(event)
	Input.flush_buffered_events()
	return true

func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
	Input.flush_buffered_events()
