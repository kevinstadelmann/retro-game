extends Node
## Glue: builds the scene tree, owns the camera, turns input into orders, steps the simulation.

const T := Defs.T

var sim := Sim.new()
var camera := Camera2D.new()
var hud
var audio
var terrain_sprite := Sprite2D.new()
var fog_sprite := Sprite2D.new()
var fog_img: Image
var fog_tex: ImageTexture
var fog_version := -1
var entities := Node2D.new()
var glow := Node2D.new()
var overlay := Node2D.new()
var tint := CanvasModulate.new()
var grade_rect: ColorRect
var lights := {}            # building id -> PointLight2D
var night := 0.0            # 0 = golden day, 1 = horde night
var settings := {"always_grid": false}
const SETTINGS_PATH := "user://settings.cfg"

var started := false
var paused := false
var speed := 1
var placing := ""
var keep_placing := false
var selected: Array = []
var _drag_start := Vector2.ZERO
var _drag_now := Vector2.ZERO
var _dragging := false
var _paint := false
var _double := false


func _ready() -> void:
	Sprites.build_all()
	var world := Node2D.new()
	add_child(world)
	terrain_sprite.centered = false
	var white := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	terrain_sprite.texture = ImageTexture.create_from_image(white)
	terrain_sprite.scale = Vector2(Defs.MW * T, Defs.MH * T)
	var ground := ShaderMaterial.new()
	ground.shader = load("res://shaders/ground.gdshader")
	ground.set_shader_parameter("map_tiles", Vector2(Defs.MW, Defs.MH))
	terrain_sprite.material = ground
	world.add_child(terrain_sprite)
	entities.set_script(load("res://scripts/world_view.gd"))
	world.add_child(entities)
	glow.set_script(load("res://scripts/world_view.gd"))
	glow.layer = 2
	var glow_layer := CanvasLayer.new()   # own canvas so night tint doesn't dim the fire and magic
	glow_layer.layer = 4   # above the colour grade, so magic and fire stay vivid
	glow_layer.follow_viewport_enabled = true
	add_child(glow_layer)
	glow_layer.add_child(glow)
	world.add_child(tint)
	var grade_layer := CanvasLayer.new()   # cinematic colour grade over the world, under the HUD
	grade_layer.layer = 3
	add_child(grade_layer)
	var grade := ColorRect.new()
	grade.set_anchors_preset(Control.PRESET_FULL_RECT)
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/grade.gdshader")
	grade.material = gm
	grade_layer.add_child(grade)
	grade_rect = grade
	fog_sprite.centered = false
	fog_sprite.scale = Vector2(T, T)
	fog_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	world.add_child(fog_sprite)
	overlay.set_script(load("res://scripts/world_view.gd"))
	world.add_child(overlay)
	entities.sim = sim; entities.main = self; entities.layer = 0
	glow.sim = sim; glow.main = self
	overlay.sim = sim; overlay.main = self; overlay.layer = 1
	world.add_child(camera)
	camera.zoom = Vector2(3.0, 3.0)

	audio = load("res://scripts/audio.gd").new()
	add_child(audio)
	hud = load("res://scripts/hud.gd").new()
	hud.sim = sim
	hud.main = self
	add_child(hud)
	hud.build_pressed.connect(start_placing)
	hud.train_pressed.connect(func(t): sim.train(_selected_building(), t))
	hud.demolish_pressed.connect(_demolish)
	hud.minimap_clicked.connect(func(p): camera.position = p)
	hud.start_pressed.connect(_on_start)
	_load_settings()
	hud.set_settings(settings)
	hud.setting_changed.connect(_on_setting_changed)

	sim.message.connect(func(t, c): hud.say(t, c))
	sim.sound.connect(func(n): audio.play(n))
	sim.game_over.connect(func(_w): hud.show_end(sim.won))
	new_game()
	var args := OS.get_cmdline_user_args()
	if "--screenshots" in args:
		_screenshots.call_deferred(args[args.find("--screenshots") + 1] if args.size() > args.find("--screenshots") + 1 else "user://")


