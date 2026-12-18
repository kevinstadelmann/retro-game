class_name Sprites
extends RefCounted
## Every piece of art is painted in code with Painter: smooth, ink-outlined, gradient-shaded
## illustrations rather than pixel art. Textures hold TEX texels per world pixel and are drawn
## at 1/TEX scale, so they stay crisp when the camera zooms in.

const T := Defs.T
const TEX := 3.0          # texels per world pixel
const DRAW_SCALE := 1.0 / TEX

static var units := {}          # type -> [texture, flipped texture]
static var unit_anchor := {}    # type -> feet position in world px inside the texture
static var buildings := {}      # type -> texture
static var building_lift := {}  # type -> world px the art rises above its footprint
static var trees: Array[Texture2D] = []
static var rocks: Array[Texture2D] = []
static var glow: Texture2D      # soft white glow, tint it and draw additively
static var light: Texture2D     # light cone for PointLight2D
static var shadow: Texture2D    # soft dark blob for unit shadows
static var built := false


static func C(hex: String) -> Color:
	return Color(hex)


static func build_all() -> void:
	if built:
		return
	built = true
	glow = Painter.radial(64, Color(1, 1, 1), Color(1, 1, 1), 1.8)
	light = Painter.radial(256, Color(1, 1, 1), Color(1, 1, 1), 1.2)
	shadow = Painter.radial(32, Color(0, 0, 0), Color(0, 0, 0), 1.0)
	for t in ["swordsman", "paladin", "archer", "mage", "cleric", "husk", "skitter", "brute"]:
		_unit(t)
	for t in Defs.BUILDINGS:
		_building(t)
	for i in 4:
		trees.append(_tree(i))
	for i in 3:
		rocks.append(_rock(i))


# ================================================================ units

static func _finish_unit(type: String, p: Painter, anchor: Vector2) -> void:
	var img := _weather(p.finish())
	var flipped := img.duplicate()
	flipped.flip_x()
	units[type] = [ImageTexture.create_from_image(img), ImageTexture.create_from_image(flipped)]
	unit_anchor[type] = anchor


static func _legs(p: Painter, col: Color, boot: Color, x := 12.0, spread := 1.6) -> void:
	p.rect(x - spread - 1.1, 21, 2.2, 5.5, col, col.darkened(0.3))
	p.rect(x + spread - 1.1, 21, 2.2, 5.5, col, col.darkened(0.3))
	p.ellipse(Vector2(x - spread - 0.1, 26.9), Vector2(1.6, 1.0), boot, boot.darkened(0.3))
	p.ellipse(Vector2(x + spread + 0.3, 26.9), Vector2(1.6, 1.0), boot, boot.darkened(0.3))


static func _torso(p: Painter, top: Color, w := 7.0) -> void:
	var h := w / 2.0
	p.poly(Painter.P([12 - h, 13, 12 + h, 13, 12 + h + 0.6, 22, 12 - h - 0.6, 22]), top.lightened(0.12), top.darkened(0.35))


static func _head(p: Painter, skin := Color("#b98f72")) -> void:
	p.circle(Vector2(12.3, 10.4), 2.5, skin.lightened(0.05), skin.darkened(0.3))


