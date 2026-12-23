class_name Sim
extends RefCounted
## The game simulation: economy, buildings, units, combat, waves and infection.
## Pure logic, no drawing, so it can be stepped headless in tests.

signal message(text: String, color: Color)
signal sound(name: String)
signal game_over(win: bool)

const T := Defs.T
const MW := Defs.MW
const MH := Defs.MH
const PLAYER := Defs.Team.PLAYER
const GLOAM := Defs.Team.GLOAM
const STATE_IDLE := 0
const STATE_HUNT := 1
const STATE_MARCH := 2
const STATE_NEST := 3   # nests never move and never march

const RED := Color("#ff6a5a")
const AMBER := Color("#ff9a3c")
const GOLD_C := Color("#ffd36a")


class Unit:
	var id: int
	var type: String
	var d: Dictionary
	var team: int
	var pos: Vector2
	var hp: float
	var max_hp: float
	var alive := true
	var cd := 0.0
	var target = null          # Unit or Building
	var path := PackedVector2Array()
	var has_order := false
	var order_pos := Vector2.ZERO
	var amove := false
	var focus = null           # enemy the player ordered this unit to attack
	var repath := false
	var state := 2
	var home := Vector2.ZERO
	var wander := Vector2.ZERO
	var has_wander := false
	var hunt := Vector2.ZERO
	var scan := 0.0
	var face := 1
	var anim := 0.0
	var hit := 0.0
	var path_goal := Vector2.ZERO
	var path_t := 0.0
	var los_t := 0.0
	var los := true
	var buff_t := 0.0     # Rallying Cry
	var order_id := 0     # troops ordered together share an id (one route drawn for them)
	var stuck_t := 0.0    # how long an ordered unit has barely moved
	var stuck_n := 0      # fresh routes tried since it last made progress
	var incoming := 0.0   # damage already flying at it (arrows, bolts): enough means it's as good as dead
	var march := 0.0      # group march speed (0 = own speed), so an ordered group keeps together
	var kills := 0        # troops: Gloam slain, for ranks
	var rank := 0
	var brood := 0        # nests: defenders spawned so far
	var last_hp := 0.0    # nests: hp at the last check, to notice attacks
	var prev := Vector2.ZERO   # position one sim step ago (for smooth drawing)
	var waypoints := PackedVector2Array()   # queued moves after order_pos (Ctrl/Shift+right-click)
	var post := Vector2.ZERO   # where an idle troop stands guard: it won't chase far from here
	var planted := false       # trading blows right now: the crowd can't shove it about


class Building:
	var id: int
	var type: String
	var d: Dictionary
	var tx: int
	var ty: int
	var pos: Vector2
	var hp: float
	var max_hp: float
	var alive := true
	var cd := 0.0
	var queue: Array[String] = []
	var qt := 0.0
	var yield_amt := 0
	var hit := 0.0
	var rally := Vector2.ZERO
	var has_rally := false
	var tech := ""      # what a Lorehall is researching
	var tech_t := 0.0
	var tech_queue: Array[String] = []   # research waiting its turn (already paid for)
	var repairing := false
	var repair_debt := {}   # fractions of resources owed while repairing
	var build_left := 0.0   # seconds of construction still to go (0: finished)
	var build_time := 0.0

	func built() -> bool:
		return build_left <= 0.0

	func progress() -> float:
		return 1.0 if build_time <= 0.0 else clampf(1.0 - build_left / build_time, 0.0, 1.0)

	func rect() -> Rect2:
		return Rect2(tx * Defs.T, ty * Defs.T, d.w * Defs.T, d.h * Defs.T)


var map := GameMap.new()
var res := {}
var units: Array[Unit] = []
## Sleeping Gloam far from your people are parked here, out of every per-tick loop,
## and moved back into `units` as soon as their patch of map wakes up.
var sleep_cells: Array = []   # one Array of sleeping Gloam per activity cell
var sleeper_count := 0
var buildings: Array[Building] = []
var build_mult := 1.0   # scales every construction time (tests and the screenshot tour use 0)
var shots: Array[Dictionary] = []
var bursts: Array[Dictionary] = []
var next_id := 1
var game_time := 0.0
var wave_idx := 0
var wave_warned: Array[bool] = []
var wave_side: Array[String] = []
var alarm := 0.0
var over := false
var won := false
var flow_dirty := true
var flow_sync := true      # build the next flow field immediately (new game)
var flow_task := -1
var _flow_result := PackedInt32Array()
var econ_timer := 0.0
var _cutoff_check := false
var _cutoff_t := 0.0
var path_budget := 0  # A* searches allowed this tick (keeps big fights smooth)
var deaths := 0
var nests: Array[Unit] = []
var objective := 0      # index into Defs.OBJECTIVES
var trained := 0
var hero: Unit = null
var hero_lvl := 1
var hero_xp := 0
var hero_dead_t := 0.0
var burst_cd := 0.0
var rally_cd := 0.0
var trained_types := {}   # unit type -> count, for challenges
var built_types := {}     # building type -> count (placed by the player)
var units_lost := 0
var best_streak := 0
var max_pop := 0
var difficulty := "normal"
var diff: Dictionary = Defs.DIFFICULTY.normal
var nests_razed := 0
var kills := 0          # Gloam slain this game
var cottages_lost := 0
var _streak := 0        # kills in the current burst of fighting
var _streak_t := 0.0
const KILL_MILESTONES := [50, 100, 250, 500, 1000, 2000, 3500, 5000]
var age := 1          # 1 timber, 2 stone, 3 arcana
var techs := {}       # researched tech id -> true  # units that died this tick (so we only compact the list when needed)
var sfx_budget := 0
var rng := RandomNumberGenerator.new()
var hearth: Building
var boss: Unit = null      # the final horde's leader, while it lives
var boss_slain := false
var bonus_done := false     # the chapter bonus, once achieved, stays achieved
var by_id := {}
var tick := 0
const IDLE_SLICES := 6   # idle Gloam think on one tick in six (they're just shuffling about)
const FAR_SLICES := 18   # ...and sleepers deep in the wilds one tick in eighteen
const FAR_IDLE_SQ := (40.0 * Defs.T) * (40.0 * Defs.T)

# spatial hash for units, rebuilt every tick
const CELL := 32
const GW := MW * T / CELL
const GH := MH * T / CELL
var grid: Array = []


var game_seed := 0


func new_game(seed_value: int, world_id := "vale", diff_id := "normal", map_v := GameMap.GEN_V) -> void:
	game_seed = seed_value
	difficulty = diff_id
	diff = Defs.DIFFICULTY[diff_id]
	finish_background_work()
	rng.seed = seed_value
	map.generate(seed_value, world_id, map_v)
	res = Defs.START_RES.duplicate()
	for k in res:
		res[k] = int(res[k] * diff.res)
	_fog_all = false
	_full_told.clear()
	god = false; _seen_real = PackedByteArray()
	objective = 0; trained = 0
	hero = null; hero_lvl = 1; hero_xp = 0; hero_dead_t = 0.0; burst_cd = 0.0; rally_cd = 0.0
	trained_types.clear(); built_types.clear(); units_lost = 0; best_streak = 0; max_pop = 0
	units.clear(); sleep_cells.clear(); sleeper_count = 0; buildings.clear(); shots.clear(); bursts.clear(); by_id.clear()
	age = 1; techs.clear()
	nests.clear(); nests_razed = 0; boss = null; boss_slain = false; bonus_done = false
	kills = 0; cottages_lost = 0; _streak = 0; _streak_t = 0.0
	next_id = 1; game_time = 0.0; wave_idx = 0; alarm = 0.0; over = false; won = false
	flow_dirty = true; flow_sync = true; econ_timer = 0.0
	wave_warned.clear(); wave_side.clear()
	for w in Defs.WAVES:
		wave_warned.append(false)
		wave_side.append("")
	grid.resize(GW * GH)
	for i in grid.size():
		grid[i] = []
	var c := map.center
	hearth = place_building("hearth", c.x - 1, c.y - 1, true)
	for a in Defs.START_ARMY:
		var su := spawn_unit(a[0], Vector2((c.x + a[1]) * T, (c.y + a[2]) * T))
		if su.d.get("hero", false):
			hero = su
	# wandering Gloam packs in the wilds
	# the wilds teem with Gloam: lurkers just past the clearing, bigger packs and Brutes further out
	var packs := 0
	var tries := 0
	while packs < int(Defs.WILD_PACKS * diff.packs) and tries < 30000:
		tries += 1
		var x := rng.randi_range(2, MW - 3)
		var y := rng.randi_range(2, MH - 3)
		var dist := Vector2(x - c.x, y - c.y).length()
		if dist < 21 or map.blocked_t(x, y) or not map.reach[y * MW + x]:
			continue
		# the closer to the map edge, the harder: more packs, bigger packs and more of the strong
		# types in them. A type itself is the same everywhere (same hp, same bite).
		var far := far_out(dist)
		if rng.randf() > 0.6 + 0.4 * far:
			continue
		var n := rng.randi_range(3, 5) + int(maxf(0.0, dist - 30.0) / 6.0) + (rng.randi_range(1, 4) if dist > 34 else 0)
		for k in n:
			_sleeper("skitter" if rng.randf() < 0.18 else "husk", x, y, 14)
		if dist > 28 and rng.randf() < 0.15 + 0.8 * far:
			for k in 1 + int(rng.randf() * 4.0 * far):
				_sleeper("brute", x, y, 10)
		if dist > 45 and rng.randf() < 0.1 + 0.85 * far:
			for k in 1 + int(rng.randf() * 6.0 * far):
				_sleeper("thornback" if rng.randf() < 0.7 else "bloater", x, y, 16)
		packs += 1
	_place_siege_ring()
	_place_nests()
	active_timer = 0.0
	_update_active(0.0)
	fog_vis.clear()
	update_fog()


## How far out in the wilds: 0 near the village, 1 at the map edge.
static func far_out(dist_tiles: float) -> float:
	return clampf((dist_tiles - 30.0) / (MW * 0.5 - 34.0), 0.0, 1.0)


func _sleeper(type: String, x: int, y: int, spread: int) -> void:
	var e := spawn_unit(type, Vector2(x * T + 8 + rng.randi_range(-spread, spread), y * T + 8 + rng.randi_range(-spread, spread)))
	e.state = STATE_IDLE
	e.home = e.pos


## The ring just beyond the clearing is crawling: dense packs a short walk from the hearth,
## so every step outside the walls is a risk and every noisy building can rouse them.
func _place_siege_ring() -> void:
	var c := map.center
	var packs := 0
	var tries := 0
	var want := int(Defs.SIEGE_PACKS * diff.packs)
	while packs < want and tries < 40000:
		tries += 1
		var ang := rng.randf() * TAU
		var dist := lerpf(Defs.SIEGE_MIN, Defs.SIEGE_MAX, sqrt(rng.randf()))
		var x := int(c.x + cos(ang) * dist)
		var y := int(c.y + sin(ang) * dist)
		if not map.in_map(x, y) or map.blocked_t(x, y) or not map.reach[y * MW + x]:
			continue
		var n := rng.randi_range(6, 10) + int((dist - Defs.SIEGE_MIN) / 6.0)
		for k in n:
			var e := spawn_unit("skitter" if rng.randf() < 0.2 else "husk",
				Vector2(x * T + 8 + rng.randi_range(-16, 16), y * T + 8 + rng.randi_range(-16, 16)))
			e.state = STATE_IDLE
			e.home = e.pos
		if dist > Defs.SIEGE_MIN + 8 and rng.randf() < 0.3:
			var b := spawn_unit("brute", Vector2(x * T + 8, y * T + 8))
			b.state = STATE_IDLE
			b.home = b.pos
		packs += 1


## Nests sit deep in the wilds, well apart, each with a guard pack around it.
func _place_nests() -> void:
	var c := map.center
	var tries := 0
	while nests.size() < Defs.NEST_COUNT and tries < 20000:
		tries += 1
		var x := rng.randi_range(6, MW - 7)
		var y := rng.randi_range(6, MH - 7)
		var dist := Vector2(x - c.x, y - c.y).length()
		if dist < 38 or not map.reach[y * MW + x]:
			continue
		var open := true
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if map.blocked_t(x + dx, y + dy):
					open = false
		if not open:
			continue
		var p := Vector2(x * T + 8, y * T + 8)
		var near := false
		for n in nests:
			if n.pos.distance_to(p) < 24 * T:
				near = true
		if near:
			continue
		var n := spawn_unit("nest", p)
		n.state = STATE_NEST
		n.home = p
		n.cd = 0.0
		n.last_hp = n.hp
		nests.append(n)
		for k in 4 + int(dist / 20.0):
			var e := spawn_unit("skitter" if k % 3 == 0 else "husk", p + Vector2(rng.randi_range(-40, 40), rng.randi_range(-40, 40)))
			e.state = STATE_IDLE
			e.home = e.pos


## A nest under attack spits out defenders every few seconds until its brood is spent.
func _update_nest(n: Unit) -> void:
	if n.hp >= n.last_hp:
		return
	n.last_hp = n.hp
	if n.cd > 0 or n.brood >= Defs.NEST_BROOD:
		return
	n.cd = n.d.rate
	var dist := n.pos.distance_to(hearth.pos) / T
	var count := 3 + int(dist / 40.0)
	var far := far_out(dist)
	for k in count:
		var t := "husk"
		if rng.randf() < 0.35 * far:   # nests near the map edge send out the strong types
			t = ["brute", "thornback", "thornback"][rng.randi() % 3]
		elif k % 3 == 2:
			t = "skitter"
		var e := spawn_unit(t, n.pos + Vector2(rng.randi_range(-18, 18), rng.randi_range(-18, 18)))
		e.state = STATE_HUNT
		e.hunt = n.pos
		e.home = n.pos
		n.brood += 1
	wake_gloam(n.pos, 10.0 * T, 1)
	burst(n.pos, Color("#9aff5a"), 12)
	if n.brood <= count:
		message.emit("The nest shrieks and spits out defenders!", RED)
		_sfx("bite")


