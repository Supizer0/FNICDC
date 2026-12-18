class_name AudioGen
extends RefCounted
## Procedurally generated placeholder sounds, so the project needs no audio
## files yet. Swap any of these for real recordings later.

const RATE := 22050


static func squelch() -> AudioStreamWAV:
	var n := int(RATE * 0.16)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / n
		s[i] = randf_range(-1.0, 1.0) * 0.5 * (1.0 - t) * (1.0 - t)
	return _wav(s)


static func click() -> AudioStreamWAV:
	var n := int(RATE * 0.03)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / n
		s[i] = (sin(i * 0.9) * 0.6 + randf_range(-0.3, 0.3)) * exp(-t * 8.0)
	return _wav(s)


static func thud() -> AudioStreamWAV:
	var n := int(RATE * 0.35)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = (sin(TAU * 55.0 * t) * 0.9 + randf_range(-0.2, 0.2)) * exp(-t * 14.0)
	return _wav(s)


## One heavy running footstep.
static func footstep() -> AudioStreamWAV:
	var n := int(RATE * 0.14)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = (sin(TAU * 80.0 * t) * 0.8 + randf_range(-0.45, 0.45)) * exp(-t * 38.0)
	return _wav(s)


## A fist hammering a door or window.
static func bang() -> AudioStreamWAV:
	var n := int(RATE * 0.9)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for hit in [0.0, 0.22, 0.44]:
			var u: float = t - hit
			if u >= 0.0:
				v += (sin(TAU * 62.0 * u) + randf_range(-0.5, 0.5) * exp(-u * 60.0)) * exp(-u * 16.0)
		s[i] = clampf(v, -1.0, 1.0)
	return _wav(s)


## A glass bottle set down on a table.
static func clink() -> AudioStreamWAV:
	var n := int(RATE * 0.5)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := (sin(TAU * 2350.0 * t) * 0.5 + sin(TAU * 3720.0 * t) * 0.3) * exp(-t * 9.0)
		var u := t - 0.07 # a second, softer touch
		if u > 0.0:
			v += sin(TAU * 2410.0 * u) * 0.3 * exp(-u * 12.0)
		v += randf_range(-0.3, 0.3) * exp(-t * 120.0) # the knock
		s[i] = clampf(v, -1.0, 1.0)
	return _wav(s)


## One slow snore (breath in rumbling, breath out), looping.
static func snore() -> AudioStreamWAV:
	var n := int(RATE * 3.2)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := 0.0
		if t < 1.3:
			env = sin(PI * t / 1.3) # rumble in
		elif t > 1.6 and t < 2.6:
			env = sin(PI * (t - 1.6) / 1.0) * 0.35 # breath out
		lp += (randf_range(-1.0, 1.0) - lp) * 0.08
		var rumble := 1.0 + 0.8 * sin(TAU * 32.0 * t) if t < 1.3 else 1.0
		s[i] = clampf(lp * env * rumble * 2.2, -1.0, 1.0)
	return _wav(s, true)


static func creak() -> AudioStreamWAV:
	var n := int(RATE * 0.7)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var freq := 180.0 + 90.0 * sin(t * 9.0) + randf_range(-15.0, 15.0)
		phase += freq / RATE
		var grain := 1.0 if fmod(phase * 3.0, 1.0) < 0.15 else 0.2
		s[i] = (fmod(phase, 1.0) * 2.0 - 1.0) * grain * 0.4 * sin(PI * t / 0.7)
	return _wav(s)


static func scream() -> AudioStreamWAV:
	var n := int(RATE * 1.6)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var freq := 900.0 + 500.0 * sin(t * 37.0) - t * 250.0
		phase += freq / RATE
		var saw := fmod(phase, 1.0) * 2.0 - 1.0
		s[i] = clampf((saw * 0.7 + randf_range(-0.6, 0.6)) * 1.4, -1.0, 1.0) * minf(1.0, (1.6 - t) * 3.0)
	return _wav(s)


static func hum() -> AudioStreamWAV:
	var n := RATE * 2
	var s := PackedFloat32Array()
	s.resize(n)
	var brown := 0.0
	for i in n:
		var t := float(i) / RATE
		brown = clampf(brown + randf_range(-0.02, 0.02), -0.5, 0.5) * 0.995
		s[i] = brown * 0.5 + sin(TAU * 60.0 * t) * 0.06 + sin(TAU * 120.0 * t) * 0.03
	return _wav(s, true)


static func _wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w