## Dev helper: `godot --path . -- --screenshots <dir>` plays a scripted opening and saves screenshots.
func _screenshots(dir: String) -> void:
	await _shot(dir + "/0_title.png")
	_on_start()
	var c := sim.map.center
	sim.res.gold = 2000; sim.res.wood = 2000; sim.res.stone = 500; sim.res.mana = 300
	for t in ["farm", "farm", "cottage", "manawell", "barracks", "sanctum", "tower", "tower", "lantern"]:
		var done := false
		for r in range(3, 9):
			for y in range(c.y - r, c.y + r):
				for x in range(c.x - r, c.x + r):
					if not done and sim.can_place(t, x, y):
						sim.place_building(t, x, y); done = true
	for t in ["mage", "cleric", "paladin"]:
		sim.spawn_unit(t, Vector2((c.x + randi_range(-3, 3)) * T, (c.y + 4) * T))
	selected = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
	settings.always_grid = true
	for i in 30:
		await get_tree().process_frame
	await _shot(dir + "/1_colony.png")
	settings.always_grid = false
	for i in int(152 * 30):
		sim.update(1.0 / 30.0)
	for i in 60:
		await get_tree().process_frame
	await _shot(dir + "/2_horde.png")
	# a night battle right at the gates
	for k in 26:
		var e := sim.spawn_unit("brute" if k % 13 == 0 else ("skitter" if k % 4 == 0 else "husk"), Vector2((c.x - 6 + k % 9) * T, (c.y + 9 + k / 9) * T))
		e.state = Sim.STATE_MARCH
	sim.order_move(selected.filter(func(s): return s is Sim.Unit), Vector2(c.x * T, (c.y + 6) * T), true)
	for i in 150:
		sim.update(1.0 / 30.0)
		_update_atmosphere(0.2)
		await get_tree().process_frame
	night = 1.0
	_update_atmosphere(0.0)
	await _shot(dir + "/3_night_battle.png")
	get_tree().quit()


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func new_game() -> void:
	sim.new_game(randi())
	var terr := Sprites.terrain(sim.map)
	terrain_sprite.material.set_shader_parameter("terrain_map", terr[0])
	terrain_sprite.material.set_shader_parameter("trail_map", terr[1])
	hud.mini_base = terr[2]
	hud.mini_tex = null
	entities.build_decorations()
	for id in lights:
		lights[id].queue_free()
	lights.clear()
	night = 0.0
	fog_img = Image.create(Defs.MW, Defs.MH, false, Image.FORMAT_RGBA8)
	fog_tex = ImageTexture.create_from_image(fog_img)
	fog_sprite.texture = fog_tex
	fog_version = -1
	camera.position = Vector2((sim.map.center.x + 0.5) * T, (sim.map.center.y + 0.5) * T)
	selected.clear(); placing = ""; paused = false; speed = 1
	_update_fog_texture()


func _on_start() -> void:
	if not started or sim.over:
		if sim.over:
			new_game()
		started = true
		hud.hide_overlay()
		audio.start_music()


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	if not started:
		return
	_pan_camera(dt)
	if not paused and not sim.over:
		sim.update(dt * speed)  # one bigger step keeps 3x speed smooth with huge hordes
	selected = selected.filter(func(s): return s.alive)
	_update_fog_texture()
	_update_atmosphere(dt)
	_update_grid()
	grade_rect.size = get_viewport().get_visible_rect().size


## Tile grid on the ground: always on if the player chose that, otherwise only while placing buildings.
func _update_grid() -> void:
	var a := 0.55 if settings.always_grid else (0.45 if placing != "" else 0.0)
	terrain_sprite.material.set_shader_parameter("grid_alpha", a)


func _on_setting_changed(key: String, value) -> void:
	settings[key] = value
	var cfg := ConfigFile.new()
	for k in settings:
		cfg.set_value("game", k, settings[k])
	cfg.save(SETTINGS_PATH)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		for k in settings:
			settings[k] = cfg.get_value("game", k, settings[k])


