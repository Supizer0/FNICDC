extends Node
## Registers the game's input actions at startup, so they can be rebound
## later (Project Settings > Input Map, or a future options menu).


func _ready() -> void:
	_key("push_to_talk", KEY_V)
	_key("toggle_monitor", KEY_SPACE)
	_key("menu", KEY_ESCAPE)
	_key("flashlight", KEY_F)
	_mouse("flashlight", MOUSE_BUTTON_RIGHT)
	_key("back", KEY_S)
	_mouse("interact", MOUSE_BUTTON_LEFT)
	_mouse("walkie_volume_up", MOUSE_BUTTON_WHEEL_UP)
	_mouse("walkie_volume_down", MOUSE_BUTTON_WHEEL_DOWN)
	_mouse("walkie_power", MOUSE_BUTTON_MIDDLE)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)


func _key(action: String, key: Key) -> void:
	_ensure(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


func _mouse(action: String, button: MouseButton) -> void:
	_ensure(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