static func _unit(type: String) -> void:
	var steel := C("#9da2aa")
	var gold := C("#a8894a")
	var wood := C("#5a3e2a")
	match type:
		"swordsman":
			var p := Painter.new(24, 30, TEX)
			p.poly(Painter.P([9, 12.5, 15, 12.5, 17, 25, 7.5, 25]), C("#5a2422"), C("#2a1010"))  # cape
			_legs(p, C("#3a3f55"), C("#3b2a1e"))
			_torso(p, C("#465468"))
			p.rect(8.3, 18.6, 7.6, 1.3, C("#5a3b22"), null, false)
			p.circle(Vector2(12, 19.2), 0.7, gold, null, false)
			_head(p)
			p.ellipse(Vector2(12.3, 9.6), Vector2(2.9, 2.4), steel, steel.darkened(0.45))   # helmet
			p.rect(9.5, 9.8, 5.6, 0.8, steel.darkened(0.3), null, false)
			p.line(Vector2(14.2, 9.8), Vector2(14.2, 12.0), 0.6, steel.darkened(0.4), false)
			p.line(Vector2(16, 15), Vector2(18, 18), 2.0, C("#465468"))                         # sword arm
			p.line(Vector2(18.2, 18.4), Vector2(22, 6.5), 1.3, steel)                           # blade
			p.line(Vector2(16.4, 17.2), Vector2(19.8, 19.4), 1.0, gold)                         # guard
			p.ellipse(Vector2(7.6, 17.5), Vector2(3.4, 4.2), C("#4a4036"), C("#2a241e"))        # shield
			p.circle(Vector2(7.6, 17.5), 1.1, gold, gold.darkened(0.3))
			_finish_unit(type, p, Vector2(12, 27.5))
		"paladin":
			var p := Painter.new(28, 32, TEX)
			p.poly(Painter.P([9, 12, 19, 12, 21.5, 28, 6.5, 28]), C("#5e2422"), C("#2a0e0e"))     # crimson cape
			p.rect(10.2, 22.5, 2.8, 6, steel, steel.darkened(0.45))
			p.rect(15, 22.5, 2.8, 6, steel, steel.darkened(0.45))
			p.ellipse(Vector2(11.6, 28.6), Vector2(2.0, 1.1), steel.darkened(0.3))
			p.ellipse(Vector2(16.6, 28.6), Vector2(2.0, 1.1), steel.darkened(0.3))
			p.poly(Painter.P([8.5, 13, 19.5, 13, 20.5, 23.5, 7.5, 23.5]), steel.lightened(0.1), steel.darkened(0.4))
			p.poly(Painter.P([11.5, 14, 16.5, 14, 17, 24, 11, 24]), C("#a69c86"), C("#6e6656"), false)  # tabard
			p.circle(Vector2(14, 18.2), 1.6, gold, gold.darkened(0.35), false)                       # sun emblem
			p.ellipse(Vector2(9, 13.5), Vector2(2.6, 2.0), steel, steel.darkened(0.4))              # pauldrons
			p.ellipse(Vector2(19, 13.5), Vector2(2.6, 2.0), steel, steel.darkened(0.4))
			p.rect(11.3, 6.6, 5.4, 5.8, steel.lightened(0.1), steel.darkened(0.5))                 # great helm
			p.rect(11.8, 8.8, 4.4, 0.7, C("#14141a"), null, false)
			p.poly(Painter.P([13.4, 6.8, 14.6, 6.8, 14.4, 3.4, 13.6, 3.4]), C("#5e2422"), C("#3a1414"))   # crest
			p.line(Vector2(20, 16), Vector2(22, 21), 2.4, steel)
			p.line(Vector2(22.4, 22), Vector2(24.4, 6), 1.2, wood)                                   # warhammer
			p.rect(21.8, 4.2, 5.2, 3.2, steel, steel.darkened(0.4))
			p.poly(Painter.P([2.5, 13, 10, 13, 10, 22, 6.2, 27.5, 2.5, 22]), C("#8a8272"), C("#4e4a40"))  # kite shield
			p.poly(Painter.P([3.6, 14, 8.9, 14, 8.9, 21.6, 6.2, 25.6, 3.6, 21.6]), C("#3a3e4a"), C("#1e2028"), false)
			p.circle(Vector2(6.25, 18.5), 1.5, gold, gold.darkened(0.3), false)
			_finish_unit(type, p, Vector2(14, 29.2))
		"archer":
			var p := Painter.new(24, 30, TEX)
			p.rect(6.5, 11, 2.6, 8, C("#6b4426"), C("#3d2614"))                                        # quiver
			p.line(Vector2(7.2, 11), Vector2(6.4, 8.5), 0.6, C("#e8e2cf"), false)
			p.line(Vector2(8.2, 11), Vector2(8.4, 8.2), 0.6, C("#e8e2cf"), false)
			_legs(p, C("#5a4630"), C("#3b2a1e"))
			_torso(p, C("#4e4a36"))
			p.rect(8.3, 18.6, 7.6, 1.2, C("#4a3020"), null, false)
			_head(p)
			p.poly(Painter.P([9.4, 11.8, 9.8, 8.2, 12.5, 7.0, 15.2, 8.4, 15.6, 11.6, 14.6, 9.6, 10.4, 9.6]), C("#3c4632"), C("#20261a"))  # hood
			p.poly(Painter.P([9, 12.4, 16, 12.4, 15.2, 14.4, 9.8, 14.4]), C("#3c4632"), C("#20261a"), false)  # mantle
			p.line(Vector2(15.8, 15), Vector2(18.6, 15.6), 1.8, C("#4e4a36"))
			p.path(Painter.P([18.4, 4.5, 20.6, 8.5, 21.4, 15, 20.6, 21.5, 18.4, 25.5]), 1.0, C("#5e432a"))  # bow
			p.line(Vector2(18.4, 4.5), Vector2(18.4, 25.5), 0.35, C("#efe6cf"), false)
			_finish_unit(type, p, Vector2(12, 27.5))
		"mage":
			var p := Painter.new(26, 32, TEX)
			p.poly(Painter.P([9, 13, 16, 13, 19.5, 29.5, 5.5, 29.5]), C("#3b3046"), C("#18121e"))   # robe
			p.poly(Painter.P([11.6, 13, 13.4, 13, 14.2, 29.5, 10.8, 29.5]), gold, gold.darkened(0.4), false)
			p.circle(Vector2(12.5, 11.0), 2.4, C("#b98f72"), C("#7d5a44"))
			p.poly(Painter.P([12.4, 12.6, 15.0, 12.4, 13.0, 17.5]), C("#a8a39a"), C("#6e6a62"))           # beard
			p.ellipse(Vector2(12.6, 9.3), Vector2(4.6, 1.2), C("#3b3046"), C("#221a2a"))                # hat brim
			p.poly(Painter.P([9.4, 9.2, 15.8, 9.2, 14.2, 4.6, 16.8, 2.2, 12.4, 3.6]), C("#463a54"), C("#221a2a"))
			p.rect(9.8, 8.0, 5.6, 1.0, gold, null, false)
			p.line(Vector2(16, 15.5), Vector2(19.2, 18), 2.0, C("#3b3046"))
			p.line(Vector2(19.5, 29.5), Vector2(20.8, 5), 1.1, wood)                                       # staff
			p.circle(Vector2(20.9, 4.2), 2.2, C("#ffd27a"), C("#ff6a1a"))                                # fire orb
			_finish_unit(type, p, Vector2(12.5, 29.5))
		"cleric":
			var p := Painter.new(26, 32, TEX)
			p.poly(Painter.P([9, 13, 16, 13, 18.8, 29.5, 6.2, 29.5]), C("#a69c86"), C("#5e584a"))       # robe
			p.rect(10.6, 13, 1.3, 16.5, gold, gold.darkened(0.3), false)                                   # stole
			p.rect(13.4, 13, 1.3, 16.5, gold, gold.darkened(0.3), false)
			_head(p)
			p.poly(Painter.P([9.4, 11.8, 9.8, 8.2, 12.5, 7.0, 15.2, 8.4, 15.6, 11.6, 14.6, 9.6, 10.4, 9.6]), C("#a69c86"), C("#6e6656"))  # hood
			p.line(Vector2(16, 15.5), Vector2(18.6, 17.5), 2.0, C("#a69c86"))
			p.line(Vector2(19, 29.5), Vector2(19.4, 7), 1.0, wood)
			for i in 8:
				var a := TAU * i / 8.0
				p.line(Vector2(19.4, 5) + Vector2.from_angle(a) * 2.2, Vector2(19.4, 5) + Vector2.from_angle(a) * 3.6, 0.6, gold, false)
			p.circle(Vector2(19.4, 5), 2.0, C("#e8d9a0"), gold)                                          # sun disk
			_finish_unit(type, p, Vector2(12.5, 29.5))
		"husk":
			var p := Painter.new(24, 28, TEX)
			var flesh := C("#6a6e58")
			p.line(Vector2(9.5, 19), Vector2(8.5, 26.5), 2.0, flesh.darkened(0.3))
			p.line(Vector2(13.5, 19), Vector2(14.5, 26.5), 2.0, flesh.darkened(0.3))
			p.poly(Painter.P([7, 12, 14.5, 9.5, 17.5, 18, 9.5, 21]), C("#45463c"), C("#1e1f1a"))          # ragged torso
			p.line(Vector2(9, 13.5), Vector2(6.5, 22), 1.7, flesh)
			p.line(Vector2(15.5, 12.5), Vector2(19.5, 19.5), 1.7, flesh)
			p.circle(Vector2(16.6, 10.4), 3.0, flesh.lightened(0.1), flesh.darkened(0.3))                  # head, thrust forward
			p.ellipse(Vector2(17.6, 10.0), Vector2(0.8, 0.6), C("#ff5f9e"), null, false)
			p.ellipse(Vector2(15.4, 10.2), Vector2(0.7, 0.5), C("#ff5f9e"), null, false)
			p.ellipse(Vector2(9, 9.8), Vector2(2.6, 1.6), C("#6e4a6a"), C("#3a2236"))                      # fungal caps
			p.ellipse(Vector2(11.6, 8.4), Vector2(1.8, 1.2), C("#7e5a7a"), C("#3a2236"))
			p.circle(Vector2(8.4, 9.4), 0.4, C("#f3d9ff"), null, false)
			_finish_unit(type, p, Vector2(11.5, 26.8))
		"skitter":
			var p := Painter.new(24, 20, TEX)
			var shell := C("#4e3a52")
			for i in 3:
				var x := 9.0 + i * 3.0
				p.path(Painter.P([x, 13, x - 3.5, 10.5, x - 5, 18]), 0.8, shell.darkened(0.45))
				p.path(Painter.P([x, 13, x + 2.5, 10, x + 3.5, 18]), 0.8, shell.darkened(0.45))
			p.ellipse(Vector2(11, 13), Vector2(5.5, 3.6), shell.lightened(0.1), shell.darkened(0.45))
			p.ellipse(Vector2(10, 12), Vector2(2.4, 1.2), shell.lightened(0.35), null, false)
			p.circle(Vector2(16.8, 13.2), 2.4, C("#5d2a7a"), C("#2c1240"))
			p.circle(Vector2(17.8, 12.6), 0.55, C("#ff5f9e"), null, false)
			p.circle(Vector2(16.6, 12.4), 0.45, C("#ff5f9e"), null, false)
			_finish_unit(type, p, Vector2(11.5, 17.6))
		"brute":
			var p := Painter.new(38, 40, TEX)
			var flesh := C("#5e6250")
			p.line(Vector2(14, 28), Vector2(12.5, 37), 4.0, flesh.darkened(0.35))
			p.line(Vector2(22, 28), Vector2(23.5, 37), 4.0, flesh.darkened(0.35))
			p.poly(Painter.P([7, 15, 18, 7, 30, 13, 29, 29, 9, 30]), C("#45404a"), C("#1a161e"))            # hulking body
			p.path(Painter.P([13, 16, 16, 21, 14, 26]), 0.9, C("#ff5f9e"), false)                            # glowing cracks
			p.path(Painter.P([23, 14, 21, 19, 24, 24]), 0.9, C("#ff5f9e"), false)
			p.line(Vector2(9, 16), Vector2(5, 31), 4.2, flesh)                                                # huge arms
			p.line(Vector2(29, 15), Vector2(33, 30), 4.2, flesh)
			p.circle(Vector2(5, 32), 2.8, flesh.lightened(0.05), flesh.darkened(0.3))
			p.circle(Vector2(33, 31), 2.8, flesh.lightened(0.05), flesh.darkened(0.3))
			p.circle(Vector2(21, 11), 4.0, flesh.lightened(0.1), flesh.darkened(0.3))
			p.ellipse(Vector2(22.6, 10.6), Vector2(1.0, 0.8), C("#ff5f9e"), null, false)
			p.ellipse(Vector2(19.4, 10.6), Vector2(1.0, 0.8), C("#ff5f9e"), null, false)
			p.ellipse(Vector2(11, 9.5), Vector2(4.2, 2.4), C("#6e4a6a"), C("#3a2236"))                       # spore growths
			p.ellipse(Vector2(15, 6.5), Vector2(3, 1.8), C("#7e5a7a"), C("#3a2236"))
			p.ellipse(Vector2(27, 9.5), Vector2(3.2, 2), C("#6e4a6a"), C("#3a2236"))
			_finish_unit(type, p, Vector2(18, 37.5))


