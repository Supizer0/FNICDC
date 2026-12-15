class_name MapBuilder
extends RefCounted
## Turns a layout.json dictionary into greybox 3D: floors, walls and ceilings
## (CSG), doorway cut-outs, room lights, props, office doors with buttons,
## and named points that cameras and enemies use.
##
## Coordinates: the layout is drawn top-down in metres. A 2D position [x, z]
## means x = east, z = south. A 3D position is [x, y, z] with y = up.

var wall_height := 3.0
var wall_thickness := 0.2
var rooms: Dictionary = {}       ## id -> Rect2 (x, z, width, depth)
var room_defs: Dictionary = {}   ## id -> the room's dictionary from the layout
var room_lights: Dictionary = {} ## id -> OmniLight3D
var points: Dictionary = {}      ## id -> Vector3 (rooms, openings and "points")
var doors: Dictionary = {}       ## opening id -> Door
var seat := Vector3.ZERO
var root: Node3D


func build(layout: Dictionary, parent: Node3D) -> void:
	root = parent
	wall_height = float(layout.get("wall_height", 3.0))
	wall_thickness = float(layout.get("wall_thickness", 0.2))
	var office: Dictionary = layout.get("office", {})
	seat = to_point(office.get("seat", [0, 0]), 0.0)

	var csg := CSGCombiner3D.new()
	csg.name = "Structure"
	parent.add_child(csg)
	for r in layout.get("rooms", []):
		_add_room(r, csg)
	for op in layout.get("openings", []):
		_add_opening(op, csg)
	var pts: Dictionary = layout.get("points", {})
	for pid in pts:
		points[pid] = to_point(pts[pid], 0.0)
	for p in layout.get("props", []):
		_add_prop(p)


# --- Helpers usable from anywhere ---------------------------------------------

static func v2(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


## [x, z] -> Vector3(x, default_y, z); [x, y, z] -> Vector3(x, y, z)
static func to_point(a: Array, default_y: float) -> Vector3:
	if a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3(float(a[0]), default_y, float(a[1]))


static func to_color(v: Variant, fallback: Color) -> Color:
	if v is String and Color.html_is_valid(v):
		return Color.html(v)
	if v is Array and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]))
	return fallback


