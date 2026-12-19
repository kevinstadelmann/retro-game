class_name Score
extends RefCounted
## The adaptive score and ambience, synthesised offline into looping WAVs (on a worker thread,
## cached in user:// after the first run). Three original pieces in D minor share one
## progression family so they can crossfade: a calm "day" piece, a tense "night" piece for an
## approaching horde, and a driving "battle" piece. Ambience loops: wind, birdsong, crickets.

const RATE := 22050
const VERSION := 1

# MIDI note helpers
static func hz(n: float) -> float:
	return 440.0 * pow(2.0, (n - 69.0) / 12.0)


## Renders one piece or ambience loop by name into a mono float buffer.
static func render(name: String) -> PackedFloat32Array:
	match name:
		"day": return _day()
		"tense": return _tense()
		"battle": return _battle()
		"wind": return _wind()
		"birds": return _birds()
		"crickets": return _crickets()
	return PackedFloat32Array()


static func to_wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	var peak := 0.001
	for v in buf:
		peak = maxf(peak, absf(v))
	var g := minf(1.0, 0.9 / peak)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = buf.size()
	return w


# ---------------------------------------------------------------- instruments

## A note: wave "sine", "tri", "saw", "square", "pad" (two detuned saws, softened), "pluck"
## (bright attack, fast decay). Envelope: attack, then exponential-ish release over the length.
static func note(buf: PackedFloat32Array, t0: float, dur: float, n: float, wave: String, vol: float,
		attack := 0.005, cutoff := 1.0, release := 0.2) -> void:
	var f := hz(n)
	var i0 := int(t0 * RATE)
	var len := int((dur + release) * RATE)
	var ph := 0.0
	var ph2 := 0.37
	var lp := 0.0
	var size := buf.size()
	for i in len:
		var t := float(i) / RATE
		var env := minf(1.0, t / maxf(attack, 0.0005))
		if t > dur:
			env *= maxf(0.0, 1.0 - (t - dur) / release)
		var x := 0.0
		ph = fmod(ph + f / RATE, 1.0)
		match wave:
			"sine": x = sin(ph * TAU)
			"tri": x = 4.0 * absf(ph - 0.5) - 1.0
			"saw": x = ph * 2.0 - 1.0
			"square": x = 1.0 if ph < 0.5 else -1.0
			"pad":
				ph2 = fmod(ph2 + f * 1.006 / RATE, 1.0)
				x = (ph * 2.0 - 1.0) * 0.5 + (ph2 * 2.0 - 1.0) * 0.5
			"pluck":
				x = (4.0 * absf(ph - 0.5) - 1.0) * 0.7 + sin(ph * TAU * 2.0) * 0.3
				env *= exp(-t * 5.0)
		lp += (x - lp) * cutoff
		var k := (i0 + i) % size   # wrap so loops join seamlessly
		buf[k] += lp * vol * env


static func chord(buf: PackedFloat32Array, t0: float, dur: float, notes: Array, wave: String, vol: float,
		attack := 0.3, cutoff := 0.08, release := 0.6) -> void:
	for n in notes:
		note(buf, t0, dur, n, wave, vol / notes.size(), attack, cutoff, release)


static func kick(buf: PackedFloat32Array, t0: float, vol: float) -> void:
	var i0 := int(t0 * RATE)
	var ph := 0.0
	for i in int(0.32 * RATE):
		var t := float(i) / RATE
		var f := 48.0 + 110.0 * exp(-t * 28.0)
		ph += f / RATE
		buf[(i0 + i) % buf.size()] += sin(ph * TAU) * vol * exp(-t * 9.0)


static func snare(buf: PackedFloat32Array, t0: float, vol: float, rng: RandomNumberGenerator) -> void:
	var i0 := int(t0 * RATE)
	var lp := 0.0
	for i in int(0.22 * RATE):
		var t := float(i) / RATE
		var nz := rng.randf() * 2.0 - 1.0
		lp += (nz - lp) * 0.45
		var body := sin(t * 190.0 * TAU) * exp(-t * 30.0) * 0.5
		buf[(i0 + i) % buf.size()] += (lp * exp(-t * 16.0) + body) * vol


