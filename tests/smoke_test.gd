extends Node
## Headless check: validates every map layout, builds the game scene, runs a
## sped-up night and reports what happened. Run with:
##   godot --headless --path . res://tests/smoke_test.tscn

var failures := PackedStringArray()


func _ready() -> void:
	var paths := ["res://maps/template/layout.json"]
	for slot in 3:
		paths.append(MapLoader.layout_path_for_slot(slot))
	for path: String in paths:
		var layout := MapLoader.load_layout(path)
		print("checked ", path)
		if layout.is_empty():
			failures.append("%s did not load" % path)
		for p in MapLoader.validate(layout):
			failures.append("%s: %s" % [path, p])

	Net.seconds_per_hour = 20.0
	var game: Node = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	await get_tree().process_frame
	_expect(game.builder.rooms.size() > 0, "rooms were built")
	_expect(game.builder.doors.size() >= 1, "at least one office door")
	_expect(game.cams.cams.size() > 0, "cameras exist")
	_expect(game.enemies.size() > 0, "enemies spawned")
	_expect(NightClock.running, "clock is running")

	# Exercise the monitor and the doors.
	game.cams.open()
	for i in game.cams.cams.size():
		game.cams.select(i)
	game.cams.close()
	var door: Door = game.builder.doors.values()[0]
	door.toggle_closed()
	door.toggle_light()
	_expect(game.power.usage() == 3, "door + light add power usage (got %d)" % game.power.usage())
	door.toggle_closed()
	door.toggle_light()

	Engine.time_scale = 8.0
	await get_tree().create_timer(125.0).timeout # ~6 in-game hours at 20 s/hour
	Engine.time_scale = 1.0
	print("SMOKE: time=%s finished=%s dead=%s power=%.1f%% enemy_steps=%s" % [
		NightClock.get_time_string(), game.night_over, game.dead, game.power.percent,
		str(game.enemies.map(func(e: Enemy) -> String: return e.current_point()))])
	_expect(game.dead or game.night_over, "night ended by death or 6 AM")

	if failures.is_empty():
		print("SMOKE TEST PASSED")
	else:
		for f in failures:
			printerr("FAIL: ", f)
		print("SMOKE TEST FAILED")
	get_tree().quit(0 if failures.is_empty() else 1)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