func nest_loot(n: Unit) -> Dictionary:
	var f := 1.0 + n.pos.distance_to(hearth.pos) / T / 60.0
	var out := {}
	for k in Defs.NEST_LOOT:
		out[k] = int(Defs.NEST_LOOT[k] * f)
	return out


func _raze_nest(n: Unit) -> void:
	nests_razed += 1
	var loot := nest_loot(n)
	var parts := []
	for k in loot:
		res[k] += loot[k]
		parts.append("+%d %s" % [loot[k], k])
	message.emit("Gloam Nest razed! " + "  ".join(parts), GOLD_C)
	burst(n.pos, Color("#ffd36a"), 30)
	burst(n.pos, Color("#9aff5a"), 20)
	sound.emit("horn")


# ---------------------------------------------------------------- entities

## A spawn point scattered into water, a forest or rock is moved to the nearest open ground.
func _onto_land(p: Vector2) -> Vector2:
	var tx := int(p.x / T)
	var ty := int(p.y / T)
	if map.open_t(tx, ty):
		return p
	for r in range(1, 8):
		var best := Vector2.INF
		for y in range(ty - r, ty + r + 1):
			for x in range(tx - r, tx + r + 1):
				if maxi(absi(x - tx), absi(y - ty)) == r and map.open_t(x, y):
					var c := Vector2(x * T + T / 2.0, y * T + T / 2.0)
					if c.distance_to(p) < best.distance_to(p):
						best = c
		if best != Vector2.INF:
			return best
	return p


func spawn_unit(type: String, p: Vector2) -> Unit:
	var u := Unit.new()
	u.id = next_id; next_id += 1
	u.type = type
	u.d = Defs.UNITS[type]
	u.team = u.d.team
	if u.team == GLOAM:
		p = _onto_land(p)
	u.pos = p
	u.prev = p
	u.post = p
	u.hp = u.d.hp; u.max_hp = u.d.hp
	if u.team == GLOAM:
		u.hp *= diff.gloam_hp; u.max_hp = u.hp
	u.cd = rng.randf() * u.d.rate
	u.anim = rng.randf() * 10.0
	u.state = STATE_MARCH
	units.append(u)
	return u


func place_building(type: String, tx: int, ty: int, free := false) -> Building:
	var d: Dictionary = Defs.BUILDINGS[type]
	if not free:
		built_types[type] = built_types.get(type, 0) + 1
		for k in d.cost:
			res[k] -= d.cost[k]
	var b := Building.new()
	b.id = next_id; next_id += 1
	b.type = type; b.d = d; b.tx = tx; b.ty = ty
	b.pos = Vector2((tx + d.w / 2.0) * T, (ty + d.h / 2.0) * T)
	b.hp = d.hp * hp_mult(d); b.max_hp = b.hp
	if not free and Defs.BUILD_TIME.get(type, 0.0) * build_mult > 0.0:
		b.build_time = Defs.BUILD_TIME[type] * build_mult
		b.build_left = b.build_time
		b.hp = b.max_hp * Defs.BUILD_HP_START
	buildings.append(b)
	by_id[b.id] = b
	map.set_occupied(tx, ty, d.w, d.h, b.id)
	_open_gate(b)
	flow_dirty = true
	if d.has("gather") or d.has("field"):
		recompute_gather()
	return b


## Each tree or rock tile feeds at most one gatherer. Older buildings keep their
## tiles; a new one only counts what is still unclaimed.
## Farms work the same way with fertile grass: each grass tile feeds one farm only.
func gather_yield(type: String, tx: int, ty: int) -> int:
	var d: Dictionary = Defs.BUILDINGS[type]
	return _yield_of(d, _claimable(d, tx, ty).size())


func _claimable(d: Dictionary, tx: int, ty: int) -> Array:
	if d.has("field"):
		return map.free_field(tx, ty, d.w, d.h, d.field)
	return map.free_near(tx, ty, d.gather)


func _yield_of(d: Dictionary, tiles: int) -> int:
	if d.has("field"):
		return mini(16, tiles)   # one food per fertile tile it works, 16 for a farm in a meadow
	if d.res == "food":   # fisher: food from water tiles
		return mini(5, int(tiles / 3.0))
	return mini(6, int(tiles / 2.5))


## Rebuilds every gatherer's claim in build order (after a gatherer is added or lost).
func recompute_gather() -> void:
	map.claim.fill(0)
	for b in buildings:
		if b.alive and (b.d.has("gather") or b.d.has("field")):
			var tiles: Array = _claimable(b.d, b.tx, b.ty)
			for i in tiles:
				map.claim[i] = b.id
			b.yield_amt = _yield_of(b.d, tiles.size())


func remove_building(b: Building) -> void:
	b.alive = false
	map.set_occupied(b.tx, b.ty, b.d.w, b.d.h, 0)
	buildings.erase(b)
	by_id.erase(b.id)
	flow_dirty = true
	if b.d.has("gather") or b.d.has("field"):
		recompute_gather()


func demolish(b: Building) -> void:
	if b == null or not b.alive or b.type == "hearth":
		return
	for k in b.d.cost:
		res[k] += int(b.d.cost[k] / 2)
	remove_building(b)
	sound.emit("crash")


## Repair: the builders patch a damaged building back up over time. A full repair costs
## REPAIR_COST of the building's price, paid bit by bit as the hit points come back;
## it pauses while the building is under attack and stops if you run dry.
func repair_cost(b: Building) -> Dictionary:
	var out := {}
	if b == null or b.max_hp <= 0:
		return out
	var frac := (b.max_hp - b.hp) / b.max_hp
	var cost: Dictionary = b.d.get("cost", {})
	if cost.is_empty():
		cost = {"wood": 60, "stone": 40}  # the hearth has no price; patching it takes timber and stone
	for k in cost:
		var n := int(ceil(cost[k] * Defs.REPAIR_COST * frac))
		if n > 0:
			out[k] = n
	return out


func why_not_repair(b: Building) -> String:
	if b == null or not b.alive:
		return "Nothing to repair"
	if not b.built():
		return "Still being built"
	if b.hp >= b.max_hp - 0.5:
		return "Already at full health"
	for k in repair_cost(b):
		if res.get(k, 0) <= 0:
			return "Need %s" % k
	return ""


func set_repair(b: Building, on: bool) -> bool:
	if b == null or not b.alive:
		return false
	if on and why_not_repair(b) != "":
		return false
	b.repairing = on
	return true


## Building sites go up on their own; health grows with them. Done: the building starts working.
func _update_construction(dt: float) -> void:
	for b in buildings:
		if b.build_left <= 0.0 or not b.alive:
			continue
		b.build_left -= dt
		b.hp = minf(b.max_hp, b.hp + b.max_hp * (1.0 - Defs.BUILD_HP_START) * dt / b.build_time)
		if b.build_left <= 0.0:
			b.build_left = 0.0
			burst(b.pos, AMBER, 14)
			sound.emit("build")
			if not b.d.has("wall"):
				message.emit("%s finished." % b.d.name, AMBER)
			_open_gate(b)
			flow_dirty = true


func _update_repairs(dt: float) -> void:
	for b in buildings:
		if not b.repairing:
			continue
		if b.hp >= b.max_hp:
			b.hp = b.max_hp
			b.repairing = false
			continue
		if b.hit > 0:
			continue  # can't hammer while it's being clawed
		var heal := minf(b.max_hp * dt / Defs.REPAIR_TIME, b.max_hp - b.hp)
		var cost: Dictionary = b.d.get("cost", {})
		if cost.is_empty():
			cost = {"wood": 60, "stone": 40}
		var frac := heal / b.max_hp
		var ok := true
		for k in cost:
			if res.get(k, 0) < cost[k] * Defs.REPAIR_COST * frac:
				ok = false
		if not ok:
			b.repairing = false
			message.emit("Repairs stopped: not enough resources", AMBER)
			continue
		for k in cost:
			b.repair_debt[k] = b.repair_debt.get(k, 0.0) + cost[k] * Defs.REPAIR_COST * frac
			var whole := int(b.repair_debt[k])
			if whole > 0:
				res[k] -= whole
				b.repair_debt[k] -= whole
		b.hp += heal


func stats() -> Dictionary:
	var s := {"workers": 0, "used": 0, "food": 0, "eat": 0, "pop": 0}
	for b in buildings:
		s.used += b.d.get("need_workers", 0)   # a building site already has its workers
		if not b.built():
			continue
		s.workers += b.d.get("workers", 0)
		s.food += b.d.get("food", 0)
		if b.d.has("field") or b.d.get("res", "") == "food":
			s.food += b.yield_amt
		s.eat += b.d.get("need_food", 0)
		s.pop += b.d.get("pop", 0)
	for u in units:
		if u.team == PLAYER:
			s.eat += u.d.get("food", 0)
	for b in buildings:  # units in training already count against food
		for q in b.queue:
			s.eat += Defs.UNITS[q].get("food", 0)
	if diff.get("admin", false):   # sandbox: food and hands to spare
		s.workers += 9999
		s.food += 9999
	return s


func affordable(cost: Dictionary) -> bool:
	for k in cost:
		if res[k] < cost[k]:
			return false
	return true


## Why the player can't build/train this right now, or "" if they can.
func why_not(type: String) -> String:
	var is_unit := Defs.UNITS.has(type)
	var d: Dictionary = Defs.UNITS[type] if is_unit else Defs.BUILDINGS[type]
	if d.get("age", 1) > age:
		return "Needs the %s. Research it at a Lorehall." % Defs.AGE_NAMES[d.age]
	if not affordable(d.cost):
		var missing := []
		for k in d.cost:
			if res[k] < d.cost[k]:
				missing.append(k)
		return "Not enough " + " & ".join(missing)
	var s := stats()
	if d.get("need_workers", 0) > s.workers - s.used:
		return "Not enough free workers. Build Cottages."
	var food_need: int = d.get("food", 0) if is_unit else d.get("need_food", 0)
	if food_need > 0 and food_need > s.food - s.eat:
		return "Not enough food. Build Farms."
	return ""


func can_place(type: String, tx: int, ty: int) -> bool:
	var d: Dictionary = Defs.BUILDINGS[type]
	var is_gate := d.has("gate")
	for y in range(ty, ty + d.h):
		for x in range(tx, tx + d.w):
			if not map.in_map(x, y) or map.blocked_t(x, y):
				return false
			var oid := map.occ_at(x, y)
			if oid != 0 and not (is_gate and _replaceable_wall(by_id.get(oid))):
				return false
	var r := Rect2(tx * T - 4, ty * T - 4, d.w * T + 8, d.h * T + 8)
	for u in units:   # your own troops step aside; the Gloam don't
		if u.team != PLAYER and r.has_point(u.pos):
			return false
	if d.get("ley", false) and map.has_ley() and ley_under(tx, ty, d.w, d.h) == 0:
		return false   # Mana Wells only on a ley line
	var c := Vector2(tx + d.w / 2.0, ty + d.h / 2.0)
	for b in buildings:
		if b.d.has("warm") and b.built() and Vector2(b.tx + b.d.w / 2.0, b.ty + b.d.h / 2.0).distance_to(c) <= b.d.warm:
			return not seals_pocket(type, tx, ty)
	return false


func ley_under(tx: int, ty: int, w: int, h: int) -> int:
	var n := 0
	for y in range(ty, ty + h):
		for x in range(tx, tx + w):
			n += 1 if map.ley_at(x, y) else 0
	return n


## Mana a well draws: 2 per ley tile under it plus 1 per ley tile right beside it, up to 6.
## (On old maps without ley lines a well keeps its flat amount.)
func ley_yield(type: String, tx: int, ty: int) -> int:
	var d: Dictionary = Defs.BUILDINGS[type]
	if not map.has_ley():
		return d.get("mana", 0)
	var under := ley_under(tx, ty, d.w, d.h)
	var ring := ley_under(tx - 1, ty - 1, d.w + 2, d.h + 2) - under
	return mini(6, under * 2 + ring) if under > 0 else 0


func mana_of(b: Building) -> int:
	if b.d.get("ley", false):
		return ley_yield(b.type, b.tx, b.ty)
	return b.d.get("mana", 0)


## True if this building would close off a patch of ground: a pocket between buildings
## that troops could get trapped in. Walls and gates are exempt (that's what they are for,
## and gates let troops through); farms are walked over, so they never seal anything.
func seals_pocket(type: String, tx: int, ty: int) -> bool:
	var d: Dictionary = Defs.BUILDINGS[type]
	if d.has("wall") or d.get("walkover", false):
		return false
	const W := 8
	var x0 := tx - W
	var y0 := ty - W
	var ww: int = d.w + 2 * W
	var wh: int = d.h + 2 * W
	var free := PackedByteArray()
	free.resize(ww * wh)
	for y in wh:
		for x in ww:
			var gx := x0 + x
			var gy := y0 + y
			var ok := map.open_t(gx, gy)
			if ok:
				var b = by_id.get(map.occ_at(gx, gy))
				ok = b == null or b.d.has("wall") or walk_through(b)
			free[y * ww + x] = 1 if ok else 0
	var starts := []
	for x in range(-1, d.w + 1):
		starts.append(Vector2i(W + x, W - 1)); starts.append(Vector2i(W + x, W + d.h))
	for y in d.h:
		starts.append(Vector2i(W - 1, W + y)); starts.append(Vector2i(W + d.w, W + y))
	# which of the tiles around the site can get out of the window now, and once it stands
	var before := _escapes(free, ww, wh, starts)
	for y in d.h:
		for x in d.w:
			free[(W + y) * ww + W + x] = 0
	var after := _escapes(free, ww, wh, starts)
	for i in starts.size():
		if before[i] and not after[i]:
			return true
	return false