static func tom(buf: PackedFloat32Array, t0: float, n: float, vol: float) -> void:
	var i0 := int(t0 * RATE)
	var ph := 0.0
	for i in int(0.4 * RATE):
		var t := float(i) / RATE
		ph += hz(n) * (1.0 + 0.6 * exp(-t * 20.0)) / RATE
		buf[(i0 + i) % buf.size()] += sin(ph * TAU) * vol * exp(-t * 7.0)


static func _buf(bars: int, bpm: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(bars * 4 * 60.0 / bpm * RATE))
	return b


# ---------------------------------------------------------------- the pieces
# chords as MIDI notes; D minor family
const DM := [50, 53, 57]
const BB := [46, 50, 53]
const F := [45, 48, 53]
const C := [48, 52, 55]
const A := [45, 49, 52]
const GM := [43, 46, 50]


## Day: unhurried, warm pads, a plucked arpeggio, a low bass and a sparse wandering tune.
static func _day() -> PackedFloat32Array:
	var bpm := 78.0
	var beat := 60.0 / bpm
	var buf := _buf(16, bpm)
	var prog := [DM, BB, F, C, DM, GM, BB, A]
	var tune := [74, -1, 72, 69, -1, -1, 70, -1, 69, -1, 65, -1, 67, -1, -1, -1,
		72, -1, 74, 72, 69, -1, -1, -1, 67, -1, 69, 70, 69, -1, -1, -1,
		74, -1, 77, -1, 76, 74, 72, -1, 70, -1, 69, -1, 67, -1, 65, -1,
		67, -1, 69, -1, 70, -1, 72, 70, 69, -1, -1, -1, -1, -1, -1, -1]
	for bar in 16:
		var ch: Array = prog[bar % 8]
		var t := bar * 4 * beat
		chord(buf, t, 4 * beat, ch.map(func(x): return x + 12), "pad", 0.22, 0.6, 0.05, 1.2)
		note(buf, t, 3.5 * beat, ch[0] - 12, "tri", 0.22, 0.02, 0.3, 0.4)
		for k in 8:   # plucked arpeggio, up and back down
			var idx: int = [0, 1, 2, 1, 0, 1, 2, 1][k]
			var nn: float = ch[idx] + 12 + (12 if k == 2 or k == 6 else 0)
			note(buf, t + k * beat * 0.5, beat * 0.5, nn, "pluck", 0.11, 0.003, 0.5, 0.25)
		if bar >= 8:   # the tune enters the second time round
			for k in 4:
				var m: int = tune[((bar - 8) * 4 + k) % tune.size()]
				if m > 0:
					note(buf, t + k * beat, beat * 0.95, m, "tri", 0.1, 0.03, 0.25, 0.35)
	return buf


## Night: a low drone, a heartbeat, a slow ticking pulse and uneasy suspended chords.
static func _tense() -> PackedFloat32Array:
	var bpm := 92.0
	var beat := 60.0 / bpm
	var buf := _buf(8, bpm)
	var prog := [DM, DM, BB, A, DM, GM, BB, A]
	for bar in 8:
		var ch: Array = prog[bar]
		var t := bar * 4 * beat
		note(buf, t, 4 * beat, 38, "pad", 0.2, 0.4, 0.03, 0.8)   # D drone
		chord(buf, t, 4 * beat, [ch[0] + 12, ch[2] + 12, ch[0] + 19], "pad", 0.16, 1.0, 0.04, 1.0)
		kick(buf, t, 0.45)                  # heartbeat: lub-dub
		kick(buf, t + beat * 0.45, 0.3)
		kick(buf, t + beat * 2.0, 0.45)
		kick(buf, t + beat * 2.45, 0.3)
		for k in 8:                         # ticking pulse
			note(buf, t + k * beat * 0.5, 0.05, 86 if k % 2 == 0 else 81, "sine", 0.03, 0.001, 1.0, 0.05)
		if bar % 2 == 1:                    # a falling sigh at the end of each phrase
			note(buf, t + 2 * beat, 2 * beat, ch[2] + 24, "tri", 0.07, 0.2, 0.2, 0.6)
			note(buf, t + 3 * beat, beat, ch[1] + 24, "tri", 0.06, 0.1, 0.2, 0.5)
	return buf


