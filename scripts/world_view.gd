extends Node2D
## Draws the simulation.
## layer 0: units, buildings, trees and rocks, depth-sorted (under the fog)
## layer 1: overlay above the fog: placement ghost, selection box, range rings
## layer 2: additive glow effects: fire, magic, sparks, lit windows (under the fog)

const T := Defs.T
const S := Sprites.DRAW_SCALE

var sim: Sim
var main  # main.gd, for selection / placing / drag state / night factor
var layer := 0
var deco_rows: Array = []   # per tile row: [[feet pos, texture, scale, flip], ...]


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if layer == 2:
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		material = m


func _process(_dt: float) -> void:
	queue_redraw()


## Trees and boulders as depth-sorted props, a little jittered so forests don't look like a grid.
func build_decorations() -> void:
	deco_rows.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = sim.map.rng.seed + 99
	for y in Defs.MH:
		var row := []
		for x in Defs.MW:
			var t := sim.map.t_at(x, y)
			if t == Defs.Terrain.TREE:
				var n := 2 if rng.randf() < 0.45 else 1
				for i in n:
					var p := Vector2(x * T + 8 + rng.randf_range(-4, 4), y * T + 14 + rng.randf_range(-3, 2) - i * 5)
					row.append([p, Sprites.trees[rng.randi_range(0, Sprites.trees.size() - 1)], rng.randf_range(0.85, 1.15), rng.randf() < 0.5])
			elif t == Defs.Terrain.ROCK:
				row.append([Vector2(x * T + 8 + rng.randf_range(-2, 2), y * T + 14), Sprites.rocks[rng.randi_range(0, Sprites.rocks.size() - 1)], rng.randf_range(0.9, 1.2), rng.randf() < 0.5])
		row.sort_custom(func(a, b): return a[0].y < b[0].y)
		deco_rows.append(row)


func _draw() -> void:
	if sim == null:
		return
	match layer:
		0: _draw_entities()
		1: _draw_overlay()
		2: _draw_glow()


func _view_rect() -> Rect2:
	var cam: Camera2D = main.camera
	var size := get_viewport_rect().size / cam.zoom
	return Rect2(cam.position - size / 2.0, size).grow(64)


func _draw_entities() -> void:
	var view := _view_rect()
	if main.placing != "":
		for b in sim.buildings:
			if b.d.has("warm"):
				draw_circle(b.pos, b.d.warm * T, Color(1, 0.6, 0.24, 0.10))
	var items := []
	for b in sim.buildings:
		if not view.has_point(b.pos):
			continue
		if b.type == "farm":
			_draw_building(b)
		else:
			items.append([b.rect().end.y - 0.5, b])
	if not deco_rows.is_empty():
		var y0 := clampi(int(view.position.y / T) - 1, 0, Defs.MH - 1)
		var y1 := clampi(int(view.end.y / T) + 2, 0, Defs.MH - 1)
		for y in range(y0, y1 + 1):
			for dco in deco_rows[y]:
				if view.has_point(dco[0]):
					items.append([dco[0].y, dco])
	for u in sim.units:
		if view.has_point(u.pos) and (u.team == Defs.Team.PLAYER or sim.visible_at(u.pos)):
			items.append([u.pos.y, u])
	items.sort_custom(func(a, b): return a[0] < b[0])
	for it in items:
		var o = it[1]
		if o is Sim.Building:
			_draw_building(o)
		elif o is Sim.Unit:
			_draw_unit(o)
		else:
			_draw_deco(o)
	for s in sim.shots:
		if s.splash > 0:
			continue  # fireballs are drawn as glows
		var f: float = s.t / s.dur
		var p: Vector2 = s.from.lerp(s.to_pos, f)
		var dir: Vector2 = (s.to_pos - s.from).normalized()
		draw_line(p - dir * 5, p, Color(0.95, 0.9, 0.75), 0.8, true)  # arrow / bolt


func _draw_deco(dco: Array) -> void:
	var tex: Texture2D = dco[1]
	var sc: float = dco[2]
	var sz := tex.get_size() * S * sc
	var r := Rect2(dco[0] - Vector2(sz.x / 2, sz.y - 2 * sc), sz)
	if dco[3]:
		r = Rect2(r.position + Vector2(r.size.x, 0), Vector2(-r.size.x, r.size.y))
	draw_texture_rect(tex, r, false)


