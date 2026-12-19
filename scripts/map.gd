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
var center := Vector2i(MW / 2, MH / 2)


func generate(seed_value: int) -> void:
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
			if water.get_noise_2d(x, y) > 0.38:
				t = WATER
			elif rock.get_noise_2d(x, y) > 0.42:
				t = ROCK
			elif forest.get_noise_2d(x, y) + rng.randf() * 0.15 > 0.22:
				t = TREE
			# a wide, open clearing for the village, ragged at its edge
			var edge := 13.0 + forest.get_noise_2d(x * 3.0, y * 3.0) * 4.0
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
	_meadows(seed_value)
	_compute_reach()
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
func _meadows(seed_value: int) -> void:
	var n := FastNoiseLite.new()
	n.seed = seed_value + 5
	n.frequency = 0.08
	for y in MH:
		for x in MW:
			var i := y * MW + x
			if terr[i] == GRASS and trail[i] == 0 and n.get_noise_2d(x, y) > 0.05:
				terr[i] = MEADOW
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


## Dijkstra from the hearth. Buildings are passable at a high cost: the Gloam chews through them.
## wall_cost(id) returns the extra cost of stepping onto a building tile.
func build_flow(hearth_rect: Rect2i, wall_cost: Callable) -> void:
	flow.fill(1 << 30)
	var heap: Array[int] = []
	for y in range(hearth_rect.position.y, hearth_rect.end.y):
		for x in range(hearth_rect.position.x, hearth_rect.end.x):
			flow[y * MW + x] = 0
			_heap_push(heap, y * MW + x)  # dist 0
	while not heap.is_empty():
		var top := _heap_pop(heap)
		var dist := top >> 16
		var i := top & 65535
		if dist > flow[i]:
			continue
		var x := i % MW
		var y := i / MW
		for k in 8:
			var dv: Vector2i = DIRS[k]
			var nx := x + dv.x
			var ny := y + dv.y
			if not in_map(nx, ny) or blocked_t(nx, ny):
				continue
			if k >= 4 and (blocked_t(x + dv.x, y) or blocked_t(x, y + dv.y)):
				continue
			var ni := ny * MW + nx
			var nd := dist + (14 if k >= 4 else 10)
			if occ[ni] != 0:
				nd += wall_cost.call(occ[ni])
			if nd < flow[ni]:
				flow[ni] = nd
				_heap_push(heap, (nd << 16) | ni)


func _heap_push(h: Array[int], v: int) -> void:
	h.append(v)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if h[p] <= h[i]:
			break
		var tmp := h[p]
		h[p] = h[i]
		h[i] = tmp
		i = p


func _heap_pop(h: Array[int]) -> int:
	var top := h[0]
	var last: int = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var i := 0
		var n := h.size()
		while true:
			var l := 2 * i + 1
			var r := l + 1
			var m := i
			if l < n and h[l] < h[m]:
				m = l
			if r < n and h[r] < h[m]:
				m = r
			if m == i:
				break
			var tmp := h[m]
			h[m] = h[i]
			h[i] = tmp
			i = m
	return top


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
