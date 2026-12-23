extends Node
## Glue: builds the scene tree, owns the camera, turns input into orders, steps the simulation.

const T := Defs.T

var sim := Sim.new()
var world   # world3d.gd
var overlay2d
var cam := Camera3D.new()
var focus := Vector3.ZERO   # ground point the camera looks at
var cam_dist := 26.0        # zoom: distance from the camera to the focus
const CAM_PITCH := 56.0     # degrees down from the horizon
const CAM_MIN := 8.0
const CAM_MAX := 70.0
var hud
var audio
var night := 0.0            # 0 = golden day, 1 = horde night
var show_fps := false
var world_id := "vale"
var _ach_t := 2.0
var settings := {"fullscreen": false, "always_grid": false, "soft_shadows": true, "msaa": 1, "worlds_unlocked": 1, "records": {}, "difficulty": "normal", "achievements": {}, "best": {}}   # worlds open in WORLD_ORDER; winning one opens the next
const SETTINGS_PATH := "user://settings.cfg"
const SAVE_PATH := "user://run.save"
const AUTOSAVE_EVERY := 60.0   # seconds of play between autosaves
var _autosave_t := AUTOSAVE_EVERY

var started := false
var paused := false
var attack_cursor := false   # A pressed: the next left click is an attack-move
var _mpan := false          # mouse wheel held down: dragging the camera
var speed := 1
var placing := ""
var keep_placing := false
var gate_turn := -1   # -1: the gate turns to fit the wall under the mouse; 0/1: turned by hand (Tab)
var selected: Array = []
var _drag_start := Vector2.ZERO
var _drag_now := Vector2.ZERO
var _dragging := false
var _paint := false
var _double := false
const SIM_STEP := 1.0 / 30.0
var _sim_acc := 0.0
var sim_alpha := 1.0          # how far the screen is between the last two sim steps
var groups := {}
var _bark_t := 0
var _mood_t := 0.0             # control groups: digit -> Array of units/buildings
var _last_group := -1
var _last_group_t := 0


func _ready() -> void:
	world = load("res://scripts/world3d.gd").new()
	world.sim = sim
	world.main = self
	add_child(world)
	cam.fov = 40.0
	cam.far = 400.0
	world.add_child(cam)
	cam.current = true
	var ol := CanvasLayer.new()   # health bars and drag box, under the HUD
	ol.layer = 2
	add_child(ol)
	overlay2d = load("res://scripts/overlay2d.gd").new()
	overlay2d.sim = sim
	overlay2d.main = self
	ol.add_child(overlay2d)

	audio = load("res://scripts/audio.gd").new()
	add_child(audio)
	audio.start_music()
	hud = load("res://scripts/hud.gd").new()
	hud.sim = sim
	hud.main = self
	add_child(hud)
	hud.build_pressed.connect(start_placing)
	hud.train_pressed.connect(_train)
	hud.demolish_pressed.connect(_demolish)
	hud.repair_pressed.connect(_repair)
	hud.revive_pressed.connect(func(): sim.revive_hero())
	hud.selection_cell_clicked.connect(_on_selection_cell)
	hud.cancel_pressed.connect(func(bid, idx):
		var b = sim.by_id.get(bid)
		if b is Sim.Building:
			sim.cancel_train(b, idx))
	hud.research_pressed.connect(func(id): sim.research(selected_building(), id))
	hud.tech_cancel_pressed.connect(func(idx): sim.cancel_tech(selected_building(), idx))
	hud.minimap_clicked.connect(func(p): focus = Vector3(p.x / T, 0, p.y / T))
	hud.start_pressed.connect(_on_start)
	hud.world_selected.connect(func(id):
		world_id = id
		started = false
		new_game())
	_load_settings()
	apply_window_mode()
	world.set_quality(settings.soft_shadows, int(settings.msaa))
	hud.set_settings(settings)
	hud.setting_changed.connect(_on_setting_changed)
	hud.keys_changed.connect(_save_settings)
	hud.resume_pressed.connect(_resume)
	hud.menu_requested.connect(_open_menu)
	hud.god_pressed.connect(toggle_god)
	hud.hero_clicked.connect(select_hero)
	hud.ability_pressed.connect(func(id):
		var why: String = sim.cast(id)
		if why != "":
			hud.say(why, Color("#ff6a5a")))
	hud.abandon_pressed.connect(func():
		if started and not sim.over:
			delete_save()
		started = false
		paused = false
		new_game()
		hud.has_save = has_save()
		hud.show_title())
	hud.save_quit_pressed.connect(func():
		save_run()
		started = false
		paused = false
		new_game()
		hud.has_save = has_save()
		hud.show_title()
		hud.say("Run saved."))
	hud.continue_pressed.connect(load_run)
	hud.begin_pressed.connect(_begin)
	hud.quit_pressed.connect(func():
		finish_and_quit())
	hud.has_save = has_save()
	hud.unlocked_ach = settings.achievements
	hud.best_stats = settings.best
	hud.show_title()

	sim.message.connect(func(t, c): hud.say(t, c))
	sim.sound.connect(func(n): audio.play(n))
	sim.game_over.connect(func(_w): _on_game_over())
	new_game()
	var args := OS.get_cmdline_user_args()
	if "--world-shots" in args:
		_world_shots.call_deferred(args[args.find("--world-shots") + 1])
	elif "--screenshots" in args:
		_screenshots.call_deferred(args[args.find("--screenshots") + 1] if args.size() > args.find("--screenshots") + 1 else "user://")


