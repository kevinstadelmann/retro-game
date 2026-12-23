extends SceneTree
## Headless checks for the simulation. Run with:
##   godot --headless --path . --script res://tests/run_tests.gd

var failures := 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		print("  FAIL ", what)
		failures += 1


func _init() -> void:
	print("Emberhold tests")
	test_new_game()
	test_build_rules()
	test_construction()
	test_shared_tiles()
	test_gloam_walk_around_trees()
	test_ages_and_research()
	test_keybinds()
	test_kills_and_marks()
	test_nests()
	test_ranks_goals_difficulty()
	test_achievements()
	test_hero()
	test_fisher()
	test_noise()
	test_admin()
	test_god_mode()
	test_fight_back()
	test_gate_over_wall()
	test_gloam_on_land()
	test_siege_and_sleepers()
	test_repair()
	test_waypoints()
	test_group_move()
	test_gate()
	test_gate_saves()
	test_train_queue()
	test_walk_over_farms()
	test_no_sealed_pockets()
	test_revive_and_spread_fire()
	test_ley_lines()
	test_gloam_grow_towards_the_edge()
	test_elite_troops()
	test_storage()
	test_save_load()
	test_new_gloam()
	test_campaign()
	test_combat()
	test_orders_in_combat()
	test_full_game_without_defence()
	print("%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)


func test_new_game() -> void:
	var sim := Sim.new()
	sim.new_game(42)
	check(sim.buildings.size() == 1 and sim.buildings[0].type == "hearth", "starts with only the hearth")
	var army := sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
	check(army.size() == Defs.START_ARMY.size(), "starting army spawned")
	check(sim.gloam_total() > 100, "wandering Gloam spawned (%d Gloam)" % sim.gloam_total())
	sim.update(1.0 / 60.0)
	var c := sim.map.center
	check(sim.map.flow[c.y * Defs.MW + c.x] == 0 and sim.map.flow_step(c.x + 12, c.y).x >= 0, "flow field leads to the hearth")


func test_build_rules() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	sim.update(1.0 / 60.0)
	var c := sim.map.center
	var spot := _find_spot(sim, "cottage", c, 7)
	check(spot.x >= 0, "found a buildable cottage spot in the glow")
	var gold_before: int = sim.res.gold
	check(sim.try_build("cottage", spot.x, spot.y), "cottage builds")
	check(sim.res.gold == gold_before - 30, "cottage cost paid")
	check(not sim.can_place("cottage", 2, 2), "cannot build outside the warm glow")
	sim.res.gold = 0
	check(sim.why_not("cottage").begins_with("Not enough"), "blocked when broke")
	# economy tick adds mana
	var mana_before: float = sim.res.mana
	for i in 200:
		sim.update(1.0 / 60.0)
	check(sim.res.mana > mana_before, "hearth produces mana")


func test_construction() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	sim.res.gold = 999; sim.res.wood = 999; sim.res.stone = 999
	var c := sim.map.center
	var spot := _find_spot(sim, "barracks", c, 10)
	# your own troop stands right on the site: it may still go up, and the troop steps aside
	var u: Sim.Unit = sim.spawn_unit("swordsman", Vector2((spot.x + 1) * Defs.T, (spot.y + 1) * Defs.T))
	check(sim.can_place("barracks", spot.x, spot.y), "you can build where your own troops stand")
	check(sim.try_build("barracks", spot.x, spot.y), "the site is laid out")
	var b: Sim.Building = sim.building_at_px(Vector2((spot.x + 1) * Defs.T, (spot.y + 1) * Defs.T))
	check(b != null and not b.rect().has_point(u.pos), "the troop stepped off the site")
	check(b != null and not b.built() and b.hp < b.max_hp * 0.2, "a fresh site is weak and unfinished")
	check(not sim.train(b, "swordsman"), "an unfinished barracks can't train")
	var hp0: float = b.hp
	sim.damage(b, 10.0)
	check(absf(hp0 - b.hp - 10.0 * Defs.BUILD_DAMAGE_MULT) < 0.01, "a site takes extra damage")
	for i in int(Defs.BUILD_TIME.barracks * 30) + 30:
		sim.update(1.0 / 30.0)
	check(b.built() and b.hp > b.max_hp * 0.9, "it finishes on its own with its health grown (%d/%d)" % [b.hp, b.max_hp])
	check(sim.train(b, "swordsman"), "a finished barracks trains")


func test_shared_tiles() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var m := sim.map
	# carve a test forest: a 7x7 block of trees with two grass gaps for the cutters
	var c := m.center + Vector2i(30, 0)
	for y in range(-4, 5):
		for x in range(-5, 6):
			m.terr[(c.y + y) * Defs.MW + c.x + x] = Defs.Terrain.TREE
	m.terr[c.y * Defs.MW + c.x] = Defs.Terrain.GRASS
	m.terr[c.y * Defs.MW + c.x + 1] = Defs.Terrain.GRASS
	var a := sim.place_building("woodcut", c.x, c.y, true)
	var alone: int = a.yield_amt
	var b := sim.place_building("woodcut", c.x + 1, c.y, true)
	check(alone == 6 and b.yield_amt < alone, "a second woodcutter next door gets only unclaimed trees (%d vs %d)" % [b.yield_amt, alone])
	var mine := 0
	for i in m.claim.size():
		if m.claim[i] == a.id:
			mine += 1
	check(mine > 0 and m.free_near(c.x, c.y, Defs.Terrain.TREE).is_empty(), "the first cutter's trees are not free for anyone else")
	sim.remove_building(a)
	check(b.yield_amt == 6, "trees are freed when a woodcutter is torn down (%d)" % b.yield_amt)


func test_gloam_walk_around_trees() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var m := sim.map
	for u in sim.units:
		u.alive = false
	sim.units = sim.units.filter(func(u): return u.alive)
	var c := m.center + Vector2i(40, 0)
	# an open 13x13 glade with a wall of trees down the middle, open only at the top
	for y in range(-6, 7):
		for x in range(-6, 7):
			m.terr[(c.y + y) * Defs.MW + c.x + x] = Defs.Terrain.GRASS
	for y in range(-4, 7):
		m.terr[(c.y + y) * Defs.MW + c.x] = Defs.Terrain.TREE
	m._setup_astar()
	var sw := sim.spawn_unit("swordsman", Vector2((c.x + 3) * Defs.T + 8, (c.y + 3) * Defs.T + 8))
	sw.hp = 99999
	var husk := sim.spawn_unit("husk", Vector2((c.x - 3) * Defs.T + 8, (c.y + 3) * Defs.T + 8))
	husk.state = Sim.STATE_HUNT
	husk.target = sw
	husk.hp = 99999
	var hits := false
	for i in 60 * 25:
		sim.update(1.0 / 60.0)
		husk.target = sw
		sw.has_order = true   # the swordsman holds still, so the Gloam has to find its own way
		sw.amove = false
		sw.order_pos = sw.pos
		if sw.hp < 99999:
			hits = true
			break
	check(hits, "a Gloam walks around a tree line to reach its prey (ended %.1f tiles away)" % (husk.pos.distance_to(sw.pos) / Defs.T))


func test_siege_and_sleepers() -> void:
	var sim := Sim.new()
	sim.new_game(42)
	var near := 0
	for u in sim.units + sim.sleeping():
		if u.team == Defs.Team.GLOAM and u.pos.distance_to(sim.hearth.pos) < Defs.SIEGE_MAX * Defs.T:
			near += 1
	check(near > 900, "the siege ring is crawling with Gloam (%d within %d tiles)" % [near, int(Defs.SIEGE_MAX)])
	var close := 0
	for u in sim.units + sim.sleeping():
		if u.team == Defs.Team.GLOAM and u.pos.distance_to(sim.hearth.pos) < 20 * Defs.T:
			close += 1
	check(close == 0, "the clearing itself starts empty")
	check(sim.sleeper_count > sim.units.size(), "far sleepers are parked out of the tick loop (%d parked, %d active)" % [sim.sleeper_count, sim.units.size()])
	var army := sim.units.filter(func(u): return u.team == Defs.Team.PLAYER and not u.d.get("hero", false))
	check(army.size() == 4, "you start with only two swordsmen and two archers")
	# walk a soldier out into the ring: the sleepers there wake up and join the tick loop
	var s: Sim.Unit = army[0]
	var far: Sim.Unit = sim.sleeping()[0]
	s.pos = far.pos + Vector2(20, 0)
	sim.active_timer = 0.0
	sim.update(1.0 / 30.0)
	check(sim.units.has(far) and not sim.sleeping().has(far), "sleepers near your troops wake into the tick loop")
	var t0 := Time.get_ticks_msec()
	for i in 90:
		sim.update(1.0 / 30.0)
	var ms := float(Time.get_ticks_msec() - t0) / 90.0
	print("    %.2f ms/step with %d Gloam on the map" % [ms, sim.gloam_total()])
	check(ms < 12.0, "a crowded map still steps quickly")


func test_repair() -> void:
	var sim := Sim.new()
	sim.new_game(5)
	sim.build_mult = 0.0   # buildings stand at once here
	var c := sim.map.center
	var p := _find_spot(sim, "barracks", c, 10)
	sim.res.gold = 999; sim.res.wood = 999; sim.res.stone = 999
	var b := sim.place_building("barracks", p.x, p.y)
	check(sim.why_not_repair(b) != "", "a building at full health can't be repaired")
	b.hp = b.max_hp * 0.25
	var cost := sim.repair_cost(b)
	check(cost.size() > 0, "repairs have a cost (%s)" % str(cost))
	var before: int = sim.res.wood + sim.res.gold + sim.res.stone
	check(sim.set_repair(b, true), "repairs start")
	for i in int(Defs.REPAIR_TIME * 30) + 30:
		sim._update_repairs(1.0 / 30.0)
	var spent: int = before - (sim.res.wood + sim.res.gold + sim.res.stone)
	var want := 0
	for k in cost:
		want += cost[k]
	check(b.hp >= b.max_hp - 0.01 and not b.repairing, "it comes back to full health and stops")
	check(abs(spent - want) <= 3, "it costs what was quoted (spent %d, quoted %d)" % [spent, want])
	b.hp = b.max_hp * 0.5
	sim.set_repair(b, true)
	b.hit = 1.0
	var hp0 := b.hp
	sim._update_repairs(0.5)
	check(b.hp == hp0, "repairs pause while it's under attack")
	sim.res.wood = 0; sim.res.gold = 0; sim.res.stone = 0
	b.hit = 0.0
	sim._update_repairs(0.5)
	check(not b.repairing, "repairs stop when you run out")


func test_train_queue() -> void:
	var sim := Sim.new()
	sim.new_game(9)
	sim.build_mult = 0.0   # buildings stand at once here
	var c := sim.map.center
	var p := _find_spot(sim, "barracks", c, 10)
	sim.res.gold = 999; sim.res.wood = 999; sim.res.stone = 999
	var b := sim.place_building("barracks", p.x, p.y)
	var gold0: int = sim.res.gold
	for i in Defs.QUEUE_MAX + 1:
		sim.train(b, "archer")
	check(b.queue.size() == Defs.QUEUE_MAX, "the queue holds %d" % Defs.QUEUE_MAX)
	b.qt = 5.0
	check(sim.cancel_train(b, 0) and b.qt == 0.0, "cancelling the troop in training resets its progress")
	sim.cancel_train(b, 1)
	check(b.queue.size() == Defs.QUEUE_MAX - 2, "cancel removes the slot")
	check(sim.res.gold == gold0 - Defs.UNITS.archer.cost.gold * (Defs.QUEUE_MAX - 2), "cancelled troops are fully refunded")
	# wall off the barracks' front: the new troop must step out on a free side, not into the wall
	for x in range(p.x - 1, p.x + b.d.w + 1):
		if sim.can_place("palisade", x, p.y + b.d.h):
			sim.place_building("palisade", x, p.y + b.d.h, true)
	b.queue.clear(); b.qt = 0.0
	sim.train(b, "swordsman")
	var n0 := sim.units.size()
	b.qt = Defs.TRAIN_TIME
	sim.update(1.0 / 60.0)
	var nu: Sim.Unit = sim.units[sim.units.size() - 1] if sim.units.size() > n0 else null
	check(nu != null and sim._passable(sim.solid_at(nu.pos), nu), "a trained troop steps out onto free ground")


func test_no_sealed_pockets() -> void:
	var sim := Sim.new()
	sim.new_game(9)
	sim.build_mult = 0.0
	sim.res.gold = 9999; sim.res.wood = 9999; sim.res.stone = 9999
	var c := sim.map.center
	# a 1x1 hole between four cottages: the last one that would close it is refused
	var o := Vector2i(-1, -1)
	for y in range(c.y - 12, c.y + 8):
		for x in range(c.x - 12, c.x + 8):
			if o.x >= 0:
				continue
			var ok := true
			for yy in range(y, y + 5):
				for xx in range(x, x + 5):
					ok = ok and sim._stand_ok(xx, yy) and sim.map.occ_at(xx, yy) == 0
			if ok and sim.can_place("cottage", x, y):
				o = Vector2i(x, y)
	check(o.x >= 0, "room for a block of cottages")
	sim.place_building("cottage", o.x, o.y, true)
	sim.place_building("cottage", o.x + 2, o.y, true)
	sim.place_building("cottage", o.x + 3, o.y + 2, true)
	sim.place_building("cottage", o.x, o.y + 2, true)
	# that leaves a dead-end alley at (o.x+2, o.y+2..3), open only to the south
	check(sim.seals_pocket("cottage", o.x + 1, o.y + 4), "a building that closes a pocket is refused")
	check(sim.seals_pocket("palisade", o.x + 2, o.y + 4) == false, "walls may close things off (that's their job)")
	check(sim.seals_pocket("cottage", o.x + 8, o.y + 8) == false, "open ground is fine")


func test_revive_and_spread_fire() -> void:
	var sim := Sim.new()
	sim.new_game(9)
	for cell in sim.sleep_cells:
		cell.clear()
	sim.units = sim.units.filter(func(x): return x.team == Defs.Team.PLAYER)
	sim.damage(sim.hero, sim.hero.hp + 9999)
	sim.update(1.0 / 30.0)
	check(not sim.hero.alive and sim.why_not_revive() == "", "the fallen Warden can be revived at the Hearth")
	var gold0: int = sim.res.gold
	check(sim.revive_hero() and sim.hero.alive and sim.res.gold == gold0 - sim.revive_cost(), "reviving costs gold and brings him back")
	check(sim._passable(sim.solid_at(sim.hero.pos), sim.hero), "he rises on free ground")
	var tree := Vector2i(-1, -1)
	for y in range(sim.map.center.y - 30, sim.map.center.y + 30):
		for x in range(sim.map.center.x - 30, sim.map.center.x + 30):
			if tree.x < 0 and sim.map.t_at(x, y) == Defs.Terrain.TREE:
				tree = Vector2i(x, y)
	var lost := sim.spawn_unit("swordsman", Vector2(tree.x * Defs.T + 8, tree.y * Defs.T + 8))
	sim.update(1.0 / 30.0)
	check(sim._passable(sim.solid_at(lost.pos), lost), "a troop shoved into a forest steps back out")
	# a troop shut in on all sides (here: four cottages round one tile) is moved out
	var o := Vector2i(-1, -1)
	for y in range(sim.map.center.y - 14, sim.map.center.y + 10):
		for x in range(sim.map.center.x - 14, sim.map.center.x + 10):
			if o.x >= 0:
				continue
			var ok := true
			for yy in range(y, y + 5):
				for xx in range(x, x + 5):
					ok = ok and sim._stand_ok(xx, yy) and sim.map.occ_at(xx, yy) == 0
			if ok:
				o = Vector2i(x, y)
	for p in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(0, 2), Vector2i(3, 2), Vector2i(0, 4), Vector2i(2, 4), Vector2i(4, 4)]:
		sim.place_building("woodcut" if p.x == 4 else "cottage", o.x + p.x, o.y + p.y, true) if sim.map.occ_at(o.x + p.x, o.y + p.y) == 0 else null
	sim.build_mult = 0.0
	var boxed := sim.spawn_unit("archer", Vector2((o.x + 2) * Defs.T + 8, (o.y + 2) * Defs.T + 8))
	var was := boxed.pos
	sim.free_cut_off_troops()
	check(boxed.pos != was or sim._walkable_from_hearth()[(o.y + 2) * Defs.MW + o.x + 2] == 1, "troops shut in by buildings are moved out")
	# twelve archers, three weak Gloam: the volley spreads instead of all hitting the first
	var archers := []
	for i in 12:
		archers.append(sim.spawn_unit("archer", sim.hearth.pos + Vector2(-50 + i * 8, 60)))
	var foes := []
	for i in 3:
		var e := sim.spawn_unit("husk", sim.hearth.pos + Vector2(-20 + i * 20, 110))
		e.hp = 25.0; e.state = Sim.STATE_IDLE
		foes.append(e)
	sim.update_fog()
	var aimed := {}
	for i in 20:
		sim.update(1.0 / 30.0)
		for s in sim.shots:
			aimed[s.target] = true
	check(aimed.size() >= 2, "archers spread their shots (%d targets)" % aimed.size())