func _escapes(free: PackedByteArray, ww: int, wh: int, starts: Array) -> Array:
	var comp := PackedInt32Array()
	comp.resize(ww * wh)
	comp.fill(-1)
	var out_of := []   # component id -> reaches the window's edge
	var res_list := []
	for s in starts:
		var i: int = s.y * ww + s.x
		if free[i] == 0:
			res_list.append(false)
			continue
		if comp[i] < 0:
			var id := out_of.size()
			var edge := false
			var stack := [i]
			comp[i] = id
			while not stack.is_empty():
				var k: int = stack.pop_back()
				var kx := k % ww
				var ky := k / ww
				if kx == 0 or ky == 0 or kx == ww - 1 or ky == wh - 1:
					edge = true
				for o in [-1, 1, -ww, ww]:
					var n: int = k + o
					if (o == -1 and kx == 0) or (o == 1 and kx == ww - 1) or n < 0 or n >= ww * wh:
						continue
					if free[n] == 1 and comp[n] < 0:
						comp[n] = id
						stack.append(n)
			out_of.append(edge)
		res_list.append(out_of[comp[i]])
	return res_list


func try_build(type: String, tx: int, ty: int) -> bool:
	var why := why_not(type)
	if why != "":
		message.emit(why, AMBER); sound.emit("no")
		return false
	if not can_place(type, tx, ty):
		var dd: Dictionary = Defs.BUILDINGS[type]
		if dd.get("ley", false) and map.has_ley() and ley_under(tx, ty, dd.w, dd.h) == 0:
			message.emit("A Mana Well must stand on a ley line (the violet veins out in the wilds).", AMBER); sound.emit("no")
		elif seals_pocket(type, tx, ty):
			message.emit("That would close off a pocket of ground. Leave a way through.", AMBER); sound.emit("no")
		return false
	if Defs.BUILDINGS[type].has("gate"):
		_clear_walls_for_gate(type, tx, ty)
	var b := place_building(type, tx, ty)
	_clear_site(b)
	sound.emit("build")
	return true


## A gate can go straight into a wall line: the wall pieces under it are taken down
## (no refund, the timber goes into the gate).
func _replaceable_wall(b) -> bool:
	return b != null and b is Building and b.alive and b.d.has("wall") and not b.d.has("gate")


func _clear_walls_for_gate(type: String, tx: int, ty: int) -> void:
	var d: Dictionary = Defs.BUILDINGS[type]
	for y in range(ty, ty + d.h):
		for x in range(tx, tx + d.w):
			var w = by_id.get(map.occ_at(x, y))
			if _replaceable_wall(w):
				remove_building(w)


## Your troops standing where a building goes up step just outside it.
func _clear_site(b: Building) -> void:
	var r := b.rect()
	for u in units:
		if u.team != PLAYER or not r.grow(u.d.r).has_point(u.pos):
			continue
		var best := Vector2.INF
		var pad: float = u.d.r + 1.0
		var cands := [Vector2(r.position.x - pad, u.pos.y), Vector2(r.end.x + pad, u.pos.y),
			Vector2(u.pos.x, r.position.y - pad), Vector2(u.pos.x, r.end.y + pad)]
		# corners and a ring further out, for a site boxed in by other buildings
		for k in 16:
			var a := k * TAU / 16.0
			cands.append(b.pos + Vector2(cos(a), sin(a)) * (maxf(r.size.x, r.size.y) * 0.5 + pad + T * (k % 2)))
		for q in cands:
			var sol = solid_at(q)
			if sol is bool and not sol and q.distance_to(u.pos) < best.distance_to(u.pos):
				best = q
		if best != Vector2.INF:
			u.pos = best
			u.prev = best
			u.post = best
			u.path = PackedVector2Array()
			if u.has_order:
				u.repath = true


func train(b: Building, type: String) -> bool:
	if b == null or not b.alive or not type in b.d.get("trains", []):
		return false
	if not b.built():
		message.emit("The %s is still being built." % b.d.name, AMBER); sound.emit("no")
		return false
	var why := why_not(type)
	if why != "":
		message.emit(why, AMBER); sound.emit("no")
		return false
	if b.queue.size() >= Defs.QUEUE_MAX:
		message.emit("The queue is full (%d)." % Defs.QUEUE_MAX, AMBER); sound.emit("no")
		return false
	for k in Defs.UNITS[type].cost:
		res[k] -= Defs.UNITS[type].cost[k]
	b.queue.append(type)
	sound.emit("click")
	return true


## Cancel a queued troop (the first one is the one in training) for a full refund.
func cancel_train(b: Building, idx: int) -> bool:
	if b == null or not b.alive or idx < 0 or idx >= b.queue.size():
		return false
	var t: String = b.queue[idx]
	for k in Defs.UNITS[t].cost:
		res[k] += Defs.UNITS[t].cost[k]
	b.queue.remove_at(idx)
	if idx == 0:
		b.qt = 0.0
	sound.emit("click")
	return true


# ---------------------------------------------------------------- research

func hp_mult(d: Dictionary) -> float:
	var m := 1.0
	if techs.has("masonry"):
		m *= 1.3
	if techs.has("walls") and d.get("wall", false):
		m *= 1.6
	return m


func dmg_of(u: Unit) -> float:
	var m := 1.0 + u.rank * Defs.RANK_BONUS
	if u == hero:
		m *= 1.0 + (hero_lvl - 1) * Defs.HERO_LVL_BONUS
	if u.buff_t > 0.0:
		m *= Defs.RALLY.dmg
	if techs.has("steel") and u.team == PLAYER and u.d.get("melee", false):
		m *= 1.25
	return u.d.dmg * m


func range_of(u: Unit) -> float:
	if techs.has("longbow") and u.type in ["archer", "arbalester"]:
		return u.d.range + 1.5 * T
	return u.d.range


func tower_range(b: Building) -> float:
	return b.d.range + (1.5 * T if techs.has("longbow") else 0.0)


func splash_of(u: Unit) -> float:
	return u.d.get("splash", 0.0) * (1.3 if techs.has("runes") else 1.0)


func heal_of(u: Unit) -> float:
	return u.d.get("heal", 0.0) * (1.3 if techs.has("runes") else 1.0)


func researching(id: String) -> bool:
	for b in buildings:
		if b.tech == id or id in b.tech_queue:
			return true
	return false


## The age the colony will be in once everything already researching or queued is done.
func planned_age() -> int:
	var a := age
	for b in buildings:
		for id in [b.tech] + Array(b.tech_queue):
			if id != "" and Defs.TECHS[id].has("to_age"):
				a = maxi(a, Defs.TECHS[id].to_age)
	return a


## Why this tech can't be started right now, or "" if it can.
func why_not_tech(b: Building, id: String) -> String:
	var t: Dictionary = Defs.TECHS[id]
	if b != null and not b.built():
		return "Still being built."
	if techs.has(id):
		return "Already known."
	if researching(id):
		return "Already being researched."
	if b != null and b.tech != "" and b.tech_queue.size() >= Defs.TECH_QUEUE_MAX:
		return "The research queue is full (%d)." % (Defs.TECH_QUEUE_MAX + 1)
	if planned_age() < t.needs_age:
		return "Needs the %s first." % Defs.AGE_NAMES[t.needs_age]
	if t.has("to_age") and t.to_age != planned_age() + 1:
		return "Not yet."
	if not affordable(t.cost):
		var missing := []
		for k in t.cost:
			if res[k] < t.cost[k]:
				missing.append(k)
		return "Not enough " + " & ".join(missing)
	return ""


func research(b: Building, id: String) -> bool:
	if b == null or not b.alive or not b.d.get("research", false):
		return false
	var why := why_not_tech(b, id)
	if why != "":
		message.emit(why, AMBER); sound.emit("no")
		return false
	for k in Defs.TECHS[id].cost:
		res[k] -= Defs.TECHS[id].cost[k]
	if b.tech == "":
		b.tech = id
		b.tech_t = 0.0
	else:
		b.tech_queue.append(id)   # paid now, starts when the current one is done
	sound.emit("click")
	return true


## Cancel research for a full refund: idx 0 is the one in progress, then the queue.
## Anything queued that needed the cancelled tech's age goes too (and is refunded).
func cancel_tech(b: Building, idx: int) -> bool:
	if b == null or not b.alive:
		return false
	var all: Array = ([b.tech] if b.tech != "" else []) + Array(b.tech_queue)
	if idx < 0 or idx >= all.size():
		return false
	all.remove_at(idx)
	var keep: Array[String] = []
	var plan := age
	for id in all:
		var t: Dictionary = Defs.TECHS[id]
		if plan >= t.needs_age and (not t.has("to_age") or t.to_age == plan + 1):
			keep.append(id)
			plan = maxi(plan, t.get("to_age", plan))
	var gone := ([b.tech] if b.tech != "" else []) + Array(b.tech_queue)
	for id in keep:
		gone.erase(id)
	for id in gone:
		for k in Defs.TECHS[id].cost:
			res[k] += Defs.TECHS[id].cost[k]
	if keep.is_empty() or b.tech != keep[0]:
		b.tech_t = 0.0
	b.tech = keep.pop_front() if not keep.is_empty() else ""
	b.tech_queue = keep
	sound.emit("click")
	return true


func _update_research(dt: float) -> void:
	for b in buildings:
		if b.tech == "" and not b.tech_queue.is_empty():
			var nt: Dictionary = Defs.TECHS[b.tech_queue[0]]
			# wait for an age another Lorehall is still working on
			if age >= nt.needs_age and (not nt.has("to_age") or nt.to_age == age + 1):
				b.tech = b.tech_queue.pop_front()
				b.tech_t = 0.0
		if b.tech == "":
			continue
		b.tech_t += dt
		var t: Dictionary = Defs.TECHS[b.tech]
		if b.tech_t >= t.time:
			finish_tech(b.tech)
			b.tech = ""
			b.tech_t = 0.0


func finish_tech(id: String) -> void:
	var t: Dictionary = Defs.TECHS[id]
	techs[id] = true
	if t.has("to_age"):
		age = t.to_age
		message.emit("The %s dawns! %s" % [t.name, t.desc], Color("#ffd36b"))
	else:
		message.emit("%s researched. %s" % [t.name, t.desc], Color("#a8d0ff"))
	if id == "walls" or id == "masonry":
		for b in buildings:  # existing buildings get the bonus too
			var f := hp_mult(b.d) / maxf(b.max_hp / b.d.hp, 0.001)
			b.max_hp *= f
			b.hp *= f
	sound.emit("click")


## Plain move (attack=false): troops walk there and ignore enemies until they arrive (retreat, reposition).
## Attack-move (attack=true): troops fight anything they meet on the way.
## queue=true adds a waypoint after the current orders instead of replacing them.
var _order_seq := 0
func order_move(troops: Array, p: Vector2, attack := false, queue := false) -> void:
	var n := troops.size()
	if n == 0:
		return
	var slots := formation(troops, p)
	# a slot on a building, a wall or water would leave its unit pushing at it: stand beside it
	var taken := {}
	for i in slots.size():
		slots[i] = _free_spot(slots[i], taken)
	_order_seq += 1
	var slow := 9999.0
	var c := Vector2.ZERO
	for u in troops:
		slow = minf(slow, u.d.speed)
		c += u.pos
	c /= n
	# one taut route for the whole group (from the unit nearest its centre); each unit joins it
	var lead: Unit = troops[0]
	for u in troops:
		if u.pos.distance_squared_to(c) < lead.pos.distance_squared_to(c):
			lead = u
	var shared := plan_path(lead, p) if n > 1 else PackedVector2Array()
	for i in n:
		var u: Unit = troops[i]
		var g: Vector2 = slots[i]
		if queue and u.has_order:
			u.waypoints.append(g)
			u.amove = u.amove or attack
			continue
		u.order_id = _order_seq
		u.has_order = true; u.order_pos = g; u.amove = attack; u.target = null; u.focus = null
		u.waypoints = PackedVector2Array()
		u.march = slow if n > 1 else 0.0
		u.stuck_t = 0.0
		u.path = _join_path(u, g, shared, p) if n > 1 else plan_path(u, g)
	bursts.append({"p": p, "v": Vector2.ZERO, "t": 0.3, "c": Color("#ff6a5a") if attack else (Color("#6fc8ff") if queue else Color("#6fd34a"))})
	sound.emit("click")


## The nearest spot a troop can stand on: open ground (or a gate), not a building or water.
## Tiles already handed out in this order are skipped, so a crowd spreads instead of stacking.
func _free_spot(p: Vector2, taken: Dictionary) -> Vector2:
	var tx := int(p.x / T)
	var ty := int(p.y / T)
	if _stand_ok(tx, ty):
		return p
	for r in range(1, 6):
		var best := Vector2.INF
		for y in range(ty - r, ty + r + 1):
			for x in range(tx - r, tx + r + 1):
				if maxi(absi(x - tx), absi(y - ty)) != r or not _stand_ok(x, y) or taken.get(Vector2i(x, y), 0) >= 2:
					continue
				var c := Vector2(x * T + T / 2.0, y * T + T / 2.0)
				if c.distance_to(p) < best.distance_to(p):
					best = c
		if best != Vector2.INF:
			var k := Vector2i(int(best.x / T), int(best.y / T))
			taken[k] = taken.get(k, 0) + 1
			return best
	return p


func _stand_ok(x: int, y: int) -> bool:
	if not map.open_t(x, y):
		return false
	var b = by_id.get(map.occ_at(x, y))
	return b == null or walk_through(b)