## Dev helper: `godot --path . -- --screenshots <dir>` plays a scripted opening and saves screenshots.
func _screenshots(dir: String) -> void:
	await _shot(dir + "/0_title.png")
	hud.show_play()
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/0b_play.png")
	var real: Dictionary = hud.unlocked_ach
	var real_best: Dictionary = hud.best_stats
	hud.unlocked_ach = {"first_light": true, "dawn": true, "kills_100": true, "nest_1": true, "steel_only": true, "pop_40": true, "streak_40": true}
	hud.best_stats = {"kills": 340, "streak": 52, "nests": 2, "pop": 57, "worlds": 1}
	hud.show_achievements()
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/0c_achievements.png")
	hud.ach_panel.visible = false
	hud.unlocked_ach = real
	hud.best_stats = real_best
	_on_start()
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/0d_intro.png")
	_begin()
	var c := sim.map.center
	sim.res.gold = 4000; sim.res.wood = 4000; sim.res.stone = 1000; sim.res.mana = 600
	sim.build_mult = 0.0   # the tour village stands at once
	for t in ["fisher", "farm", "farm", "cottage", "cottage", "manawell", "barracks", "sanctum", "tower", "tower", "lantern", "woodcut", "quarry", "warehouse"]:
		var done := false
		for r in range(3, 12):
			for y in range(c.y - r, c.y + r):
				for x in range(c.x - r, c.x + r):
					if not done and sim.can_place(t, x, y):
						sim.place_building(t, x, y); done = true
	for k in 10:
		var wt := "gate" if k == 5 else "palisade"
		if sim.can_place(wt, c.x - 5 + k, c.y + 7):
			sim.place_building(wt, c.x - 5 + k, c.y + 7)
	# one building half-way up, to show a construction site
	var site_done := false
	for r in range(4, 12):
		for y in range(c.y - r, c.y + r):
			for x in range(c.x - r, c.x + r):
				if not site_done and sim.can_place("lorehall", x, y):
					sim.build_mult = 1.0
					var sb := sim.place_building("lorehall", x, y)
					sb.build_left = sb.build_time * 0.55
					sb.hp = sb.max_hp * 0.5
					site_done = true
	for t in ["mage", "cleric", "paladin", "archer", "swordsman"]:
		sim.spawn_unit(t, Vector2((c.x + randi_range(-3, 3)) * T, (c.y + 4) * T))
	sim.update_fog()
	selected = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
	focus = Vector3(c.x + 1, 0, c.y + 2)
	cam_dist = 30.0
	for i in 20:
		await get_tree().process_frame
	await _shot(dir + "/1_colony.png")
	placing = "farm"
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/2_placing_farm.png")
	placing = "quarry"
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/2b_placing_quarry.png")
	placing = ""
	# routes: a squad with waypoints, then a barracks with its rally flag
	var squad0: Array = selected.filter(func(s): return s is Sim.Unit).slice(0, 4)
	sim.order_move(squad0, Vector2((c.x + 6) * T, (c.y + 4) * T))
	sim.order_move(squad0, Vector2((c.x + 8) * T, (c.y - 3) * T), false, true)
	sim.order_move(squad0, Vector2((c.x + 2) * T, (c.y - 7) * T), false, true)
	selected = squad0
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/2c_waypoints.png")
	for b in sim.buildings:
		if b.type == "barracks":
			b.rally = Vector2((c.x - 7) * T, (c.y + 3) * T); b.has_rally = true
			b.hp = b.max_hp * 0.45
			b.queue.assign(["swordsman", "archer", "archer"])
			b.qt = Defs.TRAIN_TIME * 0.6
			selected = [b]
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/2d_rally_repair.png")
	# a night battle right at the gates
	for k in 60:
		var e := sim.spawn_unit("brute" if k % 13 == 0 else ("skitter" if k % 4 == 0 else "husk"), Vector2((c.x - 6 + k % 12) * T, (c.y + 10 + k / 12) * T))
		e.state = Sim.STATE_MARCH
	sim.order_move(selected.filter(func(s): return s is Sim.Unit), Vector2(c.x * T, (c.y + 6) * T), true)
	for i in 90:
		sim.update(1.0 / 30.0)
		await get_tree().process_frame
	night = 1.0
	focus = Vector3(c.x, 0, c.y + 6)
	cam_dist = 20.0
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/3_night_battle.png")
	night = 0.0
	cam_dist = 60.0
	focus = Vector3(c.x, 0, c.y)
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/4_wide.png")
	# the siege ring: wake one patch and look at it
	var sleeping := sim.sleeping()
	var ring: Sim.Unit = sleeping[0]
	for u in sleeping:
		if u.pos.distance_to(sim.hearth.pos) < ring.pos.distance_to(sim.hearth.pos) and u.pos.distance_to(sim.hearth.pos) > 28 * T:
			ring = u
	var scout := sim.spawn_unit("archer", ring.pos + Vector2(0, 90))
	sim.active_timer = 0.0
	for i in 3:
		sim.update(1.0 / 30.0)
	sim.update_fog()
	scout.pos = ring.pos + Vector2(0, 60)
	sim.update_fog()
	focus = Vector3(ring.pos.x / T, 0, ring.pos.y / T + 2)
	cam_dist = 34.0
	selected = []
	for i in 6:
		await get_tree().process_frame
	await _shot(dir + "/4b_siege_ring.png")
	scout.alive = false
	hud.settings_panel.visible = true
	hud.capturing = "pan_up"
	hud._refresh_keys()
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/5_key_bindings.png")
	hud.capturing = ""
	hud.settings_panel.visible = false
	# a nest under attack
	var nest: Sim.Unit = sim.nests[0]
	for n in sim.nests:
		if n.pos.distance_to(sim.hearth.pos) < nest.pos.distance_to(sim.hearth.pos):
			nest = n
	var squad := []
	for k in 8:
		squad.append(sim.spawn_unit(["swordsman", "paladin", "archer", "mage"][k % 4], nest.pos + Vector2(-60 + k * 14, 70)))
	sim.order_attack(squad, nest)
	for i in 120:
		sim.update(1.0 / 30.0)
		sim.update_fog()
		await get_tree().process_frame
	focus = Vector3(nest.pos.x / T, 0, nest.pos.y / T + 2)
	cam_dist = 18.0
	for i in 5:
		await get_tree().process_frame
	await _shot(dir + "/6_nest.png")
	# the hero in action
	sim.hero.pos = nest.pos + Vector2(0, 40)
	sim.hero_gain(70)
	sim.res.mana = 200
	selected = [sim.hero]
	for i in 30:
		sim.update(1.0 / 30.0)
		await get_tree().process_frame
	sim.cast("burst")
	for i in 4:
		sim.update(1.0 / 30.0)
		await get_tree().process_frame
	focus = Vector3(sim.hero.pos.x / T, 0, sim.hero.pos.y / T + 1)
	cam_dist = 12.0
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/6b_hero.png")
	# the final horde's leader with its new escorts (in a fresh colony)
	new_game()
	started = true
	hud.hide_overlay()
	c = sim.map.center
	var bp := Vector2((c.x + 4) * T, (c.y + 14) * T)
	sim.boss = sim.spawn_unit("behemoth", bp)
	sim.boss.state = Sim.STATE_IDLE
	sim.boss.hp *= 0.7
	for k in 6:
		var e2 := sim.spawn_unit(["bloater", "thornback"][k % 2], bp + Vector2(-50 + k * 20, -30))
		e2.state = Sim.STATE_IDLE
	var spot := sim.spawn_unit("archer", bp + Vector2(0, -70))
	sim.update(1.0 / 30.0)
	sim.update_fog()
	selected = []
	focus = Vector3(bp.x / T, 0, bp.y / T - 1)
	cam_dist = 16.0
	for i in 6:
		await get_tree().process_frame
	await _shot(dir + "/6c_boss.png")
	spot.alive = false
	_open_menu()
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/7_pause.png")
	get_tree().quit()


