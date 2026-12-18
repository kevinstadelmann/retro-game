extends Node
## Synthesised chiptune music and sound effects. No audio files needed.

const RATE := 22050.0

var music_on := true
var alarm := false
var _sfx := {}
var _players: Array[AudioStreamPlayer] = []
var _music: AudioStreamPlayer
var _gen: AudioStreamGeneratorPlayback
var _sample := 0
var _phase := [0.0, 0.0, 0.0]
var _noise_seed := 1

# An original 8-bar loop in D minor: pulsing bass, arpeggiated square, sparse lead.
const PROG := [[50, 53, 57], [46, 50, 53], [48, 52, 55], [45, 49, 52], [50, 53, 57], [43, 46, 50], [45, 48, 52], [45, 49, 52]]
const LEAD := [74, 0, 72, 74, 77, 0, 76, 0, 70, 0, 69, 70, 72, 0, 0, 0, 72, 0, 74, 72, 71, 0, 67, 0, 69, 0, 0, 0, 73, 0, 76, 0,
	74, 0, 77, 0, 81, 0, 79, 77, 79, 0, 77, 74, 70, 0, 0, 0, 72, 0, 69, 72, 76, 0, 74, 72, 73, 0, 0, 0, 0, 0, 0, 0]
const BPM := 112.0


func _ready() -> void:
	_sfx = {
		"shot": _make([["noise", 0.05, 0.25, 0]]),
		"bite": _make([["saw", 0.08, 0.25, 140, 0.5]]),
		"slash": _make([["noise", 0.06, 0.3, 0]]),
		"click": _make([["square", 0.05, 0.25, 880]]),
		"build": _make([["square", 0.08, 0.35, 330], ["square", 0.12, 0.35, 495]]),
		"no": _make([["square", 0.15, 0.3, 160, 0.7]]),
		"die": _make([["tri", 0.4, 0.5, 300, 0.3]]),
		"crash": _make([["noise", 0.4, 0.6, 0], ["saw", 0.01, 0.0, 90]]),
		"horn": _make([["saw", 1.2, 0.35, 110, 1.02]]),
		"fire": _make([["saw", 0.25, 0.3, 220, 0.4]]),
		"heal": _make([["tri", 0.12, 0.35, 660, 1.5], ["tri", 0.15, 0.3, 990]]),
	}
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8
		add_child(p)
		_players.append(p)
	_music = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.25
	_music.stream = gen
	_music.volume_db = -10
	add_child(_music)


func start_music() -> void:
	if not _music.playing:
		_music.play()
		_gen = _music.get_stream_playback()


func toggle_music() -> bool:
	music_on = not music_on
	return music_on


func play(name: String) -> void:
	if not _sfx.has(name):
		return
	for p in _players:
		if not p.playing:
			p.stream = _sfx[name]
			p.play()
			return


## Builds a short AudioStreamWAV from a list of segments: [wave, seconds, volume, freq, slide].
func _make(parts: Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	for part in parts:
		var n := int(part[1] * RATE)
		var ph := 0.0
		for i in n:
			var f: float = part[3] * (1.0 + (part[4] - 1.0) * i / n if part.size() > 4 else 1.0)
			ph = fmod(ph + f / RATE, 1.0)
			var v := 0.0
			match part[0]:
				"square": v = 1.0 if ph < 0.5 else -1.0
				"saw": v = ph * 2.0 - 1.0
				"tri": v = 4.0 * absf(ph - 0.5) - 1.0
				"noise": v = rng.randf() * 2.0 - 1.0
			v *= part[2] * pow(0.001, float(i) / n)  # exponential decay
			data.append(int(clampf(v, -1, 1) * 127) & 0xFF)
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = int(RATE)
	s.data = data
	return s


func _process(_dt: float) -> void:
	if _gen == null:
		return
	var step_len := int(RATE * 60.0 / BPM / 2.0)
	var frames := _gen.get_frames_available()
	for i in frames:
		var step := _sample / step_len
		var t_in := float(_sample % step_len) / step_len
		var bar := (step / 8) % 8
		var s := step % 8
		var ch: Array = PROG[bar]
		var v := 0.0
		if music_on:
			v += _osc(0, _hz(ch[0] - 12), "tri") * 0.28 * (1.0 - t_in * 0.4)
			v += _osc(1, _hz(ch[s % 3] + 12), "square") * 0.05 * maxf(0.0, 1.0 - t_in * 1.6)
			var l: int = LEAD[step % 64]
			if l == 0 and step % 64 > 0 and LEAD[(step - 1) % 64] != 0:
				l = LEAD[(step - 1) % 64]  # notes ring for two steps
			if l != 0 and step >= 64:
				v += _osc(2, _hz(l), "square") * 0.07
			if (s == 0 or s == 4) and t_in < 0.08:
				_noise_seed = (_noise_seed * 1103515245 + 12345) & 0x7fffffff
				v += (float(_noise_seed % 1000) / 500.0 - 1.0) * 0.08 * (1.0 - t_in / 0.08)
		_gen.push_frame(Vector2(v, v))
		_sample += 1


func _hz(note: int) -> float:
	return 440.0 * pow(2.0, (note - 69) / 12.0)


func _osc(i: int, f: float, wave: String) -> float:
	_phase[i] = fmod(_phase[i] + f / RATE, 1.0)
	var ph: float = _phase[i]
	if wave == "tri":
		return 4.0 * absf(ph - 0.5) - 1.0
	return 1.0 if ph < 0.5 else -1.0
