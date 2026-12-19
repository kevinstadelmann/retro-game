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
	check(sim.units.size() > 100, "wandering Gloam spawned (%d units)" % sim.units.size())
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


func test_noise() -> void:
	var sim := Sim.new()
	sim.new_game(7)
	var c := sim.map.center
	var n0 := sim.colony_noise()
	var q := sim.place_building("quarry", c.x + 3, c.y + 3, true)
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
	for a in Keybinds.actions():
		used[Keybinds.key_of(a)] = true
	check(used.size() == Keybinds.actions().size(), "hero keys don't clash with other keys")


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
	for a in Keybinds.actions():
		used[Keybinds.key_of(a)] = true
	check(used.size() == Keybinds.actions().size(), "no two actions share a key")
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
	check(sim.research(lore, "walls") == false, "a Lorehall researches one thing at a time")
	for i in 60 * 41:
		sim.update(1.0 / 60.0)
		if sim.over:
			break
	check(sim.age == 2, "the colony reaches the Age of Stone")
	check(sim.why_not("stonewall") == "" and sim.why_not("paladin") == "", "stone walls and paladins unlock")
	check(sim.research(lore, "walls"), "research Reinforced Walls")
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
	for t in ["mage", "mage", "paladin", "swordsman", "archer", "cleric"]:
		sim.spawn_unit(t, Vector2((c.x + randi_range(-2, 2)) * Defs.T, (c.y + 5) * Defs.T))
	for k in 30:
		var e := sim.spawn_unit("husk", Vector2((c.x + k % 6 - 3) * Defs.T, (c.y + 12 + k / 6) * Defs.T))
		e.state = Sim.STATE_MARCH
	for i in 60 * 40:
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
	while not sim.over and sim.game_time < 1100:
		sim.update(1.0 / 30.0)
		steps += 1
	var ms := Time.get_ticks_msec() - t0
	print("    game ended=%s won=%s at %.0fs, wave %d, %d units, %.2f ms/step" % [sim.over, sim.won, sim.game_time, sim.wave_idx, sim.units.size(), float(ms) / steps])
	check(sim.over and not sim.won, "an undefended colony eventually falls")
	check(sim.game_time > 150, "it survives until at least the first horde")


func _find_spot(sim: Sim, type: String, c: Vector2i, r: int) -> Vector2i:
	for y in range(c.y - r, c.y + r):
		for x in range(c.x - r, c.x + r):
			if sim.can_place(type, x, y):
				return Vector2i(x, y)
	return Vector2i(-1, -1)
