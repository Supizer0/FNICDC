extends Node
## Multiplayer check: run one host and two clients in separate processes.
##   godot --headless --path . res://tests/net_test.tscn -- host
##   godot --headless --path . res://tests/net_test.tscn -- client
## Prints when each process sees the night start, each hour and 6 AM.


func _ready() -> void:
	var watcher := Node.new()
	watcher.set_script(Watcher)
	watcher.set("role", "client" if "client" in OS.get_cmdline_user_args() else "host")
	get_tree().root.add_child.call_deferred(watcher)


class Watcher extends Node:
	var role := "host"
	var t0 := 0

	func _ready() -> void:
		t0 = Time.get_ticks_msec()
		NightClock.hour_changed.connect(func(h: int) -> void: _log("hour %d (elapsed %.2f)" % [h, NightClock.elapsed]))
		NightClock.night_finished.connect(func() -> void:
			_log("6 AM reached")
			await get_tree().create_timer(1.0).timeout
			get_tree().quit())
		Net.night_failed.connect(func() -> void: _log("everyone died"); get_tree().quit())
		Net.players_changed.connect(func() -> void: _log("players: %s" % str(Net.players.values().map(func(p: Dictionary) -> String: return "%s=Map%d" % [p.name, p.slot + 1]))))
		if role == "host":
			Net.host_game("Host", 17777)
			while Net.players.size() < 3:
				await get_tree().create_timer(0.2).timeout
			Net.set_lobby_settings(1, 3.0)
			await get_tree().create_timer(0.5).timeout
			_log("starting night")
			Net.start_night()
		else:
			await get_tree().create_timer(0.5).timeout
			Net.join_game("Client%d" % OS.get_process_id(), "127.0.0.1", 17777)
		await get_tree().create_timer(80.0).timeout
		_log("timeout")
		get_tree().quit(1)

	func _log(msg: String) -> void:
		print("[%s %6.2fs] %s" % [role, (Time.get_ticks_msec() - t0) / 1000.0, msg])
