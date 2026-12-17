class_name MapBuilder
extends RefCounted
## Turns a layout.json dictionary into greybox 3D: floors, walls and ceilings
## (CSG), doorways and windows, room lights, props, stairs, office doors with
## buttons, and named points that cameras and enemies use.
##
## Coordinates: the layout is drawn top-down in metres. A 2D position [x, z]
## means x = east, z = south. A 3D position is [x, y, z] with y = up.
## Rooms can sit at any height ("y"), so a map can have several floors.

const STEP_RISE := 0.18

var wall_height := 3.0
var wall_thickness := 0.2
var rooms: Dictionary = {}       ## id -> Rect2 (x, z, width, depth)
var room_defs: Dictionary = {}   ## id -> the room's dictionary from the layout
var room_y: Dictionary = {}      ## id -> floor elevation
var room_h: Dictionary = {}      ## id -> height
var room_lights: Dictionary = {} ## id -> OmniLight3D
var points: Dictionary = {}      ## id -> Vector3 (rooms, openings and "points")
var doors: Dictionary = {}       ## opening id -> Door
var leaves: Dictionary = {}      ## opening id -> decorative door leaf { node, closed, open }
var sliders: Dictionary = {}     ## opening id -> sliding glass pane { node, closed, dir }
var nav: Dictionary = {}         ## point id -> Array of linked point ids (enemy walkways)
var stair_lines: Array = []      ## one PackedVector3Array per staircase (its walking line)
var seat := Vector3.ZERO
var root: Node3D
var _room_csg: Dictionary = {}  ## id -> CSGCombiner3D (one mesh per room)
var _structure: Node3D
var _material_defs: Dictionary = {}
var _material_cache: Dictionary = {}


func build(layout: Dictionary, parent: Node3D) -> void:
	root = parent
	wall_height = float(layout.get("wall_height", 3.0))
	wall_thickness = float(layout.get("wall_thickness", 0.2))
	_material_defs = layout.get("materials", {})

	_structure = Node3D.new()
	_structure.name = "Structure"
	parent.add_child(_structure)
	for r in layout.get("rooms", []):
		_add_room(r)

	var office: Dictionary = layout.get("office", {})
	var office_y: float = room_y.get(str(office.get("room", "")), 0.0)
	seat = to_point(office.get("seat", [0, 0]), 0.0) + Vector3(0, office_y, 0)

	for op in layout.get("openings", []):
		_add_opening(op)
	var pts: Dictionary = layout.get("points", {})
	for pid in pts:
		points[pid] = to_point(pts[pid], 0.0)
	for p in layout.get("props", []):
		_add_prop(p)
	for chain in layout.get("nav", []):
		for i in range(1, chain.size()):
			_link(str(chain[i - 1]), str(chain[i]))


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


## The room whose box contains this 3D point ("" if none). Smallest room wins,
## so a bathroom inside a stairwell is found before the stairwell.
func room_at(p: Vector3) -> String:
	var best := ""
	var best_area := INF
	for id in rooms:
		var r: Rect2 = rooms[id]
		var y: float = room_y[id]
		if r.has_point(Vector2(p.x, p.z)) and p.y >= y - 0.5 and p.y < y + float(room_h[id]) - 0.5:
			if r.get_area() < best_area:
				best = id
				best_area = r.get_area()
	return best


## Material from the layout's "materials" library, a colour, or "checker".
func material(spec: Variant, fallback: Color) -> StandardMaterial3D:
	var key := str(spec)
	if _material_cache.has(key):
		return _material_cache[key]
	var m: StandardMaterial3D
	if spec is String and _material_defs.has(spec):
		var d: Dictionary = _material_defs[spec]
		m = make_material(to_color(d.get("color"), Color.WHITE), float(d.get("emission", 0.0)))
		m.roughness = float(d.get("roughness", 0.85))
		if d.has("texture"):
			var tex := load(str(d["texture"])) as Texture2D
			if tex:
				m.albedo_texture = tex
				m.uv1_triplanar = true
				m.uv1_world_triplanar = true
				m.uv1_scale = Vector3.ONE / maxf(0.05, float(d.get("size", 1.0)))
		if d.has("opacity"):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = float(d["opacity"])
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		if d.has("metallic"):
			m.metallic = float(d["metallic"])
	elif key == "checker":
		var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
		img.set_pixel(0, 0, Color("1a1a1a"))
		img.set_pixel(1, 1, Color("1a1a1a"))
		img.set_pixel(1, 0, Color("d8d4cc"))
		img.set_pixel(0, 1, Color("d8d4cc"))
		m = make_material(Color.WHITE)
		m.albedo_texture = ImageTexture.create_from_image(img)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
	else:
		m = make_material(to_color(spec, fallback))
	_material_cache[key] = m
	return m


