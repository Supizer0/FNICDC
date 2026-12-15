class_name CamMap
extends Control
## Mini-map on the camera monitor, drawn straight from the layout's rooms,
## with a button for each camera at its real position.

signal camera_selected(index: int)

var _rooms: Array[Rect2] = []
var _cam_pos: Array[Vector2] = []
var _buttons: Array[Button] = []
var _bounds := Rect2()
var _office := Rect2()
var current := 0


func setup(rooms: Dictionary, office_room: String, cams: Array) -> void:
	for id in rooms:
		var r: Rect2 = rooms[id]
		_rooms.append(r)
		_bounds = r if _bounds.size == Vector2.ZERO else _bounds.merge(r)
	_office = rooms.get(office_room, Rect2())
	_bounds = _bounds.grow(1.0)
	for i in cams.size():
		var c: Dictionary = cams[i]
		var p := MapBuilder.to_point(c["pos"], 0.0)
		_cam_pos.append(Vector2(p.x, p.z))
		var b := Button.new()
		b.text = str(c.get("id", str(i + 1)))
		b.tooltip_text = str(c.get("name", ""))
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(func() -> void: camera_selected.emit(i))
		add_child(b)
		_buttons.append(b)
	resized.connect(_layout_buttons)
	_layout_buttons()


func set_current(index: int) -> void:
	current = index
	for i in _buttons.size():
		_buttons[i].modulate = Color(1, 0.85, 0.3) if i == index else Color.WHITE
	queue_redraw()


func _scale() -> float:
	if _bounds.size.x <= 0 or _bounds.size.y <= 0:
		return 1.0
	return minf(size.x / _bounds.size.x, size.y / _bounds.size.y)


func _to_px(p: Vector2) -> Vector2:
	var s := _scale()
	var offset := (size - _bounds.size * s) / 2.0
	return offset + (p - _bounds.position) * s


func _layout_buttons() -> void:
	for i in _buttons.size():
		var b := _buttons[i]
		b.size = b.get_combined_minimum_size()
		b.position = _to_px(_cam_pos[i]) - b.size / 2.0
	queue_redraw()


func _draw() -> void:
	var s := _scale()
	for r in _rooms:
		var px := Rect2(_to_px(r.position), r.size * s)
		draw_rect(px, Color(1, 1, 1, 0.08), true)
		draw_rect(px, Color(1, 1, 1, 0.6), false, 2.0)
	if _office.size != Vector2.ZERO:
		var o := Rect2(_to_px(_office.position), _office.size * s)
		draw_rect(o, Color(0.3, 0.6, 1.0, 0.25), true)
		draw_string(get_theme_default_font(), o.get_center() + Vector2(-12, 5), "YOU",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