## Dev helper for the catalog: `-- --world-shots <dir>` renders every world with a village
## and every unit lined up, plus a close look at the Lorehall.
func _world_shots(dir: String) -> void:
	for wid in Defs.WORLD_ORDER:
		world_id = wid
		new_game()
		_on_start()
		_begin()
		paused = true
		var c := sim.map.center
		for t in ["cottage", "cottage", "farm", "farm", "woodcut", "quarry", "warehouse", "lantern", "barracks", "lorehall", "manawell", "sanctum", "tower", "tower"]:
			var done := false
			for r in range(4, 13):
				for y in range(c.y - r, c.y + r):
					for x in range(c.x - r, c.x + r):
						if not done and sim.can_place(t, x, y) and absi(y - (c.y + 5)) > 2:
							sim.place_building(t, x, y, true); done = true
		for k in 9:
			var wt := "stonewall" if k % 3 == 1 else "palisade"
			if sim.can_place(wt, c.x - 4 + k, c.y + 9):
				sim.place_building(wt, c.x - 4 + k, c.y + 9, true)
		for u in sim.units.duplicate():
			u.alive = false
		sim.units = sim.units.filter(func(u): return u.alive)
		var line := ["swordsman", "archer", "paladin", "vanguard", "arbalester", "mage", "cleric", "husk", "skitter", "brute"]
		for i in line.size():
			var x := c.x - 5.5 + i * 1.6
			var u := sim.spawn_unit(line[i], Vector2(x * T, (c.y + 5.5) * T))
			u.state = Sim.STATE_IDLE
		sim._reveal(Vector2(c.x * T, c.y * T), 34.0)
		sim._update_active(1.0)
		sim._rebuild_grid()
		sim.fog_version += 1
		world.build_map()
		night = 0.0
		focus = Vector3(c.x, 0, c.y + 1)
		cam_dist = 46.0
		for i in 12:
			await get_tree().process_frame
		await _shot("%s/world_%s.png" % [dir, wid])
		focus = Vector3(c.x + 0.3, 0, c.y + 5.5)
		cam_dist = 11.0
		for i in 6:
			await get_tree().process_frame
		await _shot("%s/world_%s_units.png" % [dir, wid])
		# a clean picture of the world for the world picker, and a close look at the ground details
		hud.visible = false
		focus = Vector3(c.x + 7, 0, c.y - 4)
		var wbest := 1e9   # lean the picture toward the nearest water, so lakes show their lakes
		for y in range(c.y - 22, c.y + 22, 2):
			for x in range(c.x - 22, c.x + 22, 2):
				if sim.map.t_at(x, y) == Defs.Terrain.WATER:
					var dd := Vector2(x - c.x, y - c.y).length()
					if dd < wbest and dd > 8:
						wbest = dd
						focus = Vector3(c.x + (x - c.x) * 0.6, 0, c.y + (y - c.y) * 0.6)
		cam_dist = 24.0
		for i in 6:
			await get_tree().process_frame
		await _shot("%s/preview_%s.png" % [dir, wid])
		focus = Vector3(c.x + 13, 0, c.y + 3)
		cam_dist = 9.0
		for i in 6:
			await get_tree().process_frame
		await _shot("%s/detail_%s.png" % [dir, wid])
		hud.visible = true
		if wid == "vale":
			for b in sim.buildings:
				if b.type == "lorehall":
					focus = Vector3(b.tx + 1, 0, b.ty + 1)
					cam_dist = 9.0
			for i in 6:
				await get_tree().process_frame
			await _shot("%s/lorehall.png" % dir)
	get_tree().quit()


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func new_game() -> void:
	sim.new_game(randi(), world_id, settings.difficulty if Defs.DIFFICULTY.has(settings.difficulty) else "normal")
	world.build_map()
	hud.mini_base = world.mini_base
	hud.mini_tex = null
	night = 0.0
	focus = Vector3(sim.map.center.x + 0.5, 0, sim.map.center.y + 0.5)
	cam_dist = 26.0
	selected.clear(); placing = ""; paused = false; speed = 1


