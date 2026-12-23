class_name GameMap
extends RefCounted
## Terrain, building occupancy, the Gloam flow field and player pathfinding.

const T := Defs.T
const MW := Defs.MW
const MH := Defs.MH
const GRASS := Defs.Terrain.GRASS
const TREE := Defs.Terrain.TREE
const ROCK := Defs.Terrain.ROCK
const WATER := Defs.Terrain.WATER
const MEADOW := Defs.Terrain.MEADOW
## Map generator version. 2: more open land (fewer forests and rocks, a wider village clearing).
## Saves keep the version they were made with, since their terrain is rebuilt from the seed.
const GEN_V := 2
var gen_v := GEN_V
## Ley lines: glowing veins of mana across open ground (1 = ley). Walkable, buildable; only
## Mana Wells care. Maps from before version 2 have none (their wells draw a flat amount).
var ley := PackedByteArray()

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

var terr := PackedByteArray()
var occ := PackedInt32Array()     # building id per tile, 0 = empty
var claim := PackedInt32Array()   # gatherer id that harvests this tile, 0 = free
var trail := PackedByteArray()   # 1 = dirt trail (cosmetic)
var reach := PackedByteArray()   # 1 = can walk to the hearth from here
var flow := PackedInt32Array()    # Gloam distance-to-hearth (integer costs, 10 per straight step)
var rng := RandomNumberGenerator.new()
var astar := AStarGrid2D.new()
var blocked_mask := PackedByteArray()  # 1 = terrain blocks walking (terrain never changes in play)
var center := Vector2i(MW / 2, MH / 2)


var world := "vale"


func generate(seed_value: int, world_id := "vale", version := GEN_V) -> void:
	world = world_id
	gen_v = version
	var wd: Dictionary = Defs.WORLDS[world_id]
	var open_f := 0.07 if version >= 2 else 0.0   # thresholds raised: fewer trees and rocks
	var open_r := 0.04 if version >= 2 else 0.0
	var clearing := 16.0 if version >= 2 else 13.0
	rng.seed = seed_value
	terr.resize(MW * MH)
	trail.resize(MW * MH)
	trail.fill(0)
	occ.resize(MW * MH)
	occ.fill(0)
	claim.resize(MW * MH)
	claim.fill(0)
	flow.resize(MW * MH)
	var forest := FastNoiseLite.new()
	forest.seed = seed_value
	forest.frequency = 0.09
	var rock := FastNoiseLite.new()
	rock.seed = seed_value + 1
	rock.frequency = 0.12
	var water := FastNoiseLite.new()
	water.seed = seed_value + 2
	water.frequency = 0.05
	for y in MH:
		for x in MW:
			var d := Vector2(x - center.x, y - center.y).length()
			var t := GRASS
			if water.get_noise_2d(x, y) > wd.water:
				t = WATER
			elif rock.get_noise_2d(x, y) > wd.rock + open_r:
				t = ROCK
			elif forest.get_noise_2d(x, y) + rng.randf() * 0.15 > wd.forest + open_f:
				t = TREE
			if wd.cave:
				# the cavern wall: thick rock all round the map edge (the trails tunnel through it)
				var edge_d := mini(mini(x, y), mini(MW - 1 - x, MH - 1 - y))
				if edge_d < 6 + int((rock.get_noise_2d(x * 2.0, y * 2.0) + 0.5) * 6.0):
					t = ROCK
			# a wide, open clearing for the village, ragged at its edge
			var edge := clearing + forest.get_noise_2d(x * 3.0, y * 3.0) * 4.0
			if d < edge:
				t = GRASS
			elif d < 20 and t == WATER:
				t = GRASS
			terr[y * MW + x] = t
	# guarantee wood and stone near the start
	for k in 4:
		var a := rng.randf() * TAU
		var r := 12.0 + rng.randf() * 3.0
		_clump(center.x + int(cos(a) * r), center.y + int(sin(a) * r), TREE, 2)
	for k in 2:
		var a := rng.randf() * TAU
		var r := 13.0 + rng.randf() * 3.0
		_clump(center.x + int(cos(a) * r), center.y + int(sin(a) * r), ROCK, 1)
	# forests and rocks block movement, so cut a few winding trails from the hearth to the map edges
	for target in [Vector2i(center.x, 1), Vector2i(center.x, MH - 2), Vector2i(1, center.y), Vector2i(MW - 2, center.y)]:
		_trail(center, target + Vector2i(rng.randi_range(-40, 40) * int(target.x == center.x), rng.randi_range(-40, 40) * int(target.y == center.y)))
	_meadows(seed_value, wd)
	_compute_reach()
	ley.resize(MW * MH)
	ley.fill(0)
	if version >= 2:
		_ley_lines(seed_value)
	_setup_astar()


