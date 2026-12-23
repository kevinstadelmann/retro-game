class_name Defs
extends RefCounted
## All game data in one place: map size, buildings, units, waves.
## Tune balance here; nothing else hard-codes these numbers.

const T := 16          # tile size in pixels
const MW := 224        # map width in tiles
const MH := 224        # map height in tiles

## GRASS is bare, plain ground; MEADOW is fertile grass, the only land farms can grow food on.
enum Terrain { GRASS, TREE, ROCK, WATER, MEADOW }
enum Team { PLAYER, GLOAM }

const ECON_TICK := 3.0     # seconds between income ticks
const TRAIN_TIME := 14.0   # seconds to train one unit (elites take longer, see "train" in UNITS)

## Goals that walk a new player through a game, each with a small reward.
const OBJECTIVES := [
	{"id": "cottage", "text": "Build a Cottage to house colonists", "reward": {"gold": 25}},
	{"id": "farm", "text": "Build a Farm on fertile grass", "reward": {"wood": 20}},
	{"id": "woodcut", "text": "Build a Woodcutter next to a forest", "reward": {"gold": 20}},
	{"id": "quarry", "text": "Build a Quarry next to rocks", "reward": {"gold": 20}},
	{"id": "barracks", "text": "Build a Barracks", "reward": {"gold": 30}},
	{"id": "train", "text": "Train 3 soldiers", "reward": {"gold": 30, "wood": 20}},
	{"id": "horde", "text": "Survive the first horde", "reward": {"gold": 40}},
	{"id": "nest", "text": "Raze a Gloam Nest out in the wilds", "reward": {"mana": 30}},
	{"id": "lorehall", "text": "Build a Lorehall", "reward": {"stone": 15}},
	{"id": "age2", "text": "Reach the Age of Stone", "reward": {"gold": 60}},
	{"id": "veteran", "text": "Raise a troop to Veteran rank", "reward": {"gold": 40}},
	{"id": "age3", "text": "Reach the Age of Arcana", "reward": {"mana": 60}},
	{"id": "tide", "text": "Survive the Gloamtide", "reward": {}},
]

## Troops earn ranks from kills: each rank adds hp and damage.
const RANKS := [{"name": "Recruit", "kills": 0}, {"name": "Veteran", "kills": 4}, {"name": "Elite", "kills": 12}, {"name": "Champion", "kills": 30}]
const RANK_BONUS := 0.12   # per rank, to hp and damage

## Difficulty: scales Gloam numbers and strength, and your starting stock.
const DIFFICULTY := {
	"story": {"name": "Story", "gloam_hp": 0.7, "gloam_dmg": 0.7, "packs": 0.6, "waves": 0.6, "res": 1.5, "score": 0.5,
		"desc": "Fewer, weaker Gloam. For learning the ropes."},
	"normal": {"name": "Normal", "gloam_hp": 1.0, "gloam_dmg": 1.0, "packs": 1.0, "waves": 1.0, "res": 1.0, "score": 1.0,
		"desc": "The intended challenge."},
	"brutal": {"name": "Brutal", "gloam_hp": 1.25, "gloam_dmg": 1.2, "packs": 1.3, "waves": 1.4, "res": 0.8, "score": 2.0,
		"desc": "More Gloam, hitting harder. Double score."},
	"admin": {"name": "Admin", "gloam_hp": 1.0, "gloam_dmg": 1.0, "packs": 1.0, "waves": 1.0, "res": 1.0, "score": 0.0, "admin": true,
		"desc": "Sandbox: the whole map is revealed and resources never run out. No scores, records or achievements."},
}
const DIFF_ORDER := ["story", "normal", "brutal", "admin"]
const ADMIN_RES := 99999   # what Admin tops every resource up to

## Hero tuning
const HERO_XP := [0, 10, 30, 60, 100, 150, 220, 300, 400, 520]   # xp needed for levels 1..10
const HERO_LVL_BONUS := 0.08      # hp and damage per level
const HERO_REVIVE := 40.0
const HERO_REVIVE_GOLD := 60   # pay at the Hearth to bring him back at once (+20 per level)
const BURST := {"mana": 25, "cd": 18.0, "radius": 3.5 * T, "dmg": 50, "dmg_lvl": 12}
const RALLY := {"mana": 40, "cd": 45.0, "radius": 6 * T, "heal": 0.4, "buff": 8.0, "dmg": 1.3, "level": 3}

