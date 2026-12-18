class_name Walker
extends Enemy
## Base for enemies that walk the map's "nav" walkways (see MapBuilder):
## path following, running footsteps, banging on doors, and greybox body
## parts. Subclasses decide where to go and when (see dwarf.gd and drunk.gd).

## Layout point ids by role, from the enemy's "spots" in layout.json.
var spots := {}
var moving := false

var _path: Array[Vector3] = []
var _nodes: Array[String] = []
var _seg := 0
var _speed := 1.0
var _sneaking := false
var _rushing := false
var _arrive := Callable()
var _last_node := ""
var _step_timer := 0.0
var _phase := 0.0
var _steps: AudioStreamPlayer3D
var _bang: AudioStreamPlayer3D


func _spot(key: String) -> String:
	return str(spots.get(key, key))


func _pt(key: String) -> Vector3:
	return game.get_point(_spot(key))


func _num(key: String, fallback: float) -> float:
	return float(def.get(key, fallback))


func current_point() -> String:
	return _last_node


# --- Hooks for subclasses -----------------------------------------------------

func _move_began() -> void:
	pass


func _move_ended() -> void:
	pass


func _faces_path() -> bool:
	return true


## Back to the start of the cycle (also used when a walkway is missing).
func _reset() -> void:
	pass


# --- Moving -------------------------------------------------------------------

func _follow(route: Array[String], speed: float, sneak: bool, rush: bool, arrive: Callable) -> void:
	if route.is_empty():
		push_warning("%s: no walkway for this move" % enemy_name)
		_reset()
		return
	var line: Dictionary = game.builder.nav_path(route)
	var pts: Array[Vector3] = line["points"]
	pts[0] = position
	_start(pts, line["nodes"], speed, sneak, rush, arrive)


func _walk(pts: Array[Vector3], speed: float, sneak: bool, rush: bool, arrive: Callable) -> void:
	var nodes: Array[String] = []
	nodes.resize(pts.size())
	nodes.fill("")
	_start(pts, nodes, speed, sneak, rush, arrive)


func _start(pts: Array[Vector3], nodes: Array[String], speed: float, sneak: bool, rush: bool,
		arrive: Callable) -> void:
	_path = pts
	_nodes = nodes
	_seg = 0
	_speed = speed
	_sneaking = sneak
	_rushing = rush
	_arrive = arrive
	_step_timer = 0.0
	moving = true
	_move_began()


func _advance(delta: float) -> void:
	var left := _speed * delta
	while left > 0.0 and _seg < _path.size() - 1:
		var target := _path[_seg + 1]
		var to := target - position
		var d := to.length()
		if _faces_path():
			_face(to)
		if d <= left:
			position = target
			left -= d
			_seg += 1
			var n := _nodes[_seg]
			if n != "":
				moved.emit(_last_node, n)
				_last_node = n
		else:
			position += to / d * left
			left = 0.0
	_phase += _speed * delta * 7.0
	if _rushing:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.85 / _speed
			_steps.pitch_scale = randf_range(0.85, 1.1)
			_steps.play()
	if _seg >= _path.size() - 1:
		_path.clear()
		_rushing = false
		_sneaking = false
		moving = false
		_move_ended()
		var cb := _arrive
		_arrive = Callable()
		if cb.is_valid():
			cb.call()


func _face(dir: Vector3) -> void:
	dir.y = 0.0
	if dir.length() > 0.01:
		look_at(global_position + dir, Vector3.UP)


# --- Looks and sounds ---------------------------------------------------------

func _sound_player(stream: AudioStream, unit: float, db: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = unit
	p.volume_db = db
	p.position.y = 0.4
	add_child(p)
	return p


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cyl(r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	return m


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	return m


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	return m


func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m