# ================================================================ buildings

static func _building(type: String) -> void:
	var d: Dictionary = Defs.BUILDINGS[type]
	var w: float = d.w * T
	var h: float = d.h * T
	var lift := 22.0
	var p := Painter.new(w, h + lift, TEX)
	var b := lift  # world y of the footprint's top edge inside the image
	var stone := C("#77736e")
	var wood := C("#5e4430")
	var thatch := C("#8a7650")
	var gold := C("#a8894a")
	match type:
		"hearth":
			p.ellipse(Vector2(w / 2, b + h - 6), Vector2(w / 2 - 1, 7), C("#5b5867"), C("#2c2a33"))      # stone plinth
			p.poly(Painter.P([6, b + h - 8, 8, b + 8, w - 8, b + 8, w - 6, b + h - 8]), stone, stone.darkened(0.45))  # keep walls
			for i in 4:  # crenellations
				p.rect(7 + i * (w - 18) / 3.0, b + 3, 4, 6, stone.lightened(0.1), stone.darkened(0.2))
			p.poly(Painter.P([w / 2 - 7, b + h - 8, w / 2 - 7, b + 22, w / 2, b + 17, w / 2 + 7, b + 22, w / 2 + 7, b + h - 8]), C("#2a1a12"), C("#120a06"))  # gate
			p.ellipse(Vector2(w / 2, b + 2), Vector2(9, 3.5), C("#6b4a30"), C("#3a2414"))                  # brazier bowl
			p.poly(Painter.P([w / 2 - 8, b + 2, w / 2 + 8, b + 2, w / 2 + 4, b + 8, w / 2 - 4, b + 8]), C("#7a5232"), C("#3a2414"))
			p.rect(10, b + 18, 3, 6, C("#2a1a12"), null, false)
			p.rect(w - 13, b + 18, 3, 6, C("#2a1a12"), null, false)
			p.poly(Painter.P([12, b + 10, 15, b + 10, 15, b + 15, 13.5, b + 17, 12, b + 15]), C("#5e2422"), C("#2a0e0e"))  # banners
			p.poly(Painter.P([w - 15, b + 10, w - 12, b + 10, w - 12, b + 15, w - 13.5, b + 17, w - 15, b + 15]), C("#5e2422"), C("#2a0e0e"))
		"cottage":
			p.rect(3, b + 10, w - 6, h - 12, C("#9c907a"), C("#5e5648"))                                   # plaster walls
			p.rect(3, b + 10, 1.5, h - 12, wood, null, false); p.rect(w - 4.5, b + 10, 1.5, h - 12, wood, null, false)
			p.line(Vector2(3, b + 18), Vector2(w - 3, b + 18), 1.0, wood, false)
			p.poly(Painter.P([0, b + 12, w / 2, b - 4, w, b + 12]), thatch.lightened(0.1), thatch.darkened(0.4))  # thatched roof
			p.rect(w - 10, b - 3, 3, 7, stone, stone.darkened(0.4))                                            # chimney
			p.rect(w / 2 - 2.5, b + h - 10, 5, 8, C("#5a3a22"), C("#2a1a10"))                                # door
			p.rect(6, b + 20, 3.5, 3.5, C("#ffd36b"), C("#ff9a3c"))                                          # lit windows
			p.rect(w - 9.5, b + 20, 3.5, 3.5, C("#ffd36b"), C("#ff9a3c"))
		"farm":
			p.rect(0.5, b + 0.5, w - 1, h - 1, C("#7a5a36"), C("#5a3e22"))
			for i in 5:
				p.rect(2, b + 2.5 + i * 5.8, w - 4, 3.2, C("#a89058"), C("#6e5a30"), false)             # wheat rows
			p.rect(w - 9, b + h - 13, 7, 9, C("#5e2422"), C("#2a0e0e"))                                     # little barn
			p.poly(Painter.P([w - 10, b + h - 12, w - 5.5, b + h - 17, w - 1, b + h - 12]), C("#6b4a30"), C("#3a2414"))
		"woodcut":
			p.rect(1.5, b + 6, w - 3, h - 7, wood, wood.darkened(0.45))
			p.poly(Painter.P([0, b + 7, w / 2, b - 2, w, b + 7]), C("#4a4a3a"), C("#26261c"))
			for i in 3:
				p.circle(Vector2(4 + i * 4, b + h - 2), 1.7, C("#d8b07a"), C("#9c6c3a"))                    # log pile
			p.line(Vector2(w - 3, b + 4), Vector2(w + 0.5, b - 3), 0.8, C("#6b4426"), false)               # axe
			p.poly(Painter.P([w - 1, b - 4.5, w + 1.8, b - 3.5, w + 0.5, b - 1]), C("#cfd6e2"), null, false)
		"quarry":
			p.ellipse(Vector2(w / 2, b + h - 5), Vector2(w / 2 - 0.5, 5), C("#6a6774"), C("#3a3842"))
			p.poly(Painter.P([2, b + h - 4, 4, b + 4, 9, b + 2, 13, b + 6, 14, b + h - 4]), stone, stone.darkened(0.5))
			p.line(Vector2(12, b + h - 1), Vector2(14, b - 6), 1.0, wood)                                    # crane
			p.line(Vector2(14, b - 6), Vector2(5, b - 4), 0.8, wood)
			p.line(Vector2(5, b - 4), Vector2(5, b + 3), 0.3, C("#e8e2cf"), false)
		"manawell":
			p.ellipse(Vector2(w / 2, b + h - 9), Vector2(w / 2 - 2, 8.5), stone, stone.darkened(0.5))      # stone ring
			p.ellipse(Vector2(w / 2, b + h - 10), Vector2(w / 2 - 6, 5.5), C("#8a72b8"), C("#3e2a6e"))      # glowing pool
			p.rect(3.5, b - 2, 3, h - 6, stone, stone.darkened(0.45))                                         # arch posts
			p.rect(w - 6.5, b - 2, 3, h - 6, stone, stone.darkened(0.45))
			p.poly(Painter.P([2, b - 1, w / 2, b - 9, w - 2, b - 1, w - 2, b + 2, w / 2, b - 5, 2, b + 2]), stone.lightened(0.1), stone.darkened(0.3))
			p.circle(Vector2(w / 2, b - 5.5), 1.8, C("#e6d6ff"), C("#9b6bff"))
		"lantern":
			p.line(Vector2(w / 2, b + h - 1), Vector2(w / 2, b - 4), 1.4, C("#4a3020"))
			p.line(Vector2(w / 2, b - 4), Vector2(w / 2 + 4, b - 4), 1.0, C("#4a3020"))
			p.rect(w / 2 + 2.2, b - 3, 3.8, 5, C("#ffe28a"), C("#ff9a3c"))
			p.poly(Painter.P([w / 2 + 1.6, b - 3, w / 2 + 4.1, b - 6, w / 2 + 6.6, b - 3]), C("#3a2a20"), null)
		"palisade":
			for i in 4:
				var x := 0.4 + i * 3.9
				p.poly(Painter.P([x, b + h - 0.5, x, b + 1, x + 1.8, b - 3, x + 3.6, b + 1, x + 3.6, b + h - 0.5]), C("#9c6c3a"), C("#4f3218"))
			p.rect(0, b + 7, w, 1.6, C("#5a3a22"), null, false)
		"stonewall":
			p.rect(0, b - 4, w, h + 3.5, stone, stone.darkened(0.5))
			p.rect(0, b - 7, 5, 4, stone.lightened(0.08), stone.darkened(0.2))
			p.rect(11, b - 7, 5, 4, stone.lightened(0.08), stone.darkened(0.2))
			p.line(Vector2(0.5, b + 3), Vector2(w - 0.5, b + 3), 0.4, stone.darkened(0.45), false)
			p.line(Vector2(0.5, b + 8.5), Vector2(w - 0.5, b + 8.5), 0.4, stone.darkened(0.45), false)
			p.line(Vector2(8, b - 4), Vector2(8, b + 3), 0.4, stone.darkened(0.45), false)
			p.line(Vector2(4, b + 3), Vector2(4, b + 8.5), 0.4, stone.darkened(0.45), false)
			p.line(Vector2(12, b + 3), Vector2(12, b + 8.5), 0.4, stone.darkened(0.45), false)
		"tower":
			p.line(Vector2(3, b + h), Vector2(4.5, b - 6), 1.6, wood)
			p.line(Vector2(13, b + h), Vector2(11.5, b - 6), 1.6, wood)
			p.line(Vector2(3.5, b + 8), Vector2(12.5, b + 0), 0.8, wood.darkened(0.2), false)
			p.line(Vector2(12.5, b + 8), Vector2(3.5, b + 0), 0.8, wood.darkened(0.2), false)
			p.rect(1, b - 12, 14, 7, wood.lightened(0.1), wood.darkened(0.4))
			p.poly(Painter.P([-0.5, b - 11, w / 2, b - 20, w + 0.5, b - 11]), C("#5e2422"), C("#2a0e0e"))
			p.rect(5.5, b - 10.5, 5, 3.5, C("#2a1a12"), null, false)
		"barracks":
			p.rect(1, b + 8, w - 2, h - 9, stone, stone.darkened(0.5))
			p.poly(Painter.P([-1, b + 10, w / 2, b - 6, w + 1, b + 10]), C("#3e4048"), C("#1c1d22"))       # slate roof
			p.rect(w / 2 - 4, b + h - 12, 8, 11, C("#3a2414"), C("#1a0e06"))
			p.line(Vector2(5, b + 8), Vector2(5, b - 8), 0.8, C("#4a3020"))
			p.poly(Painter.P([5.4, b - 8, 12, b - 6, 5.4, b - 3.5]), C("#5e2422"), C("#2a0e0e"))
			p.line(Vector2(7, b + 17), Vector2(11, b + 13), 0.9, C("#cfd6e2"), false)                       # crossed swords
			p.line(Vector2(7, b + 13), Vector2(11, b + 17), 0.9, C("#cfd6e2"), false)
		"sanctum":
			p.rect(3, b + 6, w - 6, h - 7, C("#4a4652"), C("#201e26"))
			p.poly(Painter.P([w / 2 - 7, b + 8, w / 2 - 5, b - 10, w / 2, b - 21, w / 2 + 5, b - 10, w / 2 + 7, b + 8]), C("#4e4858"), C("#22202a"))  # spire
			p.circle(Vector2(w / 2, b - 8), 2.2, C("#e6d6ff"), C("#9b6bff"))
			p.rect(w / 2 - 3, b + h - 10, 6, 9, C("#2a1a3a"), C("#120a1c"))
			p.rect(6, b + 12, 2.5, 4, C("#c9a8ff"), C("#7a4ae0"), false)
			p.rect(w - 8.5, b + 12, 2.5, 4, C("#c9a8ff"), C("#7a4ae0"), false)
			p.poly(Painter.P([w / 2 - 1, b - 21, w / 2 + 1, b - 21, w / 2, b - 26]), gold, null)
	buildings[type] = ImageTexture.create_from_image(_weather(p.finish()))
	building_lift[type] = lift


