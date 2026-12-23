class_name Achievements
extends RefCounted
## Achievements and their points. `check` looks at a game in progress (or just ended) plus the
## saved records, and returns the ids that are earned. Unlocks are saved in settings.cfg.

const CAT_ORDER := ["Campaign", "Battle", "Colony", "Challenge"]
const CAT_COLOR := {"Campaign": Color("#e0a040"), "Battle": Color("#d0503a"), "Colony": Color("#7ab04a"), "Challenge": Color("#9a6ad8")}
const CAT_DESC := {"Campaign": "Conquer the four worlds.", "Battle": "Slay the Gloam and raze their nests.",
	"Colony": "Grow and advance your colony.", "Challenge": "Win the hard way."}

const LIST := [
	# campaign
	{"id": "first_light", "cat": "Campaign", "name": "First Light", "desc": "Light the Ember-Hearth for the first time.", "pts": 5},
	{"id": "dawn", "stat": "worlds", "goal": 1, "cat": "Campaign", "name": "Dawn Breaks", "desc": "Survive the Gloamtide on any world.", "pts": 20},
	{"id": "win_desert", "cat": "Campaign", "name": "Sun-Scarred", "desc": "Survive the Gloamtide in the Sunscar Desert.", "pts": 20},
	{"id": "win_mountain", "cat": "Campaign", "name": "Deep Warden", "desc": "Survive the Gloamtide in Deepforge Hollow.", "pts": 25},
	{"id": "win_lakes", "cat": "Campaign", "name": "Mirror Keeper", "desc": "Survive the Gloamtide on Mirrormere Lakes.", "pts": 30},
	{"id": "all_worlds", "stat": "worlds", "goal": 4, "cat": "Campaign", "name": "Keeper of the Last Ember", "desc": "Survive the Gloamtide on all four worlds.", "pts": 50},
	{"id": "all_marks", "cat": "Campaign", "name": "Honoured", "desc": "Earn all three marks of honour on one world.", "pts": 30},
	# battle
	{"id": "kills_100", "stat": "kills", "goal": 100, "cat": "Battle", "name": "Gloambane", "desc": "Slay 100 Gloam in one game.", "pts": 10},
	{"id": "kills_1000", "stat": "kills", "goal": 1000, "cat": "Battle", "name": "Thousand Cuts", "desc": "Slay 1,000 Gloam in one game.", "pts": 25},
	{"id": "kills_3000", "stat": "kills", "goal": 3000, "cat": "Battle", "name": "The Tide Turned", "desc": "Slay 3,000 Gloam in one game.", "pts": 40},
	{"id": "streak_40", "stat": "streak", "goal": 40, "cat": "Battle", "name": "Rampage", "desc": "Slay 40 Gloam in one fight.", "pts": 15},
	{"id": "streak_200", "stat": "streak", "goal": 200, "cat": "Battle", "name": "Legend of the Hearth", "desc": "Slay 200 Gloam in one fight.", "pts": 30},
	{"id": "nest_1", "cat": "Battle", "name": "Nest Breaker", "desc": "Raze a Gloam Nest.", "pts": 10},
	{"id": "nest_5", "stat": "nests", "goal": 5, "cat": "Battle", "name": "Purifier", "desc": "Raze 5 Gloam Nests in one game.", "pts": 20},
	{"id": "nest_all", "cat": "Battle", "name": "Scorched Wilds", "desc": "Raze every Gloam Nest on a map.", "pts": 50},
	{"id": "champion", "cat": "Battle", "name": "Champion", "desc": "Raise a troop to Champion rank.", "pts": 25},
	# colony
	{"id": "pop_40", "stat": "pop", "goal": 40, "cat": "Colony", "name": "Village", "desc": "Reach 40 colonists.", "pts": 10},
	{"id": "pop_80", "stat": "pop", "goal": 80, "cat": "Colony", "name": "Town", "desc": "Reach 80 colonists.", "pts": 20},
	{"id": "pop_150", "stat": "pop", "goal": 150, "cat": "Colony", "name": "City of Light", "desc": "Reach 150 colonists.", "pts": 35},
	{"id": "age3", "cat": "Colony", "name": "Arcanist", "desc": "Reach the Age of Arcana.", "pts": 15},
	{"id": "all_tech", "cat": "Colony", "name": "Loremaster", "desc": "Research every technology in one game.", "pts": 25},
	{"id": "goals", "cat": "Colony", "name": "By the Book", "desc": "Complete every goal in one game.", "pts": 20},
	# challenges (all need a win)
	{"id": "steel_only", "cat": "Challenge", "name": "Steel Only", "desc": "Win training only Swordsmen, Paladins and Vanguards.", "pts": 40},
	{"id": "no_magic", "cat": "Challenge", "name": "Faithless", "desc": "Win without training a Mage or Cleric.", "pts": 25},
	{"id": "no_walls", "cat": "Challenge", "name": "Open Gates", "desc": "Win without building a single wall.", "pts": 40},
	{"id": "no_towers", "cat": "Challenge", "name": "No Watch", "desc": "Win without building a Watchtower.", "pts": 25},
	{"id": "timber", "cat": "Challenge", "name": "Age of Timber", "desc": "Win without leaving the Age of Timber.", "pts": 50},
	{"id": "no_losses", "cat": "Challenge", "name": "Not One Lost", "desc": "Win without losing a single troop.", "pts": 60},
	{"id": "brutal", "cat": "Challenge", "name": "Brutal", "desc": "Win on Brutal difficulty.", "pts": 40},
	{"id": "brutal_all", "stat": "brutal_worlds", "goal": 4, "cat": "Challenge", "name": "Unbreakable", "desc": "Win on Brutal on all four worlds.", "pts": 100},
]