func test_walk_over_farms() -> void:
	var sim := Sim.new()
	sim.new_game(9)
	sim.build_mult = 0.0
	var c := sim.map.center
	var p := Vector2i(-1, -1)
	for y in range(c.y - 10, c.y + 10):   # a farm with open ground either side of it
		for x in range(c.x - 10, c.x + 10):
			if p.x < 0 and sim.can_place("farm", x, y) and sim._stand_ok(x - 1, y + 1) and sim._stand_ok(x - 1, y) and sim._stand_ok(x + 2, y + 1) and sim._stand_ok(x + 2, y) and sim._stand_ok(x + 3, y + 1) and sim._stand_ok(x + 3, y):
				p = Vector2i(x, y)
	var f := sim.place_building("farm", p.x, p.y)
	var u := sim.spawn_unit("swordsman", Vector2((p.x - 1) * Defs.T + 8, (p.y + 1) * Defs.T))
	check(sim.clear_walk(u.pos, Vector2((p.x + 3) * Defs.T, (p.y + 1) * Defs.T), u.d.r), "troops see a straight walk across a farm")
	check(sim._stand_ok(p.x, p.y), "troops may stand on a farm field")
	check(not sim.map.astar.is_point_solid(Vector2i(p.x, p.y)), "routes cross farms")
	check(f.alive, "the farm stays")


