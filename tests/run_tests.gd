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
	test_combat()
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
	for i in 130:
		sim.update(1.0 / 60.0)
	check(sim.res.mana > mana_before, "hearth produces mana")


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
