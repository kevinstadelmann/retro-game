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
				var wd := clampf(b.d.w * 700.0 / main.cam_dist, 24, 120)
				_bar(sp, wd, b.hp / b.max_hp)
				if not b.built():   # construction progress under the health bar
					draw_rect(Rect2(sp.x - wd / 2 - 1, sp.y + 6, wd + 2, 5), Color(0.05, 0.03, 0.06, 0.85))
					draw_rect(Rect2(sp.x - wd / 2, sp.y + 7, wd * b.progress(), 3), Color("#7fc4ff"))
		if b.built() and (not b.queue.is_empty() or b.tech != "") and view.has_point(b.pos):
			_work_bar(b, font)
		if sel and Defs.NOISE.get(b.type, 0) > 0:
			_circle(Vector3(b.tx + b.d.w / 2.0, 0.05, b.ty + b.d.h / 2.0), Defs.noise_radius(Defs.NOISE[b.type]), Color(1.0, 0.35, 0.25, 0.4))
		if sel and b.d.has("range"):
			_circle(Vector3(b.tx + b.d.w / 2.0, 0.05, b.ty + b.d.h / 2.0), sim.tower_range(b) / T, Color(1, 0.81, 0.42, 0.6))
	var shown: Array = sim.units_in_rect(view)
	if main.enemy_bars() and sim.sees_all():
		shown = shown + sim.sleepers_in_rect(view)   # god mode draws them too
	for u in shown:
		if not u.alive:
			continue
		var sel: bool = main.is_selected(u)
		var show_all: bool = u.team != Defs.Team.PLAYER and main.enemy_bars()
		if u.hp < u.max_hp or sel or u.rank > 0 or show_all:
			if u.team != Defs.Team.PLAYER and not sim.visible_at(u.pos):
				continue
			var big: bool = u.type in ["brute", "nest", "behemoth", "thornback", "bloater"]
			var h: float = 2.0 if u.type == "nest" else (2.6 if u.type == "behemoth" else (1.4 if big else 1.0))
			var ip: Vector2 = main.world.smooth[u.id][0] if main.world.smooth.has(u.id) else u.prev.lerp(u.pos, main.sim_alpha)
			var sp = _screen(Vector3(ip.x / T, h, ip.y / T))
			if sp != null:
				if u.hp < u.max_hp or sel or show_all:
					_bar(sp, 16 if not big else (56 if u.type in ["nest", "behemoth"] else 30), u.hp / u.max_hp, u.team != Defs.Team.PLAYER)
				for k in u.rank:   # gold chevrons for veteran ranks
					var cx: float = sp.x + (k - (u.rank - 1) / 2.0) * 6
					draw_polyline(PackedVector2Array([Vector2(cx - 3, sp.y - 4), Vector2(cx, sp.y - 7), Vector2(cx + 3, sp.y - 4)]), Color("#ffd36a"), 2.0)
	_draw_orders()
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
		elif d.get("ley", false):
			var lm: int = sim.ley_yield(main.placing, g.x, g.y)
			label = "+%d mana" % lm if lm > 0 else "Must stand on a ley line"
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


## Where the selection is headed: each unit's route through its waypoints, a marker on every
## stop, the rally flag of selected barracks, and the tiles a selected gatherer works.
func _draw_orders() -> void:
	var marks := {}
	# troops ordered together share one route: drawn once, from the group's centre through the
	# centre of each stop (units whose routes differ, like separate orders, get their own line)
	var groups := {}
	for s in main.selected:
		if s is Sim.Unit and s.alive and s.has_order:
			var key := "%d|%d" % [s.order_id, s.waypoints.size()]
			if not groups.has(key):
				groups[key] = []
			groups[key].append(s)
	for key in groups:
		var g: Array = groups[key]
		var amove: bool = g.any(func(u): return u.amove)
		var col: Color = Color(1.0, 0.42, 0.35, 0.55) if amove else Color(0.45, 0.95, 0.4, 0.5)
		var start := Vector2.ZERO
		var goal := Vector2.ZERO
		for u in g:
			start += u.prev.lerp(u.pos, main.sim_alpha)
			goal += u.order_pos
		start /= g.size()
		goal /= g.size()
		# follow the walking route of the unit nearest the group's centre, so the line bends
		# around buildings the way the troops do
		var lead: Sim.Unit = g[0]
		for u in g:
			if u.pos.distance_squared_to(start) < lead.pos.distance_squared_to(start):
				lead = u
		var pts := [start]
		var bends := 0
		for i in maxi(0, lead.path.size() - 1):
			pts.append(lead.path[i])
			bends += 1
		pts.append(lead.order_pos if lead.path.size() > 1 else goal)
		for wi in g[0].waypoints.size():
			var w := Vector2.ZERO
			for u in g:
				w += u.waypoints[wi]
			pts.append(w / g.size())
		for i in pts.size() - 1:
			_ground_line(pts[i], pts[i + 1], col)
		for i in range(1 + bends, pts.size()):   # markers on the stops, not on the bends
			var mk: Vector2i = Vector2i(int(pts[i].x / 24), int(pts[i].y / 24))
			marks[mk] = [pts[i], col, i == pts.size() - 1]
	for s in main.selected:
		if s is Sim.Building and s.alive:
			if s.has_rally:
				var c: Vector2 = s.pos
				_ground_line(c, s.rally, Color(1.0, 0.83, 0.42, 0.75), 2.5)
				_flag(s.rally, Color("#ffd36b"))
			elif s.d.has("trains") and main.selected.size() == 1:
				_hint(s.pos, "Right-click to set a rally point")
	for k in marks:
		var m: Array = marks[k]
		if m[2]:
			_flag(m[0], Color(m[1], 1.0))
		else:
			var sp = _screen(Vector3(m[0].x / T, 0.05, m[0].y / T))
			if sp != null:
				draw_circle(sp, 4.0, Color(m[1], 0.9))
				draw_arc(sp, 6.5, 0, TAU, 16, Color(0, 0, 0, 0.5), 1.5)