## Golden afternoon by default; dusk falls as a horde approaches and night holds while it attacks.
func _update_atmosphere(dt: float) -> void:
	var dark := 0.0
	if sim.wave_idx < Defs.WAVES.size():
		var left: float = Defs.WAVES[sim.wave_idx].t - sim.game_time
		dark = clampf(1.0 - (left - 5.0) / 30.0, 0.0, 1.0)
	if sim.marching_count() > 6:
		dark = 1.0
	night = move_toward(night, dark, dt * 0.25)
	tint.color = Color(0.93, 0.92, 0.88).lerp(Color(0.27, 0.29, 0.40), night)
	# a warm light for every lit building
	var alive := {}
	for b in sim.buildings:
		var spec := _light_spec(b.type)
		if spec.is_empty():
			continue
		alive[b.id] = true
		var l: PointLight2D = lights.get(b.id)
		if l == null:
			l = PointLight2D.new()
			l.texture = Sprites.light
			l.color = spec.c
			l.texture_scale = spec.s
			l.position = Vector2(b.pos.x, b.ty * T + spec.y)
			terrain_sprite.get_parent().add_child(l)
			lights[b.id] = l
		var flicker := 1.0 + (sin(sim.game_time * 11.0 + b.id) * 0.05 if b.type in ["hearth", "lantern"] else 0.0)
		l.energy = (spec.day + (spec.night - spec.day) * night) * flicker
	for id in lights.keys():
		if not alive.has(id):
			lights[id].queue_free()
			lights.erase(id)


func _light_spec(type: String) -> Dictionary:
	match type:
		"hearth": return {"c": Color(1, 0.6, 0.28), "s": 1.2, "y": -2.0, "day": 0.08, "night": 0.85}
		"lantern": return {"c": Color(1, 0.72, 0.38), "s": 0.55, "y": 0.0, "day": 0.0, "night": 0.75}
		"cottage": return {"c": Color(1, 0.7, 0.35), "s": 0.35, "y": 20.0, "day": 0.0, "night": 0.5}
		"manawell": return {"c": Color(0.55, 0.38, 1), "s": 0.5, "y": 20.0, "day": 0.05, "night": 0.7}
		"sanctum": return {"c": Color(0.6, 0.42, 1), "s": 0.5, "y": 0.0, "day": 0.03, "night": 0.6}
		"tower": return {"c": Color(1, 0.72, 0.38), "s": 0.35, "y": -8.0, "day": 0.0, "night": 0.5}
	return {}


func _update_fog_texture() -> void:
	if sim.fog_version == fog_version:
		return
	fog_version = sim.fog_version
	var data := PackedByteArray()
	data.resize(Defs.MW * Defs.MH * 4)
	for i in Defs.MW * Defs.MH:
		data[i * 4] = 8; data[i * 4 + 1] = 8; data[i * 4 + 2] = 18
		data[i * 4 + 3] = 0 if sim.fog_vis[i] else (130 if sim.fog_seen[i] else 250)
	fog_img.set_data(Defs.MW, Defs.MH, false, Image.FORMAT_RGBA8, data)
	fog_tex.update(fog_img)


func _pan_camera(dt: float) -> void:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): v.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): v.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): v.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): v.y += 1
	var m := get_viewport().get_mouse_position()
	var vs := get_viewport().get_visible_rect().size
	if not _dragging and DisplayServer.window_is_focused() and Rect2(Vector2.ZERO, vs).has_point(m):
		if m.x < 6: v.x -= 1
		if m.x > vs.x - 6: v.x += 1
		if m.y < 6: v.y -= 1
		if m.y > vs.y - 6: v.y += 1
	camera.position += v * 420.0 / camera.zoom.x * dt
	camera.position = camera.position.clamp(Vector2.ZERO, Vector2(Defs.MW * T, Defs.MH * T))


# ---------------------------------------------------------------- input

func mouse_world() -> Vector2:
	return camera.get_canvas_transform().affine_inverse() * get_viewport().get_mouse_position()


func ghost_tile() -> Vector2i:
	var d: Dictionary = Defs.BUILDINGS[placing]
	var w := mouse_world()
	return Vector2i(floori(w.x / T - d.w / 2.0 + 0.5), floori(w.y / T - d.h / 2.0 + 0.5))


func drag_active() -> bool:
	return _dragging and not _paint and _drag_start.distance_to(_drag_now) > 4


