class_name Door
extends Node3D
## An office door or window. Three styles:
##  "slab": a steel slab that drops to close a doorway, with a hall light
##          and two wall buttons (top = door, bottom = light).
##  "wood": a hinged wooden door. Clicking the doorway from the seat makes the
##          guard run to it; there the door can be closed/opened by clicking
##          and the flashlight used on the hall beyond. With hold_to_close the
##          door swings open again when the guard leaves it.
##  "awning": a window hinged at the top whose bottom tilts outward when open.
##          Works like "wood": click it to run there, click to close/open.

signal changed(door: Door)

const SPEED := 9.0
const OPEN_ANGLE := 100.0

var id := ""
var style := "slab"
var hold_to_close := true
var closed := false
var light_on := false
var locked := false ## true when the power is out (slab doors only)

# slab
var slab: MeshInstance3D
var hall_light: OmniLight3D
var door_button: StaticBody3D
var light_button: StaticBody3D
var _open_pos: Vector3
var _closed_pos: Vector3
var _door_mat: StandardMaterial3D
var _light_mat: StandardMaterial3D

# wood
var _pivot: Node3D
var _pivot_basis: Basis
var _open_sign := 1.0
var _angle := 0.0
var _edge := Vector3.ZERO
var _inward := Vector3.FORWARD
var _open_angle := 0.0
## Feet positions the guard runs through on the way here (e.g. into a shower).
var approach: Array[Vector3] = []


func build(edge: Vector3, inward: Vector3, width: float, height: float, thickness: float,
		button_pos: Vector3, light_pos: Vector3) -> void:
	style = "slab"
	_edge = edge
	_inward = inward
	var along_x := absf(inward.z) > 0.5
	var bm := BoxMesh.new()
	bm.size = Vector3(width + 0.1, height, thickness * 0.8) if along_x \
		else Vector3(thickness * 0.8, height, width + 0.1)
	slab = MeshInstance3D.new()
	slab.mesh = bm
	var metal := MapBuilder.make_material(Color("4a4f55"))
	metal.metallic = 0.6
	metal.roughness = 0.5
	slab.material_override = metal
	_closed_pos = edge + inward * (thickness * 0.5) + Vector3(0, height / 2, 0)
	_open_pos = _closed_pos + Vector3(0, height, 0)
	slab.position = _open_pos
	add_child(slab)

	_door_mat = MapBuilder.make_material(Color("b3261e"))
	_light_mat = MapBuilder.make_material(Color("e8e6dc"))
	door_button = _make_clickable(button_pos + Vector3(0, 0.13, 0), Vector3.ONE * 0.2, "door")
	_add_cube(door_button, _door_mat)
	light_button = _make_clickable(button_pos - Vector3(0, 0.13, 0), Vector3.ONE * 0.2, "light")
	_add_cube(light_button, _light_mat)

	hall_light = OmniLight3D.new()
	hall_light.position = light_pos
	hall_light.omni_range = 3.5
	hall_light.light_color = Color("fff1d0")
	hall_light.light_energy = 0.0
	hall_light.shadow_enabled = true
	add_child(hall_light)
	_refresh()


func build_wood(edge: Vector3, inward: Vector3, width: float, height: float, thickness: float,
		wood: Material, flip_hinge := false) -> void:
	style = "wood"
	_edge = edge
	_inward = inward
	var tangent := inward.cross(Vector3.UP).normalized()
	if flip_hinge:
		tangent = -tangent
	# The hinge sits at one side of the doorway, in the middle of the wall.
	_pivot = Node3D.new()
	_pivot_basis = Basis(tangent, Vector3.UP, tangent.cross(Vector3.UP))
	_pivot.basis = _pivot_basis
	_pivot.position = edge + inward * (thickness * 0.5) + tangent * (width / 2)
	add_child(_pivot)

	var leaf := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width - 0.03, height - 0.02, 0.045)
	leaf.mesh = bm
	leaf.material_override = wood
	leaf.position = Vector3(-width / 2, height / 2, 0)
	_pivot.add_child(leaf)
	# Solid, so the open leaf blocks line of sight like the real door does.
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = bm.size
	shape.shape = box
	body.add_child(shape)
	leaf.add_child(body)
	for side in [-1.0, 1.0]:
		var knob := MeshInstance3D.new()
		var km := SphereMesh.new()
		km.radius = 0.03
		km.height = 0.06
		knob.mesh = km
		knob.material_override = MapBuilder.make_material(Color("c9b27a"))
		knob.position = Vector3(-width + 0.1, height * 0.45, side * 0.05)
		_pivot.add_child(knob)

	# Open = swung into the room: pick the rotation direction that does that.
	var free_dir := -tangent
	_open_sign = 1.0 if free_dir.rotated(Vector3.UP, 0.3).dot(inward) > 0.0 else -1.0
	_open_angle = deg_to_rad(OPEN_ANGLE) * _open_sign
	_angle = _open_angle
	_apply_angle()

	# Invisible click target filling the doorway.
	var along_x := absf(inward.z) > 0.5
	var size := Vector3(width, height, thickness * 1.5) if along_x else Vector3(thickness * 1.5, height, width)
	_make_clickable(edge + inward * (thickness * 0.5) + Vector3(0, height / 2, 0), size, "door")