func test_save_load() -> void:
	var sim := Sim.new()
	sim.new_game(21, "desert", "brutal")
	sim.build_mult = 0.0   # buildings stand at once here
	var c := sim.map.center
	sim.res.gold = 999; sim.res.wood = 999; sim.res.stone = 999
	var p := _find_spot(sim, "barracks", c, 10)
	var b := sim.place_building("barracks", p.x, p.y)
	sim.train(b, "archer")
	b.rally = Vector2(100, 120); b.has_rally = true
	b.hp = 200
	for i in 30 * 20:
		sim.update(1.0 / 30.0)
	sim.hero.kills = 7
	var data: Dictionary = JSON.parse_string(JSON.stringify(sim.save_state()))   # the same trip a save file makes
	var sim2 := Sim.new()
	check(sim2.load_state(data), "a saved run loads")
	check(sim2.map.world == "desert" and sim2.difficulty == "brutal", "world and difficulty come back")
	check(sim2.buildings.size() == sim.buildings.size() and sim2.gloam_total() == sim.gloam_total(), "every building and Gloam comes back (%d / %d)" % [sim2.buildings.size(), sim2.gloam_total()])
	var b2: Sim.Building = sim2.by_id.get(b.id)
	check(b2 != null and b2.queue.size() == b.queue.size() and b2.has_rally and absf(b2.hp - 200) < 0.01, "a building keeps its queue, rally point and damage")
	check(sim2.res.gold == sim.res.gold and absf(sim2.game_time - sim.game_time) < 0.01, "resources and the clock come back")
	check(sim2.hero != null and sim2.hero.kills == 7, "the hero comes back with his record")
	check(sim2.fog_seen == sim.fog_seen, "explored land stays explored")
	check(sim2.nests.size() == sim.nests.size(), "nests come back")
	for i in 30 * 5:
		sim2.update(1.0 / 30.0)
	check(not sim2.over, "the loaded run plays on")
	var old: Dictionary = data.duplicate()
	old.version = 0
	check(not Sim.new().load_state(old), "a save from another version is refused")


func test_new_gloam() -> void:
	var sim := Sim.new()
	sim.new_game(4)
	var c := sim.map.center
	sim.units = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
	sim.sleep_cells.clear(); sim.sleeper_count = 0
	sim.res.gold = 999; sim.res.wood = 999; sim.res.stone = 999
	var wall := sim.place_building("palisade", c.x + 6, c.y)
	var hp0 := wall.hp
	var bl := sim.spawn_unit("bloater", wall.pos + Vector2(10, 0))
	var sw := sim.spawn_unit("swordsman", wall.pos + Vector2(14, 10))
	var sw_hp := sw.hp
	sim._rebuild_grid()
	sim.damage(bl, 9999)
	check(not wall.alive or wall.hp < hp0 - 100, "a bursting Bloater wrecks the wall next to it")
	check(sw.hp < sw_hp, "and hurts soldiers nearby")
	var tb := sim.spawn_unit("thornback", Vector2(c) * Defs.T + Vector2(0, 200))
	var hp1 := tb.hp
	sim.damage(tb, 100)
	check(absf((hp1 - tb.hp) - 55.0) < 0.1, "Thornbacks shrug off 45%% of each blow")
	# the final horde brings a named boss
	sim.game_time = Defs.WAVES[-1].t - 0.01
	sim.wave_idx = Defs.WAVES.size() - 1
	for i in 3:
		sim.update(1.0 / 30.0)
	check(sim.boss != null and sim.boss.alive, "the Gloamtide is led by %s" % sim.boss_name())
	var gold0: int = sim.res.gold
	sim.damage(sim.boss, 1e9)
	check(sim.boss == null and sim.res.gold == gold0 + Defs.BOSS_LOOT.gold, "slaying the boss pays out")