func _trail(from: Vector2i, to: Vector2i) -> void:
	var p := Vector2(from)
	var guard := 0
	while p.distance_to(Vector2(to)) > 1.5 and guard < 400:
		guard += 1
		var dir := (Vector2(to) - p).normalized().rotated(rng.randf_range(-0.9, 0.9))
		p += dir
		p = p.clamp(Vector2(1, 1), Vector2(MW - 2, MH - 2))
		for oy in range(0, 2):
			for ox in range(0, 2):
				var x := int(p.x) + ox
				var y := int(p.y) + oy
				if in_map(x, y):
					terr[y * MW + x] = GRASS
					if Vector2(x - center.x, y - center.y).length() > 4:
						trail[y * MW + x] = 1


## Fertile grass grows in patches on open ground; bare ground stays in between.
## A few patches always sit inside the village clearing so the first farms have a home.
func _meadows(seed_value: int, wd: Dictionary) -> void:
	var n := FastNoiseLite.new()
	n.seed = seed_value + 5
	n.frequency = 0.08
	for y in MH:
		for x in MW:
			var i := y * MW + x
			if terr[i] == GRASS and trail[i] == 0 and n.get_noise_2d(x, y) > wd.meadow:
				terr[i] = MEADOW
	# oases: fertile ground hugs the water
	var near: int = wd.meadow_by_water
	if near > 0:
		var src := terr.duplicate()
		for y in MH:
			for x in MW:
				if src[y * MW + x] != WATER:
					continue
				for oy in range(-near, near + 1):
					for ox in range(-near, near + 1):
						var px := x + ox
						var py := y + oy
						if in_map(px, py) and terr[py * MW + px] == GRASS and trail[py * MW + px] == 0 and ox * ox + oy * oy <= near * near:
							terr[py * MW + px] = MEADOW
	for k in 3:
		var a := rng.randf() * TAU
		var r := 6.0 + rng.randf() * 4.0
		var c := center + Vector2i(int(cos(a) * r), int(sin(a) * r))
		for y in range(-3, 4):
			for x in range(-3, 4):
				if x * x + y * y <= 9 + rng.randi() % 3 and in_map(c.x + x, c.y + y) and terr[(c.y + y) * MW + c.x + x] == GRASS:
					terr[(c.y + y) * MW + c.x + x] = MEADOW
	# keep the hearth's own patch bare
	for y in range(-3, 4):
		for x in range(-3, 4):
			if terr[(center.y + y) * MW + center.x + x] == MEADOW:
				terr[(center.y + y) * MW + center.x + x] = GRASS


func has_ley() -> bool:
	return gen_v >= 2


func ley_at(x: int, y: int) -> bool:
	return in_map(x, y) and ley[y * MW + x] == 1


