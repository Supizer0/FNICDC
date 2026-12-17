extends Enemy
## The Dwarf (map 1). Starts outside the sliding door and picks one of two ways in:
##
##  CLIMB: walks to the wall and climbs toward the bathroom window. While he
##         climbs, his legs show at the top of the sliding door (cam 1-3).
##         At the window: keep it closed for window_block_time seconds and he
##         bangs on it and goes back. If it stays open for window_enter_time
##         seconds he gets in.
##  SLIDE: slides the glass door open a little and comes in. Then he either
##         runs for the office (loud footsteps) or sneaks to the kitchen.
##         Kitchen -> run for the office, or sneak into the downstairs bathroom.
##         Bathroom -> run for the office, or sneak up to stairs_peek (near the
##         top of the stairs, where he can see the office door) and wait, then
##         creep to the door.
##
## Caught in a light (flashlight or camera light) while sneaking or peeking:
## stunned for stun_time seconds, then he runs for the office door.
## At the office door: closed -> he bangs on it and goes back outside; open -> you die.

enum S { OUTSIDE, LEGS, WINDOW, MOVE, WAIT, KITCHEN, WC, PEEK, STUNNED, GONE }

const STRIPE_SCALE := 9.0

var state := S.OUTSIDE
var door_id := "office_door"
var window_id := "office_window"
var slide_id := "sliding_door"
var wc_leaf := "wc_door"
var spots := {}

var _path: Array[Vector3] = []
var _nodes: Array[String] = []
var _seg := 0
var _speed := 1.0
var _sneaking := false
var _rushing := false
var _climbing := false
var _arrive := Callable()
var _last_node := ""
var _open_time := 0.0
var _block_time := 0.0
var _stun := 0.0
var _step_timer := 0.0
var _phase := 0.0
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _body: Node3D
var _steps: AudioStreamPlayer3D
var _bang: AudioStreamPlayer3D


func setup(d: Dictionary, g: Node) -> void:
	def = d
	game = g
	name = "Enemy_" + str(d.get("id", "dwarf"))
	enemy_name = str(d.get("name", "The Dwarf"))
	ai_by_hour = d.get("ai_by_hour", [3, 5, 7, 9, 11, 13])
	night_bonus = int(d.get("night_bonus", 2))
	move_interval = float(d.get("move_interval", 5.0))
	height = 0.95
	door_id = str(d.get("door", door_id))
	window_id = str(d.get("window", window_id))
	slide_id = str(d.get("slide_door", slide_id))
	wc_leaf = str(d.get("bathroom_door", wc_leaf))
	spots = d.get("spots", {})
	_build_dwarf()
	_steps = _sound_player(AudioGen.footstep(), 4.0, 3.0)
	_bang = _sound_player(AudioGen.bang(), 6.0, 4.0)
	_reset()


func _spot(key: String) -> String:
	return str(spots.get(key, key))


func _pt(key: String) -> Vector3:
	return game.get_point(_spot(key))


func _num(key: String, fallback: float) -> float:
	return float(def.get(key, fallback))


# --- Main loop ----------------------------------------------------------------

func _process(delta: float) -> void:
	_animate(delta)
	if not active or not NightClock.running:
		return
	match state:
		S.OUTSIDE, S.LEGS, S.KITCHEN, S.WC, S.PEEK:
			if state == S.PEEK and _seen():
				_caught()
				return
			_timer += delta
			if _timer >= move_interval:
				_timer -= move_interval
				var ai := current_ai()
				if ai > 0 and randi_range(1, 20) <= ai:
					_decide()
		S.MOVE:
			if _sneaking and _seen():
				_caught()
				return
			_advance(delta)
		S.WINDOW:
			_window_tick(delta)
		S.STUNNED:
			_stun -= delta
			if _stun <= 0.0:
				_rush_from_here()


func _decide() -> void:
	match state:
		S.OUTSIDE:
			if randf() < _num("climb_chance", 0.5):
				_start_climb()
			else:
				_slide_in()
		S.LEGS:
			_climbing = true
			_walk([position, _pt("window")], _num("climb_speed", 0.6), false, false, _at_window)
		S.KITCHEN:
			if randf() < _num("run_chance", 0.5):
				_rush("kitchen")
			else:
				game.builder.set_leaf(wc_leaf, true)
				_sneak("kitchen", "bathroom", _at_wc)
		S.WC:
			game.builder.set_leaf(wc_leaf, true)
			if randf() < _num("run_chance", 0.5):
				_rush("bathroom")
			else:
				_sneak("bathroom", "peek", _at_peek)
		S.PEEK:
			_sneak("peek", "door", _at_door)


# --- Climbing to the window ---------------------------------------------------