## Noise: busy buildings draw the Gloam. Each economy tick a building of noise n has an n x 10%
## chance to wake every sleeping Gloam within noise_radius(n) tiles, and they come to look.
const NOISE := {"cottage": 1, "farm": 1, "fisher": 1, "woodcut": 3, "quarry": 4, "warehouse": 1, "barracks": 3, "lorehall": 2,
	"tower": 2, "manawell": 2, "sanctum": 3}
const NOISE_RAMP := 240.0   # seconds before a noisy colony draws the Gloam at full strength

static func noise_radius(n: int) -> float:
	return 3.0 + 2.0 * n

const NEST_COUNT := 22           # nests scattered through the wilds
const NEST_BROOD := 36           # most defenders one nest can spit out
const NEST_LOOT := {"gold": 90, "wood": 60, "stone": 30, "mana": 25}   # base payout, grows with distance
const START_RES := {"gold": 120, "wood": 60, "stone": 10, "mana": 20}
## How much of each resource the Hearth can hold, and how much every Warehouse adds. Income stops
## at the limit; loot, rewards and refunds may go over it, and nothing already stored is ever lost.
const STORE_HEARTH := {"gold": 1000, "wood": 500, "stone": 400, "mana": 200}
const STORE_WAREHOUSE := {"gold": 1000, "wood": 500, "stone": 400, "mana": 200}
const RES_SHORT := {"gold": "g", "wood": "w", "stone": "s", "mana": "m"}

