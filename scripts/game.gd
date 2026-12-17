extends Node3D
## One player's night. Builds this player's map from maps/mapN/layout.json
## and runs the office, doors, cameras, power and enemies. Time itself comes
## from NightClock, which the host keeps the same for every player.

const RETURN_DELAY := 6.0

var layout: Dictionary = {}
var builder: MapBuilder
var office: OfficeView
var cams: CameraSystem
var power: PowerSystem
var hud: Hud
var enemies: Array[Enemy] = []
var dead := false
var night_over := false

var _sfx: AudioStreamPlayer
var _scream: AudioStreamPlayer
var _room_sound: AudioStreamPlayer
var _quit_armed := 0.0
## The wooden door the guard is standing at (null = in the seat).
var at_door: Door = null
var _going_to: Door = null


func _ready() -> void:
	var slot := Net.get_local_slot()
	layout = MapLoader.load_layout(MapLoader.layout_path_for_slot(slot))
	_setup_environment()

	var map_root := Node3D.new()
	map_root.name = "Map"
	add_child(map_root)
	builder = MapBuilder.new()
	builder.build(layout, map_root)
	for door: Door in builder.doors.values():
		door.changed.connect(_on_door_changed)

	var office_cfg: Dictionary = layout.get("office", {})
	office = OfficeView.new()
	office.name = "OfficeView"
	add_child(office)
	office.setup(office_cfg, builder.room_y.get(str(office_cfg.get("room", "")), 0.0))

	cams = CameraSystem.new()
	cams.name = "Cameras"
	add_child(cams)
	cams.setup(layout.get("cameras", []), builder, str(office_cfg.get("room", "")), office)
	cams.opened_changed.connect(func(o: bool) -> void: power.set_source("monitor", o))

	power = PowerSystem.new()
	add_child(power)
	power.setup(layout.get("power", {}))
	power.depleted.connect(_on_power_out)

	hud = Hud.new()
	add_child(hud)
	hud.setup(str(layout.get("name", "Map %d" % (slot + 1))))
	power.changed.connect(hud.set_power)
	hud.back_pressed.connect(_return_to_seat)
	office.arrived.connect(_on_office_arrived)

	for d in layout.get("enemies", []):
		var e := Enemy.create(d)
		add_child(e)
		e.setup(d, self)
		e.moved.connect(_on_enemy_moved)
		e.attacked.connect(_on_enemy_attack)
		enemies.append(e)

	_sfx = AudioStreamPlayer.new()
	add_child(_sfx)
	_room_sound = AudioStreamPlayer.new()
	_room_sound.volume_db = -4.0
	add_child(_room_sound)
	_scream = AudioStreamPlayer.new()
	_scream.stream = AudioGen.scream()
	add_child(_scream)
	var hum := AudioStreamPlayer.new()
	hum.stream = AudioGen.hum()
	hum.volume_db = -18.0
	add_child(hum)
	hum.play()

	NightClock.hour_changed.connect(_on_hour_changed)
	NightClock.night_finished.connect(_on_night_finished)
	Net.night_failed.connect(_on_everyone_gone)
	Walkie.set_in_game(true)

	hud.show_message("NIGHT %d" % Net.night, 3.0)
	if Net.is_online():
		Net.report_loaded()
	else:
		NightClock.start_night(Net.seconds_per_hour) # solo test (e.g. F6 in the editor)


func _exit_tree() -> void:
	Walkie.set_in_game(false)
	NightClock.stop()


# --- Queries used by enemies --------------------------------------------------

func get_point(id: String) -> Vector3:
	return builder.points.get(id, Vector3.ZERO)


func get_seat() -> Vector3:
	return office.global_position


## True if a held light (the flashlight, or the camera light on the monitor)
## shines on p with nothing solid in between.
func is_lit(p: Vector3) -> bool:
	var spots: Array[SpotLight3D] = []
	if office.flashlight.light_energy > 0.0:
		spots.append(office.flashlight)
	var cam_light := cams.current_light()
	if cam_light != null:
		spots.append(cam_light)
	for l in spots:
		var v := p - l.global_position
		if v.length() > l.spot_range or v.length() < 0.05:
			continue
		if rad_to_deg((-l.global_basis.z).angle_to(v)) > l.spot_angle:
			continue
		if line_clear(l.global_position, p):
			return true
	return false