## Saves the run: unlocks the next world on a win, and keeps the best score and marks per world.
func _on_game_over() -> void:
	delete_save()
	hud.has_save = false
	if sim.diff.get("admin", false):   # a sandbox run counts for nothing
		hud.show_end(sim.won, {"bonus": sim.chapter_bonus(), "score": 0, "best": 0, "new_best": false, "marks": [false, false, false],
			"new_marks": 0, "unlocked": "", "achievements": []})
		return
	var unlocked_now := ""
	var i := Defs.WORLD_ORDER.find(world_id)
	if sim.won and i + 1 < Defs.WORLD_ORDER.size() and i + 1 >= int(settings.worlds_unlocked):
		settings.worlds_unlocked = i + 2
		unlocked_now = Defs.WORLD_ORDER[i + 1]
	var rec: Dictionary = settings.records.get(world_id, {"score": 0, "marks": [false, false, false], "kills": 0})
	var score := sim.score()
	var new_best := score > int(rec.score)
	var marks := sim.marks()
	var new_marks := 0
	for k in 3:
		if marks[k] and not rec.marks[k]:
			new_marks += 1
		rec.marks[k] = rec.marks[k] or marks[k]
	rec.score = maxi(int(rec.score), score)
	if sim.won and sim.difficulty == "brutal":
		rec["brutal"] = true
	rec.kills = maxi(int(rec.kills), sim.kills)
	settings.records[world_id] = rec
	var fresh := _check_achievements(true)
	_save_settings()
	hud.set_settings(settings)
	var bonus := sim.chapter_bonus()
	if bonus[1] > 0 and bonus[0] >= bonus[1]:
		rec["bonus"] = true
		settings.records[world_id] = rec
		_save_settings()
	hud.show_end(sim.won, {"bonus": bonus, "score": score, "best": rec.score, "new_best": new_best, "marks": marks,
		"new_marks": new_marks, "unlocked": unlocked_now, "achievements": fresh})
	if unlocked_now != "":   # a click goes straight on to the new world
		world_id = unlocked_now
		hud.select_world(world_id)


## Selects the hero; asking again while he is selected jumps the camera to him.
## A click on a portrait in the selection panel.
func _on_selection_cell(i: int, shift: bool, ctrl: bool) -> void:
	if i >= selected.size():
		return
	var x = selected[i]
	if shift:
		selected.remove_at(i)
	elif ctrl:
		selected = selected.filter(func(s): return s.type == x.type)
	else:
		selected = [x]


func select_hero() -> void:
	if sim.hero == null or not sim.hero.alive:
		hud.say("The Warden rises again in %d s." % ceili(sim.hero_dead_t), Color("#ff6a5a"))
		return
	if selected.size() == 1 and selected[0] == sim.hero:
		focus = Vector3(sim.hero.pos.x / T, 0, sim.hero.pos.y / T)
	selected = [sim.hero]


func finish_and_quit() -> void:
	save_run()
	sim.finish_background_work()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:   # closing the window keeps the run
		save_run()


# ---------------------------------------------------------------- save / load

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


## Writes the current run (only a run in progress; a finished one has nothing to continue).
func save_run() -> void:
	if not started or sim.over:
		return
	var data := {"sim": sim.save_state(), "world_id": world_id, "focus": [focus.x, focus.z], "cam_dist": cam_dist, "speed": speed,
		"saved_at": Time.get_datetime_string_from_system()}
	var tmp := SAVE_PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(SAVE_PATH))   # never leave half a save


func load_run() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		hud.say("No saved run.", Color("#ff6a5a"))
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not data is Dictionary or not data.has("sim") or not sim.load_state(data.sim):
		hud.say("That save is from an older version and can't be loaded.", Color("#ff6a5a"))
		delete_save()
		hud.has_save = false
		hud.show_title()
		return
	world_id = data.world_id
	hud.select_world(world_id)
	world.build_map()
	hud.mini_base = world.mini_base
	hud.mini_tex = null
	night = 0.0
	focus = Vector3(data.focus[0], 0, data.focus[1])
	cam_dist = data.cam_dist
	selected.clear(); placing = ""; paused = false; speed = int(data.get("speed", 1)); groups.clear()
	_autosave_t = AUTOSAVE_EVERY
	started = true
	hud.hide_overlay()
	audio.start_music()
	hud.say("Run continued. Day %d." % (int(sim.game_time / 60.0) + 1))


func _open_menu() -> void:
	if started and not sim.over:
		paused = true
		hud.show_pause()


var always_bars := false


## Health bars over every Gloam in view: while Alt is held, or switched on with the "bars" key.
func enemy_bars() -> bool:
	return always_bars or Input.is_key_pressed(KEY_ALT)


## The Admin button: lifts the fog off the whole map, and lays it back down.
func toggle_god() -> void:
	if not started or sim.over:
		return
	if sim.diff.get("admin", false):
		hud.say("The Admin difficulty already shows the whole map.")
		return
	sim.set_god(not sim.god)
	hud.say("God mode on: the whole map is in view" if sim.god else "God mode off")
	hud.refresh()


func _resume() -> void:
	paused = false
	hud.settings_panel.visible = false
	hud.ach_panel.visible = false
	hud.hide_overlay()