## Where each unit of a group stands at p: a block facing the way the group is heading,
## wider than deep, melee in front and ranged behind, each unit keeping its side so
## nobody crosses through the group. Returns one point per unit, in the troops' order.
func formation(troops: Array, p: Vector2) -> Array:
	var n := troops.size()
	var out := []
	out.resize(n)
	if n == 1:
		out[0] = p
		return out
	var c := Vector2.ZERO
	for u in troops:
		c += u.pos
	c /= n
	var dir := (p - c).normalized() if p.distance_to(c) > 4 else Vector2(0, -1)
	var perp := Vector2(-dir.y, dir.x)
	var sp := 13.0
	var cols := int(ceil(sqrt(n * 1.6)))
	var rows := int(ceil(float(n) / cols))
	var idx := range(n)
	idx.sort_custom(func(a, b):
		var ra := 0 if troops[a].d.get("melee", false) else 1
		var rb := 0 if troops[b].d.get("melee", false) else 1
		if ra != rb:
			return ra < rb
		return (troops[a].pos - c).dot(dir) > (troops[b].pos - c).dot(dir))
	for r in rows:
		var row: Array = idx.slice(r * cols, mini((r + 1) * cols, n))
		row.sort_custom(func(a, b): return (troops[a].pos - c).dot(perp) < (troops[b].pos - c).dot(perp))
		var m := row.size()
		for k in m:
			var lat := (k - (m - 1) / 2.0) * sp
			var dep := (r - (rows - 1) / 2.0) * sp
			var g: Vector2 = p + perp * lat - dir * dep
			var tx := int(g.x / T)
			var ty := int(g.y / T)
			if not map.in_map(tx, ty) or map.blocked_t(tx, ty):
				g = p   # slot falls in a forest or water: share the centre, the crowd spreads out
			out[row[k]] = g
	return out


## A unit's way onto the group's shared route: straight to its own spot if it can see it,
## else to the farthest point of the shared route it can see, then along it to its spot.
func _join_path(u: Unit, g: Vector2, shared: PackedVector2Array, p: Vector2) -> PackedVector2Array:
	var r: float = u.d.r
	if u.pos.distance_to(g) < 14 * T and clear_walk(u.pos, g, r):
		return PackedVector2Array([g])
	# walk the shared route in its own lane: each point shifted by the unit's place in the
	# formation (where that's open ground), so the group doesn't funnel into one file
	var off := (g - p) * 0.8
	var lane := PackedVector2Array()
	# a shifted point is only used if the lane stays walkable: never across a wall the shared
	# route goes around (or through a gate in)
	var prev := Vector2.INF
	for k in shared.size() - 1:
		var q: Vector2 = shared[k] + off
		var ok := clear_walk(shared[k], q, r) and (prev == Vector2.INF or clear_walk(prev, q, r))
		prev = q if ok else shared[k]
		lane.append(prev)
	if lane.size() > 0 and not clear_walk(lane[lane.size() - 1], g, r):
		lane.append(p)
	lane.append(g)
	for k in lane.size() - 1:
		if not clear_walk(lane[k], lane[k + 1], r):
			return plan_path(u, g)   # the lane still clips a wall somewhere: plan this one alone
	for k in range(lane.size() - 2, -1, -1):
		if u.pos.distance_to(lane[k]) < 12 * T and clear_walk(u.pos, lane[k], r):
			return lane.slice(k)
	return plan_path(u, g)


## A* route to goal, then pulled taut: corners are cut wherever the straight line is clear,
## so units walk smooth diagonals instead of hopping from tile centre to tile centre.
func plan_path(u: Unit, goal: Vector2) -> PackedVector2Array:
	return plan_path_from(u.pos, goal, u.d.r)


func plan_path_from(from: Vector2, goal: Vector2, r: float) -> PackedVector2Array:
	if clear_walk(from, goal, r):
		return PackedVector2Array([goal])
	var raw := map.find_path(from, goal)
	if raw.is_empty():
		_cutoff_check = true
		return raw
	# only end on the exact goal if the route really gets there: a goal that can't be reached
	# (walled in, across water) ends at the closest reachable tile instead of pushing into a wall
	var gt := Vector2i(int(goal.x / T), int(goal.y / T))
	var lt := Vector2i(int(raw[raw.size() - 1].x / T), int(raw[raw.size() - 1].y / T))
	if lt == gt or (absi(lt.x - gt.x) <= 1 and absi(lt.y - gt.y) <= 1 and clear_walk(raw[raw.size() - 1], goal, r)):
		raw[raw.size() - 1] = goal
	var out := PackedVector2Array()
	var cur := from
	var i := 0
	while i < raw.size():
		var j := i
		var k := mini(raw.size() - 1, i + 10)
		while k > i:
			if clear_walk(cur, raw[k], r):
				j = k
				break
			k -= 1
		out.append(raw[j])
		cur = raw[j]
		i = j + 1
	return out


## Like clear_line, but buildings and walls block too.
func clear_walk(a: Vector2, b: Vector2, r: float) -> bool:
	var dv := b - a
	var dl := dv.length()
	if dl < 1.0:
		return true
	var side := Vector2(-dv.y, dv.x) / dl * r * 0.9
	var steps := int(dl / 6.0) + 1
	for i in range(1, steps + 1):
		var q0 := a + dv * (float(i) / steps)
		for o in [Vector2.ZERO, side, -side]:
			var sol = solid_at(q0 + o)
			if not (sol is bool and not sol) and not walk_through(sol):
				return false
	return true


## Focus fire: every selected unit goes after this one enemy until it dies.
func order_attack(troops: Array, enemy: Unit) -> void:
	for u in troops:
		u.focus = enemy; u.target = enemy; u.has_order = false; u.path = PackedVector2Array(); u.march = 0.0
		u.waypoints = PackedVector2Array()
	burst(enemy.pos, Color("#ff6a5a"), 6)
	sound.emit("click")


func enemy_at(p: Vector2) -> Unit:
	var best: Unit = null
	var bd := 9.0
	for e in units_near(p, 24):
		if e.team == GLOAM and e.alive and visible_at(e.pos):
			var dd: float = p.distance_to(e.pos + Vector2(0, -5))
			if e.state == STATE_NEST:
				dd = maxf(0.0, p.distance_to(e.pos) - 12.0)   # nests are big targets
			if dd < bd:
				bd = dd; best = e
	return best


# ---------------------------------------------------------------- helpers

func building_at_px(p: Vector2) -> Building:
	var id := map.occ_at(int(p.x / T), int(p.y / T))
	return by_id.get(id, null)


func solid_at(p: Vector2):
	var x := int(floor(p.x / T))
	var y := int(floor(p.y / T))
	if not map.in_map(x, y) or map.blocked_t(x, y):
		return true
	var id := map.occ[y * MW + x]
	return by_id.get(id, false) if id != 0 else false


func edge_dist(p: Vector2, b: Building) -> float:
	var r := b.rect()
	var c := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
	return p.distance_to(c)


func target_dist(u: Unit, t) -> float:
	return edge_dist(u.pos, t) if t is Building else u.pos.distance_to(t.pos)


## Gloam asleep in parked cells inside a rectangle of the map (in pixels).
func sleepers_in_rect(view: Rect2) -> Array:
	var out := []
	if sleep_cells.size() != AW * AW:
		return out
	var cs := float(ACT * T)
	for cy in range(maxi(int(view.position.y / cs), 0), mini(int(view.end.y / cs) + 1, AW)):
		for cx in range(maxi(int(view.position.x / cs), 0), mini(int(view.end.x / cs) + 1, AW)):
			for u in sleep_cells[cy * AW + cx]:
				if u.alive and view.has_point(u.pos):
					out.append(u)
	return out


func visible_at(p: Vector2) -> bool:
	return fog_vis[int(p.y / T) * MW + int(p.x / T)] > 0 if map.in_map(int(p.x / T), int(p.y / T)) else false


func burst(p: Vector2, c: Color, n: int) -> void:
	if bursts.size() > 600:
		return
	for i in n:
		bursts.append({"p": p, "v": Vector2(rng.randf_range(-45, 45), rng.randf_range(-75, 15)), "t": 0.5 + rng.randf() * 0.4, "c": c})


## Walk toward a moving goal the smart way: straight when nothing is in between,
## otherwise follow an A* route around forests, rocks and water (refreshed about once a second).
## If there is no route at all (the goal is walled in), push straight so walls get attacked.
func chase(u: Unit, goal: Vector2, spd: float, dt: float) -> Dictionary:
	u.los_t -= dt
	if u.los_t <= 0:
		u.los_t = 0.25 + rng.randf() * 0.1
		# your troops respect walls (and walk through gates); the Gloam head straight on and
		# break whatever is in the way
		u.los = clear_walk(u.pos, goal, u.d.r) if u.team == PLAYER else clear_line(u.pos, goal, u.d.r)
	if u.los:
		u.path = PackedVector2Array()
		return step_toward(u, goal, spd, dt)
	u.path_t -= dt
	# your troops always get a route (there are few of them, and a troop walking straight into a
	# forest looks broken); the Gloam horde shares a per-tick budget
	var mine := u.team == PLAYER
	if (u.path.is_empty() or u.path_t <= 0 or u.path_goal.distance_to(goal) > 2 * T) and (mine or path_budget > 0):
		if not mine:
			path_budget -= 1
		u.path_t = 0.8 + rng.randf() * 0.4
		u.path_goal = goal
		u.path = plan_path_from(u.pos, goal, u.d.r) if mine else map.find_path(u.pos, goal)
	if u.path.size() > 0:
		var r := step_toward(u, u.path[0], spd, dt)
		if r.arrived or u.pos.distance_to(u.path[0]) < 4.0:
			u.path.remove_at(0)
		return r
	return step_toward(u, goal, spd, dt)


## True if a unit of radius r can walk the straight line from a to b without touching blocked terrain.
func clear_line(a: Vector2, b: Vector2, r: float) -> bool:
	var dv := b - a
	var dl := dv.length()
	if dl < 1.0:
		return true
	var side := Vector2(-dv.y, dv.x) / dl * r * 0.8
	var steps := int(dl / 6.0) + 1
	for i in range(1, steps + 1):
		var p := a + dv * (float(i) / steps)
		for o in [Vector2.ZERO, side, -side]:
			var q: Vector2 = p + o
			if map.blocked_t(int(q.x / T), int(q.y / T)):
				return false
	return true


## Gates stay walkable in the route grid, so your troops plan through them; the Gloam
## follow the same routes but bump into the doors and have to break them.
func _open_gate(b: Building) -> void:
	if walk_through(b):   # a gate still being built stays shut
		for y in b.d.h:
			for x in b.d.w:
				map.astar.set_point_solid(Vector2i(b.tx + x, b.ty + y), false)


## Your troops walk through finished gates and across farm fields.
func walk_through(b) -> bool:
	return b is Building and (b.d.has("gate") or b.d.get("walkover", false)) and b.built()


func _passable(sol, u: Unit) -> bool:
	if sol is bool:
		return not sol
	return u.team == PLAYER and walk_through(sol)


func step_toward(u: Unit, to: Vector2, spd: float, dt: float) -> Dictionary:
	var delta := to - u.pos
	var dl := delta.length()
	if dl < 1.0:
		return {"arrived": true, "blocker": null}
	var s := minf(dl, spd * dt)
	var v := delta / dl * s
	u.face = -1 if delta.x < 0 else 1
	u.anim += dt * spd * 0.15
	# probe at most ~half a tile out: big units (r over a tile) would otherwise catch on both
	# sides of a gap the routes (planned per tile) send them through, and stand there for good
	var r: float = minf(u.d.r, 7.0)
	var blocker = null
	var tx = solid_at(Vector2(u.pos.x + v.x + signf(v.x) * r, u.pos.y))
	if _passable(tx, u):
		u.pos.x += v.x
	elif tx is Building:
		blocker = tx
	var ty = solid_at(Vector2(u.pos.x, u.pos.y + v.y + signf(v.y) * r))
	if _passable(ty, u):
		u.pos.y += v.y
	elif ty is Building and blocker == null:
		blocker = ty
	return {"arrived": dl < 3.0, "blocker": blocker}


## Coarse map of where anything of yours is (8x8-tile cells, padded by two cells).
## Idle Gloam outside it don't think, move or take part in collisions.
const ACT := 8
const AW := (MW + ACT - 1) / ACT
var active := PackedByteArray()
var active_timer := 0.0


func _update_active(dt: float) -> void:
	active_timer -= dt
	if active_timer > 0 and active.size() == AW * AW:
		return
	active_timer = 0.5
	active.resize(AW * AW)
	active.fill(0)
	var marks := []
	for b in buildings:
		marks.append(b.pos)
	for u in units:
		if u.team == PLAYER:
			marks.append(u.pos)
	for p in marks:
		var cx := int(p.x / T) / ACT
		var cy := int(p.y / T) / ACT
		for y in range(maxi(cy - 2, 0), mini(cy + 3, AW)):
			for x in range(maxi(cx - 2, 0), mini(cx + 3, AW)):
				active[y * AW + x] = 1
	_sort_sleepers()


## Park sleepers whose patch went quiet and bring back the ones whose patch woke.
## Sleepers are bucketed by activity cell, so waking a patch only touches that patch.
func _sort_sleepers() -> void:
	if sleep_cells.size() != AW * AW:
		sleep_cells.resize(AW * AW)
		for i in sleep_cells.size():
			sleep_cells[i] = []
	for i in active.size():
		if active[i] == 1 and not sleep_cells[i].is_empty():
			for u in sleep_cells[i]:
				if u.alive:
					units.append(u)
			sleeper_count -= sleep_cells[i].size()
			sleep_cells[i] = []
	var stay: Array[Unit] = []
	var parked := false
	for u in units:
		if u.team == GLOAM and u.state == STATE_IDLE and u.alive and not _active_at(u.pos):
			sleep_cells[_cell_of(u.pos)].append(u)
			sleeper_count += 1
			parked = true
		else:
			stay.append(u)
	if parked:
		units = stay


func _cell_of(p: Vector2) -> int:
	var x := clampi(int(p.x / T) / ACT, 0, AW - 1)
	var y := clampi(int(p.y / T) / ACT, 0, AW - 1)
	return y * AW + x


## Every sleeping Gloam (for tests and tools; the game never needs the full list).
func sleeping() -> Array:
	var out := []
	for c in sleep_cells:
		out.append_array(c)
	return out