static func by_id(id: String) -> Dictionary:
	for a in LIST:
		if a.id == id:
			return a
	return {}


static func total_points() -> int:
	var n := 0
	for a in LIST:
		n += a.pts
	return n


static func points(unlocked: Dictionary) -> int:
	var n := 0
	for a in LIST:
		if unlocked.has(a.id):
			n += a.pts
	return n


## Ids earned right now. `records` holds the saved per-world results (wins, brutal wins, marks).
static func check(sim: Sim, world_id: String, records: Dictionary) -> Array:
	var out := []
	var won := sim.won
	var e := func(id: String, cond: bool) -> void:
		if cond:
			out.append(id)
	e.call("first_light", sim.game_time > 1.0)
	e.call("dawn", won)
	e.call("win_desert", won and world_id == "desert")
	e.call("win_mountain", won and world_id == "mountain")
	e.call("win_lakes", won and world_id == "lakes")
	var wins := 0
	var brutal_wins := 0
	var all_marks := false
	for w in Defs.WORLD_ORDER:
		var r: Dictionary = records.get(w, {})
		var m: Array = r.get("marks", [false, false, false])
		if m[0] or (won and w == world_id):
			wins += 1
		if r.get("brutal", false) or (won and w == world_id and sim.difficulty == "brutal"):
			brutal_wins += 1
		if m.count(true) == 3:
			all_marks = true
	e.call("all_worlds", wins >= Defs.WORLD_ORDER.size())
	e.call("all_marks", all_marks or sim.marks().count(true) == 3)
	e.call("kills_100", sim.kills >= 100)
	e.call("kills_1000", sim.kills >= 1000)
	e.call("kills_3000", sim.kills >= 3000)
	e.call("streak_40", sim.best_streak >= 40)
	e.call("streak_200", sim.best_streak >= 200)
	e.call("nest_1", sim.nests_razed >= 1)
	e.call("nest_5", sim.nests_razed >= 5)
	e.call("nest_all", sim.nests.size() > 0 and sim.nests_razed >= sim.nests.size())
	var champ := false
	for u in sim.units:
		if u.team == Defs.Team.PLAYER and u.alive and u.rank >= 3:
			champ = true
	e.call("champion", champ)
	e.call("pop_40", sim.max_pop >= 40)
	e.call("pop_80", sim.max_pop >= 80)
	e.call("pop_150", sim.max_pop >= 150)
	e.call("age3", sim.age >= 3)
	e.call("all_tech", sim.techs.size() >= Defs.TECH_ORDER.size())
	e.call("goals", sim.objective >= Defs.OBJECTIVES.size())
	var tt: Dictionary = sim.trained_types
	var bt: Dictionary = sim.built_types
	e.call("steel_only", won and tt.get("archer", 0) + tt.get("arbalester", 0) + tt.get("mage", 0) + tt.get("cleric", 0) == 0)
	e.call("no_magic", won and tt.get("mage", 0) + tt.get("cleric", 0) == 0)
	e.call("no_walls", won and bt.get("palisade", 0) + bt.get("stonewall", 0) == 0)
	e.call("no_towers", won and bt.get("tower", 0) == 0)
	e.call("timber", won and sim.age == 1)
	e.call("no_losses", won and sim.units_lost == 0)
	e.call("brutal", won and sim.difficulty == "brutal")
	e.call("brutal_all", brutal_wins >= Defs.WORLD_ORDER.size())
	return out