## Thin winding veins out in the wilds (never in the village clearing), from their own noise so
## the rest of the map comes out the same. At least a couple of veins sit a fair walk out.
func _ley_lines(seed_value: int) -> void:
	var n := FastNoiseLite.new()
	n.seed = seed_value + 9
	n.frequency = 0.016
	n.fractal_type = FastNoiseLite.FRACTAL_NONE   # smooth contours: long unbroken veins, not blots
	var where := FastNoiseLite.new()   # only some regions of the map carry ley at all
	where.seed = seed_value + 10
	where.frequency = 0.02
	where.fractal_type = FastNoiseLite.FRACTAL_NONE
	var lrng := RandomNumberGenerator.new()
	lrng.seed = seed_value + 9
	var near := 0
	for y in MH:
		for x in MW:
			var d := Vector2(x - center.x, y - center.y).length()
			if d < 26 or blocked_t(x, y):
				continue
			if absf(n.get_noise_2d(x, y)) < 0.03 and where.get_noise_2d(x, y) > 0.15:
				ley[y * MW + x] = 1
				if d < 46 and reach[y * MW + x]:
					near += 1
	var tries := 0
	while near < 14 and tries < 40:   # make sure there is something to find within reach
		tries += 1
		var a := lrng.randf() * TAU
		var r := lrng.randf_range(30.0, 40.0)
		var p := Vector2(center) + Vector2(cos(a), sin(a)) * r
		var dir := Vector2(cos(a + PI / 2), sin(a + PI / 2))
		for k in 12:
			var q := p + dir * (k - 6) + Vector2(sin(k * 0.7), cos(k * 0.5)) * 0.8
			var x := int(q.x)
			var y := int(q.y)
			if in_map(x, y) and not blocked_t(x, y) and ley[y * MW + x] == 0:
				ley[y * MW + x] = 1
				if reach[y * MW + x]:
					near += 1


func _compute_reach() -> void:
	reach.resize(MW * MH)
	reach.fill(0)
	var q: Array[int] = [center.y * MW + center.x]
	reach[q[0]] = 1
	var head := 0
	while head < q.size():
		var i: int = q[head]
		head += 1
		var x := i % MW
		var y := i / MW
		for k in 4:
			var dv: Vector2i = DIRS[k]
			var nx := x + dv.x
			var ny := y + dv.y
			if in_map(nx, ny) and not blocked_t(nx, ny) and not reach[ny * MW + nx]:
				reach[ny * MW + nx] = 1
				q.append(ny * MW + nx)


func _clump(cx: int, cy: int, t: int, r: int) -> void:
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if x * x + y * y <= r * r + 1 and in_map(cx + x, cy + y):
				terr[(cy + y) * MW + cx + x] = t


func _setup_astar() -> void:
	blocked_mask.resize(MW * MH)
	for i in MW * MH:
		blocked_mask[i] = 1 if blocked_t(i % MW, i / MW) else 0
	astar.region = Rect2i(0, 0, MW, MH)
	astar.cell_size = Vector2(T, T)
	astar.offset = Vector2(T / 2.0, T / 2.0)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for y in MH:
		for x in MW:
			if blocked_t(x, y):
				astar.set_point_solid(Vector2i(x, y), true)