const BUILDINGS := {
	"hearth": {"name": "Ember-Hearth", "w": 3, "h": 3, "hp": 1600, "cost": {}, "warm": 11, "gold": 5, "mana": 1,
		"workers": 6, "food": 10, "pop": 6, "vision": 10,
		"desc": "The heart of the colony. If it falls, all is lost."},
	"cottage": {"name": "Cottage", "key": "V", "w": 2, "h": 2, "hp": 260, "cost": {"wood": 20, "gold": 30},
		"need_food": 3, "workers": 4, "pop": 5, "gold": 3, "vision": 4,
		"desc": "+5 colonists, +4 workers, +3 gold. Eats 3 food. Falls = its people rise as Gloam."},
	"farm": {"name": "Farm", "key": "J", "w": 2, "h": 2, "hp": 180, "cost": {"wood": 15, "gold": 25},
		"need_workers": 1, "field": Terrain.MEADOW, "vision": 3, "flat": true, "walkover": true,
		"desc": "Grows food only on fertile grass: up to +16 food from the grass under and around it. Needs 1 worker."},
	"woodcut": {"name": "Woodcutter", "key": "X", "w": 1, "h": 1, "hp": 150, "cost": {"wood": 8, "gold": 20},
		"need_workers": 1, "gather": Terrain.TREE, "res": "wood", "vision": 4,
		"desc": "Cuts nearby trees (radius 3) for wood."},
	"fisher": {"name": "Fisher's Hut", "key": "B", "w": 1, "h": 1, "hp": 140, "cost": {"wood": 12, "gold": 15},
		"need_workers": 1, "gather": Terrain.WATER, "res": "food", "vision": 4,
		"desc": "Fishes nearby water (radius 3) for food. Build it on the shore."},
	"quarry": {"name": "Quarry", "key": "U", "w": 1, "h": 1, "hp": 150, "cost": {"wood": 20, "gold": 30},
		"need_workers": 2, "gather": Terrain.ROCK, "res": "stone", "vision": 4,
		"desc": "Breaks nearby rock (radius 3) for stone."},
	"warehouse": {"name": "Warehouse", "key": "W", "w": 2, "h": 2, "hp": 320, "cost": {"wood": 50, "gold": 40},
		"need_workers": 1, "store": true, "vision": 3,
		"desc": "Room to store more: +1000 gold, +500 wood, +400 stone, +200 mana. Income stops when the stores are full. Needs 1 worker."},
	"manawell": {"age": 3, "ley": true, "name": "Mana Well", "key": "N", "w": 2, "h": 2, "hp": 220, "cost": {"wood": 20, "stone": 5, "gold": 40},
		"need_workers": 1, "mana": 3, "vision": 4, "desc": "Must stand on a ley line (the glowing violet veins out in the wilds). Draws up to +6 mana from the ley under and around it. Needs 1 worker."},
	"lantern": {"name": "Lantern Post", "key": "L", "w": 1, "h": 1, "hp": 120, "cost": {"wood": 10, "gold": 15},
		"warm": 6, "vision": 6, "desc": "Spreads the warm glow so you can build further out."},
	"palisade": {"name": "Palisade", "key": "P", "w": 1, "h": 1, "hp": 320, "cost": {"wood": 4},
		"wall": true, "flat": true, "vision": 1, "desc": "Cheap timber wall. The Gloam has to chew through it."},
	"gate": {"name": "Gate", "key": "G", "w": 2, "h": 1, "hp": 900, "cost": {"wood": 28, "stone": 4},
		"wall": true, "gate": true, "flat": true, "vision": 1,
		"desc": "A two-tile gap in the wall your troops walk through. The doors open for them; the Gloam have to break it. Turns to fit the wall; Tab or R turns it while you place it."},
	# one-tile gates from saves made before gates grew to two tiles (never offered for building)
	"gate_small": {"name": "Gate", "key": "G", "w": 1, "h": 1, "hp": 600, "cost": {"wood": 14, "stone": 2},
		"wall": true, "gate": true, "flat": true, "vision": 1, "turned_of": "gate",
		"desc": "A gap in the wall your troops walk through. The doors open for them; the Gloam have to break it."},
	# the same gate turned to sit in a north-south wall: picked automatically while placing
	"gate_v": {"name": "Gate", "key": "G", "w": 1, "h": 2, "hp": 900, "cost": {"wood": 28, "stone": 4},
		"wall": true, "gate": true, "flat": true, "vision": 1, "turned_of": "gate",
		"desc": "A two-tile gap in the wall your troops walk through. The doors open for them; the Gloam have to break it. Turns to fit the wall; Tab or R turns it while you place it."},
	"stonewall": {"age": 2, "name": "Stone Wall", "key": "Z", "w": 1, "h": 1, "hp": 900, "cost": {"stone": 6},
		"wall": true, "flat": true, "vision": 1, "desc": "Heavy wall. Holds a long time."},
	"tower": {"age": 2, "name": "Watchtower", "key": "T", "w": 1, "h": 1, "hp": 400, "cost": {"wood": 20, "stone": 10, "gold": 40},
		"need_workers": 1, "range": 6.5 * T, "dmg": 13, "rate": 0.75, "vision": 8,
		"desc": "A crossbowman on a post. Range 6.5. Needs 1 worker."},
	"barracks": {"name": "Barracks", "key": "K", "w": 2, "h": 2, "hp": 500, "cost": {"wood": 40, "gold": 60},
		"need_workers": 2, "vision": 5, "trains": ["swordsman", "archer", "paladin", "vanguard", "arbalester"],
		"desc": "Trains Swordsmen, Archers and Paladins, later Vanguards and Arbalesters. Needs 2 workers."},
	"lorehall": {"name": "Lorehall", "key": "O", "w": 2, "h": 2, "hp": 380, "cost": {"wood": 40, "gold": 50},
		"need_workers": 1, "vision": 4, "research": true,
		"desc": "Scholars research the next age and upgrades, one at a time. Needs 1 worker."},
	"sanctum": {"age": 3, "name": "Arcane Sanctum", "key": "Y", "w": 2, "h": 2, "hp": 420,
		"cost": {"wood": 30, "stone": 20, "gold": 80, "mana": 20}, "need_workers": 2, "vision": 5,
		"trains": ["mage", "cleric"], "desc": "Trains Mages and Clerics. Needs 2 workers."},
}
## Seconds to put each building up. Until it's done it does nothing, starts at a tenth of its
## health (growing as it goes up) and takes extra damage: no walls finished, no defence.
const BUILD_TIME := {"cottage": 18.0, "farm": 14.0, "fisher": 14.0, "woodcut": 16.0, "quarry": 20.0, "warehouse": 22.0, "lantern": 10.0,
	"palisade": 4.0, "gate": 10.0, "gate_v": 10.0, "gate_small": 8.0, "stonewall": 8.0, "tower": 24.0,
	"barracks": 32.0, "lorehall": 36.0, "manawell": 28.0, "sanctum": 42.0}