func drag_rect_world() -> Rect2:
	var inv := camera.get_canvas_transform().affine_inverse()
	var a: Vector2 = inv * _drag_start
	var b: Vector2 = inv * _drag_now
	return Rect2(a.min(b), (a - b).abs())


func start_placing(t: String) -> void:
	var why := sim.why_not(t)
	if why != "":
		hud.say(why, Color("#ff9a3c")); audio.play("no")
		return
	placing = "" if placing == t else t
	selected.clear()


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
		_drag_now = e.position
		if _dragging and _paint and placing != "" and e.shift_pressed:
			_try_place(true)


func _on_key(e: InputEventKey) -> void:
	match e.keycode:
		KEY_SPACE: paused = not paused; hud.say("Paused. Plan your defence." if paused else "Resumed.")
		KEY_ESCAPE: placing = ""; selected.clear()
		KEY_F: speed = 1 if speed >= 3 else speed + 1
		KEY_M: hud.say("Music on" if audio.toggle_music() else "Music off")
		KEY_G:
			_on_setting_changed("always_grid", not settings.always_grid)
			hud.set_settings(settings)
			hud.say("Tile grid: always shown" if settings.always_grid else "Tile grid: only when building")
		KEY_Q: selected = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
		KEY_DELETE, KEY_BACKSPACE: _demolish()
		_:
			var ch := OS.get_keycode_string(e.keycode).to_upper()
			for t in Defs.BUILD_ORDER:
				if Defs.BUILDINGS[t].key == ch:
					start_placing(t)


func _on_mouse_button(e: InputEventMouseButton) -> void:
	audio.start_music()
	if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
		camera.zoom = (camera.zoom * 1.15).clamp(Vector2(1.25, 1.25), Vector2(6, 6))
	elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
		camera.zoom = (camera.zoom / 1.15).clamp(Vector2(1.25, 1.25), Vector2(6, 6))
	elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
		if placing != "":
			placing = ""
		else:
			_order(mouse_world(), e.ctrl_pressed or e.alt_pressed)
	elif e.button_index == MOUSE_BUTTON_LEFT:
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
				_select(e.position)
				if _double:
					_select_same_type()
			_dragging = false


func _select(release_pos: Vector2) -> void:
	_drag_now = release_pos
	if _drag_start.distance_to(release_pos) > 4:
		var r := drag_rect_world().grow_individual(0, 8, 0, 4)
		selected = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER and r.has_point(u.pos))
	else:
		var w := mouse_world()
		selected = []
		for u in sim.units:
			if u.team == Defs.Team.PLAYER and absf(u.pos.x - w.x) < 7 and w.y < u.pos.y + 3 and w.y > u.pos.y - 12:
				selected = [u]
				break
		if selected.is_empty():
			var b := sim.building_at_px(w)
			if b != null:
				selected = [b]
	if not selected.is_empty():
		audio.play("click")


## Double-click a unit: select every unit of that type currently on screen.
func _select_same_type() -> void:
	if selected.size() != 1 or not selected[0] is Sim.Unit:
		return
	var type: String = selected[0].type
	var vs := get_viewport().get_visible_rect().size / camera.zoom
	var view := Rect2(camera.position - vs / 2.0, vs)
	selected = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER and u.type == type and view.has_point(u.pos))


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


func _order(p: Vector2, attack_move := false) -> void:
	var troops := selected.filter(func(s): return s is Sim.Unit)
	if troops.is_empty():
		var b := _selected_building()
		if b != null and b.d.has("trains"):
			b.rally = p; b.has_rally = true
			hud.say("Rally point set.")
		return
	var enemy := sim.enemy_at(p)
	if enemy != null:
		sim.order_attack(troops, enemy)
	else:
		sim.order_move(troops, p, attack_move)


func is_selected(x) -> bool:
	for s in selected:
		if is_same(s, x):
			return true
	return false


func _selected_building() -> Sim.Building:
	if selected.size() == 1 and selected[0] is Sim.Building:
		return selected[0]
	return null


func _demolish() -> void:
	sim.demolish(_selected_building())
	selected = selected.filter(func(s): return s.alive)