## Grime and wear: speckled darkening and dirt that gathers toward the bottom of each piece.
static func _weather(img: Image, amount := 0.22) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = img.get_width() * 7919 + img.get_height()
	if img.has_mipmaps():
		img.clear_mipmaps()
	var h := img.get_height()
	for y in h:
		var dirt := pow(float(y) / h, 3.0) * 0.25
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.05:
				continue
			var k := 1.0 - rng.randf() * amount - dirt
			img.set_pixel(x, y, Color(c.r * k, c.g * k * 0.98, c.b * k * 0.95, c.a))
	img.generate_mipmaps()
	return img


# ================================================================ nature

static func _tree(i: int) -> Texture2D:
	var p := Painter.new(22, 30, TEX)
	var hues := [C("#3a4e30"), C("#2f4434"), C("#45502e"), C("#2a3e36")]
	var g: Color = hues[i]
	p.ellipse(Vector2(11, 28), Vector2(6, 1.6), C("#1a2a16"), null, false)
	p.line(Vector2(11, 28), Vector2(11, 18), 2.4, C("#5a3a22"))
	if i % 2 == 0:  # round broadleaf
		p.circle(Vector2(7.5, 15), 5.5, g.darkened(0.1), g.darkened(0.45))
		p.circle(Vector2(14.5, 14.5), 5.5, g.darkened(0.05), g.darkened(0.45))
		p.circle(Vector2(11, 9.5), 6.5, g.lightened(0.12), g.darkened(0.3))
		p.circle(Vector2(9, 7.5), 2.2, g.lightened(0.3), null, false)
	else:  # pine
		for k in 3:
			var y := 22.0 - k * 6.0
			var r := 8.5 - k * 2.0
			p.poly(Painter.P([11 - r, y, 11, y - 9, 11 + r, y]), g.lightened(0.05 + k * 0.05), g.darkened(0.45))
	return ImageTexture.create_from_image(_weather(p.finish()))