## Checks achievements now and then during play, and at the end of a game.
func _check_achievements(at_end := false) -> Array:
	if sim.diff.get("admin", false):
		return []
	var b: Dictionary = settings.best   # personal bests, for the progress bars on the achievements page
	b.kills = maxi(int(b.get("kills", 0)), sim.kills)
	b.streak = maxi(int(b.get("streak", 0)), sim.best_streak)
	b.nests = maxi(int(b.get("nests", 0)), sim.nests_razed)
	b.pop = maxi(int(b.get("pop", 0)), sim.max_pop)
	var w := 0
	var bw := 0
	for id in Defs.WORLD_ORDER:
		var r: Dictionary = settings.records.get(id, {})
		if r.get("marks", [false])[0]:
			w += 1
		if r.get("brutal", false):
			bw += 1
	b.worlds = w
	b.brutal_worlds = bw
	var fresh := []
	for id in Achievements.check(sim, world_id, settings.records):
		if not settings.achievements.has(id):
			settings.achievements[id] = true
			fresh.append(id)
			if not at_end:
				hud.achievement_toast(id)
				audio.play("horn")
	if fresh.size() > 0:
		_save_settings()
	return fresh


## "Light the Hearth" / "Try again": a fresh colony, opened by its chapter card.
func _on_start() -> void:
	if not started or sim.over:
		if sim.over:
			started = false
			new_game()
		hud.show_intro(world_id)


func _begin() -> void:
	if not started:
		started = true
		hud.hide_overlay()
		audio.start_music()


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	if started:
		_pan_camera(dt)
		_orient_gate()
		if attack_cursor and not selected.any(func(x): return x is Sim.Unit and x.alive):
			attack_cursor = false
		var shape := Input.CURSOR_DRAG if _mpan else (Input.CURSOR_CROSS if attack_cursor else Input.CURSOR_ARROW)
		if Input.get_current_cursor_shape() != shape:
			Input.set_default_cursor_shape(shape)
	else:   # behind the menus the camera drifts slowly around the Hearth
		var tt := Time.get_ticks_msec() / 1000.0
		focus = Vector3(sim.map.center.x + 0.5 + sin(tt * 0.06) * 7.0, 0, sim.map.center.y + 0.5 + cos(tt * 0.045) * 5.0)
		cam_dist = 22.0
	_place_camera()
	if not started:
		audio.in_menu = true
		return
	if not paused and not sim.over:
		# fixed-rate sim: steady and cheap whatever the frame rate; drawing interpolates between steps
		_sim_acc += dt * speed
		var steps := 0
		while _sim_acc >= SIM_STEP and steps < 3 * speed:
			sim.update(SIM_STEP)
			_sim_acc -= SIM_STEP
			steps += 1
		if steps >= 3 * speed:
			_sim_acc = minf(_sim_acc, SIM_STEP)
		sim_alpha = clampf(_sim_acc / SIM_STEP, 0.0, 1.0)
		_autosave_t -= dt
		if _autosave_t <= 0.0:
			_autosave_t = AUTOSAVE_EVERY
			save_run()
		_ach_t -= dt
		if _ach_t <= 0.0:
			_ach_t = 2.0
			_check_achievements()  # one bigger step keeps 3x speed smooth with huge hordes
	selected = selected.filter(func(s): return s.alive)
	_update_atmosphere(dt)
	_update_grid()


func _place_camera() -> void:
	var p := deg_to_rad(CAM_PITCH)
	cam.position = focus + Vector3(0, sin(p), cos(p)) * cam_dist
	cam.look_at(focus, Vector3.UP)


## Tile grid on the ground: always on if the player chose that, otherwise only while placing buildings.
func _update_grid() -> void:
	var a := 0.55 if settings.always_grid else (0.45 if placing != "" else 0.0)
	world.ground_mat.set_shader_parameter("grid_alpha", a)


func _on_setting_changed(key: String, value) -> void:
	settings[key] = value
	_save_settings()
	if key == "soft_shadows" or key == "msaa":
		world.set_quality(settings.soft_shadows, int(settings.msaa))
	if key == "difficulty" and not started:
		new_game()   # the waiting colony is rebuilt with the new difficulty


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	for k in settings:
		cfg.set_value("game", k, settings[k])
	Keybinds.save_to(cfg)
	cfg.save(SETTINGS_PATH)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		for k in settings:
			settings[k] = cfg.get_value("game", k, settings[k])
	Keybinds.load_from(cfg)


## Golden afternoon by default; dusk falls as a horde approaches and night holds while it attacks.
func _update_atmosphere(dt: float) -> void:
	var dark := 0.0
	if sim.wave_idx < Defs.WAVES.size():
		var left: float = Defs.WAVES[sim.wave_idx].t - sim.game_time
		dark = clampf(1.0 - (left - 5.0) / 30.0, 0.0, 1.0)
	var marching := sim.marching_count()
	if marching > 6:
		dark = 1.0
	night = move_toward(night, dark, dt * 0.25)
	audio.night = night
	audio.in_menu = not started or sim.over or paused
	_mood_t -= dt
	if _mood_t <= 0.0:   # the score follows the fight: battle when the Gloam are at the walls
		_mood_t = 0.5
		var close := 0
		for u in sim.units_near(sim.hearth.pos, 24.0 * T):
			if u.team == Defs.Team.GLOAM and u.alive and u.state != Sim.STATE_IDLE:
				close += 1
		if close >= 6 or (sim.boss != null and sim.boss.alive):
			audio.mood = "battle"
		elif marching > 0 or dark > 0.3 or close > 0:
			audio.mood = "tense"
		else:
			audio.mood = "day"


