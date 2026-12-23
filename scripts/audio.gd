extends Node
## Synthesised sound effects and the adaptive score (see score.gd). No audio files needed.

const RATE := 22050.0

var music_on := true
var alarm := false
var _sfx := {}
var _players: Array[AudioStreamPlayer] = []

# adaptive score: one looping player per piece, crossfaded by mood
const MUSIC := ["day", "tense", "battle"]
const AMBIENCE := ["wind", "birds", "crickets"]
var mood := "day"           # set by the game: day, tense or battle
var night := 0.0            # 0 day .. 1 night (birds give way to crickets)
var in_menu := true         # the menu gets the calm piece and quieter ambience
var _tracks := {}           # name -> AudioStreamPlayer
var _gain := {}             # name -> current linear gain
var _render_task := -1
var _rendered := {}         # name -> AudioStreamWAV, filled by the worker
var _started := false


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
		# each unit sounds like itself: layered voices [wave, seconds, volume, freq, slide, delay, cutoff]
		"clang": _layers([["square", 0.18, 0.18, 1320, 0.97], ["tri", 0.25, 0.22, 1980, 0.99], ["noise", 0.05, 0.3, 0, 1.0, 0.0, 0.5]]),
		"hammer": _layers([["tri", 0.22, 0.45, 110, 0.6], ["noise", 0.12, 0.35, 0, 1.0, 0.0, 0.12], ["square", 0.1, 0.08, 660, 0.9]]),
		"greatsword": _layers([["square", 0.26, 0.16, 760, 0.96], ["tri", 0.35, 0.3, 150, 0.6], ["noise", 0.14, 0.32, 0, 1.0, 0.0, 0.25]]),
		"crossbow": _layers([["tri", 0.1, 0.45, 260, 0.5], ["noise", 0.06, 0.35, 0, 1.0, 0.0, 0.5], ["square", 0.05, 0.1, 900, 0.8, 0.05]]),
		"bow": _layers([["tri", 0.16, 0.4, 520, 0.55], ["noise", 0.14, 0.18, 0, 1.0, 0.02, 0.35]]),
		"fireball": _layers([["noise", 0.4, 0.35, 0, 1.0, 0.0, 0.08], ["saw", 0.3, 0.12, 180, 0.5], ["noise", 0.1, 0.15, 0, 1.0, 0.0, 0.6]]),
		"growl": _layers([["saw", 0.22, 0.22, 95, 0.75], ["saw", 0.22, 0.14, 101, 0.7], ["noise", 0.18, 0.12, 0, 1.0, 0.0, 0.06]]),
		"chitter": _layers([["square", 0.04, 0.12, 1700, 1.2], ["square", 0.04, 0.12, 1500, 1.2, 0.06], ["square", 0.04, 0.1, 1800, 1.1, 0.12]]),
		"smash": _layers([["saw", 0.4, 0.35, 62, 0.6], ["noise", 0.3, 0.45, 0, 1.0, 0.0, 0.05], ["tri", 0.3, 0.3, 48, 0.8]]),
		"squelch": _layers([["noise", 0.18, 0.3, 0, 1.0, 0.0, 0.04], ["saw", 0.15, 0.12, 160, 0.4]]),
		# order barks: a short motif per troop type when you command them
		"bark_swordsman": _layers([["square", 0.09, 0.09, 392, 1.0], ["square", 0.14, 0.09, 523, 1.0, 0.09]]),
		"bark_archer": _layers([["tri", 0.08, 0.25, 784, 1.0], ["tri", 0.16, 0.22, 988, 1.02, 0.08]]),
		"bark_paladin": _layers([["saw", 0.18, 0.1, 196, 1.0], ["saw", 0.24, 0.1, 262, 1.0, 0.16], ["tri", 0.4, 0.15, 131, 1.0]]),
		"bark_vanguard": _layers([["saw", 0.16, 0.12, 131, 1.0], ["saw", 0.16, 0.12, 165, 1.0, 0.13], ["saw", 0.36, 0.13, 196, 1.0, 0.26]]),
		"bark_arbalester": _layers([["tri", 0.08, 0.24, 587, 1.0], ["square", 0.05, 0.08, 1175, 1.0, 0.1], ["tri", 0.18, 0.22, 740, 1.0, 0.13]]),
		"bark_mage": _layers([["tri", 0.25, 0.18, 880, 1.5], ["tri", 0.25, 0.14, 1320, 1.5, 0.05], ["noise", 0.2, 0.05, 0, 1.0, 0.0, 0.7]]),
		"bark_cleric": _layers([["tri", 0.3, 0.22, 1047, 1.0], ["tri", 0.35, 0.16, 1568, 1.0, 0.1]]),
		"bark_warden": _layers([["saw", 0.35, 0.14, 98, 1.0], ["saw", 0.35, 0.1, 147, 1.0], ["tri", 0.5, 0.2, 196, 1.0, 0.15]]),
	}
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8
		add_child(p)
		_players.append(p)
	for n in MUSIC + AMBIENCE:
		var pl := AudioStreamPlayer.new()
		pl.volume_db = -80.0
		add_child(pl)
		_tracks[n] = pl
		_gain[n] = 0.0
	_render_task = WorkerThreadPool.add_task(_render_all)


