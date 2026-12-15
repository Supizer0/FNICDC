extends Node
## The shared night clock. Only the host advances "real" time: it starts the
## night for everyone, re-syncs clients every second and alone decides when
## 6 AM is reached, so all players' nights pass at exactly the same rate.

signal hour_changed(hour: int) ## 0 = 12 AM ... 6 = 6 AM
signal night_started
signal night_finished

const END_HOUR := 6
const SYNC_INTERVAL := 1.0

var seconds_per_hour := 90.0
var elapsed := 0.0
var running := false
var _sync_timer := 0.0
var _last_hour := -1


## Host only. Starts the night on every peer.
func start_night(sph: float) -> void:
	if Net.is_online():
		_start.rpc(sph)
	else:
		_start(sph)


func stop() -> void:
	running = false


func get_hour() -> int:
	return clampi(int(elapsed / seconds_per_hour), 0, END_HOUR)


## 0.0 at midnight, 1.0 at 6 AM.
func get_progress() -> float:
	return clampf(elapsed / (seconds_per_hour * END_HOUR), 0.0, 1.0)


func get_time_string() -> String:
	var h := get_hour()
	return "12 AM" if h == 0 else "%d AM" % h


func _process(delta: float) -> void:
	if not running:
		return
	var end_time := seconds_per_hour * END_HOUR
	elapsed += delta
	if not multiplayer.is_server():
		# Clients never finish on their own; they wait for the host.
		elapsed = minf(elapsed, end_time - 0.01)
	var h := get_hour()
	if h != _last_hour and h < END_HOUR:
		_last_hour = h
		hour_changed.emit(h)
	if multiplayer.is_server():
		_sync_timer += delta
		if _sync_timer >= SYNC_INTERVAL and Net.is_online():
			_sync_timer = 0.0
			_sync.rpc(elapsed)
		if elapsed >= end_time:
			if Net.is_online():
				_finish.rpc()
			else:
				_finish()


@rpc("authority", "call_local", "reliable")
func _start(sph: float) -> void:
	seconds_per_hour = sph
	elapsed = 0.0
	_sync_timer = 0.0
	_last_hour = 0
	running = true
	night_started.emit()
	hour_changed.emit(0)


@rpc("authority", "unreliable_ordered")
func _sync(host_elapsed: float) -> void:
	if not running:
		return
	# Small drift is smoothed, big jumps (lag spikes) snap.
	var diff := host_elapsed - elapsed
	elapsed = host_elapsed if absf(diff) > 0.5 else elapsed + diff * 0.5


@rpc("authority", "call_local", "reliable")
func _finish() -> void:
	if not running:
		return
	running = false
	elapsed = seconds_per_hour * END_HOUR
	hour_changed.emit(END_HOUR)
	night_finished.emit()
