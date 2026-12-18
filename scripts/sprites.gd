class_name Sprites
extends RefCounted
## All art is generated in code from tiny pixel maps, so the project ships with no image files.
## Swap any of these for real sprite sheets later without touching the game logic.

const T := Defs.T

const PAL := {
	"k": "#0b0a10", "d": "#2b2230", "w": "#e8d9b5", "s": "#c9a27a", "b": "#3d5a8a", "B": "#6c8fc4",
	"r": "#8a2b1f", "R": "#c4472e", "g": "#3f6b34", "G": "#5f9446", "y": "#ffcf6a", "o": "#ff9a3c",
	"n": "#5a4630", "N": "#8a6a44", "p": "#6b3f7a", "P": "#a463b8", "v": "#7a8f5a", "V": "#a8bd7a",
	"e": "#d63a6a", "x": "#4a4a52", "X": "#b4b4c4",
}

const UNIT_ROWS := {
	"swordsman": [
		"...kkkk...",
		"..kXXXXk..",
		"..ksssk..k",
		"..kssskkXk",
		".kbbbbbkXk",
		"kBbbbbbBk.",
		"ksbyybbsk.",
		".kbbbbbbk.",
		"..kbkkbk..",
		"..kkk.kkk."],
	"paladin": [
		"....kkkk....",
		"...kXXXXk...",
		"...kXyyXk...",
		"...kssssk...",
		"kkkXXXXXXk..",
		"kyykXXyXXXkk",
		"kyRykXyyyXsk",
		"kyykXXyXXXk.",
		"kkkXXXXXXk..",
		"...kXkkXk...",
		"...kXk.kXk..",
		"..kkkk.kkkk."],
	"archer": [
		"...kkkk.k.",
		"..kggggkNk",
		"..ksssk.kN",
		"..kssskkkN",
		".kgggggkkN",
		"kGgggggGkN",
		"ksgggggk.N",
		".kgggggkNk",
		"..kgkkgkk.",
		"..kkk.kkk."],
	"mage": [
		"......kok.",
		"...kk.kyk.",
		"..kPPk.N..",
		".kPPPPkN..",
		"..ksssk.N.",
		".kpPPPpkN.",
		"kpPPPPPsN.",
		"kpPPyPPpN.",
		"kpPPyPPpk.",
		".kpppppk..",
		".kkkkkkk.."],
	"cleric": [
		"...kkkk...",
		"..kwwwwk..",
		"..ksssk...",
		"..kssskk..",
		".kwwwwwwk.",
		"kwwwyywwk.",
		"kswyyyywsk",
		".kwwyywwk.",
		".kwwwwwwk.",
		"..kkkkkk.."],
	"husk": [
		"..kkkk...",
		".kvVvvk..",
		".kVekek..",
		".kvvvvk..",
		"kpvpvvpk.",
		"kvkpvpkvk",
		"kv.pvp.vk",
		"..kpkpk..",
		".kvk.kvk."],
	"skitter": [
		"..kkk...",
		".kPePk..",
		"kpPPPpk.",
		"kpkpkpkk",
		"k.k.k.k."],
	"brute": [
		"....kkkkk....",
		"...kvVVVvk...",
		"...kVekeVk...",
		"..kkvvvvvkk..",
		".kpvpPPPpvpk.",
		"kvvppPPPppvvk",
		"kvkpPPPPPpkvk",
		"kvkpPPPPPpkvk",
		"kVkppPPPppkVk",
		".k.kpppppk.k.",
		"...kpk.kpk...",
		"..kvvk.kvvk..",
		"..kkkk.kkkk.."],
}

static var units := {}       # type -> [texture, flipped texture]
static var buildings := {}   # type -> texture (may be taller than its footprint; extra height goes up)
static var building_lift := {}  # type -> pixels the texture extends above the footprint