const BUILD_HP_START := 0.1      # share of full health a fresh building site has
const BUILD_DAMAGE_MULT := 1.5   # damage taken while under construction
const BUILD_ORDER := ["cottage", "farm", "fisher", "woodcut", "quarry", "warehouse", "lantern", "palisade", "gate", "barracks", "lorehall", "stonewall", "tower", "manawell", "sanctum"]
## build menu tabs, in display order (the hotkeys work whichever tab is open)
const BUILD_TABS := [
	["Economy", ["cottage", "farm", "fisher", "woodcut", "quarry", "warehouse", "manawell", "lantern"]],
	["Military", ["palisade", "gate", "stonewall", "tower", "barracks", "sanctum"]],
	["Research", ["lorehall"]],
]

const UNITS := {
	# the hero: one per game, levels up from kills nearby, revives at the Hearth when slain
	"warden": {"sfx": "clang", "age": 1, "name": "Ember Warden", "team": Team.PLAYER, "hp": 520, "speed": 44, "range": 15, "acq": 5 * T, "melee": true,
		"dmg": 26, "rate": 0.9, "armor": 0.3, "regen": 3.0, "food": 0, "vision": 8, "r": 7, "hero": true, "cost": {},
		"desc": "Your hero. Gains levels from nearby kills. Emberburst (E) scorches the Gloam around him; Rallying Cry (C, level 3) heals and spurs nearby troops."},
	"swordsman": {"sfx": "clang", "age": 1, "name": "Swordsman", "team": Team.PLAYER, "hp": 128, "speed": 46, "range": 13, "acq": 4 * T, "melee": true,
		"dmg": 10, "rate": 0.8, "cost": {"gold": 25, "wood": 5}, "food": 1, "vision": 6, "r": 5,
		"desc": "Sturdy melee fighter."},
	"paladin": {"sfx": "hammer", "age": 2, "name": "Paladin", "team": Team.PLAYER, "hp": 345, "speed": 40, "range": 14, "acq": 4 * T, "melee": true,
		"dmg": 12, "rate": 1.0, "armor": 0.5, "regen": 4.0, "taunt": 3.5 * T,
		"cost": {"gold": 90, "stone": 15}, "food": 2, "vision": 6, "r": 6,
		"desc": "Tank. Takes half damage, regenerates, and draws nearby Gloam onto himself."},
	"archer": {"sfx": "bow", "age": 1, "name": "Archer", "team": Team.PLAYER, "hp": 52, "speed": 48, "range": 6 * T, "dmg": 20, "rate": 1.5,
		"cost": {"gold": 35, "wood": 10}, "food": 1, "vision": 8, "r": 5, "desc": "Long-range single-target damage."},
	# the elites of the last age: dear, slow to train, and made for the strong Gloam at the map edge
	"vanguard": {"sfx": "greatsword", "age": 3, "name": "Vanguard", "team": Team.PLAYER, "hp": 460, "speed": 42, "range": 16, "acq": 4 * T, "melee": true,
		"dmg": 40, "rate": 1.2, "armor": 0.35, "cleave": 1.3 * T, "pierce": true, "train": 24.0,
		"cost": {"gold": 140, "stone": 25, "mana": 20}, "food": 3, "vision": 6, "r": 6,
		"desc": "Elite melee. Greatsword blows sweep through everyone around the target and ignore armour."},
	"arbalester": {"sfx": "crossbow", "age": 3, "name": "Arbalester", "team": Team.PLAYER, "hp": 85, "speed": 42, "range": 7 * T, "dmg": 78, "rate": 2.6,
		"pierce": true, "train": 20.0, "cost": {"gold": 95, "wood": 25, "mana": 15}, "food": 2, "vision": 9, "r": 5,
		"desc": "Elite marksman. Slow, heavy bolts that ignore armour. Made for Brutes and Thornbacks."},
	"mage": {"sfx": "fireball", "age": 3, "name": "Mage", "team": Team.PLAYER, "hp": 45, "speed": 36, "range": 5 * T, "dmg": 16, "splash": 1.6 * T, "rate": 2.2,
		"cost": {"gold": 60, "mana": 30}, "food": 1, "vision": 7, "r": 5, "desc": "Fireballs that hit everything in an area."},
	"cleric": {"age": 3, "name": "Cleric", "team": Team.PLAYER, "hp": 56, "speed": 40, "range": 4.5 * T, "dmg": 0, "heal": 18, "heal_cost": 2,
		"rate": 1.3, "cost": {"gold": 50, "mana": 25}, "food": 1, "vision": 6, "r": 5,
		"desc": "Heals the most wounded ally nearby. Each heal costs 2 mana."},
	"husk": {"sfx": "growl", "name": "Husk", "team": Team.GLOAM, "hp": 72, "speed": 21, "range": 11, "dmg": 14, "rate": 1.0, "r": 5, "aggro": 5 * T},
	"skitter": {"sfx": "chitter", "name": "Skitter", "team": Team.GLOAM, "hp": 38, "speed": 36, "range": 10, "dmg": 8, "rate": 0.55, "r": 4, "aggro": 7 * T},
	# a Gloam nest: stationary, spits out defenders while it is under attack, pays out when razed
	"nest": {"name": "Gloam Nest", "team": Team.GLOAM, "hp": 1500, "speed": 0, "range": 0, "dmg": 0, "rate": 3.0, "r": 18, "aggro": 0, "nest": true},
	# swollen with gloam-rot: waddles up to a wall or a soldier and bursts, hurting everything around (walls most)
	"bloater": {"sfx": "squelch", "name": "Bloater", "team": Team.GLOAM, "hp": 150, "speed": 14, "range": 12, "dmg": 0, "rate": 1.0, "r": 7, "aggro": 6 * T,
		"explode": {"radius": 2.4 * T, "dmg": 95, "building": 2.2}},
	# plated in bone: shrugs off almost half of every blow
	"thornback": {"sfx": "growl", "name": "Thornback", "team": Team.GLOAM, "hp": 300, "speed": 17, "range": 12, "dmg": 24, "rate": 1.2, "r": 7,
		"armor": 0.45, "aggro": 5 * T},
	# each world's final horde is led by one of these (named per world)
	"behemoth": {"sfx": "smash", "name": "Behemoth", "team": Team.GLOAM, "hp": 7500, "speed": 12, "range": 24, "dmg": 150, "rate": 2.3, "r": 18,
		"armor": 0.25, "regen": 8.0, "cleave": 2.0 * T, "boss": true, "aggro": 8 * T},
	"brute": {"sfx": "smash", "name": "Brute", "team": Team.GLOAM, "hp": 600, "speed": 15, "range": 15, "dmg": 70, "rate": 1.7, "r": 8, "aggro": 5 * T},
}