func _pan_camera(dt: float) -> void:
	var v := Vector2.ZERO
	if hud.capturing == "":   # don't pan while the player is choosing a new key
		if Input.is_key_pressed(Keybinds.key_of("pan_left")) or Input.is_key_pressed(KEY_LEFT): v.x -= 1
		if Input.is_key_pressed(Keybinds.key_of("pan_right")) or Input.is_key_pressed(KEY_RIGHT): v.x += 1
		if Input.is_key_pressed(Keybinds.key_of("pan_up")) or Input.is_key_pressed(KEY_UP): v.y -= 1
		if Input.is_key_pressed(Keybinds.key_of("pan_down")) or Input.is_key_pressed(KEY_DOWN): v.y += 1
	var m := get_viewport().get_mouse_position()
	var vs := get_viewport().get_visible_rect().size
	if not _dragging and DisplayServer.window_is_focused() and Rect2(Vector2.ZERO, vs).has_point(m):
		if m.x < 6: v.x -= 1
		if m.x > vs.x - 6: v.x += 1
		if m.y < 6: v.y -= 1
		if m.y > vs.y - 6: v.y += 1
	focus += Vector3(v.x, 0, v.y) * cam_dist * 1.1 * dt
	focus.x = clampf(focus.x, 0, Defs.MW)
	focus.z = clampf(focus.z, 0, Defs.MH)


## Where a screen point hits the ground, in tiles (world units).
func ground_at(screen: Vector2) -> Vector3:
	var o := cam.project_ray_origin(screen)
	var n := cam.project_ray_normal(screen)
	if absf(n.y) < 0.0001:
		return focus
	var t := -o.y / n.y
	return o + n * t


## The part of the map on screen, in sim pixels (bounding box of the ground under the view).
func view_rect_px() -> Rect2:
	var vs := get_viewport().get_visible_rect().size
	var r := Rect2()
	var first := true
	for c in [Vector2.ZERO, Vector2(vs.x, 0), vs, Vector2(0, vs.y)]:
		var g := ground_at(c)
		var p := Vector2(g.x * T, g.z * T)
		if first:
			r = Rect2(p, Vector2.ZERO)
			first = false
		else:
			r = r.expand(p)
	return r


func view_rect_tiles() -> Rect2i:
	var r := view_rect_px()
	return Rect2i(Vector2i((r.position / T).floor()), Vector2i((r.size / T).ceil()))


# ---------------------------------------------------------------- input

func mouse_world() -> Vector2:
	var g := ground_at(get_viewport().get_mouse_position())
	return Vector2(g.x * T, g.z * T)


## While placing a gate: lie east-west, or north-south when the wall under the mouse runs
## that way (or Tab turned it).
func _orient_gate() -> void:
	if placing not in ["gate", "gate_v"]:
		gate_turn = -1
		return
	if gate_turn >= 0:
		placing = "gate" if gate_turn == 0 else "gate_v"
		return
	var w := mouse_world()
	var c := Vector2i(floori(w.x / T), floori(w.y / T))
	var wall := func(x: int, y: int) -> bool:
		var b: Sim.Building = sim.by_id.get(sim.map.occ_at(x, y))
		return b != null and b.d.has("wall")
	var ew := 0
	var ns := 0
	for k in range(-3, 4):
		ew += int(wall.call(c.x + k, c.y))
		ns += int(wall.call(c.x, c.y + k))
	placing = "gate_v" if ns > ew else "gate"


func ghost_tile() -> Vector2i:
	var d: Dictionary = Defs.BUILDINGS[placing]
	var w := mouse_world()
	return Vector2i(floori(w.x / T - d.w / 2.0 + 0.5), floori(w.y / T - d.h / 2.0 + 0.5))


func drag_active() -> bool:
	return _dragging and not _paint and _drag_start.distance_to(_drag_now) > 4


func drag_rect_screen() -> Rect2:
	return Rect2(_drag_start.min(_drag_now), (_drag_start - _drag_now).abs())


func _unit_screen(u) -> Variant:
	var p := Vector3(u.pos.x / T, 0.5, u.pos.y / T)
	if cam.is_position_behind(p):
		return null
	return cam.unproject_position(p)


func start_placing(t: String) -> void:
	var why := sim.why_not(t)
	if why != "":
		hud.say(why, Color("#ff9a3c")); audio.play("no")
		return
	placing = "" if placing == t or Defs.BUILDINGS.get(placing, {}).get("turned_of", "") == t else t
	selected.clear()


## While placing a gate, Tab or R (or a middle click) turns it. Caught here, before the
## interface can take Tab for itself.
## F11 or Alt+Enter switches between a movable window and fullscreen, and remembers it.
func apply_window_mode() -> void:
	if OS.has_feature("headless") or DisplayServer.get_name() == "headless":
		return
	if settings.fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)


func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and (e.keycode == KEY_F11 or (e.keycode == KEY_ENTER and e.alt_pressed)):
		settings.fullscreen = not settings.fullscreen
		apply_window_mode()
		_save_settings()
		get_viewport().set_input_as_handled()
		return
	if not started or placing not in ["gate", "gate_v"]:
		return
	var turn := false
	if e is InputEventKey and e.pressed and not e.echo:
		turn = e.keycode == KEY_TAB or e.keycode == KEY_R or Keybinds.action_for(e.keycode) == "repair"
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_MIDDLE:
		turn = true
	if turn:
		gate_turn = 0 if placing == "gate_v" else 1
		placing = "gate" if gate_turn == 0 else "gate_v"
		get_viewport().set_input_as_handled()


