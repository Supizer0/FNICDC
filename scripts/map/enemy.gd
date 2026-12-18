class_name Enemy
extends Node3D
## Default enemy behaviour ("roamer"): walks a fixed route of rooms/points,
## one step per successful movement roll. At the last step it tries the
## attack_door: closed -> it retreats, open -> jumpscare.
##
## Movement roll (classic style): every move_interval seconds it rolls 1-20;
## if the roll <= its AI level (0-20) it moves. AI level comes from
## ai_by_hour (index 0 = 12 AM) plus night_bonus per night after the first.
##
## New mechanics = new scripts that extend this one and override
## _movement_opportunity() / _on_final_step(); register them in TYPES.

signal moved(from_point: String, to_point: String)
signal attacked(enemy: Enemy)

const TYPES := {
	"roamer": "res://scripts/map/enemy.gd",
	"dwarf": "res://scripts/map/enemies/dwarf.gd",
	"drunk": "res://scripts/map/enemies/drunk.gd",
}

var def: Dictionary = {}
var game: Node ## the Game node (needs get_point / is_door_closed)
var enemy_name := ""
var route: Array = []
var step := 0
var ai_by_hour: Array = [0]
var night_bonus := 0
var move_interval := 5.0
var active := true
var height := 2.0 ## used to line the jumpscare up with the guard's eyes
var _timer := 0.0


static func create(d: Dictionary) -> Enemy:
	var type: String = d.get("type", "roamer")
	var path: String = TYPES.get(type, TYPES["roamer"])
	var e: Enemy = load(path).new()
	return e


func setup(d: Dictionary, g: Node) -> void:
	def = d
	game = g
	name = "Enemy_" + str(d.get("id", "enemy"))
	enemy_name = str(d.get("name", d.get("id", "???")))
	route = d.get("route", [])
	ai_by_hour = d.get("ai_by_hour", [0, 1, 2, 3, 4, 5])
	night_bonus = int(d.get("night_bonus", 2))
	move_interval = float(d.get("move_interval", 5.0))
	_timer = randf() * move_interval # don't all roll on the same frame
	_build_visual(MapBuilder.to_color(d.get("color"), Color("6b4a8a")),
		MapBuilder.to_color(d.get("eye_color"), Color("ffffff")),
		float(d.get("height", 2.0)))
	height = float(d.get("height", 2.0))
	_place(0)


func current_ai() -> int:
	if ai_by_hour.is_empty():
		return 0
	var h := clampi(NightClock.get_hour(), 0, ai_by_hour.size() - 1)
	return clampi(int(ai_by_hour[h]) + (Net.night - 1) * night_bonus, 0, 20)


func current_point() -> String:
	return route[step] if step < route.size() else ""


func _process(delta: float) -> void:
	if not active or not NightClock.running or route.is_empty():
		return
	_timer += delta
	if _timer >= move_interval:
		_timer -= move_interval
		_movement_opportunity()


func _movement_opportunity() -> void:
	var ai := current_ai()
	if ai <= 0 or randi_range(1, 20) > ai:
		return
	if step < route.size() - 1:
		go_to_step(step + 1)
	else:
		_on_final_step()


func _on_final_step() -> void:
	var door: String = def.get("attack_door", "")
	if door != "" and game.is_door_closed(door):
		var back := int(def.get("retreat_to", 0))
		go_to_step(clampi(back, 0, route.size() - 1))
	else:
		attacked.emit(self)


func go_to_step(i: int) -> void:
	var from := current_point()
	_place(i)
	moved.emit(from, current_point())


func _place(i: int) -> void:
	step = i
	var p: Vector3 = game.get_point(current_point())
	var jitter := Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
	position = p + jitter
	var seat: Vector3 = game.get_seat()
	var look := Vector3(seat.x, position.y, seat.z)
	if position.distance_to(look) > 0.1:
		look_at(look, Vector3.UP)


## Greybox body: capsule, head and glowing eyes. Replace with a real model by
## overriding this in a subclass or swapping the children.
func _build_visual(body_color: Color, eye_color: Color, height: float) -> void:
	var mat := MapBuilder.make_material(body_color)
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = height * 0.16
	cap.height = height * 0.7
	body.mesh = cap
	body.material_override = mat
	body.position.y = height * 0.35
	add_child(body)
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = height * 0.14
	sph.height = sph.radius * 2.0
	head.mesh = sph
	head.material_override = mat
	head.position.y = height * 0.82
	add_child(head)
	var eye_mat := MapBuilder.make_material(eye_color, 4.0)
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = height * 0.022
		em.height = em.radius * 2.0
		eye.mesh = em
		eye.material_override = eye_mat
		eye.position = Vector3(side * height * 0.05, height * 0.85, -height * 0.125)
		add_child(eye)
