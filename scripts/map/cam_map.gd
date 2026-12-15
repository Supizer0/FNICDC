class_name CamMap
extends Control
## Mini-map on the camera monitor, drawn straight from the layout's rooms,
## with a button for each camera at its real position. Maps with several
## floors get one panel per floor (room "level", default 1).

signal camera_selected(index: int)

var _levels: Array[int] = []
var _rooms: Dictionary = {}     ## level -> Array of [Rect2, label]
var _office := Rect2()
var _office_level := 1
var _cam_pos: Array[Vector2] = []
var _cam_level: Array[int] = []
var _buttons: Array[Button] = []
var _bounds := Rect2()
var current := 0


func setup(builder: MapBuilder, office_room: String, cams: Array) -> void:
	for id in builder.rooms:
		var def: Dictionary = builder.room_defs[id]
		var r: Rect2 = builder.rooms[id]
		var shown: Array = def.get("levels", [def.get("level", 1)])
		var label := "SOUND" if def.get("sound_only", false) else ""
		for lv in shown:
			var level := int(lv)
			if not _rooms.has(level):
				_rooms[level] = []
				_levels.append(level)
			_rooms[level].append([r, label])
		_bounds = r if _bounds.size == Vector2.ZERO else _bounds.merge(r)
	_levels.sort()
	_office = builder.rooms.get(office_room, Rect2())
	_office_level = int((builder.room_defs.get(office_room, {}) as Dictionary).get("level", 1))
	_bounds = _bounds.grow(0.6)
	for i in cams.size():
		var c: Dictionary = cams[i]
		var p := MapBuilder.to_point(c["pos"], 0.0)
		_cam_pos.append(Vector2(p.x, p.z))
		var room: String = c.get("room", "")
		_cam_level.append(int((builder.room_defs.get(room, {}) as Dictionary).get("level", 1)))
		var b := Button.new()
		b.text = str(c.get("id", str(i + 1)))
		b.tooltip_text = str(c.get("name", ""))
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 11)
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


func _panel_rect(level: int) -> Rect2:
	var n := maxi(1, _levels.size())
	var i := maxi(0, _levels.find(level))
	var w := size.x / n
	return Rect2(i * w, 18, w, size.y - 18)


func _scale() -> float:
	if _bounds.size.x <= 0 or _bounds.size.y <= 0:
		return 1.0
	var pr := _panel_rect(_levels[0] if not _levels.is_empty() else 1)
	return minf((pr.size.x - 8) / _bounds.size.x, pr.size.y / _bounds.size.y)


func _to_px(p: Vector2, level: int) -> Vector2:
	var s := _scale()
	var pr := _panel_rect(level)
	var offset := pr.position + (pr.size - _bounds.size * s) / 2.0
	return offset + (p - _bounds.position) * s


func _layout_buttons() -> void:
	for i in _buttons.size():
		var b := _buttons[i]
		b.size = b.get_combined_minimum_size()
		b.position = _to_px(_cam_pos[i], _cam_level[i]) - b.size / 2.0
	queue_redraw()


func _draw() -> void:
	var s := _scale()
	var font := get_theme_default_font()
	for level in _levels:
		var pr := _panel_rect(level)
		var title := "Floor %d" % level if _levels.size() > 1 else ""
		draw_string(font, pr.position + Vector2(4, -4), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
		for entry in _rooms[level]:
			var r: Rect2 = entry[0]
			var px := Rect2(_to_px(r.position, level), r.size * s)
			draw_rect(px, Color(1, 1, 1, 0.08), true)
			draw_rect(px, Color(1, 1, 1, 0.6), false, 2.0)
			if entry[1] != "":
				draw_string(font, px.get_center() + Vector2(-18, 4), entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
	if _office.size != Vector2.ZERO:
		var o := Rect2(_to_px(_office.position, _office_level), _office.size * s)
		draw_rect(o, Color(0.3, 0.6, 1.0, 0.35), true)
		draw_string(font, o.get_center() + Vector2(-11, 4), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
