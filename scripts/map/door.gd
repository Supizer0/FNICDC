class_name Door
extends Node3D
## An office door: a slab that drops to close a doorway, a hall light just
## outside it, and two wall buttons (top = door, bottom = light).

signal changed(door: Door)

const SPEED := 9.0

var id := ""
var closed := false
var light_on := false
var locked := false ## true when the power is out

var slab: MeshInstance3D
var hall_light: OmniLight3D
var door_button: StaticBody3D
var light_button: StaticBody3D
var _open_pos: Vector3
var _closed_pos: Vector3
var _door_mat: StandardMaterial3D
var _light_mat: StandardMaterial3D


func build(edge: Vector3, inward: Vector3, width: float, height: float, thickness: float,
		button_pos: Vector3, light_pos: Vector3) -> void:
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
	door_button = _make_button(button_pos + Vector3(0, 0.13, 0), _door_mat, "door")
	light_button = _make_button(button_pos - Vector3(0, 0.13, 0), _light_mat, "light")

	hall_light = OmniLight3D.new()
	hall_light.position = light_pos
	hall_light.omni_range = 3.5
	hall_light.light_color = Color("fff1d0")
	hall_light.light_energy = 0.0
	hall_light.shadow_enabled = true
	add_child(hall_light)
	_refresh()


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
	if locked and value:
		return
	if value != light_on:
		light_on = value
		_refresh()
		changed.emit(self)


func _process(delta: float) -> void:
	var target := _closed_pos if closed else _open_pos
	slab.position = slab.position.move_toward(target, SPEED * delta)


func _refresh() -> void:
	hall_light.light_energy = 2.5 if light_on else 0.0
	_glow(_door_mat, closed)
	_glow(_light_mat, light_on)


func _glow(m: StandardMaterial3D, on: bool) -> void:
	m.emission_enabled = on
	m.emission = m.albedo_color
	m.emission_energy_multiplier = 2.0


func _make_button(pos: Vector3, mat: Material, action: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.position = pos
	body.set_meta("door_id", id)
	body.set_meta("action", action)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 0.2, 0.2)
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.14, 0.14)
	mesh.mesh = bm
	mesh.material_override = mat
	body.add_child(mesh)
	add_child(body)
	return body