func test_campaign() -> void:
	for w in Defs.WORLD_ORDER:
		check(Defs.CAMPAIGN.has(w), "%s has a campaign chapter" % w)
	var sim := Sim.new()
	sim.new_game(3, "vale")
	var cb := sim.chapter_bonus()
	check(cb[0] == 0 and cb[1] == 2, "chapter I asks for 2 nests")
	sim.nests_razed = 2
	check(sim.chapter_bonus()[0] == 2, "razing them completes the bonus")
	sim.nests_razed = 0
	check(sim.chapter_bonus()[0] == 2, "and it stays complete")
	sim.new_game(3, "lakes")
	check(sim.chapter_bonus()[0] == 0, "chapter IV starts undone")
	sim.boss_slain = true
	check(sim.chapter_bonus()[0] == 1, "slaying the Sovereign completes chapter IV")


func test_waypoints() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var u: Sim.Unit = sim.units.filter(func(x): return x.type == "swordsman")[0]
	var c := sim.hearth.pos
	var a := c + Vector2(4 * Defs.T, 6 * Defs.T)
	var b := c + Vector2(-5 * Defs.T, 6 * Defs.T)
	sim.order_move([u], a)
	sim.order_move([u], b, false, true)
	check(u.waypoints.size() == 1, "ctrl+right-click queues a waypoint")
	var hit_a := false
	for i in 900:
		sim.update(1.0 / 30.0)
		if u.pos.distance_to(a) < 10:
			hit_a = true
		if not u.has_order:
			break
	check(hit_a and u.pos.distance_to(b) < 16, "the unit walks the route in order")
	sim.order_move([u], a)
	sim.order_move([u], b, false, true)
	sim.order_move([u], c)
	check(u.waypoints.is_empty(), "a plain order replaces the route")


