class_name CameraSystem
extends Node3D
## Security cameras + the monitor UI (static, camera name, clickable mini-map).

signal opened_changed(is_open: bool)

const STATIC_SHADER := """
shader_type canvas_item;
uniform float strength = 0.15;
float rand(vec2 co) { return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 cell = floor(UV * vec2(320.0, 180.0));
	float n = rand(cell + vec2(floor(TIME * 30.0) * 1.7, floor(TIME * 30.0) * 3.1));
	float scan = 0.5 + 0.5 * sin(UV.y * 700.0 + TIME * 18.0);
	COLOR = vec4(vec3(n), strength * (0.75 + 0.25 * scan));
}
"""

var cams: Array = [] ## [{ "id", "name", "room", "camera": Camera3D }]
var current := 0
var is_open := false
var office_view: OfficeView

var _ui: CanvasLayer
var _static_mat: ShaderMaterial
var _name_label: Label
var _map: CamMap
var _burst := 0.0


func setup(defs: Array, builder: MapBuilder, office_room: String, view: OfficeView) -> void:
	office_view = view
	for d in defs:
		var cam := Camera3D.new()
		cam.fov = float(d.get("fov", 70.0))
		add_child(cam)
		var pos := MapBuilder.to_point(d["pos"], 2.6)
		var target := MapBuilder.to_point(d["look_at"], 0.8)
		cam.look_at_from_position(pos, target)
		cams.append({
			"id": str(d.get("id", "")),
			"name": str(d.get("name", "")),
			"room": str(d.get("room", _room_at(builder, pos))),
			"camera": cam,
		})
	_build_ui(builder, office_room, defs)


func open() -> void:
	if is_open or cams.is_empty():
		return
	is_open = true
	_ui.visible = true
	select(current)
	opened_changed.emit(true)


func close() -> void:
	if not is_open:
		return
	is_open = false
	_ui.visible = false
	office_view.make_current()
	opened_changed.emit(false)


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func select(index: int) -> void:
	if cams.is_empty():
		return
	current = clampi(index, 0, cams.size() - 1)
	var c: Dictionary = cams[current]
	(c["camera"] as Camera3D).make_current()
	_name_label.text = "CAM %s   %s" % [c["id"], c["name"]]
	_map.set_current(current)
	burst(0.5)


func is_watching(room_or_point: String) -> bool:
	return is_open and not cams.is_empty() and cams[current]["room"] == room_or_point


## Short flash of heavy static (camera switched, something moved on camera ...).
func burst(amount := 1.0) -> void:
	_burst = maxf(_burst, amount)


func _process(delta: float) -> void:
	_burst = maxf(0.0, _burst - delta * 2.5)
	if _static_mat:
		_static_mat.set_shader_parameter("strength", 0.12 + _burst * 0.85)


func _room_at(builder: MapBuilder, p: Vector3) -> String:
	for id in builder.rooms:
		if (builder.rooms[id] as Rect2).has_point(Vector2(p.x, p.z)):
			return id
	return ""


func _build_ui(builder: MapBuilder, office_room: String, defs: Array) -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 5
	_ui.visible = false
	add_child(_ui)

	var noise := ColorRect.new()
	noise.set_anchors_preset(Control.PRESET_FULL_RECT)
	noise.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = STATIC_SHADER
	_static_mat = ShaderMaterial.new()
	_static_mat.shader = shader
	noise.material = _static_mat
	_ui.add_child(noise)

	_name_label = Label.new()
	_name_label.position = Vector2(24, 20)
	_name_label.add_theme_font_size_override("font_size", 26)
	_ui.add_child(_name_label)

	var rec := Label.new()
	rec.text = "REC"
	rec.modulate = Color(1, 0.2, 0.2)
	rec.position = Vector2(24, 56)
	_ui.add_child(rec)

	var panel := Panel.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_left = -400
	panel.offset_top = -300
	panel.offset_right = -20
	panel.offset_bottom = -20
	panel.self_modulate = Color(0, 0, 0, 0.6)
	_ui.add_child(panel)

	_map = CamMap.new()
	_map.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map.offset_left = 8
	_map.offset_top = 8
	_map.offset_right = -8
	_map.offset_bottom = -8
	panel.add_child(_map)
	_map.setup(builder.rooms, office_room, defs)
	_map.camera_selected.connect(select)