func build_awning(edge: Vector3, inward: Vector3, width: float, height: float, thickness: float,
		frame_mat: Material, glass_mat: Material, open_degrees := 35.0) -> void:
	style = "awning"
	_edge = edge
	_inward = inward
	var tangent := inward.cross(Vector3.UP).normalized()
	_pivot = Node3D.new()
	_pivot_basis = Basis(tangent, Vector3.UP, tangent.cross(Vector3.UP))
	_pivot.basis = _pivot_basis
	_pivot.position = edge + inward * (thickness * 0.5) + Vector3(0, height, 0)
	add_child(_pivot)
	var f := 0.05
	var parts := [
		[Vector3(0, -f / 2, 0), Vector3(width, f, 0.05)],
		[Vector3(0, -height + f / 2, 0), Vector3(width, f, 0.05)],
		[Vector3(-width / 2 + f / 2, -height / 2, 0), Vector3(f, height, 0.05)],
		[Vector3(width / 2 - f / 2, -height / 2, 0), Vector3(f, height, 0.05)],
		[Vector3(0, -height / 2, 0), Vector3(width - f, height - f, 0.012)],
	]
	for i in parts.size():
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = parts[i][1]
		mi.mesh = bm
		mi.material_override = glass_mat if i == 4 else frame_mat
		mi.position = parts[i][0]
		_pivot.add_child(mi)
	var handle := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.03, 0.12, 0.03)
	handle.mesh = hm
	handle.material_override = frame_mat
	handle.position = Vector3(0, -height + 0.1, 0.04)
	_pivot.add_child(handle)
	# Open = bottom tilted outward (away from the room).
	var lz := tangent.cross(Vector3.UP)
	_open_angle = deg_to_rad(open_degrees) * -signf(lz.dot(-inward))
	_angle = _open_angle
	_apply_angle()
	var along_x := absf(inward.z) > 0.5
	var size := Vector3(width, height, thickness * 1.5) if along_x else Vector3(thickness * 1.5, height, width)
	_make_clickable(edge + inward * (thickness * 0.5) + Vector3(0, height / 2, 0), size, "door")


## Where the guard stands when at this door (feet height), and which way they face.
func stand_point(distance := 0.6) -> Vector3:
	return _edge + _inward * distance


func outward() -> Vector3:
	return -_inward


func toggle_closed() -> void:
	set_closed(not closed)


func toggle_light() -> void:
	set_light(not light_on)


func set_closed(value: bool) -> void:
	if locked and value:
		return
	if value != closed:
		closed = value
		_refresh()
		changed.emit(self)


func set_light(value: bool) -> void:
	if hall_light == null or (locked and value):
		return
	if value != light_on:
		light_on = value
		_refresh()
		changed.emit(self)


func _process(delta: float) -> void:
	if style == "slab":
		var target := _closed_pos if closed else _open_pos
		slab.position = slab.position.move_toward(target, SPEED * delta)
	else:
		var target := 0.0 if closed else _open_angle
		var speed := 9.0 if closed else 3.0
		if not is_equal_approx(_angle, target):
			_angle = move_toward(_angle, target, speed * delta)
			_apply_angle()


func _apply_angle() -> void:
	if style == "awning":
		_pivot.basis = _pivot_basis * Basis(Vector3.RIGHT, _angle)
	else:
		_pivot.basis = Basis(Vector3.UP, _angle) * _pivot_basis


func _refresh() -> void:
	if style != "slab":
		return
	hall_light.light_energy = 2.5 if light_on else 0.0
	_glow(_door_mat, closed)
	_glow(_light_mat, light_on)


func _glow(m: StandardMaterial3D, on: bool) -> void:
	m.emission_enabled = on
	m.emission = m.albedo_color
	m.emission_energy_multiplier = 2.0


func _make_clickable(pos: Vector3, size: Vector3, action: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.position = pos
	body.set_meta("door_id", id)
	body.set_meta("action", action)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	return body


func _add_cube(parent: Node3D, mat: Material) -> void:
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.14, 0.14)
	mesh.mesh = bm
	mesh.material_override = mat
	parent.add_child(mesh)