## Worlds: map generation thresholds (higher = rarer) and the look of each place.
const WORLDS := {
	"vale": {"boss": {"name": "The Mirewretch", "desc": "A hill of river-mud and drowned timber that walks."}, "name": "Emberhold Vale", "lore": "The river valley where your caravan first made camp. Pine woods and wildflower meadows roll down to a slow, cold river. The Gloam here are many but slow to organise: the best place to learn to hold the light.",
		"traits": [["Wood", 3], ["Stone", 2], ["Fertile grass", 2], ["Open space", 3]], "threat": "Gloam packs in every forest. Hordes march on open trails.",
		"tip": "Farm the meadows near the Hearth and wall the trails early.",
		"desc": "Pine forests, meadows and a slow river. The classic start.",
		"water": 0.38, "rock": 0.42, "forest": 0.22, "meadow": 0.05, "meadow_by_water": 0, "cave": false,
		"trees": ["tree0", "tree1", "tree2", "tree3", "tree4"], "far_tree": "tree5", "rocks": ["rock0", "rock1", "rock2"]},
	"desert": {"boss": {"name": "The Dune Tyrant", "desc": "Sand pours from the cracks in its hide with every step."}, "name": "Sunscar Desert", "lore": "A sea of red sand broken by sun-cracked mesas. Water is rare, and every oasis is ringed with the only green for miles. The Gloam bake in the shade of the rocks by day and march when the heat breaks.",
		"traits": [["Wood", 1], ["Stone", 3], ["Fertile grass", 1], ["Open space", 3]], "threat": "Wide open sands: hordes can come from anywhere, fast.",
		"tip": "Claim an oasis for your farms; trade stone for walls, not wood.",
		"desc": "Sand, red mesas and rare oases. Wood and fertile ground are scarce.",
		"water": 0.5, "rock": 0.3, "forest": 0.38, "meadow": 0.55, "meadow_by_water": 4, "cave": false,
		"trees": ["palm0", "palm1", "cactus0", "cactus1"], "far_tree": "deadbush", "rocks": ["mesa0", "mesa1", "mesa2"]},
	"mountain": {"boss": {"name": "The Deepmaw", "desc": "It has lived in the dark so long its eyes have sealed shut."}, "name": "Deepforge Hollow", "lore": "A cavern so vast its roof is lost in the dark. Glowing mushroom groves and crystal spires light the way between black pools. Stone is everywhere, but the tunnels funnel the Gloam straight at you.",
		"traits": [["Wood", 2], ["Stone", 3], ["Fertile grass", 1], ["Open space", 1]], "threat": "Narrow tunnels: fewer paths in, but the hordes arrive packed tight.",
		"tip": "Choke the tunnels with stone walls and towers; Mages love tight crowds.",
		"desc": "A vast cavern inside a mountain. Stone everywhere, glowing mushroom groves, dark pools.",
		"water": 0.45, "rock": 0.2, "forest": 0.28, "meadow": 0.2, "meadow_by_water": 0, "cave": true,
		"trees": ["shroom0", "shroom1", "shroom0", "crystal"], "far_tree": "crystal", "rocks": ["stalag0", "stalag1", "stalag2"]},
	"lakes": {"boss": {"name": "The Drowned Sovereign", "desc": "Lake-weed hangs from it like a royal mantle."}, "name": "Mirrormere Lakes", "lore": "Mirror-still lakes and green islands joined by narrow land bridges. The soil is the richest anywhere, but the water cuts the land apart and the Gloam creep along every shore.",
		"traits": [["Wood", 3], ["Stone", 1], ["Fertile grass", 3], ["Open space", 1]], "threat": "Hordes follow the shores and arrive from unexpected sides.",
		"tip": "Hold the land bridges. Food is easy here; stone is not.",
		"desc": "Wide lakes and islands joined by narrow land bridges. Lush, but the Gloam come along the shores.",
		"water": 0.1, "rock": 0.5, "forest": 0.26, "meadow": -0.15, "meadow_by_water": 0, "cave": false,
		"trees": ["willow0", "willow1", "tree3", "tree1"], "far_tree": "willow1", "rocks": ["rock0", "rock1", "rock2"]},
}
const WORLD_ORDER := ["vale", "desert", "mountain", "lakes"]