static func make_material(c: Color, emission := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m


# --- Rooms -------------------------------------------------------------------

func _add_room(r: Dictionary, csg: CSGCombiner3D) -> void:
	var id: String = r["id"]
	var a: Array = r["rect"]
	var rect := Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	rooms[id] = rect
	room_defs[id] = r
	var c := rect.get_center()
	points[id] = Vector3(c.x, 0.0, c.y)

	var h := wall_height
	var t := wall_thickness
	var wall_mat := make_material(to_color(r.get("wall_color"), Color("6e6a75")))
	var ceil_mat := make_material(to_color(r.get("ceiling_color"), Color("2b2a2e")))
	var floor_mat := _floor_material(r)

	_box(csg, Vector3(c.x, -0.05, c.y), Vector3(rect.size.x, 0.1, rect.size.y), floor_mat)
	_box(csg, Vector3(c.x, h + 0.05, c.y), Vector3(rect.size.x, 0.1, rect.size.y), ceil_mat)
	_box(csg, Vector3(c.x, h / 2, rect.position.y + t / 2), Vector3(rect.size.x, h, t), wall_mat) # north
	_box(csg, Vector3(c.x, h / 2, rect.end.y - t / 2), Vector3(rect.size.x, h, t), wall_mat)      # south
	_box(csg, Vector3(rect.position.x + t / 2, h / 2, c.y), Vector3(t, h, rect.size.y), wall_mat) # west
	_box(csg, Vector3(rect.end.x - t / 2, h / 2, c.y), Vector3(t, h, rect.size.y), wall_mat)      # east

	var light := OmniLight3D.new()
	light.name = "Light_" + id
	light.position = Vector3(c.x, h - 0.3, c.y)
	light.omni_range = maxf(rect.size.x, rect.size.y) * 0.8 + 1.5
	light.light_energy = float(r.get("light", 0.5))
	light.light_color = to_color(r.get("light_color"), Color("ffd9a8"))
	light.shadow_enabled = true
	root.add_child(light)
	room_lights[id] = light


func _floor_material(r: Dictionary) -> StandardMaterial3D:
	var style: String = str(r.get("floor", "#3a3836"))
	if style != "checker":
		return make_material(to_color(style, Color("3a3836")))
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.set_pixel(0, 0, Color("1a1a1a"))
	img.set_pixel(1, 1, Color("1a1a1a"))
	img.set_pixel(1, 0, Color("d8d4cc"))
	img.set_pixel(0, 1, Color("d8d4cc"))
	var m := make_material(Color.WHITE)
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE
	return m


func _box(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> CSGBox3D:
	var b := CSGBox3D.new()
	b.position = pos
	b.size = size
	b.material = mat
	parent.add_child(b)
	return b


# --- Openings and doors -------------------------------------------------------

func _add_opening(op: Dictionary, csg: CSGCombiner3D) -> void:
	var ids: Array = op.get("rooms", [])
	if ids.size() != 2 or not rooms.has(ids[0]) or not rooms.has(ids[1]):
		return
	var pos := v2(op["pos"])
	var width := float(op.get("width", 1.4))
	var height := minf(float(op.get("height", 2.4)), wall_height - 0.05)
	var side := _nearest_edge(rooms[ids[0]], pos)
	var along_x := side == "north" or side == "south"
	var depth := wall_thickness * 4.0
	var size := Vector3(width, height, depth) if along_x else Vector3(depth, height, width)
	var cut := _box(csg, Vector3(pos.x, height / 2 + 0.01, pos.y), size, null)
	cut.operation = CSGShape3D.OPERATION_SUBTRACTION
	if op.has("id"):
		points[op["id"]] = Vector3(pos.x, 0.0, pos.y)
	if op.has("door"):
		_add_door(op, ids, pos, side, width, height)


func _add_door(op: Dictionary, ids: Array, pos: Vector2, side: String, width: float, height: float) -> void:
	var cfg: Dictionary = op["door"] if op["door"] is Dictionary else {}
	var inside: String = cfg.get("inside", ids[0])
	var inward := _side_normal(side)
	if inside != ids[0]:
		inward = -inward
	var edge := Vector3(pos.x, 0.0, pos.y)

	# Buttons go on the inside wall, on whichever side of the doorway is
	# closer to the office seat.
	var tangent := inward.cross(Vector3.UP).normalized()
	var face := edge + inward * (wall_thickness + 0.06) + Vector3(0, 1.3, 0)
	var a := face + tangent * (width / 2 + 0.35)
	var b := face - tangent * (width / 2 + 0.35)
	var button_pos := a if a.distance_to(seat) < b.distance_to(seat) else b

	var light_pos := edge - inward * float(cfg.get("light_distance", 1.2))
	light_pos.y = wall_height - 0.4

	var door := Door.new()
	door.name = "Door_" + str(op.get("id", ""))
	door.id = str(op.get("id", ""))
	root.add_child(door)
	door.build(edge, inward, width, height, wall_thickness, button_pos, light_pos)
	doors[door.id] = door


func _nearest_edge(rect: Rect2, p: Vector2) -> String:
	var d := {
		"west": absf(p.x - rect.position.x),
		"east": absf(p.x - rect.end.x),
		"north": absf(p.y - rect.position.y),
		"south": absf(p.y - rect.end.y),
	}
	var best := "west"
	for k: String in d:
		if d[k] < d[best]:
			best = k
	return best


## Direction pointing from the given edge into the room.
func _side_normal(side: String) -> Vector3:
	match side:
		"west": return Vector3.RIGHT
		"east": return Vector3.LEFT
		"north": return Vector3.BACK
		_: return Vector3.FORWARD


# --- Props -------------------------------------------------------------------

func _add_prop(p: Dictionary) -> void:
	var type: String = p.get("type", "box")
	var pos := to_point(p.get("pos", [0, 0, 0]), 0.0)
	var col := to_color(p.get("color"), Color("777777"))
	var node: Node3D
	match type:
		"light":
			var l := OmniLight3D.new()
			l.light_color = col if p.has("color") else Color("ffcf8a")
			l.light_energy = float(p.get("energy", 1.0))
			l.omni_range = float(p.get("range", 4.0))
			l.shadow_enabled = bool(p.get("shadows", true))
			node = l
		"text":
			var t := Label3D.new()
			t.text = str(p.get("text", ""))
			t.font_size = int(p.get("font_size", 64))
			t.modulate = col if p.has("color") else Color.WHITE
			t.pixel_size = 0.005
			node = t
		_:
			var mi := MeshInstance3D.new()
			match type:
				"cylinder":
					var cm := CylinderMesh.new()
					cm.top_radius = float(p.get("radius", 0.3))
					cm.bottom_radius = cm.top_radius
					cm.height = float(p.get("height", 1.0))
					mi.mesh = cm
				"sphere":
					var sm := SphereMesh.new()
					sm.radius = float(p.get("radius", 0.3))
					sm.height = sm.radius * 2.0
					mi.mesh = sm
				_:
					var bm := BoxMesh.new()
					bm.size = to_point(p.get("size", [1, 1, 1]), 1.0)
					mi.mesh = bm
			mi.material_override = make_material(col, float(p.get("emission", 0.0)))
			node = mi
	if p.has("name"):
		node.name = str(p["name"])
	node.position = pos
	node.rotation_degrees.y = -float(p.get("rot", 0.0))
	root.add_child(node)