func _start_climb() -> void:
	_walk([position, _pt("wall")], _num("sneak_speed", 1.0), false, false, func() -> void:
		_climbing = true
		_face(Vector3.FORWARD)
		_walk([position, _pt("climb")], _num("climb_speed", 0.6), false, false, func() -> void:
			_set_state(S.LEGS, "climb")))


func _at_window() -> void:
	_face(Vector3.FORWARD)
	_open_time = 0.0
	_block_time = 0.0
	_set_state(S.WINDOW, "window")


func _window_tick(delta: float) -> void:
	if game.is_door_closed(window_id):
		_block_time += delta
		if _block_time >= _num("window_block_time", 3.0):
			_blocked()
	else:
		_block_time = 0.0
		_open_time += delta
		var limit := maxf(3.0, _num("window_enter_time", 8.0) - current_ai() * 0.15)
		if _open_time >= limit:
			attacked.emit(self)


# --- Inside the house ---------------------------------------------------------

func _slide_in() -> void:
	_walk([position, _pt("slide")], _num("sneak_speed", 1.0), false, false, func() -> void:
		var tw := create_tween()
		tw.tween_method(func(a: float) -> void: game.builder.set_slide(slide_id, a),
			0.0, _num("slide_open", 0.55), 0.9)
		tw.tween_callback(func() -> void:
			_walk([position, _pt("inside")], _num("sneak_speed", 1.0), false, false, func() -> void:
				_last_node = _spot("inside")
				if randf() < _num("run_chance", 0.5):
					_rush("inside")
				else:
					_sneak("inside", "kitchen", func() -> void: _set_state(S.KITCHEN, "kitchen")))))


func _at_wc() -> void:
	game.builder.set_leaf(wc_leaf, false)
	_set_state(S.WC, "bathroom")


func _at_peek() -> void:
	_face(game.get_point(_spot("door")) - position)
	_set_state(S.PEEK, "peek")


func _at_door() -> void:
	if game.is_door_closed(door_id):
		_blocked()
	else:
		attacked.emit(self)


func _sneak(from_key: String, to_key: String, arrive: Callable) -> void:
	var route: Array[String] = game.builder.nav_route(_spot(from_key), _spot(to_key))
	_follow(route, _num("sneak_speed", 1.0), true, false, arrive)


func _rush(from_key: String) -> void:
	var route: Array[String] = game.builder.nav_route(_spot(from_key), _spot("door"))
	_follow(route, _rush_speed(), false, true, _at_door)


func _rush_speed() -> float:
	return _num("rush_speed", 2.8) + current_ai() * 0.05


## Caught by a light while sneaking: freeze, then run for the office.
func _caught() -> void:
	_sneaking = false
	_stun = _num("stun_time", 0.5)
	state = S.STUNNED


## Runs to the office from wherever he is: back or ahead along his current
## path to a walkway point, whichever way is shorter overall.
func _rush_from_here() -> void:
	var door := _spot("door")
	var best: Array[Vector3] = []
	var best_route: Array[String] = []
	var best_len := INF
	var options: Array = [] # [lead-in points, node]
	if not _path.is_empty():
		var ahead: Array[Vector3] = []
		for i in range(_seg + 1, _path.size()):
			ahead.append(_path[i])
			if _nodes[i] != "":
				options.append([ahead.duplicate(), _nodes[i]])
				break
		var back: Array[Vector3] = []
		for i in range(mini(_seg, _path.size() - 1), -1, -1):
			back.append(_path[i])
			if _nodes[i] != "":
				options.append([back.duplicate(), _nodes[i]])
				break
	if options.is_empty() and _last_node != "":
		var here: Array[Vector3] = [game.get_point(_last_node)]
		options.append([here, _last_node])
	for o in options:
		var lead: Array[Vector3] = o[0]
		var route: Array[String] = game.builder.nav_route(o[1], door)
		if route.is_empty():
			continue
		var length: float = game.builder.route_length(route)
		var last := position
		for q in lead:
			length += last.distance_to(q)
			last = q
		if length < best_len:
			best_len = length
			best = lead
			best_route = route
	if best_route.is_empty():
		_reset()
		return
	var line: Dictionary = game.builder.nav_path(best_route)
	var pts: Array[Vector3] = [position]
	var nodes: Array[String] = [""]
	for q in best:
		pts.append(q)
		nodes.append("")
	pts.append_array(line["points"])
	nodes.append_array(line["nodes"])
	_start(pts, nodes, _rush_speed(), false, true, _at_door)


# --- Moving -------------------------------------------------------------------

