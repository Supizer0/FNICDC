extends Node
## Headless check of the Dwarf's behaviours (map 1). Run with:
##   godot --headless --path . res://tests/dwarf_test.tscn

var failures := PackedStringArray()
var game: Node
var dwarf: Enemy


func _ready() -> void:
	Net.seconds_per_hour = 1000.0 # stay at 12 AM

	await _new_game()
	for pair in [["inside", "kitchen"], ["kitchen", "bathroom"], ["bathroom", "peek"], ["peek", "door"],
			["inside", "door"], ["kitchen", "door"], ["bathroom", "door"]]:
		var r: Array[String] = game.builder.nav_route(dwarf._spot(pair[0]), dwarf._spot(pair[1]))
		_expect(not r.is_empty(), "walkway %s -> %s" % pair)
	var up: Dictionary = game.builder.nav_path(game.builder.nav_route(dwarf._spot("inside"), dwarf._spot("door")))
	_expect(up["points"].size() > 20, "the run upstairs follows the steps (%d points)" % up["points"].size())

	# 1. Window held shut for 3 s -> he bangs and goes back outside.
	dwarf.position = game.get_point("dwarf_window")
	dwarf._at_window()
	var window: Door = game.builder.doors["office_window"]
	await _guard_to(window)
	window.set_closed(true)
	await _wait(2.5)
	_expect(dwarf.state == dwarf.S.WINDOW, "still at the window after 2.5 s shut")
	await _wait(2.0)
	_expect(dwarf.state == dwarf.S.OUTSIDE and not game.dead, "window held shut 3 s -> he gives up")
	game._return_to_seat()
	await _wait(1.0)

	# 2. Office door shut when he runs up -> bang, back outside.
	dwarf.position = game.get_point("dwarf_inside")
	dwarf._last_node = "dwarf_inside"
	dwarf._rush("inside")
	var door: Door = game.builder.doors["office_door"]
	await _guard_to(door)
	door.set_closed(true)
	await _until(func() -> bool: return dwarf.state == dwarf.S.OUTSIDE or game.dead, 15.0)
	_expect(not game.dead, "door shut in time -> no death")
	door.set_closed(false)

	# 3. Peeking from the stairs: flashlight on him -> stunned, then he runs.
	dwarf.position = game.get_point("stairs_peek")
	dwarf._last_node = "stairs_peek"
	dwarf._at_peek()
	await _wait(0.5)
	_expect(dwarf.state == dwarf.S.PEEK, "not caught in the dark")
	game.office.enabled = false
	game.office.camera.look_at(dwarf.global_position + Vector3(0, 0.7, 0))
	Input.action_press("flashlight")
	await _wait(0.3)
	_expect(dwarf.state == dwarf.S.STUNNED, "flashlight on him -> stunned (state %d)" % dwarf.state)
	Input.action_release("flashlight")
	await _wait(0.4)
	_expect(dwarf.state == dwarf.S.MOVE and dwarf._rushing, "after the stun he runs at the door")
	door.set_closed(true)
	await _until(func() -> bool: return dwarf.state == dwarf.S.OUTSIDE or game.dead, 10.0)
	_expect(not game.dead, "closed the door on him in time")

	# 4. Sneaking from the kitchen past cam 1-3 with its light on -> caught.
	await _new_game()
	dwarf.position = game.get_point("kitchen_hide")
	dwarf._last_node = "kitchen_hide"
	dwarf._sneak("kitchen", "bathroom", dwarf._at_wc)
	game.cams.open()
	game.cams.select(2)
	Input.action_press("flashlight")
	await _until(func() -> bool: return dwarf.state == dwarf.S.STUNNED or dwarf._rushing, 6.0)
	Input.action_release("flashlight")
	_expect(dwarf.state == dwarf.S.STUNNED or dwarf._rushing, "camera light caught him sneaking")
	game.cams.close()

	# 5. Window left open -> he gets in.
	await _new_game()
	dwarf.position = game.get_point("dwarf_window")
	dwarf._at_window()
	await _until(func() -> bool: return game.dead, 12.0)
	_expect(game.dead, "open window -> he got in")

	for f in failures:
		printerr("FAIL: ", f)
	print("DWARF TEST ", "PASSED" if failures.is_empty() else "FAILED")
	get_tree().quit(0 if failures.is_empty() else 1)


func _new_game() -> void:
	if game != null:
		game.queue_free()
		await get_tree().process_frame
	game = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	await _wait(0.3)
	for e in game.enemies:
		if e.def.get("type") == "dwarf":
			dwarf = e
		else:
			e.active = false # only the Dwarf in this test
	dwarf.move_interval = 9999.0 # no random moves during the checks


func _guard_to(d: Door) -> void:
	game._go_to_door(d)
	await _until(func() -> bool: return game.at_door == d, 5.0)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(cond: Callable, timeout: float) -> void:
	var t := 0.0
	while not cond.call() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()


func _expect(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		failures.append(what)