static func _rock(i: int) -> Texture2D:
	var p := Painter.new(20, 18, TEX)
	var s := C("#6e6a66").darkened(i * 0.08)
	p.ellipse(Vector2(10, 15.5), Vector2(8.5, 2), C("#1c1a22"), null, false)
	p.poly(Painter.P([2, 15, 3, 7, 8, 3, 14, 4, 18, 9, 17.5, 15]), s.lightened(0.15), s.darkened(0.5))
	p.poly(Painter.P([8, 3, 14, 4, 12, 8, 7, 7]), s.lightened(0.35), s.lightened(0.1), false)
	if i == 1:
		p.poly(Painter.P([12, 15, 14, 10, 18.5, 11.5, 19.5, 15.5]), s.lightened(0.05), s.darkened(0.5))
	return ImageTexture.create_from_image(_weather(p.finish()))


# ================================================================ terrain

## Terrain data for the ground shader (one-hot types in RGBA, smoothly blended by the GPU)
## plus a trail mask, and a small minimap image.
static func terrain(map: GameMap) -> Array:
	var data := Image.create(Defs.MW, Defs.MH, false, Image.FORMAT_RGBA8)
	var trail := Image.create(Defs.MW, Defs.MH, false, Image.FORMAT_L8)
	var mini := Image.create(Defs.MW, Defs.MH, false, Image.FORMAT_RGBA8)
	var mini_cols := [Color("#4d7a3a"), Color("#24452a"), Color("#77737f"), Color("#2b4f7e")]
	for y in Defs.MH:
		for x in Defs.MW:
			var t := map.t_at(x, y)
			data.set_pixel(x, y, Color(1 if t == Defs.Terrain.GRASS else 0, 1 if t == Defs.Terrain.TREE else 0,
				1 if t == Defs.Terrain.ROCK else 0, 1 if t == Defs.Terrain.WATER else 0))
			trail.set_pixel(x, y, Color(1, 1, 1) if map.trail[y * Defs.MW + x] else Color(0, 0, 0))
			mini.set_pixel(x, y, Color("#8a6a44") if map.trail[y * Defs.MW + x] else mini_cols[t])
	return [ImageTexture.create_from_image(data), ImageTexture.create_from_image(trail), mini]
