extends Control
## Screen-space marks over the 3D world: health bars, the drag box, tower ranges and the
## harvest/food preview while placing a building.

const T := Defs.T

var sim: Sim
var main


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_dt: float) -> void:
	queue_redraw()


func _cam() -> Camera3D:
	return main.cam


func _screen(p: Vector3) -> Variant:
	var cam := _cam()
	if cam.is_position_behind(p):
		return null
	return cam.unproject_position(p)


func _draw() -> void:
	if sim == null or main == null or not main.started:
		return
	var font: Font = main.hud.body_font
	var view: Rect2 = main.view_rect_px().grow(32)
	for b in sim.buildings:
		var sel: bool = main.is_selected(b)
		if (b.hp < b.max_hp or sel) and view.has_point(b.pos):
			var top := Vector3(b.tx + b.d.w / 2.0, _height(b.type), b.ty + b.d.h / 2.0)
			var sp = _screen(top)
			if sp != null:
				_bar(sp, clampf(b.d.w * 700.0 / main.cam_dist, 24, 120), b.hp / b.max_hp)
		if sel and Defs.NOISE.get(b.type, 0) > 0:
			_circle(Vector3(b.tx + b.d.w / 2.0, 0.05, b.ty + b.d.h / 2.0), Defs.noise_radius(Defs.NOISE[b.type]), Color(1.0, 0.35, 0.25, 0.4))
		if sel and b.d.has("range"):
			_circle(Vector3(b.tx + b.d.w / 2.0, 0.05, b.ty + b.d.h / 2.0), sim.tower_range(b) / T, Color(1, 0.81, 0.42, 0.6))
	for u in sim.units_in_rect(view):
		if not u.alive:
			continue
		var sel: bool = main.is_selected(u)
		if u.hp < u.max_hp or sel or u.rank > 0:
			if u.team != Defs.Team.PLAYER and not sim.visible_at(u.pos):
				continue
			var big: bool = u.type == "brute" or u.type == "nest"
			var h: float = 2.0 if u.type == "nest" else (1.4 if big else 1.0)
			var sp = _screen(Vector3(u.pos.x / T, h, u.pos.y / T))
			if sp != null:
				if u.hp < u.max_hp or sel:
					_bar(sp, 16 if not big else (56 if u.type == "nest" else 30), u.hp / u.max_hp, u.team != Defs.Team.PLAYER)
				for k in u.rank:   # gold chevrons for veteran ranks
					var cx: float = sp.x + (k - (u.rank - 1) / 2.0) * 6
					draw_polyline(PackedVector2Array([Vector2(cx - 3, sp.y - 4), Vector2(cx, sp.y - 7), Vector2(cx + 3, sp.y - 4)]), Color("#ffd36a"), 2.0)
	if main.placing != "":
		var d: Dictionary = Defs.BUILDINGS[main.placing]
		var g: Vector2i = main.ghost_tile()
		var c := Vector3(g.x + d.w / 2.0, 0.05, g.y + d.h / 2.0)
		if d.has("range"):
			_circle(c, d.range / T, Color(1, 0.81, 0.42, 0.6))
		var nz: int = Defs.NOISE.get(main.placing, 0)
		if nz > 0:   # how far this building's noise carries
			_circle(c, Defs.noise_radius(nz), Color(1.0, 0.35, 0.25, 0.45))
		var label := ""
		if d.has("gather"):
			label = "+%d %s" % [sim.gather_yield(main.placing, g.x, g.y), d.res]
		elif d.has("field"):
			var n: int = sim.gather_yield(main.placing, g.x, g.y)
			label = "+%d food" % n if n > 0 else "No fertile grass here: +0 food"
		if label != "":
			var sp = _screen(c + Vector3(0, 1.6, 0))
			if sp != null:
				var sz := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
				draw_rect(Rect2(sp - Vector2(sz.x / 2 + 6, 18), Vector2(sz.x + 12, 24)), Color(0.06, 0.05, 0.04, 0.75))
				draw_string(font, sp - Vector2(sz.x / 2, 0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("#ffd36b"))
	if main.show_fps:
		draw_string(font, Vector2(get_viewport_rect().size.x - 110, 112), "%d fps" % Engine.get_frames_per_second(), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("#ffd36b"))
	if main.drag_active():
		var r: Rect2 = main.drag_rect_screen()
		draw_rect(r, Color(1, 0.83, 0.42, 0.08))
		draw_rect(r, Color("#ffd36b"), false, 1.5)


func _height(type: String) -> float:
	match type:
		"hearth": return 2.8
		"tower": return 3.6
		"sanctum": return 3.0
		"barracks": return 2.2
		"palisade", "stonewall", "farm": return 1.3
	return 1.9


func _bar(c: Vector2, wd: float, f: float, enemy := false) -> void:
	draw_rect(Rect2(c.x - wd / 2 - 1, c.y - 1, wd + 2, 6), Color(0.05, 0.03, 0.06, 0.85))
	var col := Color("#7bea5a") if f > 0.5 else (Color("#ffcf6a") if f > 0.25 else Color("#ff4a3a"))
	if enemy:
		col = Color("#d04a3a")
	draw_rect(Rect2(c.x - wd / 2, c.y, wd * clampf(f, 0, 1), 4), col)


func _circle(c: Vector3, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 49:
		var a := TAU * i / 48.0
		var sp = _screen(c + Vector3(cos(a) * r, 0, sin(a) * r))
		if sp == null:
			return
		pts.append(sp)
	draw_polyline(pts, col, 1.5, true)