func in_map(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < MW and y < MH


func t_at(x: int, y: int) -> int:
	return terr[y * MW + x] if in_map(x, y) else ROCK


## Water, rock and forest all block movement (for your troops and for the Gloam).
func blocked_t(x: int, y: int) -> bool:
	var t := t_at(x, y)
	return t != GRASS and t != MEADOW


func open_t(x: int, y: int) -> bool:
	return in_map(x, y) and not blocked_t(x, y)


func occ_at(x: int, y: int) -> int:
	return occ[y * MW + x] if in_map(x, y) else 0


func set_occupied(tx: int, ty: int, w: int, h: int, id: int) -> void:
	for y in range(ty, ty + h):
		for x in range(tx, tx + w):
			occ[y * MW + x] = id
			astar.set_point_solid(Vector2i(x, y), id != 0 or blocked_t(x, y))


func count_near(tx: int, ty: int, t: int) -> int:
	var n := 0
	for y in range(-3, 4):
		for x in range(-3, 4):
			if x * x + y * y <= 10 and t_at(tx + x, ty + y) == t:
				n += 1
	return n


## Indices of fertile tiles a farm at (tx, ty) would work: its 2x2 plot plus one ring, unclaimed only.
func free_field(tx: int, ty: int, w: int, h: int, t: int) -> Array:
	var out := []
	for y in range(ty - 1, ty + h + 1):
		for x in range(tx - 1, tx + w + 1):
			if in_map(x, y) and terr[y * MW + x] == t and claim[y * MW + x] == 0:
				out.append(y * MW + x)
	return out


## Indices of tiles of type t within gather radius that no gatherer has claimed yet.
func free_near(tx: int, ty: int, t: int) -> Array:
	var out := []
	for y in range(-3, 4):
		for x in range(-3, 4):
			var px := tx + x
			var py := ty + y
			if x * x + y * y <= 10 and in_map(px, py) and t_at(px, py) == t and claim[py * MW + px] == 0:
				out.append(py * MW + px)
	return out


## Dijkstra from the hearth with a bucket queue (edge costs are small integers).
## Buildings are passable at a high cost: the Gloam chews through them. extra[i] is that cost.
## Pure function of its inputs, so it can run on a worker thread while the game plays on.
func compute_flow(hearth_rect: Rect2i, extra: PackedInt32Array) -> PackedInt32Array:
	var f := PackedInt32Array()
	f.resize(MW * MH)
	f.fill(1 << 30)
	const B := 512
	var buckets: Array = []
	for i in B:
		var arr: Array[int] = []
		buckets.append(arr)
	var pending := 0
	for y in range(hearth_rect.position.y, hearth_rect.end.y):
		for x in range(hearth_rect.position.x, hearth_rect.end.x):
			f[y * MW + x] = 0
			buckets[0].append(y * MW + x)
			pending += 1
	var bl := blocked_mask
	var d := 0
	while pending > 0:
		var slot := d % B
		var bk: Array[int] = buckets[slot]
		if bk.is_empty():
			d += 1
			continue
		var fresh: Array[int] = []
		buckets[slot] = fresh
		pending -= bk.size()
		for i in bk:
			if f[i] != d:
				continue
			var x := i % MW
			var y := i / MW
			for k in 8:
				var dv: Vector2i = DIRS[k]
				var nx := x + dv.x
				var ny := y + dv.y
				if nx < 0 or ny < 0 or nx >= MW or ny >= MH:
					continue
				var ni := ny * MW + nx
				if bl[ni]:
					continue
				if k >= 4 and (bl[y * MW + nx] or bl[ny * MW + x]):
					continue
				var nd := d + (14 if k >= 4 else 10) + extra[ni]
				if nd < f[ni]:
					f[ni] = nd
					buckets[nd % B].append(ni)
					pending += 1
		d += 1
	return f


func build_flow(hearth_rect: Rect2i, extra: PackedInt32Array) -> void:
	flow = compute_flow(hearth_rect, extra)


## Next tile downhill on the flow field, or (-1,-1) if none.
func flow_step(tx: int, ty: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bv := flow[ty * MW + tx] if in_map(tx, ty) else (1 << 30)
	for dv in DIRS:
		var nx: int = tx + dv.x
		var ny: int = ty + dv.y
		if not in_map(nx, ny):
			continue
		var v := flow[ny * MW + nx]
		if v < bv:
			bv = v
			best = Vector2i(nx, ny)
	return best


func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var a := Vector2i(clampi(int(from.x / T), 0, MW - 1), clampi(int(from.y / T), 0, MH - 1))
	var b := Vector2i(clampi(int(to.x / T), 0, MW - 1), clampi(int(to.y / T), 0, MH - 1))
	if astar.is_point_solid(b):
		b = _nearest_open(b)
		if b.x < 0:
			return PackedVector2Array()
	var was_solid := astar.is_point_solid(a)
	if was_solid:
		astar.set_point_solid(a, false)  # unit standing on an edge: let it walk off
	var p := astar.get_point_path(a, b, true)
	if was_solid:
		astar.set_point_solid(a, true)
	if p.size() > 0:
		p.remove_at(0)
	return p


func _nearest_open(g: Vector2i) -> Vector2i:
	for r in range(1, 6):
		var best := Vector2i(-1, -1)
		var bd := 1 << 30
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var c := g + Vector2i(x, y)
				if in_map(c.x, c.y) and not astar.is_point_solid(c) and x * x + y * y < bd:
					bd = x * x + y * y
					best = c
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)
