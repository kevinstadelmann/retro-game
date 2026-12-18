class_name Painter
extends RefCounted
## A tiny vector painter that rasterises outlined, gradient-shaded shapes into an Image.
## Shapes are filled scanline by scanline with Image.fill_rect (native speed), drawn at
## SS times the final resolution and then downscaled, which gives smooth anti-aliased edges.
## Coordinates are in world pixels; the image holds `res` texels per world pixel.

const SS := 2.0  # supersampling factor

var img: Image
var k: float              # raster texels per world pixel (res * SS)
var res: float            # final texels per world pixel
var w_world: float
var h_world: float
var ink := Color("#141110")
var ink_w := 0.52         # outline width in world pixels


func _init(width: float, height: float, texels_per_px := 2.0) -> void:
	w_world = width
	h_world = height
	res = texels_per_px
	k = res * SS
	img = Image.create(int(ceil(width * k)), int(ceil(height * k)), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))


func finish() -> Image:
	img.resize(int(ceil(w_world * res)), int(ceil(h_world * res)), Image.INTERPOLATE_CUBIC)
	img.generate_mipmaps()
	return img


# ---------------------------------------------------------------- primitives

func ellipse(c: Vector2, r: Vector2, top: Color, bottom = null, outlined := true) -> void:
	if outlined:
		_ellipse_raw(c, r + Vector2(ink_w, ink_w), ink, null)
	_ellipse_raw(c, r, top, bottom)


func circle(c: Vector2, r: float, top: Color, bottom = null, outlined := true) -> void:
	ellipse(c, Vector2(r, r), top, bottom, outlined)


func poly(pts: PackedVector2Array, top: Color, bottom = null, outlined := true) -> void:
	if outlined:
		var grown := Geometry2D.offset_polygon(pts, ink_w, Geometry2D.JOIN_ROUND)
		if grown.size() > 0:
			_poly_raw(grown[0], ink, null)
	_poly_raw(pts, top, bottom)


func rect(x: float, y: float, w: float, h: float, top: Color, bottom = null, outlined := true) -> void:
	poly(PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)]), top, bottom, outlined)


## A thick line with round caps.
func line(a: Vector2, b: Vector2, width: float, col: Color, outlined := true) -> void:
	var pts := _capsule(a, b, width / 2.0)
	poly(pts, col, null, outlined)


## A thick polyline (for bows, ropes, cracks).
func path(pts: PackedVector2Array, width: float, col: Color, outlined := true) -> void:
	if outlined:
		for i in pts.size() - 1:
			_poly_raw(_capsule(pts[i], pts[i + 1], width / 2.0 + ink_w), ink, null)
	for i in pts.size() - 1:
		_poly_raw(_capsule(pts[i], pts[i + 1], width / 2.0), col, null)


func _capsule(a: Vector2, b: Vector2, r: float) -> PackedVector2Array:
	var d := (b - a)
	if d.length() < 0.001:
		d = Vector2(0, 0.001)
	var n := d.normalized().orthogonal() * r
	var pts := PackedVector2Array()
	var ang := (b - a).angle()
	for i in 7:  # half circle around b
		pts.append(b + Vector2.from_angle(ang - PI / 2 + PI * i / 6.0) * r)
	for i in 7:  # half circle around a
		pts.append(a + Vector2.from_angle(ang + PI / 2 + PI * i / 6.0) * r)
	return pts


# ---------------------------------------------------------------- raster

func _row_color(top: Color, bottom, f: float) -> Color:
	return top if bottom == null else top.lerp(bottom, clampf(f, 0.0, 1.0))


func _span(py: int, x0: float, x1: float, c: Color) -> void:
	var a := int(ceil(x0 * k - 0.5))
	var b := int(floor(x1 * k - 0.5))
	if b < a or py < 0 or py >= img.get_height():
		return
	a = maxi(a, 0)
	b = mini(b, img.get_width() - 1)
	if b >= a:
		img.fill_rect(Rect2i(a, py, b - a + 1, 1), c)


func _ellipse_raw(c: Vector2, r: Vector2, top: Color, bottom) -> void:
	if r.x <= 0 or r.y <= 0:
		return
	var y0 := int(floor((c.y - r.y) * k))
	var y1 := int(ceil((c.y + r.y) * k))
	for py in range(y0, y1 + 1):
		var wy := (py + 0.5) / k
		var dy := (wy - c.y) / r.y
		if absf(dy) > 1.0:
			continue
		var hx := r.x * sqrt(1.0 - dy * dy)
		_span(py, c.x - hx, c.x + hx, _row_color(top, bottom, (wy - (c.y - r.y)) / (2.0 * r.y)))


func _poly_raw(pts: PackedVector2Array, top: Color, bottom) -> void:
	var n := pts.size()
	if n < 3:
		return
	var miny := INF
	var maxy := -INF
	for p in pts:
		miny = minf(miny, p.y)
		maxy = maxf(maxy, p.y)
	var y0 := int(floor(miny * k))
	var y1 := int(ceil(maxy * k))
	var xs: Array[float] = []
	for py in range(y0, y1 + 1):
		var wy := (py + 0.5) / k
		xs.clear()
		for i in n:
			var a := pts[i]
			var b := pts[(i + 1) % n]
			if (a.y <= wy and b.y > wy) or (b.y <= wy and a.y > wy):
				xs.append(a.x + (wy - a.y) / (b.y - a.y) * (b.x - a.x))
		if xs.size() < 2:
			continue
		xs.sort()
		var c := _row_color(top, bottom, (wy - miny) / maxf(0.001, maxy - miny))
		var i := 0
		while i + 1 < xs.size():
			_span(py, xs[i], xs[i + 1], c)
			i += 2


# ---------------------------------------------------------------- helpers

static func P(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, arr.size(), 2):
		out.append(Vector2(arr[i], arr[i + 1]))
	return out


## Soft radial gradient, used for glows, lights and shadows.
static func radial(size: int, inner: Color, outer: Color, power := 1.6) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := size / 2.0
	for y in size:
		for x in size:
			var d := clampf(Vector2(x + 0.5 - c, y + 0.5 - c).length() / c, 0.0, 1.0)
			img.set_pixel(x, y, inner.lerp(outer, pow(d, 1.0 / power)) * Color(1, 1, 1, pow(1.0 - d, power)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
