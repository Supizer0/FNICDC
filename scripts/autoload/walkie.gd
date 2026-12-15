extends Node
## In-game walkie-talkie: push-to-talk voice between all connected players.
##
## Mic audio is captured from the "WalkieMic" bus, downsampled to 16 kHz mono
## 16-bit PCM and sent to the other peers over an unreliable channel. Incoming
## voice plays through the "WalkieRx" bus, which band-passes and distorts it
## so it sounds like a radio. The mouse wheel sets the volume; scrolling down
## to 0 (or middle-clicking) switches the walkie off: you then hear nothing
## and cannot transmit.

signal volume_changed(volume: float, powered: bool)
signal local_talking(talking: bool)
signal peer_talking(peer_id: int, talking: bool)

const VOICE_RATE := 16000
const VOLUME_STEP := 0.1
const MIC_GAIN := 1.6
const MAX_PACKET_SAMPLES := 512
const MIC_BUS := "WalkieMic"
const RX_BUS := "WalkieRx"

var volume := 0.7
var powered := true
var transmitting := false
## Voice only flows while a night is being played.
var in_game := false

var _capture: AudioEffectCapture
var _mic_player: AudioStreamPlayer
var _rx_players: Dictionary = {} # peer_id -> AudioStreamPlayer
var _talking: Dictionary = {}    # peer_id -> seconds since last packet
var _resample_pos := 0.0
var _squelch: AudioStreamPlayer
var _knob: AudioStreamPlayer


func _ready() -> void:
	_setup_buses()
	_setup_mic()
	_squelch = AudioStreamPlayer.new()
	_squelch.stream = AudioGen.squelch()
	_squelch.bus = RX_BUS
	add_child(_squelch)
	_knob = AudioStreamPlayer.new()
	_knob.stream = AudioGen.click()
	_knob.volume_db = -6.0
	add_child(_knob)
	multiplayer.peer_disconnected.connect(_drop_peer)
	_apply_volume()


# --- Controls ----------------------------------------------------------------

func step_volume(direction: int) -> void:
	if not powered:
		if direction > 0:
			powered = true
			volume = VOLUME_STEP
			_knob.play()
	else:
		volume = clampf(snappedf(volume + direction * VOLUME_STEP, VOLUME_STEP), 0.0, 1.0)
		if volume <= 0.0:
			powered = false
			_knob.play()
			set_transmitting(false)
	_apply_volume()


func toggle_power() -> void:
	powered = not powered
	if powered and volume <= 0.0:
		volume = VOLUME_STEP
	if not powered:
		set_transmitting(false)
	_knob.play()
	_apply_volume()


func set_transmitting(on: bool) -> void:
	on = on and powered and in_game
	if on == transmitting:
		return
	transmitting = on
	if _capture:
		_capture.clear_buffer()
	_resample_pos = 0.0
	local_talking.emit(on)
	if Net.is_online():
		_remote_talking.rpc(on)


func set_in_game(value: bool) -> void:
	in_game = value
	if not value:
		set_transmitting(false)


# --- Setup -------------------------------------------------------------------

func _setup_buses() -> void:
	var mic := _ensure_bus(MIC_BUS)
	AudioServer.set_bus_mute(mic, true) # never play your own mic back
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.5
	AudioServer.add_bus_effect(mic, _capture)

	var rx := _ensure_bus(RX_BUS)
	var hp := AudioEffectHighPassFilter.new()
	hp.cutoff_hz = 350.0
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 3200.0
	var dist := AudioEffectDistortion.new()
	dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
	dist.drive = 0.35
	dist.post_gain = -4.0
	for fx: AudioEffect in [hp, lp, dist]:
		AudioServer.add_bus_effect(rx, fx)


func _ensure_bus(bus_name: String) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")
	return idx


func _setup_mic() -> void:
	if not ProjectSettings.get_setting("audio/driver/enable_input", false):
		push_warning("Walkie: audio input is disabled in Project Settings; you can hear but not talk.")
		return
	_mic_player = AudioStreamPlayer.new()
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = MIC_BUS
	add_child(_mic_player)
	_mic_player.play()


func _apply_volume() -> void:
	var rx := AudioServer.get_bus_index(RX_BUS)
	AudioServer.set_bus_mute(rx, not powered or volume <= 0.0)
	AudioServer.set_bus_volume_db(rx, linear_to_db(maxf(volume, 0.001)))
	volume_changed.emit(volume, powered)


# --- Sending -------------------------------------------------------------------

func _process(delta: float) -> void:
	_update_talk_timeouts(delta)
	if _capture == null:
		return
	var available := _capture.get_frames_available()
	if available <= 0:
		return
	var frames := _capture.get_buffer(available)
	if not transmitting or not Net.is_online():
		return
	var pcm := _downsample(frames)
	var count := pcm.size() / 2
	var offset := 0
	while offset < count:
		var n := mini(MAX_PACKET_SAMPLES, count - offset)
		_receive_voice.rpc(pcm.slice(offset * 2, (offset + n) * 2))
		offset += n


func _downsample(frames: PackedVector2Array) -> PackedByteArray:
	var ratio := AudioServer.get_mix_rate() / float(VOICE_RATE)
	var out := PackedByteArray()
	out.resize((int(frames.size() / ratio) + 2) * 2)
	var n := 0
	var pos := _resample_pos
	while pos < frames.size():
		var f := frames[int(pos)]
		var s := clampf((f.x + f.y) * 0.5 * MIC_GAIN, -1.0, 1.0)
		out.encode_s16(n * 2, int(s * 32767.0))
		n += 1
		pos += ratio
	_resample_pos = pos - frames.size()
	out.resize(n * 2)
	return out


# --- Receiving -------------------------------------------------------------------

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _receive_voice(pcm: PackedByteArray) -> void:
	var id := multiplayer.get_remote_sender_id()
	_mark_talking(id)
	if not powered or not in_game:
		return
	var player := _rx_player(id)
	var playback := player.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null:
		return
	var n := pcm.size() / 2
	if not playback.can_push_buffer(n):
		return # receiver is behind; drop rather than build up latency
	var frames := PackedVector2Array()
	frames.resize(n)
	for i in n:
		var s := pcm.decode_s16(i * 2) / 32768.0
		frames[i] = Vector2(s, s)
	playback.push_buffer(frames)


@rpc("any_peer", "reliable")
func _remote_talking(on: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if on:
		_mark_talking(id)
	else:
		_talking.erase(id)
		peer_talking.emit(id, false)
	if powered and in_game:
		_squelch.play()


func _mark_talking(id: int) -> void:
	if not _talking.has(id):
		peer_talking.emit(id, true)
	_talking[id] = 0.0


func _update_talk_timeouts(delta: float) -> void:
	for id in _talking.keys():
		_talking[id] += delta
		if _talking[id] > 0.6:
			_talking.erase(id)
			peer_talking.emit(id, false)


func is_peer_talking(id: int) -> bool:
	return _talking.has(id)


func _rx_player(id: int) -> AudioStreamPlayer:
	if _rx_players.has(id):
		return _rx_players[id]
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = VOICE_RATE
	gen.buffer_length = 0.4
	var p := AudioStreamPlayer.new()
	p.stream = gen
	p.bus = RX_BUS
	add_child(p)
	p.play()
	_rx_players[id] = p
	return p


func _drop_peer(id: int) -> void:
	_talking.erase(id)
	if _rx_players.has(id):
		_rx_players[id].queue_free()
		_rx_players.erase(id)
