extends Control
## Main menu + lobby: host or join, pick a map slot, host starts the night.

var _name: LineEdit
var _address: LineEdit
var _port: SpinBox
var _status: Label
var _connect_box: VBoxContainer
var _lobby_box: VBoxContainer
var _players: Label
var _slot_buttons: Array[Button] = []
var _night: SpinBox
var _sph: SpinBox
var _start: Button
var _host_settings: HBoxContainer


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("0b0b0f")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(460, 0)
	root.add_theme_constant_override("separation", 10)
	center.add_child(root)

	var title := Label.new()
	title.text = "FNICDC"
	title.add_theme_font_size_override("font_size", 56)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)
	var sub := Label.new()
	sub.text = "Co-op night shift · up to 3 guards · one map each"
	sub.modulate = Color(1, 1, 1, 0.6)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	# --- connect ---
	_connect_box = VBoxContainer.new()
	root.add_child(_connect_box)
	_name = _field(_connect_box, "Your name", "Guard")
	_address = _field(_connect_box, "Host address (to join)", "127.0.0.1")
	_port = SpinBox.new()
	_port.min_value = 1024
	_port.max_value = 65535
	_port.value = Net.DEFAULT_PORT
	_port.prefix = "Port"
	_connect_box.add_child(_port)
	var row := HBoxContainer.new()
	_connect_box.add_child(row)
	_button(row, "Host", _on_host)
	_button(row, "Join", _on_join)

	# --- lobby ---
	_lobby_box = VBoxContainer.new()
	root.add_child(_lobby_box)
	_players = Label.new()
	_lobby_box.add_child(_players)
	var slots := HBoxContainer.new()
	_lobby_box.add_child(slots)
	for i in Net.MAX_PLAYERS:
		_slot_buttons.append(_button(slots, "Play Map %d" % (i + 1), Net.request_slot.bind(i)))
	_host_settings = HBoxContainer.new()
	_lobby_box.add_child(_host_settings)
	_night = SpinBox.new()
	_night.min_value = 1
	_night.max_value = 99
	_night.prefix = "Night"
	_night.value_changed.connect(_on_settings_changed)
	_host_settings.add_child(_night)
	_sph = SpinBox.new()
	_sph.min_value = 10
	_sph.max_value = 600
	_sph.suffix = "s / hour"
	_sph.value_changed.connect(_on_settings_changed)
	_host_settings.add_child(_sph)
	var lrow := HBoxContainer.new()
	_lobby_box.add_child(lrow)
	_start = _button(lrow, "Start Night", Net.start_night)
	_button(lrow, "Leave", func() -> void: Net.leave(); _set_status(""))

	_status = Label.new()
	_status.modulate = Color(1, 0.8, 0.5)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	root.add_child(_status)

	_name.text = Net.local_name
	Net.players_changed.connect(_refresh)
	Net.connection_succeeded.connect(func() -> void: _set_status("Connected."))
	Net.connection_failed.connect(func() -> void: _set_status("Could not connect."))
	Net.session_ended.connect(_set_status)
	_refresh()


func _on_host() -> void:
	var err := Net.host_game(_name.text, int(_port.value))
	_set_status("Hosting on port %d. Friends join with your IP address." % int(_port.value)
		if err == OK else "Could not host (error %d). Is the port in use?" % err)


func _on_join() -> void:
	var err := Net.join_game(_name.text, _address.text, int(_port.value))
	_set_status("Connecting..." if err == OK else "Could not start connection (error %d)." % err)


func _on_settings_changed(_v: float) -> void:
	Net.set_lobby_settings(int(_night.value), _sph.value)


func _refresh() -> void:
	var in_lobby := Net.is_online() or (Net.is_host() and not Net.players.is_empty())
	_connect_box.visible = not in_lobby
	_lobby_box.visible = in_lobby
	if not in_lobby:
		return
	var lines := PackedStringArray(["Guards:"])
	for slot in Net.MAX_PLAYERS:
		var who := "— empty —"
		for id in Net.players:
			if int(Net.players[id]["slot"]) == slot:
				who = str(Net.players[id]["name"]) + ("  (host)" if id == 1 else "") \
					+ ("  ← you" if id == Net.local_id() else "")
		lines.append("  Map %d:  %s" % [slot + 1, who])
	_players.text = "\n".join(lines)
	_host_settings.visible = Net.is_host()
	_start.visible = Net.is_host()
	_night.set_value_no_signal(Net.night)
	_sph.set_value_no_signal(Net.seconds_per_hour)
	if not Net.is_host():
		_set_status("Night %d · %d s per hour · waiting for the host to start." % [Net.night, int(Net.seconds_per_hour)])


func _set_status(text: String) -> void:
	_status.text = text


func _field(parent: Control, placeholder: String, value: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = value
	parent.add_child(e)
	return e


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