## Every Gloam on the map, awake or asleep.
func gloam_total() -> int:
	var n := sleeper_count
	for u in units:
		if u.team == GLOAM:
			n += 1
	return n


func _active_at(p: Vector2) -> bool:
	var x := clampi(int(p.x / T) / ACT, 0, AW - 1)
	var y := clampi(int(p.y / T) / ACT, 0, AW - 1)
	return active[y * AW + x] == 1


func _rebuild_grid() -> void:
	for cell in grid:
		cell.clear()
	for u in units:
		if u.team == GLOAM and u.state == STATE_IDLE and not _active_at(u.pos):
			continue
		var cx := clampi(int(u.pos.x / CELL), 0, GW - 1)
		var cy := clampi(int(u.pos.y / CELL), 0, GH - 1)
		grid[cy * GW + cx].append(u)


## Units whose grid cell overlaps r (sim pixels). Sleeping Gloam far from you are not in the grid.
func units_in_rect(r: Rect2) -> Array:
	var out := []
	var x0 := clampi(int(r.position.x / CELL), 0, GW - 1)
	var x1 := clampi(int(r.end.x / CELL), 0, GW - 1)
	var y0 := clampi(int(r.position.y / CELL), 0, GH - 1)
	var y1 := clampi(int(r.end.y / CELL), 0, GH - 1)
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			out.append_array(grid[cy * GW + cx])
	return out


func units_near(p: Vector2, radius: float) -> Array:
	var out := []
	var x0 := clampi(int((p.x - radius) / CELL), 0, GW - 1)
	var x1 := clampi(int((p.x + radius) / CELL), 0, GW - 1)
	var y0 := clampi(int((p.y - radius) / CELL), 0, GH - 1)
	var y1 := clampi(int((p.y + radius) / CELL), 0, GH - 1)
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			out.append_array(grid[cy * GW + cx])
	return out


## The nearest visible Gloam in reach that the arrows already flying won't kill.
func _uncovered_foe(u: Unit, range_px: float):
	var best = null
	var bd := INF
	for e in units_near(u.pos, range_px + 12.0):
		if e.team == GLOAM and e.alive and e.incoming < e.hp and visible_at(e.pos):
			var dd: float = u.pos.distance_to(e.pos)
			if dd <= range_px + e.d.r and dd < bd:
				bd = dd; best = e
	return best


func nearest_foe(u: Unit, range_px: float):
	var best = null
	var bd := range_px
	if u.team == PLAYER:
		for e in units_near(u.pos, range_px):
			if e.team == GLOAM and e.alive and visible_at(e.pos):
				var dd: float = u.pos.distance_to(e.pos)
				if dd < bd:
					bd = dd; best = e
	else:
		for p in units_near(u.pos, range_px + 4 * T):
			if p.team == PLAYER and p.alive:
				var dd: float = u.pos.distance_to(p.pos)
				if p.d.has("taunt") and dd < p.d.taunt:
					dd -= 4 * T  # paladins draw the Gloam onto themselves
				if dd < bd:
					bd = dd; best = p
		for b in buildings:
			if absf(b.pos.x - u.pos.x) > range_px + 3 * T or absf(b.pos.y - u.pos.y) > range_px + 3 * T:
				continue
			var dd := edge_dist(u.pos, b)
			if dd < bd:
				bd = dd; best = b
	return best


# ---------------------------------------------------------------- combat

## Struck by the Gloam, a troop that isn't on a plain move order turns on its attacker, and
## idle comrades close by come to help (like any RTS army standing its ground).
func _fight_back(u: Unit, attacker: Unit) -> void:
	if u.has_order and not u.amove:
		return   # a plain move order still wins: you can always pull troops out
	if u.focus == null and (u.target == null or not u.target.alive or u.pos.distance_to(u.target.pos) > range_of(u) + u.target.d.r):
		u.target = attacker
	for a in units_near(u.pos, HELP_RADIUS):
		if a.team == PLAYER and a.alive and a != u and not a.has_order and a.focus == null and not a.d.has("heal") \
				and (a.target == null or not a.target.alive) and a.pos.distance_to(u.pos) <= HELP_RADIUS:
			a.target = attacker
			a.post = a.pos   # stand guard where the fight is, not back where it started


const HELP_RADIUS := 6.0 * Defs.T


func damage(t, amt: float, src = null) -> void:
	if t == null or not t.alive:
		return
	var pierce: bool = src is Unit and src.d.get("pierce", false)
	if t is Unit and t.d.has("armor") and not pierce:
		amt *= 1.0 - t.d.armor
	elif t is Building and not t.built():
		amt *= Defs.BUILD_DAMAGE_MULT
	t.hp -= amt
	t.hit = 0.12
	if t.hp > 0:
		if t is Unit and t.team == PLAYER and src is Unit and src.alive and src.team == GLOAM:
			_fight_back(t, src)
		return
	if t is Building:
		burst(t.pos, AMBER, 18)
		sound.emit("crash")
		remove_building(t)
		if t.type == "hearth":
			_end(false)
			return
		if t.type == "cottage":  # infection: the colonists rise
			cottages_lost += 1
			for k in t.d.pop:
				spawn_unit("husk", t.pos + Vector2(rng.randi_range(-10, 10), rng.randi_range(-10, 10)))
			message.emit("A Cottage fell. Its people rise as Gloam!", RED)
			alarm = 3.0
		else:
			message.emit(t.d.name + " destroyed.", AMBER)
	else:
		t.alive = false
		deaths += 1
		burst(t.pos, Color("#a8bd7a") if t.team == GLOAM else Color("#c4472e"), 8)
		if t.team == GLOAM and t.d.has("explode"):
			_explode(t)
		if t == boss:
			boss = null
			boss_slain = true
			for k in Defs.BOSS_LOOT:
				res[k] = res.get(k, 0) + Defs.BOSS_LOOT[k]
			message.emit("%s is slain! The Gloamtide falters." % boss_name(), GOLD_C)
			sound.emit("horn")
			burst(t.pos, GOLD_C, 40)
		if t.team == GLOAM and not over:
			if hero != null and hero.alive and hero.pos.distance_to(t.pos) < 8 * T:
				hero_gain(15 if t.d.get("nest", false) else (60 if t.d.get("boss", false) else (4 if t.type in ["brute", "thornback"] else 1)))
			if t.d.get("nest", false):
				_raze_nest(t)
			else:
				_on_kill()
				if rng.randf() < 0.35:
					_sfx("squelch")
				if src is Unit and src.alive and src.team == PLAYER:
					_credit(src)
		if t == hero:
			hero_dead_t = Defs.HERO_REVIVE
			message.emit("The Ember Warden has fallen! He rises again at the Hearth in %d s." % int(Defs.HERO_REVIVE), RED)
		if t.team == PLAYER:
			units_lost += 1
			sound.emit("die")
			if rng.randf() < 0.5:
				spawn_unit("husk", t.pos)


## A Bloater bursts: everything of yours nearby takes the blast, buildings worst of all.
func _explode(u: Unit) -> void:
	var ex: Dictionary = u.d.explode
	var dmg: float = ex.dmg * diff.gloam_dmg
	for o in units_near(u.pos, ex.radius):
		if o.team == PLAYER and o.alive and o.pos.distance_to(u.pos) < ex.radius:
			damage(o, dmg)
	for b in buildings.duplicate():
		if b.alive and b.rect().grow(ex.radius * 0.5).has_point(u.pos):
			damage(b, dmg * ex.building)
	burst(u.pos, Color("#9aff5a"), 26)
	_sfx("squelch")
	wake_gloam(u.pos, 10.0 * T)


## Progress on this world's chapter bonus: [done so far, goal, text].
func chapter_bonus() -> Array:
	var ch: Dictionary = Defs.CAMPAIGN.get(map.world, {})
	if ch.is_empty():
		return [0, 0, ""]
	var b: Dictionary = ch.bonus
	var cur := 0
	match b.id:
		"nests": cur = nests_razed
		"towers":
			for bb in buildings:
				if bb.alive and bb.type == "tower":
					cur += 1
		"arcana": cur = 1 if age >= 3 else 0
		"boss": cur = 1 if boss_slain else 0
	if cur >= b.goal:
		bonus_done = true
	if bonus_done:
		cur = b.goal
	return [mini(cur, b.goal), b.goal, b.text % b.goal if b.text.contains("%d") else b.text]


func boss_name() -> String:
	var w: Dictionary = Defs.WORLDS.get(map.world, {})
	return w.get("boss", {}).get("name", "The Behemoth")


func hero_gain(xp: int) -> void:
	hero_xp += xp
	while hero_lvl < Defs.HERO_XP.size() and hero_xp >= Defs.HERO_XP[hero_lvl]:
		hero_lvl += 1
		var f := (1.0 + (hero_lvl - 1) * Defs.HERO_LVL_BONUS) / (1.0 + (hero_lvl - 2) * Defs.HERO_LVL_BONUS)
		hero.max_hp *= f
		hero.hp = hero.max_hp
		message.emit("The Ember Warden reaches level %d!%s" % [hero_lvl, "  Rallying Cry learned (C)." if hero_lvl == Defs.RALLY.level else ""], GOLD_C)
		sound.emit("heal")
		for i in 16:
			bursts.append({"p": hero.pos + Vector2(rng.randi_range(-8, 8), -rng.randi_range(4, 18)), "v": Vector2(0, -40), "t": 0.8, "c": Color("#ffb050")})


func hero_xp_next() -> int:
	return Defs.HERO_XP[hero_lvl] if hero_lvl < Defs.HERO_XP.size() else -1


## Why an ability can't be cast right now ("" if it can).
func why_not_ability(id: String) -> String:
	if hero == null or not hero.alive:
		return "The Warden is down."
	var a: Dictionary = Defs.BURST if id == "burst" else Defs.RALLY
	if hero_lvl < a.get("level", 1):
		return "Needs hero level %d." % a.level
	var cd := burst_cd if id == "burst" else rally_cd
	if cd > 0:
		return "Ready in %d s." % ceili(cd)
	if res.mana < a.mana:
		return "Needs %d mana (the colony has %d). Mana Wells make more." % [a.mana, res.mana]
	return ""


func cast(id: String) -> String:
	var why := why_not_ability(id)
	if why != "":
		return why
	if id == "burst":
		var a := Defs.BURST
		res.mana -= a.mana
		burst_cd = a.cd
		var dmg: float = a.dmg + a.dmg_lvl * hero_lvl
		for e in units_near(hero.pos, a.radius):
			if e.team == GLOAM and e.alive and e.pos.distance_to(hero.pos) <= a.radius:
				damage(e, dmg, hero)
		for i in 40:
			var ang := rng.randf() * TAU
			bursts.append({"p": hero.pos, "v": Vector2(cos(ang), sin(ang)) * rng.randf_range(60, 140), "t": 0.6, "c": Color("#ff9a3c") if i % 2 else Color("#ffd36a")})
		sound.emit("fire")
		wake_gloam(hero.pos)
	else:
		var a := Defs.RALLY
		res.mana -= a.mana
		rally_cd = a.cd
		for u in units_near(hero.pos, a.radius):
			if u.team == PLAYER and u.alive and u.pos.distance_to(hero.pos) <= a.radius:
				u.hp = minf(u.max_hp, u.hp + u.max_hp * a.heal)
				u.buff_t = a.buff
				bursts.append({"p": u.pos + Vector2(0, -10), "v": Vector2(0, -30), "t": 0.7, "c": Color("#9dff9a")})
		message.emit("Rallying Cry! Nearby troops are healed and strike harder.", GOLD_C)
		sound.emit("horn")
	return ""


func _update_hero(dt: float) -> void:
	burst_cd = maxf(0.0, burst_cd - dt)
	rally_cd = maxf(0.0, rally_cd - dt)
	if hero != null and not hero.alive and hero_dead_t > 0.0:
		hero_dead_t -= dt
		if hero_dead_t <= 0.0:
			_raise_hero()


## The Warden steps out of the Hearth onto free ground (never inside a building put up there).
func _raise_hero() -> void:
	var old := hero
	hero_dead_t = 0.0
	hero = spawn_unit("warden", _exit_spot(hearth))
	hero.max_hp = old.max_hp
	hero.hp = hero.max_hp
	burst(hero.pos, GOLD_C, 16)
	message.emit("The Ember Warden rises from the Hearth!", GOLD_C)
	sound.emit("heal")


func revive_cost() -> int:
	return Defs.HERO_REVIVE_GOLD + 20 * (hero_lvl - 1)


func why_not_revive() -> String:
	if hero == null or hero.alive:
		return "The Warden is alive."
	if hearth == null or not hearth.alive:
		return "The Hearth is gone."
	if res.gold < revive_cost():
		return "Not enough gold"
	return ""


## Pay gold at the Hearth to bring the fallen Warden back right away.
func revive_hero() -> bool:
	var why := why_not_revive()
	if why != "":
		message.emit(why, AMBER); sound.emit("no")
		return false
	res.gold -= revive_cost()
	_raise_hero()
	return true


## A troop's kill tally; enough kills promote it (more hp and damage, healed by the promotion).
func _credit(u: Unit) -> void:
	u.kills += 1
	if u.d.get("hero", false):
		return   # the hero grows by levels instead
	var r := u.rank
	while r + 1 < Defs.RANKS.size() and u.kills >= Defs.RANKS[r + 1].kills:
		r += 1
	if r > u.rank:
		var old := 1.0 + u.rank * Defs.RANK_BONUS
		u.rank = r
		var f := (1.0 + r * Defs.RANK_BONUS) / old
		u.max_hp *= f
		u.hp = u.max_hp
		message.emit("%s promoted to %s!" % [u.d.name, Defs.RANKS[r].name], Color("#a8d0ff"))
		for i in 10:
			bursts.append({"p": u.pos + Vector2(rng.randi_range(-6, 6), -rng.randi_range(4, 14)), "v": Vector2(0, -30), "t": 0.7, "c": Color("#ffd36a")})