const AGE_NAMES := ["", "Age of Timber", "Age of Stone", "Age of Arcana"]

static func train_time(type: String) -> float:
	return UNITS[type].get("train", TRAIN_TIME)


## Research at the Lorehall. "to_age" techs advance the colony; the rest are upgrades.
## needs_age: the age you must already be in to start it.
const TECHS := {
	"age2": {"name": "Age of Stone", "to_age": 2, "needs_age": 1, "cost": {"gold": 150, "wood": 80}, "time": 40.0,
		"desc": "Unlocks Stone Walls, Watchtowers and Paladins."},
	"age3": {"name": "Age of Arcana", "to_age": 3, "needs_age": 2, "cost": {"gold": 300, "wood": 60, "stone": 60}, "time": 60.0,
		"desc": "Unlocks Mana Wells, the Arcane Sanctum, Mages and Clerics, and the elite Vanguards and Arbalesters."},
	"steel": {"name": "Tempered Steel", "needs_age": 1, "cost": {"gold": 90, "wood": 30}, "time": 30.0,
		"desc": "Swordsmen, Paladins and Vanguards deal +25% damage."},
	"walls": {"name": "Reinforced Walls", "needs_age": 1, "cost": {"gold": 60, "wood": 60}, "time": 30.0,
		"desc": "Every wall, old and new, gets +60% health."},
	"longbow": {"name": "Yew Longbows", "needs_age": 2, "cost": {"gold": 120, "wood": 60}, "time": 35.0,
		"desc": "Archers, Arbalesters and Watchtowers shoot 1.5 tiles further."},
	"masonry": {"name": "Masonry", "needs_age": 2, "cost": {"gold": 100, "stone": 60}, "time": 40.0,
		"desc": "Every building gets +30% health."},
	"runes": {"name": "Warding Runes", "needs_age": 3, "cost": {"gold": 150, "mana": 60}, "time": 45.0,
		"desc": "Fireballs hit a 30% wider area and Clerics heal 30% more."},
}
const TECH_ORDER := ["age2", "age3", "steel", "walls", "longbow", "masonry", "runes"]