static func build_all() -> void:
	for k in UNIT_ROWS:
		var img := _from_rows(UNIT_ROWS[k])
		var flipped := img.duplicate()
		flipped.flip_x()
		units[k] = [ImageTexture.create_from_image(img), ImageTexture.create_from_image(flipped)]
	for k in Defs.BUILDINGS:
		_make_building(k)


static func _from_rows(rows: Array) -> Image:
	var h := rows.size()
	var w: int = rows[0].length()
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			var ch: String = rows[y][x]
			if PAL.has(ch):
				img.set_pixel(x, y, Color(PAL[ch]))
	return img


static func _make_building(type: String) -> void:
	var d: Dictionary = Defs.BUILDINGS[type]
	var w: int = d.w * T
	var h: int = d.h * T
	var lift := 12
	var img := Image.create(w, h + lift, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var R := func(c: String, x: int, y: int, rw: int, rh: int) -> void:
		img.fill_rect(Rect2i(x, y + lift, rw, rh).intersection(Rect2i(0, 0, w, h + lift)), Color(c))
	R.call("#0b0a1099", 1, h - 3, w, 3)
	match type:
		"hearth":
			R.call("#3a2a20", 2, 10, w - 4, h - 12); R.call("#6b4a30", 4, 12, w - 8, h - 16)
			R.call("#8a2b1f", 0, 4, w, 10); R.call("#c4472e", 2, 4, w - 4, 4)
			R.call("#2b2230", w / 2 - 6, h - 16, 12, 12); R.call("#5a4630", w / 2 - 3, 0, 6, 6)
		"cottage":
			R.call("#6b4a30", 2, 12, w - 4, h - 14); R.call("#8a6a44", 3, 13, w - 6, 4)
			R.call("#8a2b1f", 0, 4, w, 10); R.call("#c4472e", 2, 4, w - 4, 3)
			R.call("#2b2230", w / 2 - 3, h - 10, 6, 8); R.call("#ffcf6a", 5, 16, 4, 4); R.call("#ffcf6a", w - 9, 16, 4, 4)
		"farm":
			R.call("#5a4630", 0, 0, w, h)
			for i in 4:
				R.call("#8a6a44", 2, 2 + i * 8, w - 4, 3); R.call("#a8bd7a", 3 + (i % 2) * 2, 2 + i * 8, w - 8, 1)
			R.call("#c9a27a", w - 8, h - 10, 6, 8); R.call("#8a2b1f", w - 9, h - 12, 8, 3)
		"woodcut":
			R.call("#4a3020", 2, 6, 12, 9); R.call("#8a6a44", 2, 4, 12, 3); R.call("#c9a27a", 4, 9, 8, 2); R.call("#7c7c86", 11, 1, 2, 6)
		"quarry":
			R.call("#4a4a52", 1, 5, 14, 10); R.call("#7c7c86", 2, 6, 6, 4); R.call("#9e9cab", 9, 9, 4, 3); R.call("#8a6a44", 3, 2, 10, 3)
		"manawell":
			R.call("#4a4a52", 2, 10, w - 4, h - 11); R.call("#7c7c86", 3, 11, w - 6, 3); R.call("#2b2230", 6, 14, w - 12, h - 18)
			R.call("#6b4a30", 3, 4, 2, 8); R.call("#6b4a30", w - 5, 4, 2, 8); R.call("#8a6a44", 2, 3, w - 4, 2)
		"lantern":
			R.call("#4a3020", 7, 4, 2, 11); R.call("#2b2230", 5, 1, 6, 6)
		"palisade":
			for i in 4:
				R.call("#6b4a30", i * 4, 2, 3, 13); R.call("#8a6a44", i * 4, 1, 3, 2)
			R.call("#4a3020", 0, 8, 16, 2)
		"stonewall":
			R.call("#4a4a52", 0, 2, 16, 13); R.call("#7c7c86", 1, 3, 6, 4); R.call("#7c7c86", 8, 3, 7, 4)
			R.call("#7c7c86", 4, 8, 7, 4); R.call("#9e9cab", 1, 2, 14, 1)
		"tower":
			R.call("#4a3020", 3, 6, 10, 9); R.call("#6b4a30", 1, -6, 14, 8); R.call("#8a6a44", 1, -7, 14, 2)
			R.call("#2b2230", 6, -4, 4, 4); R.call("#3d5a8a", 6, -3, 4, 3)
		"barracks":
			R.call("#4a4a52", 0, 8, w, h - 9); R.call("#6b4a30", 2, 10, w - 4, h - 13); R.call("#3d5a8a", 0, 2, w, 8)
			R.call("#6c8fc4", 2, 2, w - 4, 2); R.call("#2b2230", w / 2 - 4, h - 11, 8, 10)
			R.call("#ffcf6a", w / 2 - 1, -4, 2, 8); R.call("#c4472e", w / 2 + 1, -4, 6, 4)
		"sanctum":
			R.call("#3a2a4a", 2, 10, w - 4, h - 11); R.call("#6b3f7a", 4, 12, w - 8, h - 15); R.call("#2b2230", w / 2 - 3, h - 10, 6, 9)
			R.call("#6b3f7a", w / 2 - 6, -2, 12, 12); R.call("#a463b8", w / 2 - 4, -6, 8, 6); R.call("#a463b8", w / 2 - 1, -10, 2, 4)
	buildings[type] = ImageTexture.create_from_image(img)
	building_lift[type] = lift


## Terrain painted once into one big texture, plus a 1-pixel-per-tile minimap base.
static func terrain(map: GameMap) -> Array:
	var W := Defs.MW * T
	var H := Defs.MH * T
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var mini := Image.create(Defs.MW, Defs.MH, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = map.rng.seed
	var mini_cols := [Color("#36552e"), Color("#1f3b1d"), Color("#6a6774"), Color("#1d3150")]
	for ty in Defs.MH:
		for tx in Defs.MW:
			var t := map.t_at(tx, ty)
			var px := tx * T
			var py := ty * T
			var F := func(c: String, x: int, y: int, w: int, h: int) -> void:
				img.fill_rect(Rect2i(px + x, py + y, w, h), Color(c))
			if t == Defs.Terrain.WATER:
				F.call("#1d3150", 0, 0, T, T)
			else:
				F.call("#33502c" if (tx + ty) % 2 else "#36552e", 0, 0, T, T)
			for k in 6:
				var c := ("#2a4570" if t == Defs.Terrain.WATER else ("#3f6336" if rng.randf() < 0.5 else "#2c4626"))
				F.call(c, rng.randi_range(0, 14), rng.randi_range(0, 15), rng.randi_range(1, 2), 1)
			if t == Defs.Terrain.WATER and rng.randf() < 0.4:
				F.call("#4f74a8", rng.randi_range(2, 10), rng.randi_range(3, 12), 4, 1)
			elif t == Defs.Terrain.TREE:
				F.call("#1a2a16", 3, 12, 10, 3); F.call("#4a3020", 7, 10, 2, 5)
				F.call("#1f3b1d", 2, 3, 12, 8); F.call("#1f3b1d", 4, 1, 8, 11)
				F.call("#2f5a2a", 4, 2, 6, 6); F.call("#2f5a2a", 3, 5, 4, 4); F.call("#48803a", 5, 3, 2, 2)
			elif t == Defs.Terrain.ROCK:
				F.call("#24222a", 1, 4, 14, 11); F.call("#55525e", 2, 3, 12, 10)
				F.call("#7c7a88", 3, 4, 6, 4); F.call("#7c7a88", 10, 8, 3, 3); F.call("#9e9cab", 4, 4, 2, 1)
			mini.set_pixel(tx, ty, mini_cols[t])
	return [ImageTexture.create_from_image(img), mini]
