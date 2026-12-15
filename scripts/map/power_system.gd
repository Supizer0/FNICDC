class_name PowerSystem
extends Node
## Battery that drains faster the more things are switched on.
## usage = 1 (base) + every active source (closed door, light, monitor ...).

signal changed(percent: float, usage: int)
signal depleted

var enabled := true
var percent := 100.0
var drain_per_usage := 0.1 ## % per second for each usage bar
var _sources: Dictionary = {}
var _out := false


## cfg: the "power" object from layout.json.
func setup(cfg: Dictionary) -> void:
	enabled = bool(cfg.get("enabled", true))
	drain_per_usage = float(cfg.get("drain_per_usage", 0.1))
	percent = float(cfg.get("start", 100.0))


func set_source(source: String, on: bool) -> void:
	if on:
		_sources[source] = true
	else:
		_sources.erase(source)
	changed.emit(percent, usage())


func usage() -> int:
	return 1 + _sources.size()


func is_out() -> bool:
	return _out


func _process(delta: float) -> void:
	if not enabled or _out or not NightClock.running:
		return
	percent = maxf(0.0, percent - usage() * drain_per_usage * delta)
	changed.emit(percent, usage())
	if percent <= 0.0:
		_out = true
		_sources.clear()
		depleted.emit()