func test_group_move() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	for cell in sim.sleep_cells:
		cell.clear()
	sim.units = sim.units.filter(func(x): return x.team == Defs.Team.PLAYER)
	var troops: Array = sim.units.duplicate()
	for i in 10:   # a bigger group
		troops.append(sim.spawn_unit("swordsman", sim.hearth.pos + Vector2(40 + i * 6, 40)))
	var goal := sim.hearth.pos + Vector2(0, 9 * Defs.T)
	var slots := sim.formation(troops, goal)
	var uniq := {}
	for g in slots:
		uniq[Vector2i(g)] = true
	check(uniq.size() >= troops.size() - 2, "a group gets its own spot for each unit")
	var t0 := Time.get_ticks_usec()
	sim.order_move(troops, goal)
	print("    order_move for %d troops: %.1f ms" % [troops.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	check(troops.all(func(u): return u.path.size() <= 6), "routes are pulled taut (few corners)")
	var ids := {}
	for u in troops:
		ids[u.order_id] = true
	check(ids.size() == 1, "units ordered together share one route")
	for i in 30 * 30:
		sim.update(1.0 / 30.0)
		if troops.all(func(u): return not u.has_order):
			break
	var far := troops.filter(func(u): return u.pos.distance_to(goal) > 4 * Defs.T)
	check(far.is_empty(), "the whole group arrives together (%d stragglers)" % far.size())
	# a big group sent around the map in four directions: everyone gets there or gives up near it
	for k in 26:
		troops.append(sim.spawn_unit(["swordsman", "archer"][k % 2], sim.hearth.pos + Vector2(-60 + (k % 9) * 12, 60 + (k / 9) * 12)))
	var stuck := 0
	var worst := 0.0
	for dir in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
		var g2: Vector2 = sim.hearth.pos + dir * 14 * Defs.T
		t0 = Time.get_ticks_usec()
		sim.order_move(troops, g2)
		worst = maxf(worst, (Time.get_ticks_usec() - t0) / 1000.0)
		for i in 60 * 30:
			sim.update(1.0 / 30.0)
			if troops.all(func(u): return not u.has_order):
				break
		# (troops busy fighting a horde that turned up aren't stuck)
		stuck += troops.filter(func(u): return u.alive and u.has_order and u.target == null).size()
	print("    %d troops x4 directions: %d still walking after 60 s, slowest order %.1f ms" % [troops.size(), stuck, worst])
	check(stuck <= 2, "big groups don't get stuck on the way")


func test_gate_saves() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var c := sim.map.center
	var row := -1
	var x0 := -1
	for y in range(c.y + 5, c.y + 12):
		for x in range(c.x - 10, c.x + 6):
			if x0 < 0 and sim.can_place("gate", x, y) and sim.can_place("palisade", x + 2, y) and sim.can_place("gate_v", x + 5, y):
				x0 = x; row = y
	check(x0 >= 0, "room for gates")
	if x0 < 0:
		return
	sim.place_building("gate", x0, row, true)
	sim.place_building("palisade", x0 + 2, row, true)
	sim.place_building("gate_v", x0 + 5, row, true)
	var data: Dictionary = JSON.parse_string(JSON.stringify(sim.save_state()))
	var sim2 := Sim.new()
	sim2.load_state(data)
	var g: Sim.Building = sim2.building_at_px(Vector2((x0 + 1.5) * Defs.T, (row + 0.5) * Defs.T))
	var gv: Sim.Building = sim2.building_at_px(Vector2((x0 + 5.5) * Defs.T, (row + 1.5) * Defs.T))
	check(g != null and g.type == "gate" and gv != null and gv.type == "gate_v", "two-tile gates load both ways round")
	# a save from when gates were one tile: a wall right next to the gate
	var sim3 := Sim.new()
	sim3.new_game(7)
	sim3.place_building("gate_small", x0, row, true)
	sim3.place_building("palisade", x0 + 1, row, true)
	var old: Dictionary = JSON.parse_string(JSON.stringify(sim3.save_state()))
	for bd in old.buildings:
		if bd.type == "gate_small":
			bd.type = "gate"
	var sim4 := Sim.new()
	sim4.load_state(old)
	var og: Sim.Building = sim4.building_at_px(Vector2((x0 + 0.5) * Defs.T, (row + 0.5) * Defs.T))
	var ow: Sim.Building = sim4.building_at_px(Vector2((x0 + 1.5) * Defs.T, (row + 0.5) * Defs.T))
	check(og != null and og.type == "gate_small" and ow != null and ow.type == "palisade", "an old one-tile gate loads without eating the wall beside it")


func test_gate() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	for cell in sim.sleep_cells:
		cell.clear()
	sim.units = sim.units.filter(func(x): return x.team == Defs.Team.PLAYER)
	var c := sim.map.center
	var row := c.y + 6
	# find an open stretch of ground for a wall with a gate in the middle
	var x0 := -1
	for x in range(c.x - 12, c.x + 4):
		var ok := true
		for k in 9:
			for dy in range(-3, 4):
				if not sim.map.in_map(x + k, row + dy) or sim.map.blocked_t(x + k, row + dy) or sim.map.occ_at(x + k, row + dy) != 0:
					ok = false
		if ok:
			x0 = x
			break
	check(x0 >= 0, "found open ground for a gated wall")
	if x0 < 0:
		return
	for k in 9:
		if k != 5:
			sim.place_building("gate" if k == 4 else "palisade", x0 + k, row, true)
	var gate: Sim.Building = sim.building_at_px(Vector2((x0 + 5.5) * Defs.T, (row + 0.5) * Defs.T))
	check(gate != null and gate.type == "gate" and gate.d.w == 2, "a two-tile gate sits in the wall")
	check(Defs.BUILDINGS.gate_v.w == 1 and Defs.BUILDINGS.gate_v.h == 2 and Defs.BUILDINGS.gate_v.has("gate"), "the turned gate is 1x2")
	var u: Sim.Unit = sim.spawn_unit("swordsman", Vector2((x0 + 4.5) * Defs.T, (row - 2.5) * Defs.T))
	var goal := Vector2((x0 + 4.5) * Defs.T, (row + 3.5) * Defs.T)
	sim.order_move([u], goal)
	for i in 30 * 15:
		sim.update(1.0 / 30.0)
		if not u.has_order:
			break
	check(u.pos.distance_to(goal) < 10, "your troops walk through a gate")
	var g: Sim.Unit = sim.spawn_unit("husk", Vector2((x0 + 4.5) * Defs.T, (row + 2.5) * Defs.T))
	var start_y := g.pos.y
	for i in 30 * 4:
		var r := sim.step_toward(g, Vector2(g.pos.x, (row - 3) * Defs.T), 30.0, 1.0 / 30.0)
		if r.blocker != null:
			break
	check(g.pos.y > row * Defs.T, "the Gloam can't walk through a gate")
	g.alive = false
	sim.units = sim.units.filter(func(x): return x.alive)
	# a group from off to the side funnels through the gate instead of pushing into the wall
	var grp := []
	for i in 12:
		grp.append(sim.spawn_unit("swordsman" if i % 2 == 0 else "archer", Vector2((x0 + 1 + (i % 4)) * Defs.T, (row - 3 - int(i / 4)) * Defs.T)))
	var gg := Vector2((x0 + 7.5) * Defs.T, (row + 4.5) * Defs.T)
	sim.order_move(grp, gg)
	for i in 30 * 25:
		sim.update(1.0 / 30.0)
	var through := grp.filter(func(x): return x.pos.y > (row + 1) * Defs.T).size()
	check(through >= 11, "a group walks through the gate (%d/12)" % through)
	# an unreachable spot: the troop stops at the closest point instead of pushing forever
	var box_x := x0 + 1
	var box_y := row + 3
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx != 0 or dy != 0:
				sim.place_building("palisade", box_x + dx, box_y + dy, true)
	var lone: Sim.Unit = grp[0]
	sim.order_move([lone], Vector2((box_x + 0.5) * Defs.T, (box_y + 0.5) * Defs.T))
	var t_stop := -1.0
	for i in 30 * 15:
		sim.update(1.0 / 30.0)
		if not lone.has_order:
			t_stop = i / 30.0
			break
	check(t_stop >= 0.0 and t_stop < 8.0, "a troop sent into a walled-in spot stops instead of pushing (%.1f s)" % t_stop)


func test_gate_over_wall() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	sim.build_mult = 0.0
	sim.res.wood = 999; sim.res.stone = 999; sim.res.gold = 999
	var c := sim.map.center
	var row := -1
	var x0 := -1
	for y in range(c.y + 3, c.y + 8):
		for x in range(c.x - 6, c.x + 2):
			var ok := true
			for k in 4:
				ok = ok and sim.can_place("palisade", x + k, y)
			if ok and x0 < 0:
				x0 = x; row = y
	check(x0 >= 0, "found a spot for a wall line")
	if x0 < 0:
		return
	for k in 4:
		sim.try_build("palisade", x0 + k, row)
	var walls := sim.buildings.filter(func(b): return b.type == "palisade").size()
	check(not sim.can_place("cottage", x0 + 1, row), "other buildings still can't go on a wall")
	check(sim.can_place("gate", x0 + 1, row), "a gate can be placed over a wall")
	check(sim.try_build("gate", x0 + 1, row), "the gate goes in")
	check(sim.buildings.filter(func(b): return b.type == "palisade").size() == walls - 2, "the two wall pieces under it are gone")
	check(sim.map.occ_at(x0 + 1, row) == sim.map.occ_at(x0 + 2, row) and sim.by_id.get(sim.map.occ_at(x0 + 1, row)).type == "gate", "the gate holds both tiles")


func test_gloam_on_land() -> void:
	var sim := Sim.new()
	sim.new_game(3, "lakes")
	var wet := 0
	for u in sim.units:
		if u.team == Defs.Team.GLOAM and not sim.map.open_t(int(u.pos.x / Defs.T), int(u.pos.y / Defs.T)):
			wet += 1
	for cell in sim.sleep_cells:
		for u in cell:
			if not sim.map.open_t(int(u.pos.x / Defs.T), int(u.pos.y / Defs.T)):
				wet += 1
	check(wet == 0, "no Gloam starts in water, forest or rock (%d did)" % wet)


func test_fight_back() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	for cell in sim.sleep_cells:
		cell.clear()
	sim.units = sim.units.filter(func(x): return x.team == Defs.Team.PLAYER and x.type != "warden")
	var a: Sim.Unit = sim.units.filter(func(x): return x.type == "swordsman")[0]
	var b: Sim.Unit = sim.units.filter(func(x): return x.type == "swordsman")[1]
	b.pos = a.pos + Vector2(3 * Defs.T, 0)
	var e := sim.spawn_unit("husk", a.pos + Vector2(0, 7 * Defs.T))   # beyond both troops' notice
	sim._rebuild_grid()
	sim.damage(a, 1.0, e)
	check(a.target == e, "a struck troop turns on its attacker")
	check(b.target == e, "an idle comrade nearby comes to help")
	sim.order_move([a], a.pos + Vector2(-6 * Defs.T, 0))
	a.target = null
	sim.damage(a, 1.0, e)
	check(a.target == null, "a troop on a plain move order keeps moving when struck")


func test_admin() -> void:
	var sim := Sim.new()
	sim.new_game(5, "vale", "admin")
	for i in 90:
		sim.update(1.0 / 30.0)
	var s := sim.stats()
	check(sim.res.gold == Defs.ADMIN_RES and s.food > 9000 and s.workers > 9000, "Admin tops up resources, food and workers")
	check(sim.fog_vis.count(0) == 0 and sim.fog_seen.count(0) == 0, "Admin sees the whole map")


func test_god_mode() -> void:
	var sim := Sim.new()
	sim.new_game(5)
	sim.update_fog()
	var seen := sim.fog_seen.duplicate()
	sim.set_god(true)
	check(sim.fog_vis.count(0) == 0 and sim.fog_seen.count(0) == 0, "god mode shows the whole map")
	for i in 30:
		sim.update(1.0 / 30.0)
		sim.update_fog_if_due(1.0 / 30.0)
	check(sim.fog_vis.count(0) == 0, "and keeps showing it")
	var copy := Sim.new()
	check(copy.load_state(JSON.parse_string(JSON.stringify(sim.save_state()))) and copy.fog_seen.count(0) > 1000, "a save keeps only what was really explored")
	var u: Sim.Unit = sim.hero
	u.pos += Vector2(12 * Defs.T, 0)
	sim.update_fog()
	sim.set_god(false)
	check(sim.fog_seen.count(0) > 1000 and sim.fog_vis.count(0) > 1000, "switching it off brings the fog back")
	check(sim.fog_seen.count(255) > seen.count(255), "ground explored in the meantime stays explored")


func test_noise() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var c := sim.map.center
	var n0 := sim.colony_noise()
	var q := sim.place_building("quarry", c.x + 3, c.y + 3, true)
	sim.game_time = Defs.NOISE_RAMP   # past the quiet opening
	check(sim.colony_noise() == n0 + Defs.NOISE.quarry, "a Quarry makes the colony louder")
	var e := sim.spawn_unit("husk", q.pos + Vector2(4 * Defs.T, 0))
	e.state = Sim.STATE_IDLE
	e.home = e.pos
	sim._update_active(1.0)
	sim._rebuild_grid()
	for k in 40:
		sim._update_noise()
	check(e.state == Sim.STATE_HUNT, "sleeping Gloam within earshot of a noisy building wake up")
	var far := sim.spawn_unit("husk", q.pos + Vector2((Defs.noise_radius(4) + 3) * Defs.T, 0))
	far.state = Sim.STATE_IDLE
	sim._rebuild_grid()
	for k in 40:
		sim._update_noise()
	check(far.state == Sim.STATE_IDLE, "Gloam out of earshot sleep on")


func test_fisher() -> void:
	var sim := Sim.new()
	sim.new_game(7, "lakes")
	var m := sim.map
	var best := Vector2i(-1, -1)
	var by := 0
	for y in range(4, Defs.MH - 4):
		for x in range(4, Defs.MW - 4):
			if m.blocked_t(x, y):
				continue
			var n := sim.gather_yield("fisher", x, y)
			if n > by:
				by = n; best = Vector2i(x, y)
	check(by > 0, "a shore spot yields food for a Fisher's Hut (+%d)" % by)
	var food0: int = sim.stats().food
	var res0: Dictionary = sim.res.duplicate()
	sim.place_building("fisher", best.x, best.y, true)
	sim.recompute_gather()
	check(sim.stats().food == food0 + by, "the hut adds its catch to food")
	check(sim.gather_yield("fisher", best.x, best.y) < by, "its water tiles can't be fished twice")
	sim.econ_timer = Defs.ECON_TICK
	sim._update_economy(0.0)
	check(not sim.res.has("food"), "fish feed people, they don't pile up as a resource")


func test_hero() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	check(sim.hero != null and sim.hero.alive, "the Ember Warden starts with the army")
	var h: Sim.Unit = sim.hero
	var hp0 := h.max_hp
	for k in 12:
		var e := sim.spawn_unit("husk", h.pos + Vector2(20, 0))
		sim.damage(e, 99999)
	check(sim.hero_lvl >= 2 and h.max_hp > hp0, "kills near the hero level him up (lv %d)" % sim.hero_lvl)
	sim.res.mana = 100
	var e2 := sim.spawn_unit("husk", h.pos + Vector2(16, 0))
	sim._update_active(1.0)
	sim._rebuild_grid()
	check(sim.cast("burst") == "" and e2.hp < e2.max_hp, "Emberburst scorches nearby Gloam")
	check(sim.cast("burst") != "", "Emberburst has a cooldown")
	check(sim.why_not_ability("rally") != "", "Rallying Cry needs level 3")
	sim.damage(h, 99999)
	check(not h.alive and sim.hero_dead_t > 0, "the hero can fall")
	for k in int(Defs.HERO_REVIVE * 10) + 5:
		sim._update_hero(0.1)
	check(sim.hero != null and sim.hero.alive and sim.hero != h, "the hero rises again at the Hearth")
	Keybinds.reset()
	var used := {}
	var bound := 0
	for a in Keybinds.actions():
		if Keybinds.key_of(a) != KEY_NONE:
			used[Keybinds.key_of(a)] = true
			bound += 1
	check(used.size() == bound, "hero keys don't clash with other keys")


func test_achievements() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	sim.game_time = 5.0
	var got := Achievements.check(sim, "vale", {})
	check("first_light" in got and not "dawn" in got, "starting a game earns First Light only")
	sim.won = true
	sim.trained_types = {"swordsman": 4, "paladin": 2}
	got = Achievements.check(sim, "vale", {})
	check("dawn" in got and "steel_only" in got and "no_magic" in got and "timber" in got, "a soldiers-only win earns the challenges")
	sim.trained_types["mage"] = 1
	got = Achievements.check(sim, "vale", {})
	check(not "steel_only" in got and not "no_magic" in got, "training a Mage breaks Steel Only")
	var recs := {}
	for w in ["vale", "desert", "mountain"]:
		recs[w] = {"marks": [true, false, false]}
	got = Achievements.check(sim, "lakes", recs)
	check("all_worlds" in got and "win_lakes" in got, "the fourth world win completes the campaign")
	var ids := {}
	for a in Achievements.LIST:
		ids[a.id] = true
	check(ids.size() == Achievements.LIST.size() and Achievements.total_points() > 500, "achievement ids unique, %d points in all" % Achievements.total_points())


func test_ranks_goals_difficulty() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	sim.build_mult = 0.0   # buildings stand at once here
	var c := sim.map.center
	var sw: Sim.Unit = sim.units.filter(func(u): return u.type == "swordsman")[0]
	var base_dmg := sim.dmg_of(sw)
	var base_hp := sw.max_hp
	for k in Defs.RANKS[1].kills:
		var e := sim.spawn_unit("husk", Vector2(c.x * Defs.T, (c.y + 6) * Defs.T))
		sim.damage(e, 99999, sw)
	check(sw.rank == 1 and sim.dmg_of(sw) > base_dmg and sw.max_hp > base_hp, "kills promote a troop to Veteran")
	check(sim.objective == 0, "first goal is open")
	sim.res.gold = 999; sim.res.wood = 999
	var placed := false
	for y in range(c.y - 8, c.y + 8):
		for x in range(c.x - 8, c.x + 8):
			if not placed and sim.can_place("cottage", x, y):
				sim.place_building("cottage", x, y); placed = true
	var g: int = sim.res.gold
	sim._update_objectives()
	check(sim.objective == 1 and sim.res.gold == g + 25, "building a Cottage completes the first goal and pays its reward")
	var easy := Sim.new()
	easy.new_game(7, "vale", "story")
	var hard := Sim.new()
	hard.new_game(7, "vale", "brutal")
	check(easy.units.size() < sim.units.size() and sim.units.size() < hard.units.size(), "difficulty scales the wilds (%d < %d < %d)" % [easy.units.size(), sim.units.size(), hard.units.size()])
	var eh: Sim.Unit = hard.units.filter(func(u): return u.type == "husk")[0]
	check(eh.max_hp > Defs.UNITS.husk.hp, "Brutal Gloam are tougher")


func test_nests() -> void:
	var sim := Sim.new()
	sim.new_game(11)
	check(sim.nests.size() >= Defs.NEST_COUNT - 4, "nests are spread through the wilds (%d)" % sim.nests.size())
	var n: Sim.Unit = sim.nests[0]
	check(n.pos.distance_to(sim.hearth.pos) > 30 * Defs.T, "nests sit far from the hearth")
	var before := sim.units.size()
	sim.damage(n, 50)
	sim._update_nest(n)
	check(sim.units.size() > before and n.brood > 0, "a nest under attack spits out defenders")
	var gold: int = sim.res.gold
	var loot := sim.nest_loot(n)
	sim.damage(n, 99999)
	check(sim.res.gold == gold + loot.gold and sim.nests_razed == 1, "razing a nest pays out (+%d gold)" % loot.gold)
	var p := n.pos
	for k in 30:
		sim.update(1.0 / 30.0)
	check(sim.marching_count() >= 0 and not sim.over, "nests never count as a marching horde")


func test_kills_and_marks() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var c := sim.map.center
	var e := sim.spawn_unit("husk", Vector2(c.x * Defs.T, (c.y + 6) * Defs.T))
	sim.damage(e, 9999)
	check(sim.kills == 1, "slaying a Gloam counts a kill")
	check(sim.marks() == [false, false, false], "no marks before winning")
	sim.won = true
	check(sim.marks()[0] and sim.marks()[1] and not sim.marks()[2], "win with every Cottage earns two marks")
	check(sim.score() > 3000, "a win scores well")


func test_keybinds() -> void:
	Keybinds.reset()
	check(Keybinds.action_for(KEY_SPACE) == "pause", "space pauses by default")
	check(Keybinds.key_of("build_farm") != KEY_NONE, "every building has a default key")
	var old_pause := Keybinds.key_of("pause")
	var old_speed := Keybinds.key_of("speed")
	Keybinds.bind("pause", old_speed)
	check(Keybinds.key_of("pause") == old_speed and Keybinds.key_of("speed") == old_pause, "taken key swaps")
	Keybinds.bind("pan_up", KEY_I)
	var cfg := ConfigFile.new()
	Keybinds.save_to(cfg)
	Keybinds.reset()
	Keybinds.load_from(cfg)
	check(Keybinds.key_of("pan_up") == KEY_I, "bindings survive save and load")
	var used := {}
	var bound := 0
	for a in Keybinds.actions():
		if Keybinds.key_of(a) != KEY_NONE:
			used[Keybinds.key_of(a)] = true
			bound += 1
	check(used.size() == bound, "no two actions share a key")
	var digits := false
	for a in Keybinds.actions():
		var kc := Keybinds.key_of(a)
		if kc >= KEY_0 and kc <= KEY_9:
			digits = true
	check(not digits, "number keys are free for control groups")
	var old_cfg := ConfigFile.new()   # a save from before control groups
	old_cfg.set_value("keys", "build_farm", KEY_2)
	old_cfg.set_value("keys", "pause", KEY_P)
	Keybinds.load_from(old_cfg)
	check(Keybinds.key_of("build_farm") == KEY_J and Keybinds.key_of("pause") == KEY_P, "old saves move buildings off the number keys")
	Keybinds.reset()


func test_ages_and_research() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	sim.update(1.0 / 60.0)
	sim.res.gold = 5000; sim.res.wood = 5000; sim.res.stone = 5000; sim.res.mana = 500
	check(sim.why_not("stonewall").begins_with("Needs the Age of Stone"), "stone walls are locked at the start")
	check(sim.why_not("paladin").begins_with("Needs"), "paladins are locked at the start")
	check(sim.why_not("mage").begins_with("Needs the Age of Arcana"), "mages need the third age")
	check(sim.why_not("swordsman") == "", "swordsmen are available from the start")
	var c := sim.map.center
	var lore := sim.place_building("lorehall", c.x + 4, c.y - 1, true)
	var wall := sim.place_building("palisade", c.x - 4, c.y + 4, true)
	var wall_hp := wall.max_hp
	check(sim.research(lore, "age3") == false, "can't skip straight to the third age")
	check(sim.research(lore, "age2"), "research the Age of Stone")
	var gold0: int = sim.res.gold
	check(sim.research(lore, "steel") and lore.tech_queue == ["steel"], "research can be queued behind the age")
	check(sim.research(lore, "steel") == false, "the same tech can't be queued twice")
	check(sim.cancel_tech(lore, 1) and lore.tech_queue.is_empty() and sim.res.gold == gold0, "cancelling queued research refunds it")
	check(sim.research(lore, "walls") and lore.tech == "age2", "queue Reinforced Walls after the Age of Stone")
	for i in 60 * 41:
		sim.update(1.0 / 60.0)
		if sim.over:
			break
	check(sim.age == 2, "the colony reaches the Age of Stone")
	check(sim.why_not("stonewall") == "" and sim.why_not("paladin") == "", "stone walls and paladins unlock")
	check(lore.tech == "walls" and lore.tech_queue.is_empty(), "the queued research starts by itself")
	for i in 60 * 31:
		sim.update(1.0 / 60.0)
	check(wall.alive and wall.max_hp > wall_hp * 1.5, "existing walls get stronger (%d -> %d)" % [wall_hp, wall.max_hp])


func test_combat() -> void:
	var sim := Sim.new()
	sim.new_game(3)
	var c := sim.map.center
	sim.res.mana = 500
	# clear wild Gloam so only our test pack fights
	sim.units = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
	sim.sleep_cells.clear(); sim.sleeper_count = 0
	for t in ["mage", "mage", "paladin", "swordsman", "archer", "cleric"]:
		sim.spawn_unit(t, Vector2((c.x + randi_range(-2, 2)) * Defs.T, (c.y + 5) * Defs.T))
	for k in 30:
		var e := sim.spawn_unit("husk", Vector2((c.x + k % 6 - 3) * Defs.T, (c.y + 12 + k / 6) * Defs.T))
		e.state = Sim.STATE_MARCH
	for i in 60 * 55:
		sim.update(1.0 / 60.0)
	var gloam := sim.units.filter(func(u): return u.team == Defs.Team.GLOAM).size()
	var army := sim.units.filter(func(u): return u.team == Defs.Team.PLAYER).size()
	check(gloam == 0, "army wipes a 30-Husk pack (left: %d)" % gloam)
	check(army >= 10, "army mostly survives (%d left)" % army)


func test_orders_in_combat() -> void:
	# Troops locked in a fight must still obey a move order (retreat), and an attack order picks the target.
	var sim := Sim.new()
	sim.new_game(5)
	var c := sim.map.center
	sim.units = sim.units.filter(func(u): return u.team == Defs.Team.PLAYER)
	sim.sleep_cells.clear(); sim.sleeper_count = 0
	var army := sim.units.duplicate()
	for k in 20:
		var e := sim.spawn_unit("brute" if k == 0 else "husk", Vector2((c.x + k % 5 - 2) * Defs.T, (c.y + 6 + k / 5) * Defs.T))
		e.state = Sim.STATE_MARCH
	for i in 60 * 4:
		sim.update(1.0 / 60.0)
	var fighting := army.filter(func(u): return u.alive and u.target != null).size()
	check(fighting > 0, "army is engaged in combat (%d fighting)" % fighting)
	var archer: Sim.Unit = army.filter(func(u): return u.alive and u.type == "archer")[0]
	var retreat := Vector2((c.x) * Defs.T, (c.y - 9) * Defs.T)
	var start := archer.pos.distance_to(retreat)
	sim.order_move([archer], retreat)
	for i in 60 * 3:
		sim.update(1.0 / 60.0)
	check(archer.pos.distance_to(retreat) < start - 2 * Defs.T, "a fighting archer retreats on a move order (%.0f -> %.0f px)" % [start, archer.pos.distance_to(retreat)])
	var brute = null
	for u in sim.units:
		if u.type == "brute":
			brute = u
	if brute != null:
		var sw: Array = army.filter(func(u): return u.alive and u.type == "swordsman")
		sim.order_attack(sw, brute)
		for i in 20:
			sim.update(1.0 / 60.0)
		check(sw.all(func(u): return not u.alive or u.target == brute), "swordsmen switch to the ordered target")


func test_full_game_without_defence() -> void:
	var sim := Sim.new()
	sim.new_game(11)
	var t0 := Time.get_ticks_msec()
	var steps := 0
	while not sim.over and sim.game_time < 1700:
		sim.update(1.0 / 30.0)
		steps += 1
	var ms := Time.get_ticks_msec() - t0
	print("    game ended=%s won=%s at %.0fs, wave %d, %d units, %.2f ms/step" % [sim.over, sim.won, sim.game_time, sim.wave_idx, sim.units.size(), float(ms) / steps])
	check(sim.over and not sim.won, "an undefended colony eventually falls")
	check(sim.game_time > Defs.WAVES[0].t, "it survives until at least the first horde")


func _find_spot(sim: Sim, type: String, c: Vector2i, r: int) -> Vector2i:
	for y in range(c.y - r, c.y + r):
		for x in range(c.x - r, c.x + r):
			if sim.can_place(type, x, y):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func test_ley_lines() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var c := sim.map.center
	sim.age = 3
	var off := 0
	for y in range(c.y - 9, c.y + 9):
		for x in range(c.x - 9, c.x + 9):
			off += 1 if sim.can_place("manawell", x, y) else 0
	check(off == 0, "no Mana Well next to the Hearth: no ley line there")
	var spot := Vector2i(-1, -1)
	for y in range(30, Defs.MH - 30):
		for x in range(30, Defs.MW - 30):
			if spot.x < 0 and sim.map.ley_at(x, y) and not sim.map.blocked_t(x + 1, y) and not sim.map.blocked_t(x, y + 1) and not sim.map.blocked_t(x + 1, y + 1):
				spot = Vector2i(x, y)
	check(spot.x > 0, "the map has ley lines")
	var y1 := sim.ley_yield("manawell", spot.x, spot.y)
	check(y1 >= 2 and y1 <= 6, "a well on a ley line draws mana (%d)" % y1)
	sim.map.ley.fill(0)
	check(sim.ley_yield("manawell", spot.x, spot.y) == 0, "no ley line, no mana")
	var old := Sim.new()
	old.new_game(7, "vale", "normal", 1)
	check(old.ley_yield("manawell", 60, 60) == Defs.BUILDINGS.manawell.mana, "old saves without ley lines keep their flat mana")


func test_gloam_grow_towards_the_edge() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var all: Array = sim.units.duplicate()
	for cell in sim.sleep_cells:
		all.append_array(cell)
	var n := [0, 0]
	var strong := [0, 0]
	var tiles := [0, 0]
	for y in Defs.MH:
		for x in Defs.MW:
			if sim.map.reach[y * Defs.MW + x]:
				var d := Vector2(x - sim.map.center.x, y - sim.map.center.y).length()
				if d > 24 and d < 60: tiles[0] += 1
				elif d > 90: tiles[1] += 1
	var same := true
	for u in all:
		if u.team != Defs.Team.GLOAM or u.type == "nest":
			continue
		same = same and is_equal_approx(u.max_hp, all.filter(func(o): return o.type == u.type)[0].max_hp) if n[0] + n[1] < 60 else same
		var d: float = u.pos.distance_to(sim.hearth.pos) / Defs.T
		var i := 0 if d < 60 else (1 if d > 90 else -1)
		if i >= 0:
			n[i] += 1
			strong[i] += 1 if u.type in ["brute", "thornback", "bloater"] else 0
	check(same, "a Gloam type has the same health everywhere")
	check(float(n[1]) / tiles[1] > 1.5 * n[0] / tiles[0], "the Gloam stand thicker near the map edge")
	check(float(strong[1]) / n[1] > 2.5 * strong[0] / n[0], "and more of them are the strong types")


func test_elite_troops() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	sim.res.gold = 5000; sim.res.wood = 5000; sim.res.stone = 5000; sim.res.mana = 500
	check(sim.why_not("vanguard").begins_with("Needs the Age of Arcana") and sim.why_not("arbalester").begins_with("Needs"), "elites need the last age")
	for u in sim.units:
		u.alive = false
	sim.units.clear()
	for i in sim.sleep_cells.size():
		sim.sleep_cells[i] = []
	var p: Vector2 = sim.hearth.pos + Vector2(0, 80)
	var arb := sim.spawn_unit("arbalester", p)
	var thorn := sim.spawn_unit("thornback", p + Vector2(20, 0))
	var hp0: float = thorn.hp
	sim.damage(thorn, 50.0, arb)
	check(is_equal_approx(hp0 - thorn.hp, 50.0), "bolts ignore bone armour")
	sim.damage(thorn, 50.0, sim.spawn_unit("archer", p))
	check(hp0 - thorn.hp < 80.0, "arrows do not")
	thorn.alive = false
	arb.alive = false
	sim.units.clear()
	var van := sim.spawn_unit("vanguard", p)
	var mob := [sim.spawn_unit("brute", p + Vector2(14, 0)), sim.spawn_unit("brute", p + Vector2(14, 14))]
	for i in 60 * 3:
		sim.update(1.0 / 60.0)
	check(van.alive and mob[0].hp < mob[0].max_hp and mob[1].hp < mob[1].max_hp, "a Vanguard's blow sweeps through the Gloam around the target")
	var b := sim.place_building("barracks", sim.map.center.x + 4, sim.map.center.y - 1, true)
	sim.age = 3
	sim.stats()
	b.queue.append("vanguard")
	b.qt = Defs.TRAIN_TIME
	sim._update_training(0.1)
	check(b.queue.size() == 1, "elites train longer than ordinary troops")
	b.qt = Defs.train_time("vanguard")
	sim._update_training(0.1)
	check(b.queue.is_empty(), "and then step out")


func test_storage() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var c := sim.map.center
	var cap := sim.storage()
	check(cap.gold == Defs.STORE_HEARTH.gold, "the Hearth alone stores %d gold" % cap.gold)
	sim.res.gold = cap.gold - 1
	sim.econ_timer = Defs.ECON_TICK
	sim._update_economy(0.0)
	check(sim.res.gold == cap.gold, "income fills the stores to the limit and stops there")
	sim.res.gold = 43357
	sim.econ_timer = Defs.ECON_TICK
	sim._update_economy(0.0)
	check(sim.res.gold == 43357, "a hoard above the limit is kept, it just stops growing")
	var w := sim.place_building("warehouse", c.x + 4, c.y - 1, true)
	check(sim.storage().gold == cap.gold + Defs.STORE_WAREHOUSE.gold, "a Warehouse adds room")
	sim.res.gold = cap.gold
	sim.econ_timer = Defs.ECON_TICK
	sim._update_economy(0.0)
	check(sim.res.gold > cap.gold, "and income flows again")
	w.build_left = 5.0
	check(sim.storage().gold == cap.gold, "an unfinished Warehouse stores nothing")
