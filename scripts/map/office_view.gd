class_name OfficeView
extends Node3D
## The seated guard's view. Moving the mouse toward the screen edges turns
## the head (FNAF-style); left-click hits buttons in the office.

const BUTTON_LAYER := 2

signal arrived

var camera: Camera3D
var flashlight: SpotLight3D
var enabled := true
var moving := false
var _seat_pos := Vector3.ZERO
var _seat_yaw := 0.0
var _seat_range := 70.0
var _tween: Tween
var base_yaw := 0.0
var look_range := 70.0
var yaw := 0.0
var pitch := 0.0


## office: the "office" object from layout.json.
func setup(office: Dictionary, floor_y := 0.0) -> void:
	var seat: Array = office.get("seat", [0, 0])
	var eye := float(office.get("eye_height", 1.45))
	position = MapBuilder.to_point(seat, eye) + Vector3(0, floor_y, 0)
	base_yaw = -float(office.get("facing", 0.0)) # compass degrees: 0 = north, 90 = east
	look_range = float(office.get("look_range", 70.0))
	camera = Camera3D.new()
	camera.fov = float(office.get("fov", 75.0))
	camera.near = 0.05
	add_child(camera)
	camera.make_current()
	_seat_pos = position
	_seat_yaw = base_yaw
	_seat_range = look_range

	flashlight = SpotLight3D.new()
	flashlight.position = Vector3(0.15, -0.15, 0)
	flashlight.spot_range = 10.0
	flashlight.spot_angle = 24.0
	flashlight.spot_attenuation = 0.6
	flashlight.light_color = Color("fff4dc")
	flashlight.light_energy = 0.0
	flashlight.shadow_enabled = true
	camera.add_child(flashlight)
	# Sounds are heard from the guard's head, even while watching a camera.
	var ear := AudioListener3D.new()
	camera.add_child(ear)
	ear.make_current.call_deferred()
	_apply()


func set_flashlight(on: bool) -> void:
	flashlight.light_energy = (3.2 + randf_range(-0.3, 0.3)) if on else 0.0


const RUN_SPEED := 4.5 ## metres per second

var _path: Array[Vector3] = []


## Run (through optional "via" eye positions) to a spot and face a direction;
## emits "arrived".
func go_to(eye_pos: Vector3, facing: Vector3, new_range: float, via: Array[Vector3] = []) -> void:
	var target_yaw := rad_to_deg(atan2(-facing.x, -facing.z))
	target_yaw = base_yaw + wrapf(target_yaw - base_yaw, -180.0, 180.0)
	var pts: Array[Vector3] = via.duplicate()
	pts.append(eye_pos)
	_move(pts, target_yaw, new_range)


func return_to_seat(via: Array[Vector3] = []) -> void:
	var pts: Array[Vector3] = via.duplicate()
	pts.append(_seat_pos)
	_move(pts, base_yaw + wrapf(_seat_yaw - base_yaw, -180.0, 180.0), _seat_range)


func _move(points: Array[Vector3], target_yaw: float, new_range: float) -> void:
	if _tween:
		_tween.kill()
	moving = true
	look_range = new_range
	_path = [position]
	_path.append_array(points)
	var duration := maxf(0.35, _path_length() / RUN_SPEED)
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_method(_follow_path, 0.0, 1.0, duration)
	_tween.tween_property(self, "base_yaw", target_yaw, duration)
	_tween.tween_property(self, "yaw", 0.0, duration)
	_tween.chain().tween_callback(func() -> void:
		moving = false
		arrived.emit())


func make_current() -> void:
	camera.make_current()


func _process(delta: float) -> void:
	if not enabled:
		return
	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	if size.x <= 0 or size.y <= 0:
		return
	var m := vp.get_mouse_position() / size
	var nx := clampf((m.x - 0.5) * 2.0, -1.0, 1.0)
	var t := 0.0
	if absf(nx) > 0.15:
		t = signf(nx) * (absf(nx) - 0.15) / 0.85
	var k := 1.0 - exp(-6.0 * delta)
	if moving:
		# Head bob while running.
		camera.position.y = sin(Time.get_ticks_msec() * 0.025) * 0.04
		_apply()
		return
	camera.position.y = lerpf(camera.position.y, 0.0, k)
	yaw = lerpf(yaw, -t * look_range, k)
	pitch = lerpf(pitch, -clampf((m.y - 0.5) * 2.0, -1.0, 1.0) * 8.0, k)
	_apply()


func _apply() -> void:
	camera.rotation_degrees = Vector3(pitch, base_yaw + yaw, 0.0)


func _path_length() -> float:
	var total := 0.0
	for i in range(1, _path.size()):
		total += _path[i - 1].distance_to(_path[i])
	return total


func _follow_path(t: float) -> void:
	var d := t * _path_length()
	for i in range(1, _path.size()):
		var seg := _path[i - 1].distance_to(_path[i])
		if d <= seg or i == _path.size() - 1:
			position = _path[i - 1].lerp(_path[i], clampf(d / maxf(seg, 0.001), 0.0, 1.0))
			return
		d -= seg


## Returns the office button under the screen position, or null.
func pick(screen_pos: Vector2) -> Node:
	var from := camera.project_ray_origin(screen_pos)
	var to := from + camera.project_ray_normal(screen_pos) * 25.0
	var query := PhysicsRayQueryParameters3D.create(from, to, BUTTON_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider") if not hit.is_empty() else null