func _follow(route: Array[String], speed: float, sneak: bool, rush: bool, arrive: Callable) -> void:
	if route.is_empty():
		push_warning("Dwarf: no walkway for this move")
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
	state = S.MOVE


func _advance(delta: float) -> void:
	var left := _speed * delta
	while left > 0.0 and _seg < _path.size() - 1:
		var target := _path[_seg + 1]
		var to := target - position
		var d := to.length()
		if not _climbing:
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
		state = S.WAIT
		var cb := _arrive
		_arrive = Callable()
		if cb.is_valid():
			cb.call()


func _set_state(s: S, spot_key: String) -> void:
	state = s
	_timer = 0.0
	var n := _spot(spot_key)
	if game.builder.points.has(n) and n != _last_node:
		moved.emit(_last_node, n)
		_last_node = n


func _seen() -> bool:
	return game.is_lit(global_position + Vector3(0, 0.5, 0)) \
		or game.is_lit(global_position + Vector3(0, 0.82, 0))


## Bang on the closed door/window, then start over outside.
func _blocked() -> void:
	state = S.GONE
	_bang.play()
	await get_tree().create_timer(1.0).timeout
	if state == S.GONE:
		_reset()


func _reset() -> void:
	_path.clear()
	_rushing = false
	_sneaking = false
	_climbing = false
	game.builder.set_slide(slide_id, 0.0)
	game.builder.set_leaf(wc_leaf, false)
	position = _pt("outside")
	_face(Vector3.FORWARD)
	_last_node = _spot("outside")
	state = S.OUTSIDE
	_timer = 0.0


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


func _animate(delta: float) -> void:
	if _body == null:
		return
	var moving := state == S.MOVE
	var swing := sin(_phase) * (0.7 if _rushing else 0.4) if moving else 0.0
	if _climbing and state in [S.MOVE, S.LEGS, S.WINDOW]:
		# Arms up, legs scrabbling against the wall.
		_phase += delta * (6.0 if state == S.MOVE else 1.5)
		for i in 2:
			_arms[i].rotation.x = PI * 0.85 + sin(_phase + i * PI) * 0.25
			_legs[i].rotation.x = 0.3 + sin(_phase + i * PI) * 0.35
	else:
		for i in 2:
			var sgn := 1.0 if i == 0 else -1.0
			_legs[i].rotation.x = swing * sgn
			_arms[i].rotation.x = -swing * sgn * 0.8
	# Stunned: shudder.
	_body.position.x = randf_range(-0.02, 0.02) if state == S.STUNNED else 0.0
	_body.rotation.x = 0.25 if _rushing else 0.0


## A little guy in black-and-white stripes with a black cap (white round
## logo). No face.
func _build_dwarf() -> void:
	var img := Image.create(1, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color("111111"))
	img.set_pixel(0, 1, Color("eeeeee"))
	var stripes := StandardMaterial3D.new()
	stripes.albedo_texture = ImageTexture.create_from_image(img)
	stripes.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	stripes.uv1_triplanar = true
	stripes.uv1_scale = Vector3(1, STRIPE_SCALE, 1)
	stripes.roughness = 0.9
	var skin := MapBuilder.make_material(Color("d2b49a"))
	var black := MapBuilder.make_material(Color("101010"))
	var white := MapBuilder.make_material(Color("f4f4f4"))

	_body = Node3D.new()
	add_child(_body)
	for side in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(side * 0.075, 0.38, 0)
		_body.add_child(hip)
		_part(hip, _cyl(0.058, 0.34), stripes, Vector3(0, -0.17, 0))
		_part(hip, _box(Vector3(0.1, 0.06, 0.16)), black, Vector3(0, -0.35, -0.03))
		_legs.append(hip)
	_part(_body, _capsule(0.155, 0.42), stripes, Vector3(0, 0.55, 0))
	for side in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(side * 0.19, 0.66, 0)
		_body.add_child(shoulder)
		_part(shoulder, _cyl(0.045, 0.28), stripes, Vector3(0, -0.14, 0))
		_part(shoulder, _sphere(0.045), skin, Vector3(0, -0.3, 0))
		_arms.append(shoulder)
	_part(_body, _sphere(0.12), skin, Vector3(0, 0.8, 0))
	var cap := SphereMesh.new()
	cap.radius = 0.128
	cap.height = 0.128
	cap.is_hemisphere = true
	_part(_body, cap, black, Vector3(0, 0.83, 0))
	_part(_body, _box(Vector3(0.2, 0.014, 0.13)), black, Vector3(0, 0.835, -0.15))
	var logo := _part(_body, _cyl(0.034, 0.006), white, Vector3(0, 0.895, -0.112))
	logo.rotation.x = deg_to_rad(-62)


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


func current_point() -> String:
	return _last_node