func _unhandled_input(e: InputEvent) -> void:
	if not started or sim.over:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		_on_key(e)
	elif e is InputEventKey and not e.pressed and e.keycode == KEY_SHIFT and keep_placing:
		placing = ""; keep_placing = false
	elif e is InputEventMouseButton:
		_on_mouse_button(e)
	elif e is InputEventMouseMotion:
		if _mpan:   # wheel held down: drag the map along with the mouse
			var a := ground_at(e.position - e.relative)
			var b := ground_at(e.position)
			focus += Vector3(a.x - b.x, 0, a.z - b.z)
			focus.x = clampf(focus.x, 0, Defs.MW)
			focus.z = clampf(focus.z, 0, Defs.MH)
		_drag_now = e.position
		if _dragging and _paint and placing != "" and e.shift_pressed:
			_try_place(true)


## Control groups: Ctrl+digit stores the selection, Shift+digit adds to it,
## digit recalls it and a second tap within half a second centres the camera on it.
func _control_group(n: int, e: InputEventKey) -> void:
	if e.ctrl_pressed or e.meta_pressed:
		groups[n] = selected.duplicate()
		hud.say("Group %d: %d selected" % [n, selected.size()] if selected.size() > 0 else "Group %d cleared" % n)
		return
	if e.shift_pressed:
		var g: Array = groups.get(n, [])
		for s in selected:
			if not g.any(func(x): return is_same(x, s)):
				g.append(s)
		groups[n] = g
		hud.say("Group %d: %d selected" % [n, g.size()])
		return
	var g: Array = groups.get(n, []).filter(func(x): return x.alive)
	groups[n] = g
	if g.is_empty():
		hud.say("Group %d is empty. Ctrl+%d to set it." % [n, n])
		return
	var now := Time.get_ticks_msec()
	if _last_group == n and now - _last_group_t < 500:
		var c := Vector2.ZERO
		for x in g:
			c += x.pos
		c /= g.size()
		focus = Vector3(c.x / T, 0, c.y / T)
	_last_group = n
	_last_group_t = now
	placing = ""
	selected = g.duplicate()


func _repair() -> void:
	var bs := selected_buildings()
	if bs.size() > 1:
		_repair_many(bs)
		return
	var b := selected_building()
	if b == null:
		hud.say("Select a damaged building to repair it.")
		return
	if b.repairing:
		sim.set_repair(b, false)
		hud.say("Repairs stopped.")
		return
	var why := sim.why_not_repair(b)
	if why != "":
		hud.say(why, Color("#ff6a5a"))
		audio.play("no")
		return
	sim.set_repair(b, true)
	hud.say("Repairing the %s." % b.d.name)
	audio.play("build")


## Repair every damaged building in the selection (or stop them all if they're all repairing).
func _repair_many(bs: Array) -> void:
	var damaged := bs.filter(func(b): return b.alive and b.hp < b.max_hp - 0.5)
	if damaged.is_empty():
		hud.say("They're all at full health.")
		return
	if damaged.all(func(b): return b.repairing):
		for b in damaged:
			sim.set_repair(b, false)
		hud.say("Repairs stopped on %d buildings." % damaged.size())
		return
	var started := 0
	var why := ""
	for b in damaged:
		if b.repairing:
			continue
		if sim.set_repair(b, true):
			started += 1
		else:
			why = sim.why_not_repair(b)
	if started == 0:
		hud.say(why if why != "" else "Can't repair these now.", Color("#ff6a5a"))
		audio.play("no")
		return
	hud.say("Repairing %d buildings." % started)
	audio.play("build")


## Train a troop. With several barracks selected, it goes to the one with the shortest queue,
## so pressing the button repeatedly spreads the training across them.
func _train(t: String) -> void:
	var bs := selected_buildings().filter(func(b): return b.alive and t in b.d.get("trains", []))
	if bs.is_empty():
		return
	bs.sort_custom(func(a, b): return a.queue.size() < b.queue.size() or (a.queue.size() == b.queue.size() and a.qt > b.qt))
	sim.train(bs[0], t)


func _on_key(e: InputEventKey) -> void:
	if e.keycode >= KEY_0 and e.keycode <= KEY_9 and not hud.overlay.visible:
		_control_group(e.keycode - KEY_0, e)
		return
	var action := Keybinds.action_for(e.keycode)
	if e.keycode == KEY_BACKSPACE and action == "":
		action = "demolish"
	if hud.overlay.visible:   # pause menu open: only Cancel works, and it resumes
		if action == "cancel" and hud.page == "pause" and hud.quit_confirm:   # Esc backs out of "really quit?"
			hud.quit_confirm = false
			hud.show_pause()
		elif action == "cancel" and hud.page == "pause":
			_resume()
		return
	if action == "cancel" and placing == "" and selected.is_empty():
		_open_menu()
		return
	match action:
		"pause": paused = not paused; hud.say("Paused. Plan your defence." if paused else "Resumed.")
		"cancel":
			if attack_cursor:
				attack_cursor = false
			else:
				placing = ""; selected.clear()
		"attack_move":
			if selected.any(func(x): return x is Sim.Unit):
				attack_cursor = true
				placing = ""
				hud.say("Attack-move: left-click a spot (they fight whatever they meet) or a Gloam")
			else:
				hud.say("Select troops first.")
		"speed": speed = 1 if speed >= 3 else speed + 1
		"music": hud.say("Music on" if audio.toggle_music() else "Music off")
		"god": toggle_god()
		"bars":
			always_bars = not always_bars
			hud.say("Enemy health bars: always shown" if always_bars else "Enemy health bars: only when hurt (hold Alt to see them all)")
		"fps": show_fps = not show_fps
		"grid":
			_on_setting_changed("always_grid", not settings.always_grid)
			hud.set_settings(settings)
			hud.say("Tile grid: always shown" if settings.always_grid else "Tile grid: only when building")
		"all_troops": selected = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
		"demolish": _demolish()
		"repair": _repair()
		"hero": select_hero()
		"hero_burst", "hero_rally":
			var why: String = sim.cast("burst" if action == "hero_burst" else "rally")
			if why != "":
				hud.say(why, Color("#ff6a5a"))
				audio.play("no")
		"idle":
			selected = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER and u.alive and not u.has_order and u.target == null and not u.d.has("heal"))
			hud.say("%d idle troops selected" % selected.size() if selected.size() > 0 else "No idle troops")
		_:
			if action.begins_with("build_"):
				start_placing(action.substr(6))


