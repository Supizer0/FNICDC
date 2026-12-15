class_name MapLoader
extends RefCounted
## Finds and validates each player's map layout (maps/mapN/layout.json).
## Slot 0 plays maps/map1, slot 1 maps/map2, slot 2 maps/map3. A map that
## doesn't exist yet falls back to map1, so the game runs while you design.


static func layout_path_for_slot(slot: int) -> String:
	var path := "res://maps/map%d/layout.json" % (slot + 1)
	if FileAccess.file_exists(path):
		return path
	return "res://maps/map1/layout.json"


static func load_layout(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		push_error("%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		push_error("%s: top level must be an object { }" % path)
		return {}
	var layout: Dictionary = json.data
	for problem in validate(layout):
		push_warning("%s: %s" % [path, problem])
	return layout


## Returns a list of human-readable problems (empty = the layout is fine).
static func validate(layout: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	var room_ids := {}
	for r in layout.get("rooms", []):
		if not r.has("id") or not r.has("rect") or r["rect"].size() != 4:
			problems.append("room needs an \"id\" and a \"rect\": [x, z, width, depth]: %s" % str(r))
			continue
		room_ids[r["id"]] = true
	var point_ids := room_ids.duplicate()
	for pid in layout.get("points", {}):
		point_ids[pid] = true
	for p in layout.get("props", []):
		if p.get("type", "") == "stairs":
			for suffix in ["_bottom", "_middle", "_top"]:
				point_ids[str(p.get("name", "stairs")) + suffix] = true
	for op in layout.get("openings", []):
		for rid in op.get("rooms", []):
			if not room_ids.has(rid):
				problems.append("opening %s names unknown room \"%s\"" % [op.get("id", "?"), rid])
		var n: int = op.get("rooms", []).size()
		if n < 1 or n > 2:
			problems.append("opening %s must list 1 room (window/outside door) or 2 rooms" % op.get("id", "?"))
		if op.has("id"):
			point_ids[op["id"]] = true
	var office: Dictionary = layout.get("office", {})
	if not room_ids.has(office.get("room", "")):
		problems.append("\"office.room\" must name one of the rooms")
	for cam in layout.get("cameras", []):
		if not cam.has("pos") or not cam.has("look_at"):
			problems.append("camera %s needs \"pos\" and \"look_at\"" % cam.get("id", "?"))
		if cam.has("room") and not room_ids.has(cam["room"]):
			problems.append("camera %s names unknown room \"%s\"" % [cam.get("id", "?"), cam["room"]])
	var door_ids := {}
	for op in layout.get("openings", []):
		if op.has("door"):
			door_ids[op.get("id", "")] = true
	for e in layout.get("enemies", []):
		for step in e.get("route", []):
			if not point_ids.has(step):
				problems.append("enemy %s route step \"%s\" is not a room or point" % [e.get("id", "?"), step])
		var door: String = e.get("attack_door", "")
		if door != "" and not door_ids.has(door):
			problems.append("enemy %s attack_door \"%s\" is not an opening with a door" % [e.get("id", "?"), door])
	return problems
