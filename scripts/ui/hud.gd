class_name Hud
extends CanvasLayer
## On-screen info: clock, night, power, walkie state and teammates.

var _time: Label
var _night: Label
var _power: Label
var _walkie: Label
var _walkie_bar: ProgressBar
var _tx: Label
var _team: Label
var _message: Label
var _flash: ColorRect
var _overlay: ColorRect
var _overlay_label: Label
var _msg_time := 0.0
var _door_panel: HBoxContainer
## Set while the on-screen FLASHLIGHT button is held.
var flash_button_held := false

signal back_pressed


func setup(map_name: String) -> void:
	layer = 10
	_flash = _rect(Color(0, 0, 0, 0))
	_overlay = _rect(Color(0, 0, 0, 0))
	_overlay_label = _label(Vector2.ZERO, 48)
	_overlay_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	_time = _label(Vector2(0, 16), 34)
	_time.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_time.offset_left = -220
	_time.offset_right = -24
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_night = _label(Vector2(0, 58), 18)
	_night.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_night.offset_left = -320
	_night.offset_right = -24
	_night.offset_top = 58
	_night.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_night.text = "Night %d — %s" % [Net.night, map_name]

	_power = _label(Vector2(24, 0), 20)
	_power.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_power.offset_left = 24
	_power.offset_top = -70
	_power.offset_right = 400

	_walkie = _label(Vector2.ZERO, 18)
	_walkie.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_walkie.offset_left = 24
	_walkie.offset_top = -150
	_walkie.offset_right = 300
	_walkie_bar = ProgressBar.new()
	_walkie_bar.show_percentage = false
	_walkie_bar.max_value = 1.0
	_walkie_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_walkie_bar.offset_left = 24
	_walkie_bar.offset_top = -122
	_walkie_bar.offset_right = 204
	_walkie_bar.offset_bottom = -110
	_walkie_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_walkie_bar)
	_tx = _label(Vector2.ZERO, 18)
	_tx.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_tx.offset_left = 214
	_tx.offset_top = -128
	_tx.offset_right = 340
	_tx.modulate = Color(1, 0.3, 0.3)

	_team = _label(Vector2(24, 16), 16)

	var hint := _label(Vector2.ZERO, 13)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.offset_left = -1000
	hint.offset_top = -30
	hint.offset_right = -24
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.modulate = Color(1, 1, 1, 0.5)
	hint.text = "Mouse: look · Click: door/buttons · Space: cameras · F/right-click: light · Hold V: talk · Wheel: walkie volume · Middle-click: walkie on/off"

	_door_panel = HBoxContainer.new()
	_door_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_door_panel.offset_left = -300
	_door_panel.offset_right = 300
	_door_panel.offset_top = -120
	_door_panel.offset_bottom = -76
	_door_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	_door_panel.add_theme_constant_override("separation", 14)
	_door_panel.visible = false
	add_child(_door_panel)
	var tip := Label.new()
	tip.text = "Click the door: close / open"
	tip.add_theme_color_override("font_shadow_color", Color.BLACK)
	_door_panel.add_child(tip)
	var flash_btn := Button.new()
	flash_btn.text = "FLASHLIGHT (hold F)"
	flash_btn.focus_mode = Control.FOCUS_NONE
	flash_btn.button_down.connect(func() -> void: flash_button_held = true)
	flash_btn.button_up.connect(func() -> void: flash_button_held = false)
	_door_panel.add_child(flash_btn)
	var back_btn := Button.new()
	back_btn.text = "BACK (S)"
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.pressed.connect(func() -> void: back_pressed.emit())
	_door_panel.add_child(back_btn)

	_message = _label(Vector2.ZERO, 40)
	_message.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_message.offset_left = -400
	_message.offset_right = 400
	_message.offset_top = 90
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	Walkie.volume_changed.connect(_on_walkie)
	Walkie.local_talking.connect(func(on: bool) -> void: _tx.text = "TALKING" if on else "")
	Walkie.peer_talking.connect(func(_id: int, _on: bool) -> void: _refresh_team())
	Net.players_changed.connect(_refresh_team)
	Net.player_status_changed.connect(_on_status)
	_on_walkie(Walkie.volume, Walkie.powered)
	_refresh_team()
	set_power(100.0, 1)


func set_power(percent: float, usage: int) -> void:
	_power.text = "Power left: %d%%\nUsage: %s" % [ceili(percent), "█".repeat(usage)]


func show_door_panel(on: bool) -> void:
	_door_panel.visible = on
	if not on:
		flash_button_held = false


func show_message(text: String, seconds := 3.0) -> void:
	_message.text = text
	_msg_time = seconds


func flash(color: Color) -> void:
	_flash.color = color


func show_overlay(text: String, color := Color(0, 0, 0, 0.85)) -> void:
	_overlay.color = color
	_overlay_label.text = text


func _process(delta: float) -> void:
	_time.text = NightClock.get_time_string()
	if _msg_time > 0.0:
		_msg_time -= delta
		_message.modulate.a = clampf(_msg_time, 0.0, 1.0)
	_flash.color.a = maxf(0.0, _flash.color.a - delta * 1.5)


func _on_walkie(volume: float, powered: bool) -> void:
	_walkie.text = "WALKIE  %s" % ("%d%%" % roundi(volume * 100) if powered else "OFF")
	_walkie_bar.value = volume if powered else 0.0
	_walkie_bar.modulate = Color.WHITE if powered else Color(1, 1, 1, 0.3)


func _on_status(peer_id: int, status: String) -> void:
	if peer_id != Net.local_id() and status in ["dead", "disconnected"]:
		show_message("%s went silent..." % Net.get_player_name(peer_id), 4.0)
	_refresh_team()


func _refresh_team() -> void:
	var lines := PackedStringArray()
	for id in Net.players:
		if id == Net.local_id():
			continue
		var p: Dictionary = Net.players[id]
		var talk := "  ((talking))" if Walkie.is_peer_talking(id) else ""
		lines.append("Map %d  %s  [%s]%s" % [int(p["slot"]) + 1, p["name"], p["status"], talk])
	_team.text = "\n".join(lines)


func _label(pos: Vector2, font_size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_shadow_color", Color.BLACK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r