## Hordes: time in seconds and how many of each Gloam. The last one is the Gloamtide from every side.
const WAVES := [
	# a calm opening: six minutes to settle in before the first, small horde
	{"t": 360, "n": {"husk": 12, "skitter": 2}},
	{"t": 600, "n": {"husk": 28, "skitter": 10}},
	{"t": 810, "n": {"husk": 44, "skitter": 20, "brute": 2, "bloater": 3}},
	{"t": 1020, "n": {"husk": 62, "skitter": 30, "brute": 4, "bloater": 5, "thornback": 4}},
	{"t": 1230, "n": {"husk": 84, "skitter": 40, "brute": 7, "bloater": 8, "thornback": 8}},
	{"t": 1500, "n": {"husk": 360, "skitter": 150, "brute": 22, "bloater": 24, "thornback": 30, "behemoth": 1}, "final": true},
]

const START_ARMY := [["warden", 0.5, 2], ["swordsman", -2, 3], ["swordsman", 3, 3], ["archer", -2, -2], ["archer", 3, -2]]
const QUEUE_MAX := 5
const TECH_QUEUE_MAX := 3   # research waiting behind the one in progress

## The campaign: one chapter per world, in WORLD_ORDER. Each has an intro, a bonus objective
## on top of surviving the Gloamtide, and a closing line when you win it.
const CAMPAIGN := {
	"vale": {"chapter": "Chapter I", "title": "The Last Ember",
		"intro": "The river towns are gone. Of the Order of the Ember, only your caravan made it out of the marsh, carrying the last living coal of the great Hearth of Varrow.\n\nThe old maps call this valley Emberhold, as if someone always knew it would end here. Light the Hearth. Raise walls. Hold until the Gloamtide breaks.",
		"bonus": {"id": "nests", "goal": 2, "text": "Raze %d Gloam Nests"},
		"outro": "The Mirewretch sinks back into the river mud, and the valley is quiet for the first time in a year. But the scouts bring word: the Gloam came out of the south, out of the desert."},
	"desert": {"chapter": "Chapter II", "title": "Ash and Sand",
		"intro": "You follow the Gloam's trail south, into the Sunscar. Somewhere past the red mesas lies whatever woke them.\n\nWater is life here. Hold the oasis, watch the long horizon, and do not let the heat make you careless.",
		"bonus": {"id": "towers", "goal": 4, "text": "Raise %d Watchtowers"},
		"outro": "The Dune Tyrant falls, and in the sand where it died you find old dwarven stonework: a stair leading down. The trail goes underground."},
	"mountain": {"chapter": "Chapter III", "title": "The Deep Roads",
		"intro": "Beneath the desert lies Deepforge Hollow, a dwarf-hold abandoned long before the Gloam. Its forges are cold, but its stone is endless.\n\nThe tunnels will funnel the Gloam straight at you. Dig in, and learn the old arcana written on these walls.",
		"bonus": {"id": "arcana", "goal": 1, "text": "Reach the Age of Arcana"},
		"outro": "The Deepmaw is silenced. Carved over its lair you read the truth: the Gloam pours from the drowned throne beneath Mirrormere. End it there."},
	"lakes": {"chapter": "Chapter IV", "title": "The Drowned Crown",
		"intro": "Mirrormere: still water, green islands, and under the deepest lake a throne that should have stayed sunk.\n\nThe Drowned Sovereign leads the last and greatest Gloamtide. Hold the islands, and when it comes, kill it.",
		"bonus": {"id": "boss", "goal": 1, "text": "Slay the Drowned Sovereign"},
		"outro": "The Sovereign's crown sinks into the black water and the lakes go still. Across the land the Gloam falter, wander and fall. The Ember burns on: Emberhold endures."},
}
const BOSS_LOOT := {"gold": 400, "mana": 120}
# repairs: a full repair costs this share of the building's price and takes this many seconds
const REPAIR_COST := 0.4
const REPAIR_TIME := 20.0
# the siege ring: dense Gloam packs in a band just past the clearing (tiles from the hearth)
const SIEGE_PACKS := 70
const WILD_PACKS := 640
const SIEGE_MIN := 24.0
const SIEGE_MAX := 50.0