func _draw_building(b: Sim.Building) -> void:
	var tex: Texture2D = Sprites.buildings[b.type]
	var lift: float = Sprites.building_lift[b.type]
	var w: float = b.d.w * T
	var h: float = b.d.h * T
	draw_texture_rect(Sprites.shadow, Rect2(b.tx * T - 2, (b.ty + b.d.h) * T - 5, w + 4, 8), false, Color(1, 1, 1, 0.45))
	draw_texture_rect(tex, Rect2(b.tx * T, b.ty * T - lift, w, h + lift), false, Color(2.2, 2.2, 2.2) if b.hit > 0 else Color.WHITE)
	var sel: bool = main.is_selected(b)
	if b.hp < b.max_hp or sel:
		_hp_bar(Vector2(b.pos.x, b.ty * T - lift + 4), maxf(w - 4, 12), b.hp / b.max_hp)
	if sel:
		_sel_ring(Vector2(b.pos.x, (b.ty + b.d.h) * T - 2), w * 0.62)
		if b.d.has("range"):
			draw_arc(b.pos, b.d.range, 0, TAU, 64, Color(1, 0.81, 0.42, 0.35), 1.0, true)


func _draw_unit(u: Sim.Unit) -> void:
	var pair: Array = Sprites.units[u.type]
	var tex: Texture2D = pair[0] if u.face > 0 else pair[1]
	var sz := tex.get_size() * S
	var anchor: Vector2 = Sprites.unit_anchor[u.type]
	if u.face < 0:
		anchor.x = sz.x - anchor.x
	var bob := absf(sin(u.anim)) * 0.8
	var lunge := Vector2.ZERO
	if u.target != null and u.target.alive and u.cd > u.d.rate - 0.18:
		lunge = (u.target.pos - u.pos).normalized() * 2.0  # strike!
	var feet := u.pos + lunge
	var r: float = u.d.r
	draw_texture_rect(Sprites.shadow, Rect2(u.pos.x - r * 1.6, u.pos.y - r * 0.5, r * 3.2, r * 1.1), false, Color(1, 1, 1, 0.55))
	var sel: bool = main.is_selected(u)
	if sel:
		_sel_ring(u.pos, r * 1.5)
	draw_texture_rect(tex, Rect2(feet - anchor - Vector2(0, bob), sz), false, Color(2.6, 2.6, 2.6) if u.hit > 0 else Color.WHITE)
	if u.hp < u.max_hp or sel:
		_hp_bar(Vector2(u.pos.x, u.pos.y - anchor.y - 2), 11, u.hp / u.max_hp)


func _sel_ring(c: Vector2, rx: float) -> void:
	draw_set_transform(c, 0, Vector2(1, 0.45))
	draw_arc(Vector2.ZERO, rx, 0, TAU, 32, Color("#ffd36b"), 1.6, true)
	draw_set_transform(Vector2.ZERO)


func _hp_bar(c: Vector2, w: float, f: float) -> void:
	draw_rect(Rect2(c.x - w / 2 - 0.8, c.y - 0.8, w + 1.6, 3.1), Color(0.05, 0.03, 0.06, 0.85))
	var col := Color("#7bea5a") if f > 0.5 else (Color("#ffcf6a") if f > 0.25 else Color("#ff4a3a"))
	draw_rect(Rect2(c.x - w / 2, c.y, w * clampf(f, 0, 1), 1.5), col)


# ---------------------------------------------------------------- glow layer (additive)

func _glow(p: Vector2, radius: float, c: Color) -> void:
	draw_texture_rect(Sprites.glow, Rect2(p - Vector2(radius, radius), Vector2(radius * 2, radius * 2)), false, c)