## Goals: checked every economy tick, the next one shows once the current one is done.
func _objective_done(id: String) -> bool:
	match id:
		"cottage", "woodcut", "quarry", "barracks", "lorehall":
			for b in buildings:
				if b.type == id and b.built():
					return true
			return false
		"farm":
			for b in buildings:
				if b.type == "farm" and b.yield_amt > 0:
					return true
			return false
		"train": return trained >= 3
		"horde": return wave_idx >= 2 or (wave_idx >= 1 and marching_count() == 0)
		"nest": return nests_razed > 0
		"age2": return age >= 2
		"age3": return age >= 3
		"veteran":
			for u in units:
				if u.team == PLAYER and u.rank >= 1:
					return true
			return false
		"tide": return won
	return false


func _update_objectives() -> void:
	while objective < Defs.OBJECTIVES.size():
		var o: Dictionary = Defs.OBJECTIVES[objective]
		if not _objective_done(o.id):
			return
		objective += 1
		var parts := []
		for k in o.reward:
			res[k] += o.reward[k]
			parts.append("+%d %s" % [o.reward[k], k])
		message.emit("Goal done: %s  %s" % [o.text, "  ".join(parts)], GOLD_C)
		sound.emit("click")


## Feedback for the slaughter: milestones and streaks during a big fight.
func _on_kill() -> void:
	kills += 1
	if kills in KILL_MILESTONES:
		message.emit("%d Gloam slain!" % kills, GOLD_C)
	_streak += 1
	_streak_t = 4.0
	best_streak = maxi(best_streak, _streak)
	if _streak in [15, 40, 100, 200]:
		message.emit({15: "Killing spree! 15 Gloam in one fight", 40: "Rampage! 40 Gloam in one fight",
			100: "Unbroken line! 100 Gloam in one fight", 200: "Legend of the Hearth! 200 in one fight"}[_streak], GOLD_C)
		sound.emit("horn")


## End-of-game marks: surviving, keeping every Cottage, and reaching the Age of Arcana.
func marks() -> Array:
	return [won, won and cottages_lost == 0, won and age >= 3]


func score() -> int:
	var m := marks().count(true)
	return int((kills * 5 + stats().pop * 20 + int(game_time) + (3000 if won else 0) + m * 1500 + nests_razed * 300) * diff.score)


func shoot(from: Vector2, to, dmg: float, col: Color, splash := 0.0, src = null) -> void:
	var tp: Vector2 = to.pos
	if splash <= 0.0 and to is Unit:
		to.incoming += dmg
	shots.append({"from": from + Vector2(0, -6), "to_pos": tp + Vector2(0, -4), "t": 0.0,
		"dur": maxf(0.15, from.distance_to(tp) / (220.0 if splash > 0 else 170.0)),   # arrows fly in a visible arc
		"col": col, "target": to, "dmg": dmg, "splash": splash, "src": src})
	var nm := "fire" if splash > 0 else "shot"
	if src is Unit:
		nm = src.d.get("sfx", nm)
	_sfx(nm)
	wake_gloam(from, (12.0 if splash > 0 else 9.0) * T)   # fire magic is the loudest thing on the field


func colony_noise() -> int:
	var n := 0
	for b in buildings:
		n += Defs.NOISE.get(b.type, 0) if b.built() else 0
	return n


## Busy buildings draw the Gloam: now and then the sleepers within earshot wake and come to look.
## The first minutes are quiet: the noise only grows into its full pull over NOISE_RAMP seconds.
func _update_noise() -> void:
	var ramp := clampf(game_time / Defs.NOISE_RAMP, 0.0, 1.0)
	for b in buildings:
		var n: int = Defs.NOISE.get(b.type, 0) if b.built() else 0
		if n > 0 and rng.randf() < n * 0.1 * ramp:
			wake_gloam(b.pos, Defs.noise_radius(n) * T, 0)


## Fighting is loud: idle Gloam nearby come to investigate, and now and then a pack that wakes
## shrieks and rouses the packs right beside it. Kept local: one short hop at most, so noise
## never drags in Gloam from far across the map.
func wake_gloam(p: Vector2, radius := 9.0 * T, depth := 1) -> void:
	for e in units_near(p, radius):
		if e.team == GLOAM and e.state == STATE_IDLE and e.pos.distance_to(p) < radius:
			e.state = STATE_HUNT
			e.hunt = p
			if depth > 0 and rng.randf() < 0.15:
				wake_gloam(e.pos, 5.0 * T, depth - 1)


func _sfx(n: String) -> void:
	if sfx_budget < 6:
		sfx_budget += 1
		sound.emit(n)


# ---------------------------------------------------------------- update

func update(dt: float) -> void:
	if over:
		return
	game_time += dt
	_cutoff_t -= dt
	if _cutoff_check and _cutoff_t <= 0.0:   # a troop found no route at all: is it shut in?
		_cutoff_check = false
		_cutoff_t = 2.0
		free_cut_off_troops()
	sfx_budget = 0
	if diff.get("admin", false):   # sandbox: the stock never runs dry
		for k in res:
			res[k] = Defs.ADMIN_RES
	for u in units:
		u.prev = u.pos
	_update_hero(dt)
	if _streak_t > 0.0:
		_streak_t -= dt
		if _streak_t <= 0.0:
			_streak = 0
	_update_flow()
	_update_waves(dt)
	if alarm > 0:
		alarm -= dt
	_update_economy(dt)
	_update_training(dt)
	_update_research(dt)
	_update_repairs(dt)
	_update_construction(dt)
	_update_active(dt)
	_rebuild_grid()
	path_budget = 40
	_update_towers(dt)
	tick += 1
	var count := units.size()  # units spawned this tick start moving next tick
	for k in count:
		var u: Unit = units[k]
		if not u.alive:
			continue
		var udt := dt
		if u.team == GLOAM and u.state == STATE_IDLE:
			# sleepers nowhere near your people rest completely (nobody can see them anyway)
			if not _active_at(u.pos):
				continue
			var slices := IDLE_SLICES if u.home.distance_squared_to(hearth.pos) < FAR_IDLE_SQ else FAR_SLICES
			if (u.id + tick) % slices != 0:
				continue
			udt = dt * slices
		u.cd -= udt
		if u.hit > 0:
			u.hit -= udt
		if u.team == PLAYER:
			_update_player(u, udt)
		else:
			_update_gloam(u, udt)
	_separate()
	_update_shots(dt)
	if deaths > 0:
		units = units.filter(func(u): return u.alive)
		deaths = 0
	for b in buildings:
		if b.hit > 0:
			b.hit -= dt
	update_fog_if_due(dt)
	if wave_idx >= Defs.WAVES.size() and not over:
		var marching := false
		for u in units:
			if u.team == GLOAM and u.state != STATE_IDLE and u.state != STATE_NEST:
				marching = true
				break
		if not marching:
			_end(true)


## Rebuilds the Gloam's flow field after buildings change. The first one (new game) runs at once;
## later ones run on a worker thread so placing a building never freezes the game.
func _update_flow() -> void:
	if flow_task >= 0 and WorkerThreadPool.is_task_completed(flow_task):
		WorkerThreadPool.wait_for_task_completion(flow_task)
		flow_task = -1
		map.flow = _flow_result
	if not flow_dirty or flow_task >= 0:
		return
	flow_dirty = false
	var rect := Rect2i(hearth.tx, hearth.ty, 3, 3)
	var extra := _flow_extra()
	if flow_sync:
		flow_sync = false
		map.build_flow(rect, extra)
	else:
		flow_task = WorkerThreadPool.add_task(func(): _flow_result = map.compute_flow(rect, extra))


func finish_background_work() -> void:
	if flow_task >= 0:
		WorkerThreadPool.wait_for_task_completion(flow_task)
		flow_task = -1
		map.flow = _flow_result


func _flow_extra() -> PackedInt32Array:
	var extra := PackedInt32Array()
	extra.resize(MW * MH)
	for b in buildings:
		var c := 140 if b.d.get("wall", false) else 100
		for y in range(b.ty, b.ty + b.d.h):
			for x in range(b.tx, b.tx + b.d.w):
				extra[y * MW + x] = c
	return extra


func _update_waves(_dt: float) -> void:
	if wave_idx >= Defs.WAVES.size():
		return
	var w: Dictionary = Defs.WAVES[wave_idx]
	if w.t - game_time < 25 and not wave_warned[wave_idx]:
		wave_warned[wave_idx] = true
		wave_side[wave_idx] = "all" if w.get("final", false) else ["north", "south", "east", "west"][rng.randi_range(0, 3)]
		message.emit("THE GLOAMTIDE IS COMING. From every side." if w.get("final", false)
			else "A Gloam horde gathers to the %s!" % wave_side[wave_idx], RED)
		sound.emit("horn")
		alarm = 4.0
	if game_time >= w.t:
		_spawn_wave(w, wave_side[wave_idx] if wave_side[wave_idx] != "" else "north")
		wave_idx += 1


func _spawn_wave(w: Dictionary, side: String) -> void:
	var sides := ["north", "south", "east", "west"] if side == "all" else [side]
	var k := 0
	for type in w.n:
		for i in maxi(1 if w.n[type] > 0 else 0, int(round(w.n[type] * diff.waves))):
			var s: String = sides[k % sides.size()]
			k += 1
			var x := 0
			var y := 0
			for tries in 40:
				var a := rng.randi_range(4, MW - 5)
				match s:
					"north": x = a; y = 1
					"south": x = a; y = MH - 2
					"east": x = MW - 2; y = a
					_: x = 1; y = a
				if not map.blocked_t(x, y) and map.flow[y * MW + x] < (1 << 30):
					break
			var e := spawn_unit(type, Vector2(x * T + 8 + rng.randi_range(-6, 6), y * T + 8 + rng.randi_range(-6, 6)))
			e.state = STATE_MARCH
			if e.d.get("boss", false):
				boss = e
				message.emit("%s rises to lead the Gloamtide!" % boss_name(), Color("#c6ff6a"))
	message.emit("THE GLOAMTIDE!" if w.get("final", false) else "The horde is marching!", RED)
	sound.emit("horn")
	alarm = 5.0


func _update_economy(dt: float) -> void:
	econ_timer += dt
	if econ_timer < Defs.ECON_TICK:
		return
	econ_timer -= Defs.ECON_TICK
	_update_objectives()
	_update_noise()
	max_pop = maxi(max_pop, stats().pop)
	var income := {"gold": 0, "wood": 0, "stone": 0, "mana": 0}
	for b in buildings:
		if not b.built():
			continue
		income.gold += b.d.get("gold", 0)
		income.mana += mana_of(b)
		if b.d.has("gather") and b.d.res != "food":
			income[b.d.res] += b.yield_amt
	income.wood += 1  # the hearth crew always scavenges a little
	var cap := storage()
	for k in income:
		var room: int = maxi(0, cap[k] - int(res[k]))
		res[k] += mini(income[k], room)
		if income[k] < room:
			_full_told.erase(k)
		elif income[k] > room and not _full_told.has(k):
			_full_told[k] = true
			message.emit("The stores are full of %s. Build a Warehouse to keep more." % k, AMBER)


## What the colony can store of each resource: the Hearth's cellar plus every finished Warehouse.
func storage() -> Dictionary:
	var cap: Dictionary = Defs.STORE_HEARTH.duplicate()
	for b in buildings:
		if b.alive and b.built() and b.d.get("store", false):
			for k in cap:
				cap[k] += Defs.STORE_WAREHOUSE[k]
	return cap


var _full_told := {}   # resources the player was already told are full


func _update_training(dt: float) -> void:
	for b in buildings:
		if b.queue.is_empty():
			continue
		b.qt += dt
		if b.qt >= Defs.train_time(b.queue[0]):
			b.qt = 0.0
			var t: String = b.queue.pop_front()
			var u := spawn_unit(t, _exit_spot(b))
			if b.has_rally:
				u.has_order = true; u.order_pos = b.rally; u.amove = true
				_order_seq += 1
				u.order_id = _order_seq
				u.path = plan_path(u, b.rally)
			trained += 1
			trained_types[t] = trained_types.get(t, 0) + 1
			message.emit(u.d.name + " ready.", Color("#a8d0ff"))


## Where a freshly trained troop steps out: the free tile around the building closest to its
## rally point (or the front door), never inside a wall, another building or water.
func _exit_spot(b: Building) -> Vector2:
	var want := b.rally if b.has_rally else Vector2(b.pos.x, (b.ty + b.d.h) * T + 8)
	for ring in range(1, 6):
		var best := Vector2.INF
		for y in range(b.ty - ring, b.ty + b.d.h + ring):
			for x in range(b.tx - ring, b.tx + b.d.w + ring):
				var edge: bool = x == b.tx - ring or x == b.tx + b.d.w + ring - 1 or y == b.ty - ring or y == b.ty + b.d.h + ring - 1
				if not edge or not _stand_ok(x, y):
					continue
				var c := Vector2(x * T + T / 2.0, y * T + T / 2.0)
				if c.distance_to(want) < best.distance_to(want):
					best = c
		if best != Vector2.INF:
			return best + Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4))
	return Vector2(b.pos.x, (b.ty + b.d.h) * T + 8)


func _update_towers(dt: float) -> void:
	for b in buildings:
		if not b.d.has("range") or not b.built():
			continue
		b.cd -= dt
		if b.cd > 0:
			continue
		var best = null
		var bd: float = tower_range(b)
		for e in units_near(b.pos, bd):
			if e.team == GLOAM and e.alive and e.incoming < e.hp:   # skip ones already as good as dead
				var dd: float = b.pos.distance_to(e.pos)
				if dd < bd:
					bd = dd; best = e
		if best != null:
			b.cd = b.d.rate
			shoot(b.pos + Vector2(0, -10), best, b.d.dmg, Color("#ffcf6a"))