## No wall, closed decorative door or closed office door/window between a and b.
func line_clear(a: Vector3, b: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(a, b, 1 | 2)
	var skip: Array[RID] = []
	for i in 6:
		q.exclude = skip
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return true
		var body: Object = hit["collider"]
		if body is CollisionObject3D and (body as CollisionObject3D).collision_layer == 2:
			var d: Door = builder.doors.get(body.get_meta("door_id", ""))
			var blocks: bool = d != null and d.closed and str(body.get_meta("action", "")) == "door" \
				and d.style in ["wood", "awning"]
			if not blocks:
				skip.append(hit["rid"])
				continue
		return false
	return true


func is_door_closed(id: String) -> bool:
	var d: Door = builder.doors.get(id)
	return d != null and d.closed


# --- Input -------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	# Walkie works everywhere, even over the camera UI and after death.
	if event.is_action_pressed("walkie_volume_up"):
		Walkie.step_volume(1)
	elif event.is_action_pressed("walkie_volume_down"):
		Walkie.step_volume(-1)
	elif event.is_action_pressed("walkie_power"):
		Walkie.toggle_power()
	elif event.is_action_pressed("push_to_talk"):
		Walkie.set_transmitting(true)
	elif event.is_action_released("push_to_talk"):
		Walkie.set_transmitting(false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		if _quit_armed > 0.0:
			Net.leave()
			get_tree().change_scene_to_file(Net.MENU_SCENE)
		else:
			_quit_armed = 2.0
			hud.show_message("Press Esc again to leave", 2.0)
		return
	if dead or night_over:
		return
	if event.is_action_pressed("toggle_monitor") and not power.is_out() \
			and at_door == null and not office.moving:
		cams.toggle()
	elif event.is_action_pressed("back") and at_door != null:
		_return_to_seat()
	elif event.is_action_pressed("interact") and not cams.is_open and not office.moving:
		var hit := office.pick(get_viewport().get_mouse_position())
		if hit and hit.has_meta("door_id"):
			var door: Door = builder.doors.get(hit.get_meta("door_id"))
			if door == null:
				return
			if door.style in ["wood", "awning"]:
				if at_door == door:
					door.toggle_closed()
				elif at_door == null:
					_go_to_door(door)
			elif not power.is_out():
				if hit.get_meta("action") == "door":
					door.toggle_closed()
				else:
					door.toggle_light()


func _go_to_door(door: Door) -> void:
	_going_to = door
	var cfg: Dictionary = layout.get("office", {})
	var eye_h := float(cfg.get("standing_eye_height", 1.6))
	var eye := door.stand_point(float(cfg.get("door_distance", 0.6)))
	eye.y += eye_h
	office.go_to(eye, door.outward(), 35.0, _eye_path(door.approach, eye_h))
	_footsteps()


func _eye_path(feet: Array[Vector3], eye_h: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p in feet:
		out.append(p + Vector3(0, eye_h, 0))
	return out


func _return_to_seat() -> void:
	if at_door == null or office.moving:
		return
	if at_door.hold_to_close:
		at_door.set_closed(false)
	var back := _eye_path(at_door.approach, float(layout.get("office", {}).get("standing_eye_height", 1.6)))
	back.reverse()
	at_door = null
	hud.show_door_panel(false)
	office.return_to_seat(back)
	_footsteps()


func _on_office_arrived() -> void:
	at_door = _going_to
	_going_to = null
	hud.show_door_panel(at_door != null and not dead)


func _footsteps() -> void:
	_sfx.stream = AudioGen.thud()
	_sfx.pitch_scale = 1.8
	_sfx.play()


func _process(delta: float) -> void:
	_quit_armed = maxf(0.0, _quit_armed - delta)
	_update_lights()
	# Something waiting in a sound-only room makes noise now and then.
	for e in enemies:
		if e.active and NightClock.running and randf() < delta / 6.0 \
				and is_sound_only(builder.room_at(e.global_position + Vector3(0, 0.6, 0))):
			_play_room_sound()


# --- Events -------------------------------------------------------------------

## Flashlight at the door / camera light on the monitor, while held.
func _update_lights() -> void:
	var held := (Input.is_action_pressed("flashlight") or hud.flash_button_held
		or cams.light_button_held) and not power.is_out() and not dead and not night_over
	var torch := held and at_door != null and not office.moving
	office.set_flashlight(torch)
	cams.set_light(held and cams.is_open)
	power.set_source("flashlight", torch)
	power.set_source("cam_light", cams.is_light_on())


func _on_door_changed(door: Door) -> void:
	if door.style == "slab":
		power.set_source("door:" + door.id, door.closed)
		power.set_source("light:" + door.id, door.light_on)
	_sfx.pitch_scale = 1.0
	_sfx.stream = AudioGen.thud() if door.closed else AudioGen.creak()
	_sfx.play()


func _on_enemy_moved(from_point: String, to_point: String) -> void:
	var from_room := builder.room_at(get_point(from_point))
	var to_room := builder.room_at(get_point(to_point))
	if cams.is_watching(from_room) or cams.is_watching(to_room):
		cams.burst(1.0)
	if is_sound_only(to_room):
		_play_room_sound()


## Rooms with "sound_only": true have no camera; you hear what's in them.
func is_sound_only(room: String) -> bool:
	return bool((builder.room_defs.get(room, {}) as Dictionary).get("sound_only", false))


func _play_room_sound() -> void:
	if dead or night_over:
		return
	_room_sound.stream = [AudioGen.thud(), AudioGen.creak()].pick_random()
	_room_sound.pitch_scale = randf_range(0.8, 1.15)
	_room_sound.play()


func _on_hour_changed(hour: int) -> void:
	if hour > 0 and hour < NightClock.END_HOUR:
		hud.show_message(NightClock.get_time_string(), 2.0)


func _on_power_out() -> void:
	cams.close()
	for door: Door in builder.doors.values():
		if door.style == "slab": # wooden doors still work by hand
			door.set_closed(false)
			door.set_light(false)
			door.locked = true
	for light: OmniLight3D in builder.room_lights.values():
		light.visible = false
	hud.show_message("POWER OUT", 3.0)
	# Something comes for you in the dark unless 6 AM arrives first.
	await get_tree().create_timer(randf_range(10.0, 20.0)).timeout
	if not dead and not night_over and not enemies.is_empty():
		_on_enemy_attack(enemies.pick_random())


func _on_enemy_attack(enemy: Enemy) -> void:
	if dead or night_over:
		return
	dead = true
	cams.close()
	hud.show_door_panel(false)
	office.enabled = false
	for e in enemies:
		e.active = false
	# Jumpscare: the enemy appears right in front of your face.
	var cam := office.camera
	var dist := clampf(enemy.height * 0.45, 0.5, 0.9)
	enemy.global_position = cam.global_position - cam.global_basis.z * dist - Vector3(0, enemy.height * 0.84, 0)
	enemy.look_at(Vector3(cam.global_position.x, enemy.global_position.y, cam.global_position.z), Vector3.UP)
	_scream.play()
	hud.flash(Color(1, 0, 0, 0.6))
	await get_tree().create_timer(1.6).timeout
	hud.show_overlay("YOU DIED\n%s got you\n\nYour team can still hear you on the walkie." % enemy.enemy_name)
	if Net.is_online():
		Net.report_status("dead")


func _on_night_finished() -> void:
	if night_over:
		return
	night_over = true
	for e in enemies:
		e.active = false
	cams.close()
	if dead:
		hud.show_overlay("6 AM\nYour team made it without you.")
	else:
		hud.show_overlay("6 AM\nYou survived Night %d" % Net.night, Color(0, 0, 0, 0.9))
	Net.on_night_survived()
	await get_tree().create_timer(RETURN_DELAY).timeout
	Net.return_to_lobby()


func _on_everyone_gone() -> void:
	if night_over:
		return
	night_over = true
	hud.show_overlay("GAME OVER\nNo one made it to 6 AM.", Color(0.15, 0, 0, 0.95))
	await get_tree().create_timer(RETURN_DELAY).timeout
	Net.return_to_lobby()


func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.25, 0.3)
	env.ambient_light_energy = float(layout.get("ambient", 0.08))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = MapBuilder.to_color(layout.get("fog_color"), Color(0.05, 0.05, 0.06))
	env.fog_density = float(layout.get("fog", 0.04))
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