func _ground_line(a: Vector2, b: Vector2, col: Color, width := 1.6) -> void:
	var pa = _screen(Vector3(a.x / T, 0.05, a.y / T))
	var pb = _screen(Vector3(b.x / T, 0.05, b.y / T))
	if pa == null or pb == null:
		return
	var len: float = pa.distance_to(pb)
	var n := maxi(1, int(len / 12.0))
	for i in n:   # dashes
		var f0 := float(i) / n
		var f1 := f0 + 0.55 / n
		draw_line(pa.lerp(pb, f0), pa.lerp(pb, f1), col, width, true)


func _flag(p: Vector2, col: Color) -> void:
	var base = _screen(Vector3(p.x / T, 0.0, p.y / T))
	var tip = _screen(Vector3(p.x / T, 1.1, p.y / T))
	if base == null or tip == null or not (base as Vector2).is_finite() or not (tip as Vector2).is_finite() or absf(tip.x) > 20000.0 or absf(tip.y) > 20000.0:
		return   # behind or far off the screen
	draw_arc(base, 7.0, 0, TAU, 20, Color(col, 0.8), 2.0, true)
	draw_line(base, tip, Color("#2a2016"), 2.5, true)
	var w: float = maxf(8.0, (base.y - tip.y) * 0.55)
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(w, w * 0.3), tip + Vector2(0, w * 0.6)]), col)


func _hint(p: Vector2, text: String) -> void:
	var sp = _screen(Vector3(p.x / T, 2.6, p.y / T))
	if sp == null:
		return
	var font: Font = main.hud.body_font
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	draw_rect(Rect2(sp - Vector2(sz.x / 2 + 6, 16), Vector2(sz.x + 12, 21)), Color(0.06, 0.05, 0.04, 0.7))
	draw_string(font, sp - Vector2(sz.x / 2, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#e6d6b4"))


## Training or research under way: a labelled bar over the building, shown without selecting it.
func _work_bar(b, font: Font) -> void:
	var sp = _screen(Vector3(b.tx + b.d.w / 2.0, _height(b.type) + 0.9, b.ty + b.d.h / 2.0))
	if sp == null:
		return
	var label := ""
	var f := 0.0
	var col := Color("#ffcf6a")
	if b.tech != "":
		var t: Dictionary = Defs.TECHS[b.tech]
		label = t.name + ((" +%d" % b.tech_queue.size()) if not b.tech_queue.is_empty() else "")
		f = b.tech_t / t.time
		col = Color("#8fc4ff")
	elif not b.tech_queue.is_empty():
		label = Defs.TECHS[b.tech_queue[0]].name + " (waiting)"
		col = Color("#8fc4ff")
	else:
		label = Defs.UNITS[b.queue[0]].name + ((" +%d" % (b.queue.size() - 1)) if b.queue.size() > 1 else "")
		f = b.qt / Defs.train_time(b.queue[0])
	var wd := clampf(b.d.w * 900.0 / main.cam_dist, 60, 140)
	var fs := 13
	var sz := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var top: float = sp.y - 18
	draw_rect(Rect2(sp.x - maxf(wd, sz.x + 8) / 2, top - 2, maxf(wd, sz.x + 8), 26), Color(0.05, 0.04, 0.03, 0.72))
	draw_string(font, Vector2(sp.x - sz.x / 2, top + 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#efe2c2"))
	draw_rect(Rect2(sp.x - wd / 2, top + 16, wd, 5), Color(0.15, 0.12, 0.1, 0.9))
	draw_rect(Rect2(sp.x - wd / 2, top + 16, wd * clampf(f, 0, 1), 5), col)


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
