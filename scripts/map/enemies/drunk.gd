extends Walker
## The Drunk (map 1). A camera enemy: he only moves on while nobody is watching
## his room on the monitor.
##
##  DRINKING: sits at the small round table in the living room. Each step he
##            takes adds a bottle to the table.
##  ASLEEP:   after bottles_to_sleep bottles he passes out on the couch (and
##            snores). This is the last warning.
##  RUN:      the next step, he gets up and runs for the office: through the
##            corridor and up the stairs (loud footsteps).
##  At the office door: closed -> he bangs on it, and everything starts over
##  (bottles gone, back at the table); open -> you die.
##
## Every move_interval seconds he rolls against his AI level, but only if the
## monitor is NOT showing his room ("watch_room"). Watching freezes him.

enum S { DRINKING, ASLEEP, RUN, GONE }

var state := S.DRINKING
var bottles := 0
var door_id := "office_door"
var watch_room := "living_room"
var bottles_to_sleep := 4

var _bottle_nodes: Array[Node3D] = []
var _hand_bottle: Node3D
var _body: Node3D
var _hips: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _shoulders: Array[Node3D] = []
var _clink: AudioStreamPlayer3D
var _snore: AudioStreamPlayer3D

const HIP_H := 0.8   # hip height when standing
const LEG := 0.4     # thigh and shin length


func setup(d: Dictionary, g: Node) -> void:
	def = d
	game = g
	name = "Enemy_" + str(d.get("id", "drunk"))
	enemy_name = str(d.get("name", "The Drunk"))
	ai_by_hour = d.get("ai_by_hour", [0, 2, 4, 6, 8, 10])
	night_bonus = int(d.get("night_bonus", 2))
	move_interval = float(d.get("move_interval", 6.0))
	height = 1.65
	door_id = str(d.get("door", door_id))
	watch_room = str(d.get("watch_room", watch_room))
	bottles_to_sleep = int(d.get("bottles_to_sleep", bottles_to_sleep))
	spots = d.get("spots", {})
	_build_body()
	_build_bottles()
	_steps = _sound_player(AudioGen.footstep(), 4.0, 5.0)
	_bang = _sound_player(AudioGen.bang(), 6.0, 5.0)
	_clink = _sound_player(AudioGen.clink(), 2.0, -6.0)
	_snore = _sound_player(AudioGen.snore(), 2.5, -4.0)
	_reset()


## True while the monitor shows his room: he can't move on then.
func is_watched() -> bool:
	return game.cams.is_watching(watch_room)


func _process(delta: float) -> void:
	_animate(delta)
	if not active or not NightClock.running:
		if _snore.playing and not active:
			_snore.stop()
		return
	match state:
		S.DRINKING, S.ASLEEP:
			_timer += delta
			if _timer >= move_interval:
				_timer -= move_interval
				if is_watched():
					return
				var ai := current_ai()
				if ai > 0 and randi_range(1, 20) <= ai:
					_step()
		S.RUN:
			_advance(delta)


func _step() -> void:
	if state == S.DRINKING:
		bottles += 1
		_show_bottles()
		_clink.play()
		if bottles >= bottles_to_sleep:
			_fall_asleep()
	elif state == S.ASLEEP:
		_wake_and_run()


func _fall_asleep() -> void:
	state = S.ASLEEP
	_pose_sleep()
	_snore.play()
	moved.emit(_last_node, _spot("couch"))
	_last_node = _spot("couch")


func _wake_and_run() -> void:
	_snore.stop()
	_pose_stand()
	position = _pt("wake")
	_last_node = _spot("wake")
	var route: Array[String] = game.builder.nav_route(_spot("wake"), _spot("door"))
	_follow(route, _num("rush_speed", 3.0) + current_ai() * 0.05, false, true, _at_door)


func _move_began() -> void:
	state = S.RUN


func _at_door() -> void:
	if game.is_door_closed(door_id):
		state = S.GONE
		_bang.play()
		await get_tree().create_timer(1.0).timeout
		if state == S.GONE:
			_reset()
	else:
		attacked.emit(self)


func _reset() -> void:
	_path.clear()
	moving = false
	_rushing = false
	_snore.stop()
	bottles = 0
	_show_bottles()
	_pose_sit()
	_last_node = _spot("chair")
	state = S.DRINKING
	_timer = 0.0


# --- Poses --------------------------------------------------------------------

func _pose_sit() -> void:
	var chair := _pt("chair")
	position = chair
	_face(_table_center() - chair)
	var seat := _num("seat_height", 0.45)
	_body.rotation = Vector3.ZERO
	_body.position = Vector3(0, seat - HIP_H + 0.04, 0.05)
	for i in 2:
		_hips[i].rotation.x = PI / 2 # thighs forward
		_knees[i].rotation.x = -PI / 2 # shins down
	_shoulders[0].rotation.x = 0.15
	_shoulders[1].rotation = Vector3(PI * 0.42, 0, 0) # bottle hand on the table
	_hand_bottle.visible = true


