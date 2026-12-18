extends Node2D
## Draws the simulation. One node per layer: entities (layer 0) sit under the fog,
## the overlay (layer 1: placement ghost, selection box, range rings) sits above it.

const T := Defs.T

var sim: Sim
var main  # main.gd, for selection / placing / drag state
var layer := 0


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	if layer == 0:
		_draw_entities()
	else:
		_draw_overlay()


func _view_rect() -> Rect2:
	var cam: Camera2D = main.camera
	var size := get_viewport_rect().size / cam.zoom
	return Rect2(cam.position - size / 2.0, size).grow(48)


func _draw_entities() -> void:
	var view := _view_rect()
	var t := sim.game_time
	# warm glow while placing
	if main.placing != "":
		for b in sim.buildings:
			if b.d.has("warm"):
				draw_circle(b.pos, b.d.warm * T, Color(1, 0.6, 0.24, 0.09))
	var items := []
	for b in sim.buildings:
		if not view.has_point(b.pos):
			continue
		if b.d.get("flat", false):
			_draw_building(b, t)
		else:
			items.append([b.rect().end.y, b])
	for u in sim.units:
		if view.has_point(u.pos) and (u.team == Defs.Team.PLAYER or sim.visible_at(u.pos)):
			items.append([u.pos.y, u])
	items.sort_custom(func(a, b): return a[0] < b[0])
	for it in items:
		if it[1] is Sim.Building:
			_draw_building(it[1], t)
		else:
			_draw_unit(it[1])
	for s in sim.shots:
		var f: float = s.t / s.dur
		var p: Vector2 = s.from.lerp(s.to_pos, f)
		if s.splash > 0:
			p.y -= sin(f * PI) * 14
			draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), s.col)
			draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), Color("#ffcf6a"))
		else:
			draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), s.col)
	for p in sim.bursts:
		draw_rect(Rect2(p.p, Vector2(2, 2)), p.c)


func _draw_building(b: Sim.Building, t: float) -> void:
	var tex: Texture2D = Sprites.buildings[b.type]
	var lift: int = Sprites.building_lift[b.type]
	var o := Vector2(b.tx * T, b.ty * T - lift)
	draw_texture(tex, o, Color(2, 2, 2) if b.hit > 0 else Color.WHITE)
	var w: int = b.d.w * T
	var h: int = b.d.h * T
	var base := Vector2(b.tx * T, b.ty * T)
	match b.type:  # animated bits
		"hearth":
			var f := sin(t * 9) * 1.5
			draw_rect(Rect2(base + Vector2(w / 2 - 4, h - 14 + f), Vector2(8, 8 - f)), Color("#ff9a3c"))
			draw_rect(Rect2(base + Vector2(w / 2 - 2, h - 11 + f), Vector2(4, 5 - f)), Color("#ffcf6a"))
		"lantern":
			draw_rect(Rect2(base + Vector2(6, 2), Vector2(4, 4)), Color(1, 0.81, 0.42, 0.7 + sin(t * 5 + b.id) * 0.3))
		"manawell":
			var a := 0.6 + sin(t * 3 + b.id) * 0.4
			draw_rect(Rect2(base + Vector2(8, 13), Vector2(w - 16, 4)), Color(0.72, 0.55, 1, a))
			draw_rect(Rect2(base + Vector2(w / 2 - 1, 2 + sin(t * 4) * 2), Vector2(2, 8)), Color(0.89, 0.82, 1, a))
		"sanctum":
			var a := 0.6 + sin(t * 3 + b.id) * 0.4
			draw_rect(Rect2(base + Vector2(w / 2 - 1, 2), Vector2(2, 4)), Color(0.89, 0.82, 1, a))
	var sel: bool = main.is_selected(b)
	if b.hp < b.max_hp or sel:
		_hp_bar(Vector2(b.pos.x, b.ty * T - 4), w - 2, b.hp / b.max_hp)
	if sel:
		draw_rect(b.rect().grow(1), Color("#ffcf6a"), false, 1.0)
		if b.d.has("range"):
			draw_arc(b.pos, b.d.range, 0, TAU, 48, Color(1, 0.81, 0.42, 0.35), 1.0)


func _draw_unit(u: Sim.Unit) -> void:
	var pair: Array = Sprites.units[u.type]
	var tex: Texture2D = pair[0] if u.face > 0 else pair[1]
	var sz := tex.get_size()
	var bob := 1.0 if sin(u.anim) > 0 else 0.0
	draw_rect(Rect2(u.pos.x - sz.x / 2 + 1, u.pos.y, sz.x - 2, 2), Color(0.04, 0.04, 0.06, 0.5))
	draw_texture(tex, Vector2(round(u.pos.x - sz.x / 2), round(u.pos.y - sz.y + 1 - bob)), Color(2.5, 2.5, 2.5) if u.hit > 0 else Color.WHITE)
	var sel: bool = main.is_selected(u)
	if sel:
		draw_arc(u.pos + Vector2(0, 1), 7, 0, TAU, 16, Color("#ffcf6a"), 1.0)
	if u.hp < u.max_hp or sel:
		_hp_bar(Vector2(u.pos.x, u.pos.y - sz.y - 3), 10, u.hp / u.max_hp)


func _hp_bar(c: Vector2, w: float, f: float) -> void:
	draw_rect(Rect2(c.x - w / 2 - 1, c.y - 1, w + 2, 4), Color("#0b0a10"))
	var col := Color("#6fd34a") if f > 0.5 else (Color("#ffcf6a") if f > 0.25 else Color("#ff4a3a"))
	draw_rect(Rect2(c.x - w / 2, c.y, w * clampf(f, 0, 1), 2), col)


func _draw_overlay() -> void:
	if main.placing != "":
		var d: Dictionary = Defs.BUILDINGS[main.placing]
		var g: Vector2i = main.ghost_tile()
		var ok: bool = sim.can_place(main.placing, g.x, g.y) and sim.why_not(main.placing) == ""
		var r := Rect2(g.x * T, g.y * T, d.w * T, d.h * T)
		draw_rect(r, Color(0.43, 0.83, 0.29, 0.33) if ok else Color(1, 0.29, 0.23, 0.33))
		draw_rect(r, Color("#6fd34a") if ok else Color("#ff4a3a"), false, 1.0)
		if d.has("range"):
			draw_arc(r.get_center(), d.range, 0, TAU, 48, Color(1, 0.81, 0.42, 0.35), 1.0)
		if d.has("gather"):
			for y in range(-3, 4):
				for x in range(-3, 4):
					if x * x + y * y <= 10 and sim.map.t_at(g.x + x, g.y + y) == d.gather:
						draw_rect(Rect2((g.x + x) * T, (g.y + y) * T, T, T), Color(1, 0.81, 0.42, 0.25))
			draw_string(ThemeDB.fallback_font, Vector2(g.x * T, g.y * T - 2), "+%d" % sim.gather_yield(main.placing, g.x, g.y),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color("#ffcf6a"))
	if main.drag_active():
		draw_rect(main.drag_rect_world(), Color("#ffcf6a"), false, 1.0)