func _draw_glow() -> void:
	var view := _view_rect()
	var t := sim.game_time + Time.get_ticks_msec() / 1000.0 * 0.0
	var night: float = main.night
	for b in sim.buildings:
		if not view.has_point(b.pos):
			continue
		var base := Vector2(b.tx * T, b.ty * T)
		var w: float = b.d.w * T
		match b.type:
			"hearth":
				var f := 1.0 + sin(t * 9.0) * 0.08 + sin(t * 23.0) * 0.05
				_glow(base + Vector2(w / 2, -3), 16 * f, Color(1, 0.55, 0.15, 0.9))
				_glow(base + Vector2(w / 2, -6), 8 * f, Color(1, 0.85, 0.4, 0.9))
				for i in 5:  # rising embers
					var ph := fmod(t * 0.6 + i * 0.21, 1.0)
					_glow(base + Vector2(w / 2 + sin(t * 2 + i * 1.7) * 5, -6 - ph * 26), 2.2 * (1 - ph), Color(1, 0.6, 0.2, 1 - ph))
			"lantern":
				_glow(base + Vector2(T / 2.0 + 4, -0.5), 5 + night * 4, Color(1, 0.75, 0.3, 0.6 + 0.2 * sin(t * 5 + b.id)))
			"cottage":
				if night > 0.2:
					_glow(base + Vector2(7.7, 21.7), 4, Color(1, 0.7, 0.3, night * 0.7))
					_glow(base + Vector2(w - 7.7, 21.7), 4, Color(1, 0.7, 0.3, night * 0.7))
			"manawell":
				_glow(base + Vector2(w / 2, 22), 12, Color(0.55, 0.35, 1, 0.55 + 0.15 * sin(t * 3 + b.id)))
				for i in 4:
					var ph := fmod(t * 0.4 + i * 0.25, 1.0)
					_glow(base + Vector2(w / 2 + sin(t + i * 2.1) * 6, 22 - ph * 30), 1.8, Color(0.75, 0.6, 1, 1 - ph))
			"sanctum":
				_glow(base + Vector2(w / 2, -8), 8 + sin(t * 3) * 1.5, Color(0.6, 0.4, 1, 0.75))
	for u in sim.units:
		if not view.has_point(u.pos):
			continue
		if u.team == Defs.Team.PLAYER:
			match u.type:
				"mage":
					_glow(u.pos + Vector2(8.4 * u.face, -25.5), 4.5, Color(1, 0.55, 0.15, 0.8))
				"cleric":
					_glow(u.pos + Vector2(6.9 * u.face, -24.5), 4.5, Color(1, 0.9, 0.5, 0.7))
				"paladin":
					_glow(u.pos + Vector2(0, -10), 11, Color(1, 0.85, 0.4, 0.10 + 0.05 * sin(t * 2 + u.id)))
		elif night > 0.3 and sim.visible_at(u.pos):  # Gloam eyes burn in the dark
			_glow(u.pos + Vector2(4 * u.face, -27 if u.type == "brute" else -16), 2.5, Color(1, 0.3, 0.6, night * 0.8))
	for s in sim.shots:
		if s.splash <= 0:
			continue
		var f: float = s.t / s.dur
		var p: Vector2 = s.from.lerp(s.to_pos, f) - Vector2(0, sin(f * PI) * 14)
		var f2 := maxf(0.0, f - 0.12)
		_glow(p, 9, Color(1, 0.45, 0.1, 0.9))
		_glow(p, 4, Color(1, 0.9, 0.5, 1))
		_glow(s.from.lerp(s.to_pos, f2) - Vector2(0, sin(f2 * PI) * 14), 5, Color(1, 0.3, 0.05, 0.5))
	for p in sim.bursts:
		var c: Color = p.c
		_glow(p.p, 3.0 * clampf(p.t * 2.0, 0.3, 1.0), Color(c.r, c.g, c.b, clampf(p.t * 1.8, 0, 1)))


# ---------------------------------------------------------------- overlay

func _draw_overlay() -> void:
	if main.placing != "":
		var d: Dictionary = Defs.BUILDINGS[main.placing]
		var g: Vector2i = main.ghost_tile()
		var ok: bool = sim.can_place(main.placing, g.x, g.y) and sim.why_not(main.placing) == ""
		var r := Rect2(g.x * T, g.y * T, d.w * T, d.h * T)
		var tex: Texture2D = Sprites.buildings[main.placing]
		var lift: float = Sprites.building_lift[main.placing]
		draw_texture_rect(tex, Rect2(r.position - Vector2(0, lift), r.size + Vector2(0, lift)), false, Color(0.7, 1, 0.7, 0.6) if ok else Color(1, 0.5, 0.5, 0.6))
		draw_rect(r, Color("#7bea5a") if ok else Color("#ff4a3a"), false, 1.0)
		if d.has("range"):
			draw_arc(r.get_center(), d.range, 0, TAU, 64, Color(1, 0.81, 0.42, 0.35), 1.0, true)
		if d.has("gather"):
			for y in range(-3, 4):
				for x in range(-3, 4):
					if x * x + y * y <= 10 and sim.map.t_at(g.x + x, g.y + y) == d.gather:
						draw_rect(Rect2((g.x + x) * T, (g.y + y) * T, T, T), Color(1, 0.81, 0.42, 0.22))
			draw_string(main.hud.body_font, Vector2(g.x * T, g.y * T - lift - 2), "+%d %s" % [sim.gather_yield(main.placing, g.x, g.y), d.res],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#ffd36b"))
	if main.drag_active():
		var r: Rect2 = main.drag_rect_world()
		draw_rect(r, Color(1, 0.83, 0.42, 0.08))
		draw_rect(r, Color("#ffd36b"), false, 1.0)
