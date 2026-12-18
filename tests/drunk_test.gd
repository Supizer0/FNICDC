extends Node
## Headless check of the Drunk (map 1). Run with:
##   godot --headless --path . res://tests/drunk_test.tscn

var failures := PackedStringArray()
var game: Node
var drunk: Enemy


func _ready() -> void:
	Net.seconds_per_hour = 1000.0 # stay at 12 AM
	await _new_game()
	var route: Array[String] = game.builder.nav_route(drunk._spot("wake"), drunk._spot("door"))
	_expect(not route.is_empty(), "walkway from the couch to the office door")
	_expect(drunk.state == drunk.S.DRINKING and drunk.bottles == 0, "starts at the table, no bottles")

	# 1. Watching the living room on the monitor freezes him.
	game.cams.open()
	game.cams.select(0) # CAM 1-1, living room
	_expect(drunk.is_watched(), "CAM 1-1 counts as watching him")
	await _wait(2.0)
	_expect(drunk.bottles == 0, "no bottles while watched (got %d)" % drunk.bottles)

	# 2. Another camera = not watched: he drinks, falls asleep, then runs.
	game.cams.select(2)
	_expect(not drunk.is_watched(), "another camera doesn't count")
	await _until(func() -> bool: return drunk.bottles >= 2, 3.0)
	_expect(drunk.bottles >= 2, "bottles pile up when not watched (got %d)" % drunk.bottles)
	game.cams.select(0)
	var frozen: int = drunk.bottles
	await _wait(1.5)
	_expect(drunk.bottles == frozen, "frozen again while watched")
	game.cams.close()
	await _until(func() -> bool: return drunk.state == drunk.S.ASLEEP, 5.0)
	_expect(drunk.state == drunk.S.ASLEEP and drunk.bottles == drunk.bottles_to_sleep, "asleep on the couch after %d bottles" % drunk.bottles_to_sleep)

	# 3. He runs; the door is shut when he gets there -> bang, start over.
	var door: Door = game.builder.doors["office_door"]
	await _until(func() -> bool: return drunk.state == drunk.S.RUN, 5.0)
	_expect(drunk.state == drunk.S.RUN, "wakes up and runs")
	game._go_to_door(door)
	await _until(func() -> bool: return game.at_door == door, 5.0)
	door.set_closed(true)
	drunk.move_interval = 9999.0
	await _until(func() -> bool: return drunk.state == drunk.S.DRINKING or game.dead, 15.0)
	_expect(not game.dead and drunk.bottles == 0, "door shut -> back at the table with no bottles")

	# 4. Door open when he arrives -> death.
	await _new_game()
	drunk.bottles = drunk.bottles_to_sleep - 1
	drunk._step()
	drunk._step()
	await _until(func() -> bool: return game.dead, 15.0)
	_expect(game.dead, "door open -> he got you")

	for f in failures:
		printerr("FAIL: ", f)
	print("DRUNK TEST ", "PASSED" if failures.is_empty() else "FAILED")
	get_tree().quit(0 if failures.is_empty() else 1)


func _new_game() -> void:
	if game != null:
		game.queue_free()
		await get_tree().process_frame
	game = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	await _wait(0.3)
	for e in game.enemies:
		if e.def.get("type") == "drunk":
			drunk = e
		else:
			e.active = false # only the Drunk in this test
	drunk.ai_by_hour = [20, 20, 20, 20, 20, 20] # every roll succeeds
	drunk.move_interval = 0.25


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