## Battle: driving drums, an eighth-note bass, brass-like stabs and a rising war tune.
static func _battle() -> PackedFloat32Array:
	var bpm := 134.0
	var beat := 60.0 / bpm
	var buf := _buf(8, bpm)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var prog := [DM, C, BB, A, DM, C, GM, A]
	var tune := [62, 62, 65, 67, 69, -1, 67, 65, 64, -1, 62, 64, 65, -1, 64, 61,
		62, 62, 65, 67, 69, -1, 72, 70, 69, -1, 67, 65, 64, -1, 61, -1]
	for bar in 8:
		var ch: Array = prog[bar]
		var t := bar * 4 * beat
		for k in 8:   # bass eighths
			note(buf, t + k * beat * 0.5, beat * 0.42, ch[0] - 12, "saw", 0.16, 0.003, 0.18, 0.05)
		chord(buf, t, beat * 0.6, ch.map(func(x): return x + 12), "saw", 0.3, 0.01, 0.12, 0.25)          # stab on 1
		chord(buf, t + beat * 2.5, beat * 0.4, ch.map(func(x): return x + 12), "saw", 0.22, 0.01, 0.12, 0.2)
		for k in 4:
			kick(buf, t + k * beat, 0.6)
			if k % 2 == 1:
				snare(buf, t + k * beat, 0.35, rng)
			note(buf, t + k * beat + beat * 0.5, 0.03, 96, "square", 0.02, 0.001, 0.6, 0.02)   # hat
		if bar % 4 == 3:   # tom fill into the next phrase
			tom(buf, t + 3 * beat, 45, 0.4)
			tom(buf, t + 3.25 * beat, 43, 0.4)
			tom(buf, t + 3.5 * beat, 40, 0.45)
			tom(buf, t + 3.75 * beat, 38, 0.45)
		for k in 4:
			var m: int = tune[(bar * 4 + k) % tune.size()]
			if m > 0:
				note(buf, t + k * beat, beat * 0.9, m + 12, "square", 0.05, 0.01, 0.2, 0.1)
				note(buf, t + k * beat, beat * 0.9, m, "saw", 0.06, 0.02, 0.15, 0.1)
	return buf


## Wind: slowly breathing filtered noise.
static func _wind() -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(RATE * 12)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lp := 0.0
	var lp2 := 0.0
	for i in buf.size():
		var t := float(i) / buf.size()
		var gust := 0.55 + 0.45 * sin(t * TAU * 2.0) * sin(t * TAU * 3.0 + 1.0)
		var nz := rng.randf() * 2.0 - 1.0
		lp += (nz - lp) * (0.015 + 0.02 * gust)
		lp2 += (lp - lp2) * 0.2
		buf[i] = lp2 * gust * 4.0
	# fade the seam
	var fade := RATE / 4
	for i in fade:
		var a := float(i) / fade
		buf[i] = buf[i] * a + buf[buf.size() - fade + i] * (1.0 - a)
	return buf


## Birdsong: a few short chirps and trills scattered over a long loop.
static func _birds() -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(RATE * 16)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 14:
		var t0 := rng.randf() * 15.0
		var base := rng.randf_range(2400.0, 4200.0)
		var notes := rng.randi_range(2, 5)
		for j in notes:
			var i0 := int((t0 + j * 0.09) * RATE)
			var ph := 0.0
			for i in int(0.07 * RATE):
				var t := float(i) / RATE
				var f := base * (1.0 + 0.25 * sin(t * 60.0)) * (1.0 + j * 0.04)
				ph += f / RATE
				buf[(i0 + i) % buf.size()] += sin(ph * TAU) * 0.12 * sin(PI * t / 0.07)
	return buf


## Crickets: pulsing high chirps in two voices.
static func _crickets() -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(RATE * 8)
	for voice in 2:
		var f := 4300.0 + voice * 380.0
		var period := 0.62 + voice * 0.17
		var t0 := voice * 0.21
		while t0 < 8.0:
			for p in 3:
				var i0 := int((t0 + p * 0.045) * RATE)
				for i in int(0.03 * RATE):
					var t := float(i) / RATE
					buf[(i0 + i) % buf.size()] += sin(t * f * TAU) * 0.08 * sin(PI * t / 0.03)
			t0 += period
	return buf