# --- Rooms -------------------------------------------------------------------

func _add_room(r: Dictionary) -> void:
	var id: String = r["id"]
	var csg := CSGCombiner3D.new()
	csg.name = "Room_" + id
	# Solid for line-of-sight checks (layer 1); clicks use layer 2.
	csg.use_collision = true
	csg.collision_layer = 1
	csg.collision_mask = 0
	_structure.add_child(csg)
	_room_csg[id] = csg
	var a: Array = r["rect"]
	var rect := Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	var y := float(r.get("y", 0.0))
	var h := float(r.get("height", wall_height))
	rooms[id] = rect
	room_defs[id] = r
	room_y[id] = y
	room_h[id] = h
	var c := rect.get_center()
	points[id] = Vector3(c.x, y, c.y)

	var t := wall_thickness
	var wall_mat := material(r.get("walls", r.get("wall_color", "")), Color("6e6a75"))
	var ceil_mat := material(r.get("ceiling", r.get("ceiling_color", "")), Color("2b2a2e"))
	var floor_mat := material(r.get("floor", ""), Color("3a3836"))
	var my := y + h / 2

	_box(csg, Vector3(c.x, y - 0.05, c.y), Vector3(rect.size.x, 0.1, rect.size.y), floor_mat)
	# The ceiling sits just under h, so it never covers the floor of a room above.
	_box(csg, Vector3(c.x, y + h - 0.03, c.y), Vector3(rect.size.x, 0.04, rect.size.y), ceil_mat)
	_box(csg, Vector3(c.x, my, rect.position.y + t / 2), Vector3(rect.size.x, h, t), wall_mat) # north
	_box(csg, Vector3(c.x, my, rect.end.y - t / 2), Vector3(rect.size.x, h, t), wall_mat)      # south
	_box(csg, Vector3(rect.position.x + t / 2, my, c.y), Vector3(t, h, rect.size.y), wall_mat) # west
	_box(csg, Vector3(rect.end.x - t / 2, my, c.y), Vector3(t, h, rect.size.y), wall_mat)      # east

	var energy := float(r.get("light", 0.5))
	if energy <= 0.0:
		return
	var light := OmniLight3D.new()
	light.name = "Light_" + id
	var lp: Array = r.get("light_pos", [c.x, c.y])
	light.position = Vector3(float(lp[0]), y + float(r.get("light_y", h - 0.3)), float(lp[1]))
	light.omni_range = float(r.get("light_range", maxf(rect.size.x, rect.size.y) * 0.8 + 1.5))
	light.light_energy = energy
	light.light_color = to_color(r.get("light_color"), Color("ffd9a8"))
	light.shadow_enabled = true
	root.add_child(light)
	room_lights[id] = light