func _pose_sleep() -> void:
	position = _pt("couch") # his feet
	_face(Vector3.BACK) # facing the room
	_body.rotation = Vector3(0, 0, PI / 2) # lying on his side along the couch
	_body.position = Vector3(0, _num("couch_height", 0.5) + 0.24, 0)
	for i in 2:
		_hips[i].rotation.x = 0.35
		_knees[i].rotation.x = -0.5
	_shoulders[0].rotation.x = 0.9
	_shoulders[1].rotation.x = -0.2
	_hand_bottle.visible = false


func _pose_stand() -> void:
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	for i in 2:
		_hips[i].rotation.x = 0.0
		_knees[i].rotation.x = 0.0
		_shoulders[i].rotation = Vector3.ZERO
	_hand_bottle.visible = false


func _animate(_delta: float) -> void:
	if _body == null or state != S.RUN:
		return
	var swing := sin(_phase) * 0.75
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		_hips[i].rotation.x = swing * sgn
		_knees[i].rotation.x = -maxf(0.0, -swing * sgn) * 0.9
		_shoulders[i].rotation.x = -swing * sgn * 0.8
	_body.rotation.x = -0.2 # leaning into the run


# --- Bottles ------------------------------------------------------------------

func _table_center() -> Vector3:
	var t: Array = def.get("table", [3.8, 0.64, 1.9])
	return Vector3(float(t[0]), float(t[1]), float(t[2]))


func _build_bottles() -> void:
	var c := _table_center()
	for i in bottles_to_sleep:
		var b := _make_bottle()
		var a := TAU * i / maxf(1.0, bottles_to_sleep) + 0.4
		b.position = c + Vector3(cos(a), 0, sin(a)) * 0.22
		b.rotation.y = a
		game.builder.root.add_child(b)
		_bottle_nodes.append(b)


func _show_bottles() -> void:
	for i in _bottle_nodes.size():
		_bottle_nodes[i].visible = i < bottles


func _make_bottle() -> Node3D:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color("2f5a2a")
	glass.roughness = 0.15
	glass.metallic_specular = 0.9
	var label := MapBuilder.make_material(Color("c9b27a"))
	var b := Node3D.new()
	_part(b, _cyl(0.036, 0.2), glass, Vector3(0, 0.1, 0))
	_part(b, _cyl(0.037, 0.07), label, Vector3(0, 0.1, 0))
	var shoulder := CylinderMesh.new()
	shoulder.top_radius = 0.014
	shoulder.bottom_radius = 0.036
	shoulder.height = 0.05
	_part(b, shoulder, glass, Vector3(0, 0.225, 0))
	_part(b, _cyl(0.013, 0.07), glass, Vector3(0, 0.285, 0))
	return b


# --- Body ---------------------------------------------------------------------

## A heavy man: stained white tank top, dark jeans, bald, no face.
## Origin = between his feet; he faces -Z.
func _build_body() -> void:
	var skin := MapBuilder.make_material(Color("d9a98c"))
	var shirt := MapBuilder.make_material(Color("dcd6c4"))
	var jeans := MapBuilder.make_material(Color("27324a"))
	var shoe := MapBuilder.make_material(Color("2a1e16"))
	var stain := MapBuilder.make_material(Color("9c8a5e"))
	_body = Node3D.new()
	add_child(_body)
	for side in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(side * 0.12, HIP_H, 0)
		_body.add_child(hip)
		_part(hip, _cyl(0.085, LEG), jeans, Vector3(0, -LEG / 2, 0))
		var knee := Node3D.new()
		knee.position = Vector3(0, -LEG, 0)
		hip.add_child(knee)
		_part(knee, _cyl(0.07, LEG), jeans, Vector3(0, -LEG / 2, 0))
		_part(knee, _box(Vector3(0.12, 0.08, 0.24)), shoe, Vector3(0, -LEG + 0.02, -0.05))
		_hips.append(hip)
		_knees.append(knee)
	_part(_body, _capsule(0.25, 0.62), shirt, Vector3(0, 1.08, 0)) # belly and chest
	_part(_body, _sphere(0.1), stain, Vector3(0.06, 1.0, -0.2))    # stain on the belly
	_part(_body, _cyl(0.07, 0.1), skin, Vector3(0, 1.4, 0))         # neck
	_part(_body, _sphere(0.13), skin, Vector3(0, 1.52, 0))          # bald head
	for side in [-1.0, 1.0]:
		var sh := Node3D.new()
		sh.position = Vector3(side * 0.3, 1.3, 0)
		_body.add_child(sh)
		_part(sh, _cyl(0.065, 0.55), skin, Vector3(0, -0.28, 0))
		_part(sh, _sphere(0.065), skin, Vector3(0, -0.58, 0))
		_shoulders.append(sh)
	_hand_bottle = _make_bottle()
	_hand_bottle.position = Vector3(0, -0.72, 0)
	_shoulders[1].add_child(_hand_bottle)