func _update_player(u: Unit, dt: float) -> void:
	var d := u.d
	if not _passable(solid_at(u.pos), u):
		# shoved into a forest, rocks or a building by the crowd: step back out onto open ground
		_rescue(u, _free_spot(u.pos, {}))
	if u.buff_t > 0.0:
		u.buff_t -= dt
	if d.has("regen") and u.hp < u.max_hp:
		u.hp = minf(u.max_hp, u.hp + d.regen * dt)
	if d.has("heal"):  # clerics heal the most wounded ally in range, paid from the mana pool
		if u.cd <= 0:
			var best: Unit = null
			var bw := 8.0
			for a in units_near(u.pos, d.range):
				if a.team == PLAYER and a.alive and a.max_hp - a.hp > bw and u.pos.distance_to(a.pos) <= d.range:
					bw = a.max_hp - a.hp; best = a
			if best != null and res.mana >= d.heal_cost:
				res.mana -= d.heal_cost
				best.hp = minf(best.max_hp, best.hp + heal_of(u))
				u.cd = d.rate
				u.face = -1 if best.pos.x < u.pos.x else 1
				for i in 6:
					bursts.append({"p": best.pos + Vector2(rng.randi_range(-5, 5), -rng.randi_range(2, 12)), "v": Vector2(0, -25), "t": 0.5, "c": Color("#9dff9a")})
				_sfx("heal")
		_move_along(u, dt)
		return
	if u.has_order and not u.amove:  # a plain move order always wins over fighting
		u.target = null
		u.planted = false
		_move_along(u, dt)
		return
	if u.focus != null and not u.focus.alive:
		u.focus = null
		u.post = u.pos   # the fight it was sent to is won: it stands guard here now
	if u.focus != null:
		u.target = u.focus
	var rng_px := range_of(u)
	var acq: float = maxf(rng_px, d.get("acq", 0.0))
	var valid: bool = u.target != null and u.target.alive
	u.planted = false
	if u.focus == null and (not valid or u.pos.distance_to(u.target.pos) > acq * 1.6):
		u.target = nearest_foe(u, acq + (0.0 if u.has_order else 2.0 * T))
	elif u.focus == null and valid and u.pos.distance_to(u.target.pos) > rng_px + u.target.d.r:
		# swarmed: don't walk after a far target while others claw at you, hit what is in reach
		var near = nearest_foe(u, rng_px + 8.0)
		if near != null and u.pos.distance_to(near.pos) <= rng_px + near.d.r:
			u.target = near
	# an idle troop guards its post: it won't run off after a Gloam far from it (out through a
	# gate, say), and walks back once the fight there is over
	var guarding: bool = not u.has_order and u.focus == null
	var leash: float = acq + 3.0 * T
	if guarding and u.target != null and u.target.pos.distance_to(u.post) > leash \
			and u.pos.distance_to(u.target.pos) > rng_px + u.target.d.r:
		u.target = null
	if u.target != null:
		var reach: float = rng_px + u.target.d.r
		if u.pos.distance_to(u.target.pos) <= reach:
			u.planted = true
			u.face = -1 if u.target.pos.x < u.pos.x else 1
			if u.cd <= 0:
				u.cd = d.rate
				if d.get("melee", false):
					var at: Vector2 = u.target.pos
					damage(u.target, dmg_of(u), u)
					if d.has("cleave"):   # a wide blow: half damage to the Gloam around the target
						for o in units_near(at, d.cleave):
							if o.team == GLOAM and o.alive and o != u.target and o.pos.distance_to(at) < d.cleave:
								damage(o, dmg_of(u) * 0.5, u)
					burst(at + Vector2(0, -5), Color.WHITE, 3)
					_sfx(d.get("sfx", "slash"))
					wake_gloam(u.pos)
				else:
					var splash := splash_of(u)
					if splash <= 0.0 and u.focus == null and u.target.incoming >= u.target.hp:
						# enough arrows are already on their way to that one: pick another in reach,
						# or hold the shot until one comes free (no overkill volleys)
						var alt = _uncovered_foe(u, rng_px)
						if alt == null:
							u.cd = 0.0
							return
						u.target = alt
						u.face = -1 if alt.pos.x < u.pos.x else 1
					shoot(u.pos, u.target, dmg_of(u), Color("#ff9a3c") if splash > 0 else Color.WHITE, splash, u)
			return
		if not u.has_order or d.get("melee", false) or u.focus != null:
			chase(u, u.target.pos, d.speed, dt)
			u.repath = true
			return
	if guarding and u.pos.distance_to(u.post) > T:
		chase(u, u.post, d.speed * 0.8, dt)   # back to its post
		return
	_move_along(u, dt)


func _move_along(u: Unit, dt: float) -> void:
	if u.has_order and u.repath:
		u.repath = false
		u.path = plan_path(u, u.order_pos)
	var spd: float = u.d.speed if u.march <= 0.0 else minf(u.d.speed, u.march)
	var before := u.pos
	_move_step(u, spd, dt)
	if not u.has_order:
		return
	# crowding: a unit that can't get any closer gives up its exact spot once it's near,
	# tries a fresh route if it's far, and gives up after a few seconds of no progress
	if u.pos.distance_to(before) < spd * dt * 0.3:
		u.stuck_t += dt
	elif u.path.size() <= 1 and u.pos.distance_to(u.order_pos) < 1.5 * T:
		u.stuck_t += dt * 0.6   # jostling in the crowd right by its spot: close enough soon
	else:
		u.stuck_t = maxf(0.0, u.stuck_t - dt * 2.0)
		if u.stuck_t == 0.0 and u.stuck_n > 0 and u.path.size() > 0 and u.pos.distance_to(before) > spd * dt * 0.8:
			u.stuck_n = maxi(0, u.stuck_n - 1) if rng.randf() < 0.02 else u.stuck_n
	if u.stuck_t > 0.8 and u.pos.distance_to(u.order_pos) < 2.5 * T and u.path.size() <= 1:
		u.path = PackedVector2Array()
		_next_stop(u)
	elif u.stuck_t > 1.2:
		# held up (a corner, a crowd in a gap): plan again from where it stands, stepping
		# sideways first so it doesn't keep pushing into the same spot; only after several
		# tries does it give up, and then only if it is close
		u.stuck_n += 1
		u.stuck_t = 0.0
		if u.stuck_n > 4 or (u.stuck_n > 2 and u.pos.distance_to(u.order_pos) < 5 * T):
			u.path = PackedVector2Array()
			_next_stop(u)
		else:
			u.path = plan_path(u, u.order_pos)
			var side := _side_step(u)
			if side != Vector2.INF:
				u.path.insert(0, side)


func _rescue(u: Unit, out: Vector2) -> void:
	u.pos = out; u.prev = out; u.post = out
	u.path = PackedVector2Array()
	u.stuck_t = 0.0
	if u.has_order:
		u.repath = true


## Every tile a troop can walk to from the Hearth (open ground, gates and farms count).
func _walkable_from_hearth() -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(MW * MH)
	if hearth == null:
		return seen
	var q: Array[int] = []
	for y in range(hearth.ty - 1, hearth.ty + hearth.d.h + 1):
		for x in range(hearth.tx - 1, hearth.tx + hearth.d.w + 1):
			if _stand_ok(x, y):
				seen[y * MW + x] = 1
				q.append(y * MW + x)
	var head := 0
	while head < q.size():
		var i: int = q[head]
		head += 1
		var x := i % MW
		var y := i / MW
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = x + o.x
			var ny: int = y + o.y
			if map.in_map(nx, ny) and seen[ny * MW + nx] == 0 and _stand_ok(nx, ny):
				seen[ny * MW + nx] = 1
				q.append(ny * MW + nx)
	return seen


## Troops cut off from the colony (shut in by buildings or trees, saved inside a building)
## are moved to the nearest ground that connects to the Hearth.
func free_cut_off_troops() -> int:
	var ok := _walkable_from_hearth()
	var n := 0
	for u in units:
		if u.team != PLAYER or not u.alive:
			continue
		var tx := int(u.pos.x / T)
		var ty := int(u.pos.y / T)
		if map.in_map(tx, ty) and ok[ty * MW + tx] == 1:
			continue
		for r in range(1, 40):
			var best := Vector2.INF
			for y in range(ty - r, ty + r + 1):
				for x in range(tx - r, tx + r + 1):
					if maxi(absi(x - tx), absi(y - ty)) != r or not map.in_map(x, y) or ok[y * MW + x] == 0:
						continue
					var c := Vector2(x * T + T / 2.0, y * T + T / 2.0)
					if c.distance_to(u.pos) < best.distance_to(u.pos):
						best = c
			if best != Vector2.INF:
				_rescue(u, best)
				n += 1
				break
	return n


## A free spot a little to one side of a held-up unit (open, walkable, reachable in a line).
func _side_step(u: Unit) -> Vector2:
	var fwd := (u.path[0] - u.pos).normalized() if u.path.size() > 0 else Vector2.RIGHT
	var perp := Vector2(-fwd.y, fwd.x) * (1 if rng.randf() < 0.5 else -1)
	for dir in [perp, -perp, -fwd + perp, -fwd - perp, -fwd]:
		var q: Vector2 = u.pos + dir.normalized() * T * 0.9
		if clear_walk(u.pos, q, u.d.r) and units_near(q, 5.0).filter(func(o): return o.alive and o.pos.distance_to(q) < 5.0).is_empty():
			return q
	return Vector2.INF


func _next_stop(u: Unit) -> void:
	u.stuck_t = 0.0
	u.stuck_n = 0
	if u.waypoints.size() > 0:
		u.order_pos = u.waypoints[0]
		u.waypoints.remove_at(0)
		u.path = plan_path(u, u.order_pos)
	else:
		u.has_order = false
		u.march = 0.0
		u.post = u.pos


func _move_step(u: Unit, spd: float, dt: float) -> void:
	if u.path.size() > 0:
		var r := step_toward(u, u.path[0], spd, dt)
		if r.arrived or (u.path.size() > 1 and u.pos.distance_to(u.path[0]) < 5.0):
			u.path.remove_at(0)
			# route ran out short of an unreachable spot: stop here instead of pushing into a wall
			if u.path.is_empty() and u.has_order and not clear_walk(u.pos, u.order_pos, u.d.r):
				_next_stop(u)
	elif u.has_order:
		if step_toward(u, u.order_pos, spd, dt).arrived or u.pos.distance_to(u.order_pos) < 6:
			_next_stop(u)


func _update_gloam(u: Unit, dt: float) -> void:
	var d := u.d
	if d.has("regen") and u.hp < u.max_hp:
		u.hp = minf(u.max_hp, u.hp + d.regen * dt)
	if u.state == STATE_NEST:
		_update_nest(u)
		return
	u.scan -= dt
	if u.scan <= 0:
		u.scan = 0.3 + rng.randf() * 0.2
		var range_px: float = d.aggro * (1.0 if u.state == STATE_IDLE else 1.4)
		var t = nearest_foe(u, range_px)
		if t != null:
			u.target = t
			if u.state == STATE_IDLE:
				u.state = STATE_HUNT
				u.hunt = t.pos
		elif u.target != null and not u.target.alive:
			u.target = null
	var spd: float = d.speed * (0.5 if u.state == STATE_IDLE else (1.15 if u.type == "husk" else 1.0))
	if u.target != null and u.target.alive:
		if target_dist(u, u.target) <= d.range:
			if u.cd <= 0:
				u.cd = d.rate
				if d.has("explode"):
					damage(u, u.hp + 1.0)   # bursts (the blast happens as it dies)
					return
				damage(u.target, d.dmg * diff.gloam_dmg, u)
				if d.has("cleave"):    # the blow sweeps through everyone around the target
					for o in units_near(u.target.pos, d.cleave):
						if o.team == PLAYER and o.alive and o != u.target and o.pos.distance_to(u.target.pos) < d.cleave:
							damage(o, d.dmg * diff.gloam_dmg * 0.5)
					burst(u.target.pos, Color("#c6ff6a"), 14)
				_sfx(d.get("sfx", "bite"))
			return
		var r := chase(u, u.target.pos, spd, dt)
		if r.blocker != null:
			u.target = r.blocker
		return
	u.target = null
	if u.state == STATE_IDLE:  # shuffle around home
		if not u.has_wander or u.pos.distance_to(u.wander) < 3:
			u.wander = u.home + Vector2(rng.randi_range(-30, 30), rng.randi_range(-30, 30))
			u.has_wander = true
		if rng.randf() < 0.3 * dt:
			return
		step_toward(u, u.wander, spd, dt)
		return
	if u.state == STATE_HUNT:  # walk toward the noise, then join the march
		if u.pos.distance_to(u.hunt) < 2 * T:
			u.state = STATE_MARCH
		else:
			var r := chase(u, u.hunt, spd, dt)
			if r.blocker != null:
				u.target = r.blocker
			elif rng.randf() < dt * 0.3:
				u.state = STATE_MARCH
			return
	# march down the flow field toward the hearth
	var tx := int(u.pos.x / T)
	var ty := int(u.pos.y / T)
	var nxt := map.flow_step(tx, ty)
	if nxt.x >= 0:
		var bid := map.occ_at(nxt.x, nxt.y)
		if bid != 0:
			u.target = by_id.get(bid)
			return
		# aim between the next two steps of the route, so marchers cut corners smoothly
		# instead of zigzagging from tile centre to tile centre
		var aim := Vector2(nxt.x * T + 8, nxt.y * T + 8)
		var nn := map.flow_step(nxt.x, nxt.y)
		if nn.x >= 0 and map.occ_at(nn.x, nn.y) == 0 and map.open_t(nn.x, nn.y) and map.open_t(nxt.x, ty) and map.open_t(tx, nxt.y):
			aim = aim.lerp(Vector2(nn.x * T + 8, nn.y * T + 8), 0.5)
		var r := step_toward(u, aim, spd, dt)
		if r.blocker != null:
			u.target = r.blocker
	elif hearth.alive:
		u.target = hearth