func _box(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> CSGBox3D:
	var b := CSGBox3D.new()
	b.position = pos
	b.size = size
	b.material = mat
	parent.add_child(b)
	return b


# --- Openings, windows and doors ---------------------------------------------

## Cuts a hole through every room mesh the box touches.
func _cut(center: Vector3, size: Vector3) -> void:
	var cut_box := AABB(center - size / 2, size)
	for id in _room_csg:
		var r: Rect2 = rooms[id]
		var t := wall_thickness
		var room_box := AABB(Vector3(r.position.x - t, room_y[id] - 0.2, r.position.y - t),
			Vector3(r.size.x + 2 * t, room_h[id] + 0.4, r.size.y + 2 * t))
		if room_box.intersects(cut_box):
			var b := _box(_room_csg[id], center, size, null)
			b.operation = CSGShape3D.OPERATION_SUBTRACTION


func _add_opening(op: Dictionary) -> void:
	var ids: Array = op.get("rooms", [])
	if ids.is_empty() or ids.size() > 2:
		return
	for rid in ids:
		if not rooms.has(rid):
			return
	var a_id: String = ids[0]
	var pos := v2(op["pos"])
	var width := float(op.get("width", 1.0))
	# Base = the higher floor of the two rooms (stairwells span two floors);
	# top = the lower ceiling.
	var base: float = room_y[a_id]
	var top: float = room_y[a_id] + room_h[a_id]
	for rid in ids:
		base = maxf(base, room_y[rid])
		top = minf(top, room_y[rid] + room_h[rid])
	base = float(op.get("y", base))
	var sill := float(op.get("sill", 0.0))
	var height := minf(float(op.get("height", 2.2)), top - base - sill - 0.05)
	var side := _nearest_edge(rooms[a_id], pos)
	var along_x := side == "north" or side == "south"
	var depth := wall_thickness * 4.0
	var size := Vector3(width, height, depth) if along_x else Vector3(depth, height, width)
	var bottom := base + sill
	_cut(Vector3(pos.x, bottom + height / 2 + 0.01, pos.y), size)
	if op.has("id"):
		points[op["id"]] = Vector3(pos.x, base, pos.y)

	var inward := _side_normal(side) # into room A
	var edge := Vector3(pos.x, bottom, pos.y)
	var awning: bool = op.has("door") and op["door"] is Dictionary and str(op["door"].get("style", "")) == "awning"
	if awning:
		_frame(edge, along_x, width, height)
	if op.get("glass", false) and not awning:
		var glass := MeshInstance3D.new()
		var gm := BoxMesh.new()
		gm.size = Vector3(width, height, 0.03) if along_x else Vector3(0.03, height, width)
		glass.mesh = gm
		glass.material_override = material("glass" if _material_defs.has("glass") else "#a8c8e0", Color("a8c8e0"))
		if not _material_defs.has("glass"):
			var gmat := (glass.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gmat.albedo_color.a = 0.18
			glass.material_override = gmat
		glass.position = edge + Vector3(0, height / 2, 0)
		root.add_child(glass)
		if op.has("slide") and op.has("id"):
			# "slide": the side the pane slides toward ("east"/"west"/"north"/"south").
			sliders[op["id"]] = {"node": glass, "closed": glass.position,
				"dir": _side_normal(str(op["slide"])) * -1.0}
		_frame(edge, along_x, width, height)
	if op.has("leaf"):
		_add_leaf(op, edge, inward, along_x, width, height)
	if op.has("door"):
		_add_door(op, ids, pos, base, side, width, height)


## Thin frame around a window or glass door.
func _frame(edge: Vector3, along_x: bool, width: float, height: float) -> void:
	var mat := material("frame" if _material_defs.has("frame") else "#d8d6d0", Color("d8d6d0"))
	var t := 0.06
	var parts := [
		[Vector3(0, -t / 2, 0), Vector3(width + t * 2, t, t * 2)],
		[Vector3(0, height + t / 2, 0), Vector3(width + t * 2, t, t * 2)],
		[Vector3(width / 2 + t / 2, height / 2, 0), Vector3(t, height, t * 2)],
		[Vector3(-width / 2 - t / 2, height / 2, 0), Vector3(t, height, t * 2)],
	]
	for p in parts:
		var off: Vector3 = p[0]
		var sz: Vector3 = p[1]
		if not along_x:
			off = Vector3(0, off.y, off.x)
			sz = Vector3(sz.z, sz.y, sz.x)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		mi.material_override = mat
		mi.position = edge + off
		root.add_child(mi)


## A decorative (non-player) door leaf: "closed" fills the doorway,
## "open" stands swung 90° into the first room.
func _add_leaf(op: Dictionary, edge: Vector3, inward: Vector3, along_x: bool, width: float, height: float) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width - 0.04, height - 0.02, 0.05)
	mi.mesh = bm
	mi.material_override = material(op.get("leaf_material", "door" if _material_defs.has("door") else "#8a6a4a"), Color("8a6a4a"))
	var tangent := Vector3.RIGHT if along_x else Vector3.BACK
	var center := edge + Vector3(0, height / 2, 0)
	var hinge := center + tangent * (width / 2)
	var open_xf := Transform3D(Basis(Vector3.UP, 0.0 if not along_x else PI / 2), hinge + inward * (width / 2))
	var closed_xf := Transform3D(Basis(Vector3.UP, 0.0 if along_x else PI / 2), center)
	mi.transform = open_xf if str(op["leaf"]) == "open" else closed_xf
	root.add_child(mi)
	if op.has("id"):
		leaves[op["id"]] = {"node": mi, "closed": closed_xf, "open": open_xf}
	var body := StaticBody3D.new() # blocks line of sight
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = bm.size
	shape.shape = box
	body.add_child(shape)
	mi.add_child(body)
	var knob := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radius = 0.035
	km.height = 0.07
	knob.mesh = km
	knob.material_override = make_material(Color("c9b27a"))
	knob.position = Vector3(width / 2 - 0.12, -0.1, 0.05)
	mi.add_child(knob)


func _add_door(op: Dictionary, ids: Array, pos: Vector2, base: float, side: String, width: float, height: float) -> void:
	var cfg: Dictionary = op["door"] if op["door"] is Dictionary else {}
	var inside: String = cfg.get("inside", ids[0])
	var inward := _side_normal(side)
	if inside != ids[0]:
		inward = -inward
	var edge := Vector3(pos.x, base, pos.y)

	# Buttons go on the inside wall, on whichever side of the doorway is
	# closer to the office seat.
	var tangent := inward.cross(Vector3.UP).normalized()
	var face := edge + inward * (wall_thickness + 0.06) + Vector3(0, 1.3, 0)
	var a := face + tangent * (width / 2 + 0.3)
	var b := face - tangent * (width / 2 + 0.3)
	var pick := str(cfg.get("buttons", "auto"))
	var button_pos := a if a.distance_to(seat) < b.distance_to(seat) else b
	if pick == "a":
		button_pos = a
	elif pick == "b":
		button_pos = b

	var outside: String = ids[1] if ids.size() > 1 and ids[0] == inside else ids[0]
	var light_pos := edge - inward * float(cfg.get("light_distance", 1.0))
	light_pos.y = room_y.get(outside, base) + minf(room_h.get(outside, wall_height), wall_height) - 0.4

	var door := Door.new()
	door.name = "Door_" + str(op.get("id", ""))
	door.id = str(op.get("id", ""))
	door.hold_to_close = bool(cfg.get("hold_to_close", true))
	root.add_child(door)
	var style := str(cfg.get("style", "slab"))
	if style == "wood":
		door.build_wood(edge, inward, width, height, wall_thickness,
			material(cfg.get("material", "door" if _material_defs.has("door") else "#7a5232"), Color("7a5232")),
			bool(cfg.get("flip_hinge", false)))
	elif style == "awning":
		var sill_edge := edge + Vector3(0, float(op.get("sill", 0.0)), 0)
		door.build_awning(sill_edge, inward, width, height, wall_thickness,
			material(cfg.get("frame", "frame" if _material_defs.has("frame") else "#e8e8e4"), Color("e8e8e4")),
			_glass_material(), float(cfg.get("open_degrees", 35.0)))
		door._edge = edge
	else:
		door.build(edge, inward, width, height, wall_thickness, button_pos, light_pos)
	for ap in cfg.get("approach", []):
		door.approach.append(to_point(ap, 0.0) + Vector3(0, base, 0))
	doors[door.id] = door


func _glass_material() -> Material:
	if _material_defs.has("glass"):
		return material("glass", Color("a8c8e0"))
	var gmat := make_material(Color("a8c8e0"))
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.albedo_color.a = 0.18
	gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return gmat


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


# --- Stairs ------------------------------------------------------------------

## A staircase that follows a turtle-style path:
## "start": [x, z], "heading": compass degrees, "segments": [{"straight": m},
## {"turn": degrees (+ = clockwise), "radius": m}, ...], "rise": total height.
## Writes "<name>_bottom", "<name>_middle" and "<name>_top" points.
func _add_stairs(p: Dictionary) -> void:
	var base := float(p.get("y", 0.0))
	var rise := float(p.get("rise", wall_height))
	var width := float(p.get("width", 1.0))
	var mat := material(p.get("material", p.get("color", "#8a6a4a")), Color("8a6a4a"))
	var samples := _stair_path(p)
	var total: float = samples[-1]["s"]
	var n := maxi(1, ceili(rise / float(p.get("step_rise", STEP_RISE))))
	var riser := rise / n
	var run := total / n
	var node := Node3D.new()
	node.name = str(p.get("name", "Stairs"))
	root.add_child(node)
	for i in n:
		var at := _sample_at(samples, (i + 0.5) * run)
		var depth := run * 1.05
		if at["radius"] > 0.0:
			depth = run * (at["radius"] + width / 2) / at["radius"] * 1.05
		var top := base + (i + 1) * riser
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(width, top - base, depth)
		mi.mesh = bm
		mi.material_override = mat
		var pos2: Vector2 = at["pos"]
		mi.position = Vector3(pos2.x, (base + top) / 2, pos2.y)
		mi.rotation.y = -deg_to_rad(at["heading"])
		node.add_child(mi)
	var nm := str(p.get("name", "stairs"))
	var line := PackedVector3Array()
	var count := maxi(2, ceili(total / 0.25))
	for i in count + 1:
		var at := _sample_at(samples, total * i / count)
		var pos2: Vector2 = at["pos"]
		line.append(Vector3(pos2.x, base + rise * float(i) / count, pos2.y))
	stair_lines.append(line)
	for k in [["_bottom", 0.0], ["_middle", 0.5], ["_top", 1.0]]:
		var at := _sample_at(samples, clampf(total * k[1], 0.0, total))
		var pos2: Vector2 = at["pos"]
		points[nm + k[0]] = Vector3(pos2.x, base + rise * k[1], pos2.y)


func _stair_path(p: Dictionary) -> Array:
	var pos := v2(p.get("start", [0, 0]))
	var heading := float(p.get("heading", 0.0))
	var s := 0.0
	var out: Array = [{"s": 0.0, "pos": pos, "heading": heading, "radius": 0.0}]
	for seg in p.get("segments", []):
		if seg.has("straight"):
			var length := float(seg["straight"])
			var steps := maxi(1, ceili(length / 0.05))
			for i in steps:
				var dir := Vector2(sin(deg_to_rad(heading)), -cos(deg_to_rad(heading)))
				pos += dir * (length / steps)
				s += length / steps
				out.append({"s": s, "pos": pos, "heading": heading, "radius": 0.0})
		elif seg.has("turn"):
			var angle := float(seg["turn"])
			var radius := float(seg.get("radius", 1.0))
			var arc := absf(deg_to_rad(angle)) * radius
			var steps := maxi(1, ceili(arc / 0.05))
			for i in steps:
				var dh := angle / steps
				# advance along the chord at the mid heading
				var mid := heading + dh / 2
				var dir := Vector2(sin(deg_to_rad(mid)), -cos(deg_to_rad(mid)))
				pos += dir * (arc / steps)
				heading += dh
				s += arc / steps
				out.append({"s": s, "pos": pos, "heading": heading, "radius": radius})
	return out


func _sample_at(samples: Array, s: float) -> Dictionary:
	for i in range(1, samples.size()):
		if samples[i]["s"] >= s:
			var a: Dictionary = samples[i - 1]
			var b: Dictionary = samples[i]
			var t: float = 0.0 if b["s"] == a["s"] else (s - a["s"]) / (b["s"] - a["s"])
			return {
				"pos": (a["pos"] as Vector2).lerp(b["pos"], t),
				"heading": lerpf(a["heading"], b["heading"], t),
				"radius": b["radius"],
			}
	return samples[-1]


# --- Things enemies can change ------------------------------------------------

## Swings a decorative door leaf open or shut.
func set_leaf(id: String, open: bool) -> void:
	if leaves.has(id):
		var l: Dictionary = leaves[id]
		(l["node"] as Node3D).transform = l["open"] if open else l["closed"]


## Slides a sliding glass door open by `amount` metres (0 = shut).
func set_slide(id: String, amount: float) -> void:
	if sliders.has(id):
		var s: Dictionary = sliders[id]
		(s["node"] as Node3D).position = s["closed"] + (s["dir"] as Vector3) * amount


# --- Enemy walkways ("nav") ---------------------------------------------------
# "nav": [["a", "b", "c"], ...] links points in chains. Enemies walk between
# linked points in straight lines; a link between two points on a staircase
# follows the steps.

func _link(a: String, b: String) -> void:
	if not points.has(a) or not points.has(b):
		push_warning("nav: unknown point %s or %s" % [a, b])
		return
	if not nav.has(a): nav[a] = []
	if not nav.has(b): nav[b] = []
	if not nav[a].has(b): nav[a].append(b)
	if not nav[b].has(a): nav[b].append(a)


## Shortest chain of point ids from a to b (empty if there is no way).
func nav_route(a: String, b: String) -> Array[String]:
	var out: Array[String] = []
	if not nav.has(a) or not nav.has(b):
		return out
	var dist := {a: 0.0}
	var prev := {}
	var open := [a]
	while not open.is_empty():
		var best := 0
		for i in open.size():
			if dist[open[i]] < dist[open[best]]:
				best = i
		var cur: String = open.pop_at(best)
		if cur == b:
			break
		for nb: String in nav[cur]:
			var d: float = dist[cur] + _leg_length(cur, nb)
			if not dist.has(nb) or d < dist[nb]:
				dist[nb] = d
				prev[nb] = cur
				open.append(nb)
	if not dist.has(b):
		return out
	var cur := b
	while cur != a:
		out.push_front(cur)
		cur = prev[cur]
	out.push_front(a)
	return out


## The walking line of a route: { "points": [Vector3], "nodes": [id or ""] }.
func nav_path(route: Array[String]) -> Dictionary:
	var pts: Array[Vector3] = []
	var nodes: Array[String] = []
	for i in route.size():
		if i > 0:
			for q in _stair_between(points[route[i - 1]], points[route[i]]):
				pts.append(q)
				nodes.append("")
		pts.append(points[route[i]])
		nodes.append(route[i])
	return {"points": pts, "nodes": nodes}


func route_length(route: Array[String]) -> float:
	var total := 0.0
	for i in range(1, route.size()):
		total += _leg_length(route[i - 1], route[i])
	return total


func _leg_length(a: String, b: String) -> float:
	var total := 0.0
	var last: Vector3 = points[a]
	for q in _stair_between(points[a], points[b]) + [points[b]]:
		total += last.distance_to(q)
		last = q
	return total


## The stair samples strictly between two points that both lie on a staircase.
func _stair_between(a: Vector3, b: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for line: PackedVector3Array in stair_lines:
		var ia := _nearest_on(line, a)
		var ib := _nearest_on(line, b)
		if ia < 0 or ib < 0:
			continue
		if ia == ib:
			return out
		var stepi := 1 if ib > ia else -1
		var i := ia + stepi
		while i != ib:
			out.append(line[i])
			i += stepi
		return out
	return out


func _nearest_on(line: PackedVector3Array, p: Vector3) -> int:
	var best := -1
	var best_d := 0.35
	for i in line.size():
		var d := line[i].distance_to(p)
		if d < best_d:
			best_d = d
			best = i
	return best


# --- Props -------------------------------------------------------------------

func _add_prop(p: Dictionary) -> void:
	var type: String = p.get("type", "box")
	if type == "stairs":
		_add_stairs(p)
		return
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
			t.pixel_size = float(p.get("pixel_size", 0.005))
			t.outline_size = int(p.get("outline", 12))
			node = t
		_:
			var mi := MeshInstance3D.new()
			match type:
				"cylinder":
					var cm := CylinderMesh.new()
					cm.top_radius = float(p.get("radius", 0.3))
					cm.bottom_radius = float(p.get("bottom_radius", cm.top_radius))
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
			if p.has("material"):
				mi.material_override = material(p["material"], col)
			else:
				mi.material_override = make_material(col, float(p.get("emission", 0.0)))
			node = mi
	if p.has("name"):
		node.name = str(p["name"])
	node.position = pos
	node.rotation_degrees.y = -float(p.get("rot", 0.0))
	node.rotation_degrees.x = float(p.get("tilt", 0.0))
	if p.has("scale"):
		node.scale = to_point(p["scale"], 1.0)
	root.add_child(node)