func _on_mouse_button(e: InputEventMouseButton) -> void:
	audio.start_music()
	if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
		cam_dist = clampf(cam_dist / 1.12, CAM_MIN, CAM_MAX)
	elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
		cam_dist = clampf(cam_dist * 1.12, CAM_MIN, CAM_MAX)
	elif e.button_index == MOUSE_BUTTON_MIDDLE:
		_mpan = e.pressed
	elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
		if attack_cursor:
			attack_cursor = false
		elif placing != "":
			placing = ""
		else:
			_order(mouse_world(), e.alt_pressed, e.ctrl_pressed or e.shift_pressed)
	elif e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and attack_cursor:   # A, then click: attack-move there, or attack that Gloam
			attack_cursor = false
			_order(mouse_world(), true, e.shift_pressed)
			_dragging = false
			return
		if e.pressed:
			_double = e.double_click
			_dragging = true
			_drag_start = e.position
			_drag_now = e.position
			_paint = placing != ""
			if _paint:
				_try_place(e.shift_pressed)
		else:
			if _dragging and not _paint:
				var before := selected.duplicate()
				_select(e.position)
				if e.shift_pressed and not _double:   # shift: add to the selection
					for x in before:
						if not selected.any(func(y): return is_same(x, y)):
							selected.append(x)
				if _double:
					_select_same_type()
			_dragging = false


func _select(release_pos: Vector2) -> void:
	_drag_now = release_pos
	if _drag_start.distance_to(release_pos) > 4:
		var r := drag_rect_screen().grow(6)
		selected = sim.units.filter(func(u):
			if u.team != Defs.Team.PLAYER:
				return false
			var sp = _unit_screen(u)
			return sp != null and r.has_point(sp))
	else:
		selected = []
		var best := 22.0
		for u in sim.units:
			if u.team != Defs.Team.PLAYER:
				continue
			var sp = _unit_screen(u)
			if sp != null and sp.distance_to(release_pos) < best:
				best = sp.distance_to(release_pos)
				selected = [u]
		if selected.is_empty():
			var b := sim.building_at_px(mouse_world())
			if b != null:
				selected = [b]
	if not selected.is_empty():
		var troops := selected.filter(func(x): return x is Sim.Unit)
		if troops.is_empty():
			audio.play("click")
		else:
			_bark(troops)


## Double-click a unit or building: select everything of that type currently on screen.
func _select_same_type() -> void:
	if selected.size() != 1:
		return
	var type: String = selected[0].type
	var vs := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var pool: Array = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER) if selected[0] is Sim.Unit else sim.buildings
	selected = pool.filter(func(x):
		if x.type != type or not x.alive:
			return false
		var sp = _unit_screen(x)
		return sp != null and vs.has_point(sp))
	if selected.size() > 1 and selected[0] is Sim.Building:
		hud.say("%d %s selected" % [selected.size(), selected[0].d.name])


func _try_place(keep: bool) -> void:
	var g := ghost_tile()
	if sim.why_not(placing) != "":
		sim.try_build(placing, g.x, g.y)  # reports why
		placing = ""
		return
	if sim.try_build(placing, g.x, g.y):
		if keep:
			keep_placing = true
		else:
			placing = ""


## Right-click: move or attack. Alt: attack-move. Ctrl or Shift: add a waypoint to the route.
func _order(p: Vector2, attack_move := false, queue := false) -> void:
	var troops := selected.filter(func(s): return s is Sim.Unit)
	if troops.is_empty():
		var any := false
		for b in selected:
			if b is Sim.Building and b.d.has("trains"):
				b.rally = p; b.has_rally = true
				any = true
		if any:
			sim.burst(p, Color("#ffd36b"), 6)
			audio.play("click")
			hud.say("Rally point set. New troops will march there.")
		return
	_bark(troops)
	var enemy := sim.enemy_at(p) if not queue else null
	if enemy != null:
		sim.order_attack(troops, enemy)
	else:
		sim.order_move(troops, p, attack_move, queue)


## A short call from the troops you just commanded, in the voice of the most common type.
func _bark(troops: Array) -> void:
	var now := Time.get_ticks_msec()
	if now - _bark_t < 250 or troops.is_empty():
		return
	_bark_t = now
	var count := {}
	for u in troops:
		count[u.type] = count.get(u.type, 0) + 1
	var best: String = count.keys()[0]
	for t in count:
		if count[t] > count[best]:
			best = t
	audio.play("bark_" + best)


func is_selected(x) -> bool:
	for s in selected:
		if is_same(s, x):
			return true
	return false


func selected_building() -> Sim.Building:
	if selected.size() == 1 and selected[0] is Sim.Building:
		return selected[0]
	return null


func selected_buildings() -> Array:
	return selected.filter(func(x): return x is Sim.Building and x.alive)


func _demolish() -> void:
	var bs := selected_buildings()
	if bs.size() > 1:
		for b in bs:
			if b.type != "hearth":
				sim.demolish(b)
	else:
		sim.demolish(selected_building())
	selected = selected.filter(func(s): return s.alive)