## A shove may only land on open ground, and never squeeze a unit diagonally between two
## blocked tiles (from there neither its own steps nor a route could get it out again).
func _push_ok(u: Unit, to: Vector2) -> bool:
	if not _passable(solid_at(to), u):
		return false
	var ax := int(floor(u.pos.x / T))
	var ay := int(floor(u.pos.y / T))
	var bx := int(floor(to.x / T))
	var by := int(floor(to.y / T))
	if ax != bx and ay != by:
		return _passable(solid_at(Vector2(to.x, u.pos.y)), u) and _passable(solid_at(Vector2(u.pos.x, to.y)), u)
	return true


func _separate() -> void:
	for cell in grid:
		var n: int = cell.size()
		if n < 2:
			continue
		var awake := false
		for u in cell:
			if u.team != GLOAM or u.state != STATE_IDLE:
				awake = true
				break
		if not awake:
			continue  # a cell of sleepers: nothing to push
		for i in n:
			var a: Unit = cell[i]
			var a_idle := a.team == GLOAM and a.state == STATE_IDLE
			for j in range(i + 1, n):
				var b: Unit = cell[j]
				if a_idle and b.team == GLOAM and b.state == STATE_IDLE:
					continue  # sleeping packs don't need to jostle
				var dv := b.pos - a.pos
				var mn: float = a.d.r + b.d.r - 2
				var dd2 := dv.length_squared()
				if dd2 >= mn * mn:
					continue   # not touching (cheap check first: most pairs end here)
				var dd := sqrt(dd2)
				if dd < 0.1:
					dv = Vector2(rng.randf() - 0.5, rng.randf() - 0.5)
					dd = dv.length()
				if dd < mn:
					var push := dv / dd * (mn - dd) / 2.0
					if a.has_order and b.has_order and a.order_id == b.order_id and a.team == PLAYER:
						push *= 0.45   # marching together: give way gently instead of shoving
					if a.planted != b.planted:   # a troop trading blows holds its ground
						push *= 0.25 if a.planted else 1.75
					if a.state == STATE_NEST and a.team == GLOAM:
						push *= 2.0
					elif b.state == STATE_NEST and b.team == GLOAM:
						push *= -2.0
					if a.state != STATE_NEST and _push_ok(a, a.pos - push):
						a.pos -= push
					if b.state != STATE_NEST and _push_ok(b, b.pos + push):
						b.pos += push


func _update_shots(dt: float) -> void:
	for s in shots:
		s.t += dt
		if s.t >= s.dur and not s.has("done"):
			s["done"] = true
			if s.splash > 0:
				for e in units_near(s.to_pos, s.splash):
					if e.team == GLOAM and e.alive and e.pos.distance_to(s.to_pos + Vector2(0, 4)) <= s.splash:
						damage(e, s.dmg, s.src)
				burst(s.to_pos, AMBER, 14)
				burst(s.to_pos, Color("#ffcf6a"), 8)
			else:
				if s.target is Unit:
					s.target.incoming = maxf(0.0, s.target.incoming - s.dmg)
				damage(s.target, s.dmg, s.src)
	shots = shots.filter(func(s): return not s.has("done"))
	for p in bursts:
		p.t -= dt
		p.p += p.v * dt
		p.v.y += 160 * dt
	bursts = bursts.filter(func(p): return p.t > 0)


func _end(win: bool) -> void:
	if over:
		return
	over = true
	won = win
	sound.emit("horn" if win else "crash")
	game_over.emit(win)


# ---------------------------------------------------------------- save / load
## A run is saved as plain data: the map is rebuilt from its seed (terrain never changes in
## play), then every unit, building, resource and counter is put back. Targets and paths are
## not saved; everyone picks them up again within a tick.

const SAVE_VERSION := 1
const _SIM_VARS := ["game_time", "wave_idx", "alarm", "econ_timer", "objective", "trained", "hero_lvl", "hero_xp",
	"hero_dead_t", "burst_cd", "rally_cd", "units_lost", "best_streak", "max_pop", "nests_razed", "kills",
	"cottages_lost", "age", "next_id", "boss_slain", "bonus_done"]


func save_state() -> Dictionary:
	var d := {"version": SAVE_VERSION, "seed": game_seed, "world": map.world, "difficulty": difficulty, "map_v": map.gen_v,
		"res": res.duplicate(), "techs": techs.keys(), "trained_types": trained_types.duplicate(),
		"built_types": built_types.duplicate(), "wave_warned": Array(wave_warned), "wave_side": Array(wave_side),
		"fog_seen": Marshalls.raw_to_base64(explored().compress(FileAccess.COMPRESSION_DEFLATE)),
		"hero": hero.id if hero != null else -1, "hero_max_hp": hero.max_hp if hero != null else 0.0,
		"units": [], "buildings": [], "nests": [], "boss": boss.id if boss != null and boss.alive else -1}
	for k in _SIM_VARS:
		d[k] = get(k)
	for b in buildings:
		if b.alive:
			d.buildings.append({"id": b.id, "type": b.type, "tx": b.tx, "ty": b.ty, "hp": b.hp, "max_hp": b.max_hp,
				"queue": Array(b.queue), "qt": b.qt, "rally": [b.rally.x, b.rally.y], "has_rally": b.has_rally,
				"tech": b.tech, "tech_t": b.tech_t, "tech_queue": Array(b.tech_queue), "repairing": b.repairing,
				"build_left": b.build_left, "build_time": b.build_time})
	for u in units + sleeping():
		if u.alive:
			d.units.append(_unit_data(u))
	for n in nests:
		d.nests.append(n.id)
	return d


func _unit_data(u: Unit) -> Dictionary:
	var wp := []
	for w in u.waypoints:
		wp.append([w.x, w.y])
	return {"id": u.id, "type": u.type, "x": u.pos.x, "y": u.pos.y, "hp": u.hp, "max_hp": u.max_hp, "state": u.state,
		"home": [u.home.x, u.home.y], "order": [u.order_pos.x, u.order_pos.y] if u.has_order else null, "amove": u.amove,
		"wp": wp, "kills": u.kills, "rank": u.rank, "brood": u.brood, "cd": u.cd, "buff_t": u.buff_t,
		"hunt": [u.hunt.x, u.hunt.y], "alive": u.alive}


func load_state(d: Dictionary) -> bool:
	if int(d.get("version", 0)) != SAVE_VERSION or not Defs.WORLDS.has(d.get("world", "")):
		return false
	new_game(int(d.seed), d.world, d.difficulty, int(d.get("map_v", 1)))
	# throw away the fresh start and put the saved run in its place
	for b in buildings.duplicate():
		remove_building(b)
	units.clear(); sleep_cells.clear(); sleeper_count = 0; nests.clear(); by_id.clear(); hero = null
	res = d.res.duplicate()
	for k in res:
		res[k] = int(res[k])
	techs.clear()
	for t in d.techs:
		techs[t] = true
	trained_types = d.trained_types.duplicate()
	built_types = d.built_types.duplicate()
	wave_warned.assign(d.wave_warned)
	wave_side.assign(d.wave_side)
	for k in _SIM_VARS:
		set(k, d.get(k, get(k)))
	var taken := {}
	for bd in d.buildings:
		var sd: Dictionary = Defs.BUILDINGS[bd.type]
		var one: bool = bd.type == "gate"   # a gate's own first tile only: its second is checked below
		for y in (1 if one else sd.h):
			for x in (1 if one else sd.w):
				taken[Vector2i(int(bd.tx) + x, int(bd.ty) + y)] = true
	for bd in d.buildings:
		var type: String = bd.type
		if type == "gate" and taken.has(Vector2i(int(bd.tx) + 1, int(bd.ty))):
			type = "gate_small"   # saved while gates were one tile wide
		var b := place_building(type, int(bd.tx), int(bd.ty), true)
		by_id.erase(b.id)
		map.set_occupied(b.tx, b.ty, b.d.w, b.d.h, int(bd.id))
		_open_gate(b)
		b.id = int(bd.id)
		by_id[b.id] = b
		b.hp = bd.hp; b.max_hp = bd.max_hp
		b.queue.assign(bd.queue)
		b.qt = bd.qt; b.rally = Vector2(bd.rally[0], bd.rally[1]); b.has_rally = bd.has_rally
		b.tech = bd.tech; b.tech_t = bd.tech_t; b.repairing = bd.repairing
		b.tech_queue.assign(bd.get("tech_queue", []))
		b.build_left = float(bd.get("build_left", 0.0)); b.build_time = float(bd.get("build_time", 0.0))
		if (b.d.has("gate") or b.d.get("walkover", false)) and not b.built():   # still being built: shut to routes
			for gy in b.d.h:
				for gx in b.d.w:
					map.astar.set_point_solid(Vector2i(b.tx + gx, b.ty + gy), true)
		if b.type == "hearth":
			hearth = b
	recompute_gather()
	for ud in d.units:
		var u := spawn_unit(ud.type, Vector2(ud.x, ud.y))
		by_id.erase(u.id)
		u.id = int(ud.id)
		by_id[u.id] = u
		u.hp = ud.hp; u.max_hp = ud.max_hp; u.state = int(ud.state)
		u.home = Vector2(ud.home[0], ud.home[1]); u.hunt = Vector2(ud.hunt[0], ud.hunt[1])
		if u.team == GLOAM and not map.open_t(int(u.home.x / T), int(u.home.y / T)):
			u.home = u.pos   # older saves could leave a pack's home in the water
		u.amove = ud.amove; u.kills = int(ud.kills); u.rank = int(ud.rank); u.brood = int(ud.brood)
		u.cd = ud.cd; u.buff_t = ud.buff_t
		if u.team == PLAYER and not _passable(solid_at(u.pos), u):   # saved standing in a building
			u.pos = _free_spot(u.pos, {}); u.prev = u.pos; u.post = u.pos
		if ud.order != null:
			u.has_order = true
			u.order_pos = Vector2(ud.order[0], ud.order[1])
			u.repath = true
		for w in ud.wp:
			u.waypoints.append(Vector2(w[0], w[1]))
		if u.state == STATE_NEST:
			u.last_hp = u.hp
	for nid in d.nests:
		var n = by_id.get(int(nid))
		if n is Unit:
			nests.append(n)
	hero = by_id.get(int(d.hero)) if by_id.get(int(d.hero)) is Unit else null
	if hero == null and float(d.get("hero_max_hp", 0.0)) > 0.0:   # saved while the Warden was down
		hero = Unit.new()
		hero.type = "warden"; hero.d = Defs.UNITS.warden; hero.team = PLAYER
		hero.alive = false; hero.max_hp = d.hero_max_hp
	boss = by_id.get(int(d.get("boss", -1))) if by_id.get(int(d.get("boss", -1))) is Unit else null
	next_id = maxi(next_id, int(d.next_id))
	var raw := Marshalls.base64_to_raw(d.fog_seen)
	fog_seen = raw.decompress(MW * MH, FileAccess.COMPRESSION_DEFLATE)
	fog_vis.resize(MW * MH)
	flow_dirty = true; flow_sync = true
	active_timer = 0.0
	_update_active(0.0)
	_rebuild_grid()
	free_cut_off_troops()   # older versions could leave troops inside buildings or shut in
	update_fog()
	return true


# ---------------------------------------------------------------- fog of war

var fog_vis := PackedByteArray()
var fog_seen := PackedByteArray()
var fog_timer := 0.0
var fog_version := 0


func update_fog_if_due(dt: float) -> void:
	fog_timer += dt
	if fog_timer >= 0.25 or fog_vis.is_empty():
		fog_timer = 0.0
		update_fog()


var _fog_all := false
var god := false                      # god mode: the whole map in view, switched on and off mid-game
var _seen_real := PackedByteArray()   # what has really been explored, kept while god mode shows everything


func set_god(on: bool) -> void:
	if on == god or sees_all() and not god:
		return
	if on:
		update_fog()   # make sure the fog exists before it is set aside
		_seen_real = fog_seen.duplicate()
	else:
		fog_seen = _seen_real
	god = on
	_fog_all = false
	update_fog()


func sees_all() -> bool:
	return god or diff.get("admin", false)


## What the colony has really explored (this is what a save keeps).
func explored() -> PackedByteArray:
	return _seen_real if god else fog_seen


func update_fog() -> void:
	if fog_vis.size() != MW * MH:
		fog_vis.resize(MW * MH)
		fog_seen.resize(MW * MH)
		fog_seen.fill(0)
		_fog_all = false
	if god:   # the troops keep exploring underneath
		fog_seen = _seen_real
		for b in buildings:
			_reveal(b.pos, b.d.vision + b.d.w / 2.0)
		for u in units:
			if u.team == PLAYER:
				_reveal(u.pos, u.d.vision)
		_seen_real = fog_seen
		fog_seen = fog_vis.duplicate()
		fog_seen.fill(255)
	if sees_all():   # the whole map stays in view
		if not _fog_all:
			fog_vis.fill(255)
			fog_seen.fill(255)
			_fog_all = true
			fog_version += 1
		return
	fog_vis.fill(0)
	for b in buildings:
		_reveal(b.pos, b.d.vision + b.d.w / 2.0)
	for u in units:
		if u.team == PLAYER:
			_reveal(u.pos, u.d.vision)
	fog_version += 1


func _reveal(p: Vector2, r: float) -> void:
	var cx := p.x / T
	var cy := p.y / T
	for y in range(int(floor(cy - r)), int(cy + r) + 1):
		for x in range(int(floor(cx - r)), int(cx + r) + 1):
			if not map.in_map(x, y):
				continue
			var dx := x + 0.5 - cx
			var dy := y + 0.5 - cy
			if dx * dx + dy * dy <= r * r:
				fog_vis[y * MW + x] = 255   # 255 so the arrays upload straight into fog textures
				fog_seen[y * MW + x] = 255


func marching_count() -> int:
	var n := 0
	for u in units:
		if u.team == GLOAM and u.state != STATE_IDLE and u.state != STATE_NEST:
			n += 1
	return n
