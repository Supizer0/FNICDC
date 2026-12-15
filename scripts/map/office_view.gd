class_name OfficeView
extends Node3D
## The seated guard's view. Moving the mouse toward the screen edges turns
## the head (FNAF-style); left-click hits buttons in the office.

const BUTTON_LAYER := 2

var camera: Camera3D
var enabled := true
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
	_apply()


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
	yaw = lerpf(yaw, -t * look_range, k)
	pitch = lerpf(pitch, -clampf((m.y - 0.5) * 2.0, -1.0, 1.0) * 8.0, k)
	_apply()


func _apply() -> void:
	camera.rotation_degrees = Vector3(pitch, base_yaw + yaw, 0.0)


## Returns the office button under the screen position, or null.
func pick(screen_pos: Vector2) -> Node:
	var from := camera.project_ray_origin(screen_pos)
	var to := from + camera.project_ray_normal(screen_pos) * 25.0
	var query := PhysicsRayQueryParameters3D.create(from, to, BUTTON_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider") if not hit.is_empty() else null