## Builds every loop, or loads it from the cache written on an earlier run.
func _render_all() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://score"))
	for n in MUSIC + AMBIENCE:
		var path := "user://score/%s_v%d.wav" % [n, Score.VERSION]
		var w: AudioStreamWAV = null
		if FileAccess.file_exists(path):
			w = AudioStreamWAV.load_from_file(path)
		if w == null or w.data.is_empty():
			w = Score.to_wav(Score.render(n))
			w.save_to_wav(path)
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = w.data.size() / 2
		_rendered[n] = w


func start_music() -> void:
	_started = true


func toggle_music() -> bool:
	music_on = not music_on
	return music_on


func _exit_tree() -> void:
	if _render_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_render_task)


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


## Layered voices mixed together (unlike _make, which plays its parts one after another).
## A voice: [wave, seconds, volume, freq, slide, delay, cutoff]; cutoff (0..1) smooths noise
## into a rumble (low) or a hiss (high).
func _layers(voices: Array) -> AudioStreamWAV:
	var total := 0
	for v in voices:
		total = maxi(total, int((v[1] + (v[5] if v.size() > 5 else 0.0)) * RATE))
	var buf := PackedFloat32Array()
	buf.resize(total)
	var rng := RandomNumberGenerator.new()
	rng.seed = voices.size() * 7919 + total
	for v in voices:
		var n := int(v[1] * RATE)
		var start := int((v[5] if v.size() > 5 else 0.0) * RATE)
		var slide: float = v[4] if v.size() > 4 else 1.0
		var cut: float = v[6] if v.size() > 6 else 1.0
		var ph := 0.0
		var lp := 0.0
		for i in n:
			var f: float = v[3] * (1.0 + (slide - 1.0) * i / n)
			ph = fmod(ph + f / RATE, 1.0)
			var x := 0.0
			match v[0]:
				"square": x = 1.0 if ph < 0.5 else -1.0
				"saw": x = ph * 2.0 - 1.0
				"tri": x = 4.0 * absf(ph - 0.5) - 1.0
				"noise": x = rng.randf() * 2.0 - 1.0
			lp += (x - lp) * cut
			var env := minf(1.0, i / (RATE * 0.004)) * pow(0.001, float(i) / n)   # tiny attack, exponential decay
			buf[start + i] += lp * v[2] * env
	var data := PackedByteArray()
	data.resize(total)
	for i in total:
		data[i] = int(clampf(buf[i], -1, 1) * 127) & 0xFF
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_8_BITS
	st.mix_rate = int(RATE)
	st.data = data
	return st


func _process(dt: float) -> void:
	if _render_task >= 0:
		if not WorkerThreadPool.is_task_completed(_render_task):
			return
		WorkerThreadPool.wait_for_task_completion(_render_task)
		_render_task = -1
		for n in _rendered:
			_tracks[n].stream = _rendered[n]
			_tracks[n].play()
	var want := {}
	for n in MUSIC:
		var on: bool = music_on and _started and n == ("day" if in_menu else mood)
		want[n] = 0.55 if on else 0.0
	var amb := 0.35 if in_menu else 1.0
	want["wind"] = 0.32 * amb
	want["birds"] = 0.4 * (1.0 - night) * amb
	want["crickets"] = 0.3 * night * amb
	for n in want:
		var rate := 0.35 if n in MUSIC else 0.5   # crossfades over a couple of seconds
		_gain[n] = move_toward(_gain[n], want[n], dt * rate)
		_tracks[n].volume_db = linear_to_db(maxf(_gain[n], 0.0001))
