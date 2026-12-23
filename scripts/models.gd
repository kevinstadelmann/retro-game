class_name Models
extends RefCounted
## Builds Emberhold's chunky low-poly models (the approved catalog style) out of primitives,
## then bakes each one into a single mesh (one surface per material) so the game can draw
## hundreds of buildings and thousands of Gloam cheaply.

const LOWPOLY := preload("res://shaders/lowpoly.gdshader")
const LOWPOLY_TEX := preload("res://shaders/lowpoly_tex.gdshader")
## Light of a modeled building's "light" marker: colour, energy, range.
const MODEL_LIGHTS := {
	"hearth": [Color("#ff9a40"), 2.8, 8.0], "tower": [Color("#ffa850"), 1.6, 2.8], "manawell": [Color("#8a60ff"), 1.3, 2.7],
	"lantern": [Color("#ffa850"), 1.2, 3.0], "lorehall": [Color("#ffb060"), 1.2, 1.9], "sanctum": [Color("#8a60ff"), 1.6, 1.5],
	"nest": [Color("#9aff5a"), 1.4, 2.5],
}
## Kinds modeled and textured in Blender (tools/blender/build.py), loaded from art/models.
const MODEL_DIR := "res://art/models/%s.gltf"

var rng := RandomNumberGenerator.new()
var mats := {}
var holder: Node3D
var baked := {}   # kind -> {"mesh": ArrayMesh, "lights": [[pos, color, energy, range]], "smoke": [pos]}


## Which surface detail a material gets, from its name.
const KIND_WORDS := [
	[1, ["timber", "plank", "log", "bark", "door", "boat", "deck", "cutwood", "wood", "beam", "crate", "barrel", "fence", "post", "basket", "shaft", "handle", "palisade", "pole", "rail", "trunk", "flowerbox"]],
	[2, ["stone", "rock", "pebble", "mesa", "sandrock", "stalag", "wall", "cobble", "brick", "slate", "base", "found", "plaster", "roof", "berm", "coal"]],
	[3, ["steel", "gold", "armor", "iron", "metal", "bronze", "blade", "helm"]],
	[4, ["team", "robe", "cape", "cloth", "tabard", "banner", "hood", "rags", "leather", "flag", "awning", "tent", "net", "belt", "leg", "boot"]],
	[5, ["leaf", "foliage", "pine", "canopy", "bush", "palm", "frond", "moss", "willow", "grass", "tuft", "reed", "stem", "cactus", "shroomcap"]],
	[6, ["thatch", "straw", "hay", "wheat", "crop", "field"]],
	[7, ["husk", "boil", "flesh", "nest", "fung", "skin", "brute", "shcap", "shstem", "shspot"]],
]
static func _kind_of(key: String) -> int:
	var k := key.to_lower()
	for entry in KIND_WORDS:
		for w in entry[1]:
			if k.contains(w):
				return entry[0]
	return 0


func mat(key: String, col: Color, rough := 0.85, emit := Color.BLACK, emit_e := 0.0) -> ShaderMaterial:
	if mats.has(key):
		return mats[key]
	var m := ShaderMaterial.new()
	m.shader = LOWPOLY
	m.set_shader_parameter("albedo", col)
	m.set_shader_parameter("roughness", rough)
	m.set_shader_parameter("kind", _kind_of(key))
	if emit_e > 0.0:
		m.set_shader_parameter("emission", emit)
		m.set_shader_parameter("emission_energy", emit_e)
	mats[key] = m
	return m


## Marks a part as a limb for the walk cycle (1 left leg, 2 right leg, 3 left arm, 4 right arm),
## swinging about the given pivot height (in the part's parent space). Children inherit it.
func limb(part: Node3D, code: int, pivot_y: float, pivot_z := 0.0) -> Node3D:
	part.set_meta("limb", code)
	part.set_meta("pivot", pivot_y)
	part.set_meta("pivot_z", pivot_z)
	return part


func node_at(pos: Vector3, rot_y := 0.0) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation_degrees.y = rot_y
	holder.add_child(n)
	return n


func box(parent: Node3D, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi


func cyl(parent: Node3D, top: float, bot: float, h: float, pos: Vector3, m: Material, seg := 8) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bot
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi


func sphere(parent: Node3D, r: float, pos: Vector3, m: Material, scale := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.material_override = m
	mi.position = pos
	mi.scale = scale
	parent.add_child(mi)
	return mi


func prism_roof(parent: Node3D, w: float, d: float, h: float, pos: Vector3, m: Material, rot_y := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(w, h, d)
	mi.mesh = pm
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees.y = rot_y
	parent.add_child(mi)
	return mi


## Rows of overlapping shingles or thatch bundles laid over a gable roof (same size and place
## as prism_roof), so roofs read as built from many pieces instead of one smooth slab.
func shingles(parent: Node3D, w: float, d: float, h: float, pos: Vector3, m: Material, m2: Material, rot_y := 0.0, rows := 6) -> void:
	var r := Node3D.new()
	r.position = pos
	r.rotation_degrees.y = rot_y
	parent.add_child(r)
	var half := w / 2.0
	var slope := sqrt(half * half + h * h)
	var ang := atan2(h, half)
	var row_len := slope / rows
	for side: float in [-1.0, 1.0]:
		for i in rows:
			var t := (i + 0.5) / rows       # 0 at the eave, 1 at the ridge
			var x := side * half * (1.0 - t)
			var y := -h / 2.0 + h * t + 0.035
			var b := box(r, Vector3(row_len * 1.35, 0.06, d + 0.12 - (0.04 if i % 2 else 0.0)), Vector3(x, y, 0), m if i % 2 == 0 else m2)
			b.rotation.z = side * ang
	# ridge cap
	box(r, Vector3(0.18, 0.12, d + 0.16), Vector3(0, h / 2.0 + 0.04, 0), m2)


## A framed window with a cross mullion, a sill and open shutters. Faces +z in the parent.
func window(parent: Node3D, pos: Vector3, w := 0.4, h := 0.36, shutters := true) -> void:
	var frame := mat("timber", Color("#4a3322"))
	box(parent, Vector3(w, h, 0.05), pos, mat("window", Color("#ffb24a"), 0.5, Color("#ff9a30"), 1.5))
	box(parent, Vector3(w + 0.1, 0.06, 0.08), pos + Vector3(0, h / 2 + 0.02, 0.02), frame)
	box(parent, Vector3(w + 0.16, 0.06, 0.14), pos + Vector3(0, -h / 2 - 0.02, 0.04), frame)   # sill
	box(parent, Vector3(0.05, h, 0.07), pos + Vector3(-w / 2 - 0.02, 0, 0.02), frame)
	box(parent, Vector3(0.05, h, 0.07), pos + Vector3(w / 2 + 0.02, 0, 0.02), frame)
	box(parent, Vector3(0.035, h, 0.07), pos + Vector3(0, 0, 0.03), frame)
	box(parent, Vector3(w, 0.035, 0.07), pos + Vector3(0, 0, 0.03), frame)
	if shutters:
		var sh := mat("shutter", Color("#3c5a3a"))
		box(parent, Vector3(w * 0.5, h + 0.04, 0.04), pos + Vector3(-w * 0.78, 0, 0.06), sh, Vector3(0, -25, 0))
		box(parent, Vector3(w * 0.5, h + 0.04, 0.04), pos + Vector3(w * 0.78, 0, 0.06), sh, Vector3(0, 25, 0))


## A plank door with iron bands, a frame and a stone step. Faces +z.
func door(parent: Node3D, pos: Vector3, w := 0.5, h := 0.8) -> void:
	var frame := mat("timber", Color("#4a3322"))
	var iron := mat("iron", Color("#2e2e30"), 0.4)
	box(parent, Vector3(w, h, 0.06), pos, mat("door", Color("#3a2618")))
	for k in 3:
		box(parent, Vector3(0.025, h - 0.04, 0.07), pos + Vector3(-w / 3 + k * w / 3, 0, 0.005), mat("doorplank", Color("#2e1e12")))
	for yy in [-h * 0.3, h * 0.3]:
		box(parent, Vector3(w * 0.9, 0.04, 0.08), pos + Vector3(0, yy, 0.01), iron)
	box(parent, Vector3(w + 0.14, 0.08, 0.1), pos + Vector3(0, h / 2 + 0.04, 0.01), frame)
	box(parent, Vector3(0.07, h, 0.1), pos + Vector3(-w / 2 - 0.035, 0, 0.01), frame)
	box(parent, Vector3(0.07, h, 0.1), pos + Vector3(w / 2 + 0.035, 0, 0.01), frame)
	box(parent, Vector3(w + 0.3, 0.1, 0.3), Vector3(pos.x, 0.05 if pos.y - h / 2 < 0.5 else pos.y - h / 2 - 0.05, pos.z + 0.15), mat("stone3", Color("#5a564e")))


## A wall torch: bracket, stick and a small flame with light.
func torch(parent: Node3D, pos: Vector3) -> void:
	box(parent, Vector3(0.05, 0.05, 0.16), pos + Vector3(0, 0, -0.06), mat("iron", Color("#2e2e30"), 0.4))
	cyl(parent, 0.03, 0.025, 0.3, pos + Vector3(0, 0.1, 0.02), mat("bark", Color("#3d2a1c")), 5).rotation_degrees = Vector3(18, 0, 0)
	sphere(parent, 0.07, pos + Vector3(0, 0.3, 0.07), mat("flame", Color("#ffcf6a"), 0.3, Color("#ff8a20"), 6.0), Vector3(1, 1.5, 1))
	# no light: every extra light is another pass in the OpenGL renderer; the glow sells the flame


## A cluster of hard, faceted boulders, half sunk into the ground, with moss on the tops
## and a scatter of loose stones around the foot.
func rock(pos: Vector3, s: float) -> void:
	var n := node_at(pos, rng.randf() * 360)
	var m := mat("rock", Color("#6d6a63"))
	var m2 := mat("rock_dark", Color("#57544f"))
	var mm := mat("moss", Color("#4a5530"))
	boulder(n, 0.8 * s, Vector3(0, 0.0, 0), m, Vector3(1.2, 1.05, 1.0), mm)
	boulder(n, 0.55 * s, Vector3(0.75 * s, 0.0, 0.35 * s), m2, Vector3(1.0, 1.1, 1.15), mm)
	if s > 1.0:
		boulder(n, 0.45 * s, Vector3(-0.7 * s, 0.0, 0.45 * s), m, Vector3(1.2, 0.7, 0.9), null)
	for k in 5:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.9, 1.4) * s
		boulder(n, rng.randf_range(0.08, 0.16) * s, Vector3(cos(a) * d, 0.0, sin(a) * d * 0.8), m2, Vector3(1.2, 0.7, 1.0), null)


## One faceted stone: a low-poly sphere pushed in and out at random, flat-shaded, its base
## sunk below the ground. A moss cap follows the top when given.
func boulder(parent: Node3D, r: float, pos: Vector3, m: Material, sc: Vector3, moss: Material) -> void:
	var seed_v := Vector3(rng.randf() * 50.0, rng.randf() * 50.0, rng.randf() * 50.0)
	var mi := MeshInstance3D.new()
	mi.mesh = _facet_mesh(r, sc, seed_v, 1.0)
	mi.material_override = m
	mi.position = pos + Vector3(0, -r * sc.y * 0.12, 0)
	mi.rotation.y = rng.randf() * TAU
	parent.add_child(mi)
	if moss != null:
		var cap := MeshInstance3D.new()
		cap.mesh = _facet_mesh(r * 1.02, sc, seed_v, 0.0)
		cap.material_override = moss
		cap.position = mi.position
		cap.rotation.y = mi.rotation.y
		parent.add_child(cap)


func _facet_mesh(r: float, sc: Vector3, seed_v: Vector3, full: float) -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 9
	sm.rings = 6
	var arr := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var out := PackedVector3Array()
	for i in verts.size():
		var v: Vector3 = verts[i]
		# the same bump for the same point, so the seam stays closed
		var k := v.snapped(Vector3.ONE * 0.001) + seed_v
		var bump := 0.78 + 0.3 * absf(sin(k.x * 3.1 + k.y * 1.7) * cos(k.z * 2.3 - k.x * 1.1))
		bump += 0.12 * sin(k.x * 7.0 + k.z * 5.0)
		v *= bump
		if v.y > 0.75:   # flatter, chiselled top faces
			v.y = 0.75 + (v.y - 0.75) * 0.4
		out.append(Vector3(v.x * sc.x, v.y * sc.y, v.z * sc.z) * r)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for t in range(0, idx.size(), 3):
		var a := out[idx[t]]
		var b := out[idx[t + 1]]
		var c := out[idx[t + 2]]
		if full == 0.0:
			# moss: only the faces that look up, pulled out a hair so they sit on the stone
			var nrm := (c - a).cross(b - a).normalized()
			if absf(nrm.y) < 0.8 or minf(a.y, minf(b.y, c.y)) < r * sc.y * 0.5 or hash(a.snapped(Vector3.ONE * 0.01)) % 3 == 0:
				continue
		for v in [a, b, c]:
			st.set_uv(Vector2(v.x + v.y, v.z))   # same vertex format as the primitive meshes, so they merge
			st.add_vertex(v)
	st.generate_normals()
	st.generate_tangents()
	st.index()   # indexed like the primitive meshes, or a merge with them drops these faces
	return st.commit()


func barrel(parent: Node3D, pos: Vector3) -> void:
	cyl(parent, 0.26, 0.26, 0.6, pos + Vector3(0, 0.3, 0), mat("barrel", Color("#6a4a2c")), 8)
	cyl(parent, 0.28, 0.28, 0.06, pos + Vector3(0, 0.12, 0), mat("iron", Color("#3a3a3c"), 0.5), 8)
	cyl(parent, 0.28, 0.28, 0.06, pos + Vector3(0, 0.48, 0), mat("iron", Color("#3a3a3c"), 0.5), 8)


func crate(parent: Node3D, pos: Vector3, s := 0.5) -> void:
	box(parent, Vector3(s, s, s), pos + Vector3(0, s * 0.5, 0), mat("crate", Color("#7a5a36")), Vector3(0, rng.randf() * 40, 0))
	box(parent, Vector3(s * 1.02, s * 0.12, s * 1.02), pos + Vector3(0, s * 0.5, 0), mat("timber", Color("#4a3322")), Vector3(0, 0, 0))


func lamp_post(pos: Vector3) -> void:
	var n := node_at(pos)
	cyl(n, 0.06, 0.08, 2.2, Vector3(0, 1.1, 0), mat("timber", Color("#4a3322")), 5)
	box(n, Vector3(0.5, 0.06, 0.06), Vector3(0.22, 2.15, 0), mat("timber", Color("#4a3322")))
	box(n, Vector3(0.2, 0.28, 0.2), Vector3(0.42, 1.95, 0), mat("lampglass", Color("#ffcf80"), 0.4, Color("#ff9a30"), 2.5))
	var l := OmniLight3D.new()
	l.light_color = Color("#ffa850")
	l.light_energy = 1.2
	l.omni_range = 5.0
	l.position = Vector3(0.42, 1.9, 0)
	n.add_child(l)


func smoke(parent: Node3D, pos: Vector3) -> void:
	var p := CPUParticles3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	sm.radial_segments = 6
	sm.rings = 3
	p.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.42, 0.42, 0.44, 0.16)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.material_override = m
	p.amount = 10
	p.lifetime = 4.0
	p.preprocess = 4.0
	p.direction = Vector3(0.3, 1, 0.2)
	p.spread = 12
	p.gravity = Vector3(0.25, 0.3, 0.1)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.6
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var c := Curve.new()
	c.add_point(Vector2(0, 0.4))
	c.add_point(Vector2(1, 2.2))
	p.scale_amount_curve = c
	p.position = pos
	parent.add_child(p)


func cottage(pos: Vector3, rot: float) -> void:
	var n := node_at(pos, rot)
	var stone := mat("stone", Color("#6a655c"))
	var timber := mat("timber", Color("#4a3322"))
	var thatch := mat("thatch", Color("#6e5430"))
	var thatch2 := mat("thatch2", Color("#5a4226"))
	box(n, Vector3(2.5, 0.45, 2.1), Vector3(0, 0.22, 0), stone)
	box(n, Vector3(2.2, 1.2, 1.8), Vector3(0, 1.0, 0), mat("plaster", Color("#9c8f76")))
	# timber framing
	for x in [-1.08, 1.08]:
		for z in [-0.88, 0.88]:
			box(n, Vector3(0.14, 1.3, 0.14), Vector3(x, 1.0, z), timber)
	for z in [-0.92, 0.92]:
		box(n, Vector3(2.3, 0.12, 0.08), Vector3(0, 1.58, z), timber)
		box(n, Vector3(2.3, 0.1, 0.08), Vector3(0, 0.5, z), timber)
		box(n, Vector3(0.09, 1.25, 0.06), Vector3(-0.55, 1.05, z), timber, Vector3(0, 0, 38))
	# overhanging layered thatch with ridge
	prism_roof(n, 2.9, 2.5, 1.6, Vector3(0, 2.42, 0), thatch2, 90)
	shingles(n, 2.9, 2.5, 1.6, Vector3(0, 2.42, 0), thatch, thatch2, 90, 7)
	box(n, Vector3(0.16, 0.16, 2.6), Vector3(0, 3.22, 0), timber, Vector3(0, 0, 45)).rotation_degrees = Vector3(0, 90, 45)
	door(n, Vector3(0, 0.85, 0.93), 0.5, 0.8)
	window(n, Vector3(0.65, 1.2, 0.93))
	window(n, Vector3(-0.65, 1.2, 0.93))
	window(n, Vector3(0, 1.2, -0.93) * Vector3(1, 1, 1), 0.36, 0.3, false)
	torch(n, Vector3(0.34, 1.1, 0.96))
	box(n, Vector3(0.5, 0.12, 0.16), Vector3(-0.65, 0.98, 1.0), mat("flowerbox", Color("#8a3a3a")))
	# chimney with smoke
	box(n, Vector3(0.42, 1.4, 0.42), Vector3(0.7, 2.8, -0.45), stone)
	box(n, Vector3(0.5, 0.1, 0.5), Vector3(0.7, 3.5, -0.45), mat("stone3", Color("#5a564e")))
	smoke(n, Vector3(0.7, 3.6, -0.45))
	# yard clutter
	barrel(n, Vector3(1.45, 0, 0.6))
	barrel(n, Vector3(1.5, 0, 0.05))
	crate(n, Vector3(-1.5, 0, 0.7), 0.45)
	box(n, Vector3(0.8, 0.5, 0.5), Vector3(-1.55, 0.25, -0.3), mat("logs", Color("#5e4028")))


func tower(pos: Vector3) -> void:
	var n := node_at(pos, rng.randf() * 90)
	var st := mat("stone2", Color("#8a8478"))
	var st3 := mat("stone3", Color("#6e695f"))
	var timber := mat("timber", Color("#4a3322"))
	cyl(n, 1.35, 1.55, 0.8, Vector3(0, 0.4, 0), st3, 8)
	cyl(n, 1.0, 1.3, 4.2, Vector3(0, 2.1, 0), st, 8)
	cyl(n, 1.08, 1.08, 0.18, Vector3(0, 2.2, 0), st3, 8)
	box(n, Vector3(0.22, 0.5, 0.1), Vector3(0, 3.0, 1.06), mat("slit", Color("#1a1410")))
	# timber hoarding platform with posts
	cyl(n, 1.55, 1.3, 0.35, Vector3(0, 4.35, 0), timber, 8)
	for i in 8:
		var a := TAU * i / 8.0
		box(n, Vector3(0.1, 0.9, 0.1), Vector3(cos(a) * 1.4, 4.9, sin(a) * 1.4), timber)
	cyl(n, 1.5, 1.5, 0.3, Vector3(0, 4.7, 0), mat("rail", Color("#5a4028")), 8)
	cyl(n, 0.0, 1.85, 1.9, Vector3(0, 6.2, 0), mat("roofblue", Color("#2c3e66")), 8)
	cyl(n, 1.86, 1.86, 0.12, Vector3(0, 5.27, 0), mat("roofedge", Color("#c9a868"), 0.4), 8)
	cyl(n, 0.03, 0.03, 1.2, Vector3(0, 7.6, 0), mat("pole", Color("#3a2a1c")), 4)
	box(n, Vector3(0.7, 0.4, 0.03), Vector3(0.36, 7.95, 0), mat("banner", Color("#2f56a8")))
	# an archer on the platform
	var l := OmniLight3D.new()
	l.light_color = Color("#ffa850")
	l.light_energy = 1.6
	l.omni_range = 7.0
	l.position = Vector3(0, 4.8, 0)
	n.add_child(l)
	box(n, Vector3(0.18, 0.22, 0.18), Vector3(1.1, 4.95, 0.3), mat("lampglass", Color("#ffcf80"), 0.4, Color("#ff9a30"), 2.5))


## Wall pieces are built in tile units (1 = one tile): a post on every wall tile,
## plus an arm reaching toward each neighbouring wall tile (+X, rotated per side).
func palisade_post() -> void:
	var n := node_at(Vector3.ZERO)
	box(n, Vector3(0.7, 0.08, 0.7), Vector3(0, 0.02, 0), mat("berm", Color("#4f3c28")))
	cyl(n, 0.11, 0.12, 1.15, Vector3(0, 0.57, 0), mat("palisade", Color("#5a4028")), 6)
	cyl(n, 0.0, 0.11, 0.25, Vector3(0, 1.27, 0), mat("stakeTip", Color("#7a6248")), 6)


func palisade_arm() -> void:
	var n := node_at(Vector3.ZERO)
	box(n, Vector3(0.5, 0.08, 0.6), Vector3(0.25, 0.02, 0), mat("berm", Color("#4f3c28")))
	for k in 2:
		var x := 0.2 + k * 0.22
		var h := 1.0 + rng.randf() * 0.18
		var mm := mat("palisade2", Color("#4c3520")) if k == 0 else mat("palisade", Color("#5a4028"))
		cyl(n, 0.1, 0.11, h, Vector3(x, h * 0.5, 0), mm, 6)
		cyl(n, 0.0, 0.1, 0.22, Vector3(x, h + 0.11, 0), mat("stakeTip", Color("#7a6248")), 6)
	for y in [0.35, 0.8]:
		box(n, Vector3(0.5, 0.07, 0.06), Vector3(0.25, y, -0.12), mat("timber", Color("#4a3322")))


func stonewall_post() -> void:
	var n := node_at(Vector3.ZERO)
	box(n, Vector3(0.62, 1.2, 0.62), Vector3(0, 0.6, 0), mat("stone3", Color("#6e695f")))
	box(n, Vector3(0.7, 0.12, 0.7), Vector3(0, 1.22, 0), mat("stone2", Color("#8a8478")))


func stonewall_arm() -> void:
	var n := node_at(Vector3.ZERO)
	box(n, Vector3(0.5, 0.95, 0.46), Vector3(0.25, 0.47, 0), mat("stone2", Color("#8a8478")))
	box(n, Vector3(0.5, 0.06, 0.5), Vector3(0.25, 0.95, 0), mat("stone3", Color("#6e695f")))
	box(n, Vector3(0.18, 0.2, 0.46), Vector3(0.36, 1.08, 0), mat("stone2", Color("#8a8478")))
	box(n, Vector3(0.48, 0.03, 0.01), Vector3(0.25, 0.4, 0.235), mat("stone3", Color("#6e695f")))

func soldier(pos: Vector3, rot: float, kind: String) -> void:
	var n := node_at(pos, rot)
	var team := mat("team", Color("#2f56a8"))
	var team_d := mat("teamd", Color("#1f3a78"))
	var steel := mat("steel", Color("#9aa0a8"), 0.3)
	var dsteel := mat("dsteel", Color("#5c6168"), 0.35)
	var gold := mat("gold", Color("#c9a868"), 0.3)
	var skin := mat("skin", Color("#c99a78"))
	var leather := mat("leather", Color("#5a4a30"))
	var s := 1.0
	var armor := steel
	if kind == "paladin":
		s = 1.28
		armor = mat("palarmor", Color("#a9a597"), 0.3)
	elif kind == "warden":
		s = 1.42
		armor = mat("wardarmor", Color("#b8873a"), 0.25)
		team = mat("wardteam", Color("#8e2a22"))
		team_d = mat("wardteamd", Color("#5e1a16"))
	n.scale = Vector3.ONE * s
	# legs, boots, belt
	for x in [-0.13, 0.13]:
		var lc := 1 if x < 0 else 2
		limb(cyl(n, 0.1, 0.085, 0.44, Vector3(x, 0.3, 0), mat("leg", Color("#3a3028")), 8), lc, 0.52)
		var bt := cyl(n, 0.1, 0.11, 0.16, Vector3(x, 0.08, 0.02), mat("boot", Color("#2a201a")), 8)
		bt.scale = Vector3(1, 1, 1.3)
		limb(bt, lc, 0.52)
	if kind == "mage":
		cyl(n, 0.24, 0.42, 1.0, Vector3(0, 0.5, 0), mat("robe", Color("#4a3a7a")), 8)
		cyl(n, 0.3, 0.3, 0.06, Vector3(0, 0.95, 0), gold, 8)
		box(n, Vector3(0.48, 0.42, 0.32), Vector3(0, 1.12, 0), mat("robe", Color("#4a3a7a")))
	else:
		var torso := cyl(n, 0.28, 0.23, 0.6, Vector3(0, 0.79, 0), armor if kind != "archer" else leather, 10)
		torso.scale = Vector3(1, 1, 0.68)
		box(n, Vector3(0.56, 0.1, 0.38), Vector3(0, 0.52, 0), mat("belt", Color("#2a1e14")))
		box(n, Vector3(0.12, 0.1, 0.04), Vector3(0, 0.52, 0.2), gold)
		box(n, Vector3(0.4, 0.4, 0.04), Vector3(0, 0.78, 0.17), team)  # tabard
	# cape
	var cape := box(n, Vector3(0.5, 0.85, 0.05), Vector3(0, 0.66, -0.22), team_d if kind != "archer" else mat("greencape", Color("#3e5230")), Vector3(-12, 0, 0))
	if kind == "mage":
		cape.material_override = mat("purplecape", Color("#3a2a62"))
	# shoulders and arms
	for x in [-0.33, 0.33]:
		if kind == "swordsman" or kind == "paladin" or kind == "warden":
			sphere(n, 0.17, Vector3(x, 1.02, 0), dsteel if kind == "swordsman" else armor, Vector3(1.1, 0.8, 1.1))
			if kind != "swordsman":
				sphere(n, 0.08, Vector3(x * 1.05, 1.12, 0), gold)
		var ac := 3 if x < 0 else 4
		limb(cyl(n, 0.075, 0.065, 0.5, Vector3(x, 0.76, 0.02), skin if kind == "archer" else armor, 8), ac, 1.0)
		limb(sphere(n, 0.07, Vector3(x, 0.5, 0.04), skin if kind != "mage" else mat("robe", Color("#4a3a7a"))), ac, 1.0)   # hands
	sphere(n, 0.19, Vector3(0, 1.3, 0), skin)
	box(n, Vector3(0.1, 0.1, 0.1), Vector3(0, 1.12, 0), skin)   # neck
	match kind:
		"swordsman":
			sphere(n, 0.215, Vector3(0, 1.36, 0), steel, Vector3(1, 0.85, 1))
			box(n, Vector3(0.36, 0.05, 0.05), Vector3(0, 1.3, 0.17), dsteel)  # visor
			# kite shield
			limb(box(n, Vector3(0.06, 0.62, 0.44), Vector3(-0.42, 0.78, 0.12), team), 3, 1.0)
			limb(box(n, Vector3(0.07, 0.64, 0.08), Vector3(-0.43, 0.78, 0.12), gold), 3, 1.0)
			limb(box(n, Vector3(0.07, 0.08, 0.46), Vector3(-0.43, 0.85, 0.12), gold), 3, 1.0)
			# sword
			var sw := Node3D.new()
			sw.position = Vector3(0.36, 0.55, 0.15)
			sw.rotation_degrees = Vector3(55, 0, 0)
			n.add_child(sw)
			limb(sw, 4, 1.0)
			box(sw, Vector3(0.06, 0.7, 0.02), Vector3(0, 0.45, 0), steel)
			box(sw, Vector3(0.24, 0.05, 0.05), Vector3(0, 0.1, 0), gold)
			box(sw, Vector3(0.05, 0.15, 0.05), Vector3(0, 0.0, 0), leather)
		"paladin":
			sphere(n, 0.225, Vector3(0, 1.36, 0), armor, Vector3(1, 0.95, 1))
			box(n, Vector3(0.05, 0.22, 0.32), Vector3(0, 1.6, -0.02), mat("plume", Color("#a8302a")))
			# tower shield with sun emblem
			box(n, Vector3(0.08, 0.85, 0.55), Vector3(-0.44, 0.72, 0.14), team)
			cyl(n, 0.12, 0.12, 0.04, Vector3(-0.49, 0.78, 0.14), gold, 10).rotation_degrees = Vector3(0, 0, 90)
			box(n, Vector3(0.09, 0.87, 0.04), Vector3(-0.44, 0.72, 0.42), gold)
			box(n, Vector3(0.09, 0.87, 0.04), Vector3(-0.44, 0.72, -0.14), gold)
			# warhammer
			cyl(n, 0.03, 0.03, 0.95, Vector3(0.38, 0.85, 0.2), leather, 5)
			box(n, Vector3(0.28, 0.16, 0.16), Vector3(0.38, 1.3, 0.2), gold)
			var aura := OmniLight3D.new()
			aura.light_color = Color("#ffe0a0")
			aura.light_energy = 0.4
			aura.omni_range = 1.6
			aura.position = Vector3(0, 1.0, 0.4)
			n.add_child(aura)
		"warden":
			# open-faced crowned helm with an ember in the brow, and a burning greatsword
			sphere(n, 0.215, Vector3(0, 1.4, -0.06), armor, Vector3(1, 0.85, 0.95))
			box(n, Vector3(0.05, 0.14, 0.05), Vector3(0, 1.3, 0.18), armor)   # nose guard
			for k in 5:
				var a := -0.9 + k * 0.45
				cyl(n, 0.0, 0.045, 0.2, Vector3(sin(a) * 0.2, 1.58, cos(a) * 0.2 - 0.02), gold, 4)
			var ember := mat("ember", Color("#ffb050"), 0.3, Color("#ff7a20"), 5.0)
			sphere(n, 0.055, Vector3(0, 1.47, 0.15), ember)
			var gs := Node3D.new()
			gs.position = Vector3(0.38, 0.6, 0.18)
			gs.rotation_degrees = Vector3(40, 0, 0)
			n.add_child(gs)
			limb(gs, 4, 1.0)
			box(gs, Vector3(0.09, 1.0, 0.03), Vector3(0, 0.62, 0), ember)
			box(gs, Vector3(0.34, 0.06, 0.06), Vector3(0, 0.1, 0), gold)
			box(gs, Vector3(0.06, 0.22, 0.06), Vector3(0, -0.04, 0), leather)
			var fl := OmniLight3D.new()
			fl.light_color = Color("#ff8a30")
			fl.light_energy = 1.2
			fl.omni_range = 2.8
			fl.position = Vector3(0.38, 1.2, 0.5)
			n.add_child(fl)
		"archer":
			sphere(n, 0.23, Vector3(0, 1.38, -0.03), mat("hood", Color("#3e5230")), Vector3(1, 0.95, 1.15))
			var bow := Node3D.new()
			bow.position = Vector3(-0.34, 0.9, 0.18)
			n.add_child(bow)
			limb(bow, 3, 1.0)
			for k in 3:
				box(bow, Vector3(0.05, 0.42, 0.05), Vector3(0, (k - 1) * 0.36, -absf(k - 1) * 0.1), mat("bark", Color("#3d2a1c")), Vector3((k - 1) * -28, 0, 0))
			box(bow, Vector3(0.01, 1.05, 0.01), Vector3(0, 0, -0.17), mat("string", Color("#d8d0c0")))
			# quiver
			cyl(n, 0.1, 0.09, 0.55, Vector3(0.12, 0.9, -0.24), leather, 6).rotation_degrees = Vector3(-15, 0, -20)
			for k in 4:
				box(n, Vector3(0.02, 0.18, 0.02), Vector3(0.16 + k * 0.03, 1.22, -0.3), mat("fletch", Color("#d8d0c0")), Vector3(-15, 0, -20))
		"mage":
			cyl(n, 0.36, 0.36, 0.04, Vector3(0, 1.46, 0), mat("robe", Color("#4a3a7a")), 10)
			var hat := cyl(n, 0.0, 0.22, 0.6, Vector3(0.03, 1.75, -0.04), mat("robe", Color("#4a3a7a")), 8)
			hat.rotation_degrees = Vector3(-14, 0, 8)
			sphere(n, 0.1, Vector3(0, 1.22, 0.14), mat("beard", Color("#cfc8b8")), Vector3(1, 1.6, 0.8))
			cyl(n, 0.03, 0.035, 1.6, Vector3(0.36, 0.8, 0.05), mat("bark", Color("#3d2a1c")), 5)
			sphere(n, 0.12, Vector3(0.36, 1.66, 0.05), mat("orb", Color("#ffcf6a"), 0.2, Color("#ff7a20"), 4.0))
			var ol := OmniLight3D.new()
			ol.light_color = Color("#ff8a30")
			ol.light_energy = 0.8
			ol.omni_range = 2.5
			ol.position = Vector3(0.36, 1.7, 0.05)
			n.add_child(ol)


const HUSK_PARTS := [
	# mesh kind, size, offset, material key
	["box", Vector3(0.45, 0.62, 0.3), Vector3(0, 0.78, 0), "husk"],
	["box", Vector3(0.5, 0.2, 0.34), Vector3(0, 1.08, -0.04), "huskd"],      # hunched shoulders
	["sph", 0.19, Vector3(0, 1.22, 0.16), "huskh"],
	["box", Vector3(0.14, 0.48, 0.14), Vector3(-0.12, 0.24, 0), "huskl", 1, 0.48],
	["box", Vector3(0.14, 0.48, 0.14), Vector3(0.12, 0.24, 0), "huskl", 2, 0.48],
	["box", Vector3(0.1, 0.65, 0.1), Vector3(-0.29, 0.8, 0.06), "husk", 3, 1.1],     # long reaching arms
	["box", Vector3(0.1, 0.65, 0.1), Vector3(0.29, 0.8, 0.06), "husk", 4, 1.1],
	["sph", 0.095, Vector3(-0.27, 1.1, 0.06), "huskd", 3, 1.1],                     # shoulder joints
	["sph", 0.095, Vector3(0.27, 1.1, 0.06), "huskd", 4, 1.1],
	["box", Vector3(0.36, 0.3, 0.06), Vector3(0, 0.62, 0.16), "rags"],
	["sph", 0.045, Vector3(-0.07, 1.24, 0.33), "eye"],
	["sph", 0.045, Vector3(0.07, 1.24, 0.33), "eye"],
]


func _mk_box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


func _mk_sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2
	s.radial_segments = 6
	s.rings = 4
	return s


func hearth(pos: Vector3) -> void:
	var n := node_at(pos, 20)
	var st := mat("stone2", Color("#8a8478"))
	cyl(n, 3.2, 3.5, 0.6, Vector3(0, 0.3, 0), st, 10)
	cyl(n, 2.4, 2.8, 2.4, Vector3(0, 1.8, 0), st, 10)
	cyl(n, 2.7, 2.5, 0.4, Vector3(0, 3.1, 0), mat("stone3", Color("#6e695f")), 10)
	for i in 10:
		var a := TAU * i / 10.0
		box(n, Vector3(0.6, 0.6, 0.6), Vector3(cos(a) * 2.5, 3.5, sin(a) * 2.5), st, Vector3(0, -rad_to_deg(a), 0))
	cyl(n, 1.3, 1.5, 0.5, Vector3(0, 3.5, 0), mat("coal", Color("#2a1a12")), 10)
	sphere(n, 0.6, Vector3(0, 3.9, 0), mat("fire", Color("#ffb04a"), 1.0, Color("#ff6a10"), 2.5), Vector3(1, 1.4, 1))
	var l := OmniLight3D.new()
	l.light_color = Color("#ff9a40")
	l.light_energy = 4.0
	l.omni_range = 16.0
	l.position = Vector3(0, 5.0, 0)
	n.add_child(l)
	# banners
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		var b := Vector3(cos(a) * 3.3, 0, sin(a) * 3.3)
		cyl(n, 0.07, 0.07, 4.2, b + Vector3(0, 2.1, 0), mat("pole", Color("#3a2a1c")), 5)
		box(n, Vector3(0.9, 1.4, 0.05), b + Vector3(0, 3.3, 0) + Vector3(cos(a), 0, sin(a)) * 0.0, mat("banner", Color("#2f56a8")), Vector3(0, -rad_to_deg(a) + 90, 0))


func manawell(pos: Vector3) -> void:
	var n := node_at(pos)
	var st := mat("stone3", Color("#6e695f"))
	cyl(n, 1.6, 1.8, 0.7, Vector3(0, 0.35, 0), st, 10)
	cyl(n, 1.3, 1.3, 0.1, Vector3(0, 0.66, 0), mat("mana", Color("#b89cff"), 0.2, Color("#7a4cff"), 1.3), 10)
	for i in 4:
		var a := TAU * i / 4.0
		box(n, Vector3(0.35, 2.4, 0.35), Vector3(cos(a) * 1.9, 1.2, sin(a) * 1.9), st, Vector3(0, 0, 6))
	var l := OmniLight3D.new()
	l.light_color = Color("#8a60ff")
	l.light_energy = 2.0
	l.omni_range = 6.0
	l.position = Vector3(0, 1.5, 0)
	n.add_child(l)


func farm(pos: Vector3, rot: float) -> void:
	var n := node_at(pos, rot)
	for i in 6:
		box(n, Vector3(5.0, 0.25, 0.55), Vector3(0, 0.1, -1.6 + i * 0.65), mat("crop" + str(i % 2), [Color("#b39a45"), Color("#8f8a3a")][i % 2]))
	box(n, Vector3(5.4, 0.08, 4.4), Vector3(0, 0.02, 0), mat("soil", Color("#4f3a26")))


## kind 0-2: pines in three greens, 3-4: broadleaf, 5: blighted dead tree.
func tree_kind(kind: int) -> void:
	var n := node_at(Vector3.ZERO)
	var bark := mat("bark", Color("#3d2a1c"))
	if kind == 5:
		var dm := mat("deadwood", Color("#4a4038"))
		cyl(n, 0.08, 0.2, 2.6, Vector3(0, 1.3, 0), dm, 5)
		for k in 3:
			var b := box(n, Vector3(0.08, 1.1, 0.08), Vector3(0, 1.6 + k * 0.4, 0), dm, Vector3(rng.randf_range(35, 60), k * 120 + rng.randf() * 40, 0))
			b.translate_object_local(Vector3(0, 0.5, 0))
		return
	# trunk with a root flare
	cyl(n, 0.11, 0.2, 1.1, Vector3(0, 0.55, 0), bark, 7)
	for k in 4:
		var ra := TAU * k / 4.0 + rng.randf() * 0.6
		box(n, Vector3(0.34, 0.1, 0.1), Vector3(cos(ra) * 0.17, 0.05, sin(ra) * 0.17), bark, Vector3(0, -rad_to_deg(ra), rng.randf_range(-12, -4)))
	if kind >= 3:   # broadleaf: forked trunk, a dome of leaf clumps in two shades
		var lc: Color = [Color("#4a5a2a"), Color("#3f522a")][kind - 3]
		var lm := mat("leaf" + str(lc), lc)
		var lm2 := mat("leafd" + str(lc), lc.darkened(0.22))
		var lm3 := mat("leafl" + str(lc), lc.lightened(0.12))
		cyl(n, 0.09, 0.13, 1.0, Vector3(0, 1.4, 0), bark, 6)
		for k in 2:
			var br := box(n, Vector3(0.08, 0.8, 0.08), Vector3(0, 1.5, 0), bark, Vector3(rng.randf_range(28, 40), k * 180 + rng.randf() * 40, 0))
			br.translate_object_local(Vector3(0, 0.35, 0))
		for k in 9:
			var a2 := TAU * k / 9.0 + rng.randf() * 0.5
			var rr := 0.35 + rng.randf() * 0.45 if k < 7 else 0.1
			var hh := 2.0 + rng.randf() * 0.5 + (0.6 if k >= 7 else 0.0)
			var mm: Material = lm2 if hh < 2.25 else (lm3 if hh > 2.6 else lm)
			sphere(n, rng.randf_range(0.5, 0.78), Vector3(cos(a2) * rr, hh, sin(a2) * rr), mm, Vector3(1, rng.randf_range(0.7, 0.85), 1))
		return
	# conifer: six jittered tiers, darker underneath, lighter toward the tip
	var g: Color = [Color("#2c4a26"), Color("#36552a"), Color("#26402a")][kind]
	var tiers := 6
	for k in tiers:
		var t := float(k) / (tiers - 1)
		var col := g.darkened(0.28 * (1.0 - t)).lightened(0.08 * t)
		var tm := mat("pine%d_%s" % [k, str(g)], col)
		var r := lerpf(1.2, 0.3, t) * rng.randf_range(0.92, 1.06)
		var c := cyl(n, 0.0, r, lerpf(1.25, 0.75, t), Vector3(rng.randf_range(-0.04, 0.04), 1.2 + k * 0.42, rng.randf_range(-0.04, 0.04)), tm, 9)
		c.rotation = Vector3(rng.randf_range(-0.05, 0.05), rng.randf() * TAU, rng.randf_range(-0.05, 0.05))
	cyl(n, 0.0, 0.12, 0.45, Vector3(0, 3.85, 0), mat("pine5_" + str(g), g.lightened(0.08)), 6)


func cleric(pos: Vector3, rot: float) -> void:
	var n := node_at(pos, rot)
	var robe := mat("clrobe", Color("#d8cfb8"))
	var robe_d := mat("clrobed", Color("#a89f88"))
	var gold := mat("gold", Color("#c9a868"), 0.3)
	var skin := mat("skin", Color("#c99a78"))
	for x in [-0.13, 0.13]:
		limb(box(n, Vector3(0.22, 0.14, 0.28), Vector3(x, 0.07, 0.03), mat("boot", Color("#2a201a"))), 1 if x < 0 else 2, 0.5)
	cyl(n, 0.24, 0.42, 1.0, Vector3(0, 0.5, 0), robe, 8)
	cyl(n, 0.3, 0.3, 0.06, Vector3(0, 0.95, 0), gold, 8)
	box(n, Vector3(0.48, 0.42, 0.32), Vector3(0, 1.12, 0), robe)
	box(n, Vector3(0.16, 0.95, 0.04), Vector3(0, 0.6, 0.27), mat("team", Color("#2f56a8")), Vector3(-12, 0, 0))  # blue stole
	box(n, Vector3(0.5, 0.85, 0.05), Vector3(0, 0.66, -0.22), robe_d, Vector3(-12, 0, 0))
	for x in [-0.33, 0.33]:
		box(n, Vector3(0.15, 0.48, 0.17), Vector3(x, 0.85, 0.02), robe)
	sphere(n, 0.19, Vector3(0, 1.3, 0), skin)
	sphere(n, 0.235, Vector3(0, 1.36, -0.04), robe_d, Vector3(1, 0.95, 1.15))  # hood
	# sun pendant
	cyl(n, 0.09, 0.09, 0.03, Vector3(0, 1.08, 0.18), gold, 10).rotation_degrees = Vector3(90, 0, 0)
	# staff topped with a glowing sun disc
	cyl(n, 0.03, 0.035, 1.7, Vector3(0.36, 0.85, 0.05), mat("bark", Color("#3d2a1c")), 5)
	var disc := cyl(n, 0.17, 0.17, 0.04, Vector3(0.36, 1.78, 0.05), gold, 12)
	disc.rotation_degrees = Vector3(90, 0, 0)
	sphere(n, 0.09, Vector3(0.36, 1.78, 0.09), mat("holy", Color("#fff2c0"), 0.2, Color("#ffd870"), 3.5))
	var l := OmniLight3D.new()
	l.light_color = Color("#ffe6a0")
	l.light_energy = 0.9
	l.omni_range = 2.5
	l.position = Vector3(0.36, 1.8, 0.2)
	n.add_child(l)


func gloam(sc: float, lean: float, brute := false) -> void:
	var keys := {
		"husk": mat("husk", Color("#4e5446")), "huskd": mat("huskd", Color("#2e3129")),
		"huskh": mat("huskh", Color("#5c6152")), "huskl": mat("huskl", Color("#2a2a22")),
		"rags": mat("rags", Color("#3a3226")), "eye": mat("eye", Color("#b0ff5a"), 0.5, Color("#7aff2a"), 4.5),
	}
	var face := 0.0
	var b := Basis(Vector3.UP, face).scaled(Vector3.ONE * sc)
	b = Basis(Vector3(cos(face), 0, -sin(face)), lean) * b
	var root := node_at(Vector3.ZERO)
	for part in HUSK_PARTS:
		var mi := MeshInstance3D.new()
		mi.mesh = _mk_box(part[1]) if part[0] == "box" else _mk_sphere(part[1])
		mi.material_override = keys[part[3]]
		var off: Vector3 = part[2]
		if brute and part[3] == "huskd":
			off += Vector3(0, 0.05, 0)
		mi.transform = Transform3D(b, b * off)
		root.add_child(mi)
		if part.size() > 4:   # legs and arms: pivot at hip / shoulder, in the leaned body's space
			var pv: Vector3 = b * Vector3(0, part[5], part[2].z)
			limb(mi, part[4], pv.y, pv.z)
	if brute:
		for k in 3:
			var mi := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.0
			cm.bottom_radius = 0.06
			cm.height = 0.35
			cm.radial_segments = 5
			mi.mesh = cm
			mi.material_override = mat("bone", Color("#cfc6a8"))
			mi.transform = Transform3D(b * Basis(Vector3.RIGHT, -0.5), b * Vector3((k - 1) * 0.16, 1.22, -0.12))
			root.add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color("#9aff5a")
	l.light_energy = 0.5 if sc > 0.8 else 0.12
	l.omni_range = 1.2 * sc
	l.position = b * Vector3(0, 1.24, 0.6)
	root.add_child(l)


## A Bloater: a swollen sack of rot on stumpy legs, studded with glowing boils.
func bloater() -> void:
	var n := node_at(Vector3.ZERO)
	var skin := mat("huskb", Color("#5a6248"))
	var dark := mat("huskd", Color("#2e3129"))
	var boil := mat("boil", Color("#b0ff5a"), 0.4, Color("#7aff2a"), 3.5)
	for x in [-0.18, 0.18]:
		limb(box(n, Vector3(0.18, 0.34, 0.18), Vector3(x, 0.17, 0), mat("huskl", Color("#2a2a22"))), 1 if x < 0 else 2, 0.34)
	sphere(n, 0.55, Vector3(0, 0.78, 0.04), skin, Vector3(1.05, 0.95, 1.0))
	sphere(n, 0.42, Vector3(0, 0.7, 0.2), dark, Vector3(1.0, 0.8, 0.8))     # sagging belly
	sphere(n, 0.17, Vector3(0, 1.38, 0.22), mat("huskh", Color("#5c6152")))
	for k in 9:
		var a := k * 2.4
		var hgt := 0.5 + fmod(k * 0.37, 0.7)
		sphere(n, 0.06 + fmod(k * 0.13, 0.06), Vector3(sin(a) * 0.5, hgt, cos(a) * 0.48), boil)
	for x in [-0.07, 0.07]:
		sphere(n, 0.04, Vector3(x, 1.4, 0.37), mat("eye", Color("#b0ff5a"), 0.5, Color("#7aff2a"), 4.5))
	for x in [-0.5, 0.5]:
		limb(box(n, Vector3(0.09, 0.4, 0.09), Vector3(x, 0.95, 0.12), skin), 3 if x < 0 else 4, 1.1)
	var l := OmniLight3D.new()
	l.light_color = Color("#9aff5a")
	l.light_energy = 0.35
	l.omni_range = 1.4
	l.position = Vector3(0, 0.9, 0.7)
	n.add_child(l)


## A Thornback: a husk grown a ridge of bone spikes and shoulder plates.
func thornback() -> void:
	gloam(1.15, 0.38)
	var n := node_at(Vector3.ZERO)
	var bone := mat("bone", Color("#cfc6a8"))
	var b := Basis(Vector3(1, 0, 0), 0.38).scaled(Vector3.ONE * 1.15)
	for k in 5:
		var c := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.07
		cm.height = 0.34 - k * 0.03
		cm.radial_segments = 5
		c.mesh = cm
		c.material_override = bone
		c.transform = Transform3D(b * Basis(Vector3.RIGHT, -0.7), b * Vector3(0, 1.15 - k * 0.15, -0.18))
		n.add_child(c)
	for x in [-0.3, 0.3]:
		var pl := MeshInstance3D.new()
		pl.mesh = _mk_box(Vector3(0.26, 0.1, 0.34))
		pl.material_override = bone
		pl.transform = Transform3D(b * Basis(Vector3.FORWARD, x * 0.9), b * Vector3(x, 1.18, 0))
		n.add_child(pl)


## A Behemoth: the leader of the final horde, a towering brute crowned with horns and a
## burning green heart showing through its ribs.
func behemoth() -> void:
	gloam(3.4, 0.12, true)
	var n := node_at(Vector3.ZERO)
	var bone := mat("bone", Color("#cfc6a8"))
	var core := mat("core", Color("#c6ff6a"), 0.3, Color("#8aff3a"), 6.0)
	var b := Basis(Vector3(1, 0, 0), 0.12).scaled(Vector3.ONE * 3.4)
	var heart := MeshInstance3D.new()
	heart.mesh = _mk_sphere(0.1)
	heart.material_override = core
	heart.transform = Transform3D(b, b * Vector3(0, 0.85, 0.16))
	n.add_child(heart)
	for k in 4:   # ribs over the heart
		var rib := MeshInstance3D.new()
		rib.mesh = _mk_box(Vector3(0.36, 0.025, 0.04))
		rib.material_override = bone
		rib.transform = Transform3D(b, b * Vector3(0, 0.7 + k * 0.09, 0.17))
		n.add_child(rib)
	for k in 6:   # horn crown
		var a := -1.2 + k * 0.48
		var h := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.04
		cm.height = 0.3 if k == 0 or k == 5 else 0.2
		cm.radial_segments = 5
		h.mesh = cm
		h.material_override = bone
		h.transform = Transform3D(b * Basis(Vector3.FORWARD, a * 0.5) * Basis(Vector3.RIGHT, -0.3), b * Vector3(sin(a) * 0.17, 1.38, 0.12 + cos(a) * 0.06))
		n.add_child(h)
	var l := OmniLight3D.new()
	l.light_color = Color("#9aff5a")
	l.light_energy = 2.0
	l.omni_range = 5.0
	l.position = b * Vector3(0, 0.9, 0.5)
	n.add_child(l)


## A Gloam nest: a heaped mound of dark sludge, ringed with bone spikes, a green glowing maw.
func nest() -> void:
	var n := node_at(Vector3.ZERO)
	var sludge := mat("nest", Color("#2c2f26"), 0.95)
	var sludge2 := mat("nest2", Color("#3d4234"), 0.9)
	var bone := mat("bone", Color("#cfc6a8"))
	var glow := mat("nestglow", Color("#8aff3a"), 0.4, Color("#7aff2a"), 5.0)
	sphere(n, 1.6, Vector3(0, 0.1, 0), sludge, Vector3(1.25, 0.45, 1.1))
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf() * 0.4
		var r := 1.3 + rng.randf() * 0.5
		sphere(n, 0.55 + rng.randf() * 0.3, Vector3(cos(a) * r, 0.05, sin(a) * r), sludge2 if i % 2 else sludge, Vector3(1, 0.6, 1))
	sphere(n, 0.55, Vector3(0, 0.72, 0), glow, Vector3(1, 0.35, 1))
	for i in 11:
		var a := TAU * i / 11.0 + rng.randf() * 0.3
		var r := 1.5 + rng.randf() * 0.5
		var h := 0.9 + rng.randf() * 0.9
		var mi := cyl(n, 0.0, 0.11, h, Vector3(cos(a) * r, h * 0.45, sin(a) * r), bone, 5)
		mi.rotation = Vector3(sin(a) * 0.45, 0, -cos(a) * 0.45)
	for i in 5:   # glowing blisters
		var a := rng.randf() * TAU
		sphere(n, 0.12 + rng.randf() * 0.1, Vector3(cos(a) * 1.0, 0.55, sin(a) * 0.9), glow)
	var l := OmniLight3D.new()
	l.light_color = Color("#9aff5a")
	l.light_energy = 1.4
	l.omni_range = 4.0
	l.position = Vector3(0, 1.3, 0)
	n.add_child(l)


func scarecrow(pos: Vector3) -> void:
	var n := node_at(pos, -20)
	var t := mat("timber", Color("#4a3322"))
	cyl(n, 0.05, 0.05, 1.8, Vector3(0, 0.9, 0), t, 5)
	box(n, Vector3(1.1, 0.07, 0.07), Vector3(0, 1.35, 0), t)
	box(n, Vector3(0.45, 0.55, 0.22), Vector3(0, 1.2, 0), mat("rags", Color("#3a3226")))
	sphere(n, 0.17, Vector3(0, 1.62, 0), mat("hay", Color("#8f7a40")))
	cyl(n, 0.0, 0.3, 0.25, Vector3(0, 1.82, 0), mat("thatch2", Color("#5a4226")), 8)


func woodcutter(pos: Vector3) -> void:
	var n := node_at(pos, 25)
	var timber := mat("timber", Color("#4a3322"))
	var logm := mat("logs", Color("#5e4028"))
	var cut := mat("logend", Color("#b89a6a"))
	box(n, Vector3(1.8, 0.25, 1.5), Vector3(0, 0.12, 0), mat("stone", Color("#6a655c")))
	box(n, Vector3(1.6, 1.1, 1.3), Vector3(0, 0.8, 0), mat("plank", Color("#6a5034")))
	for x in [-0.8, 0.8]:
		for z in [-0.65, 0.65]:
			box(n, Vector3(0.12, 1.2, 0.12), Vector3(x, 0.8, z), timber)
	prism_roof(n, 2.1, 1.8, 0.9, Vector3(0, 1.8, 0), mat("thatch2", Color("#5a4226")), 90)
	shingles(n, 2.1, 1.8, 0.9, Vector3(0, 1.8, 0), mat("shingle", Color("#6a4c30")), mat("shingle2", Color("#58402a")), 90, 5)
	for k in 5:   # plank seams
		box(n, Vector3(0.025, 1.05, 1.34), Vector3(-0.6 + k * 0.3, 0.8, 0), mat("plankseam", Color("#4a3624")))
	door(n, Vector3(0, 0.62, 0.66), 0.45, 0.75)
	window(n, Vector3(0.52, 0.95, 0.66), 0.28, 0.26)
	# saw horse with a log
	for x in [-0.25, 0.25]:
		box(n, Vector3(0.05, 0.55, 0.05), Vector3(0.9 + x, 0.25, -0.95), timber, Vector3(0, 0, 18))
		box(n, Vector3(0.05, 0.55, 0.05), Vector3(0.9 + x, 0.25, -0.95), timber, Vector3(0, 0, -18))
	cyl(n, 0.12, 0.12, 0.9, Vector3(0.9, 0.5, -0.95), logm, 8).rotation_degrees = Vector3(0, 0, 90)
	# log pile
	for row in 3:
		for i in 3 - row:
			var lg := cyl(n, 0.14, 0.14, 1.2, Vector3(-1.25, 0.15 + row * 0.25, -0.35 + i * 0.29 + row * 0.14), logm, 8)
			lg.rotation_degrees = Vector3(0, 0, 90)
	# chopping block with an axe
	cyl(n, 0.28, 0.3, 0.45, Vector3(1.1, 0.22, 0.9), logm, 10)
	cyl(n, 0.27, 0.27, 0.02, Vector3(1.1, 0.46, 0.9), cut, 10)
	var ax := Node3D.new()
	ax.position = Vector3(1.1, 0.47, 0.9)
	ax.rotation_degrees = Vector3(0, 30, -25)
	n.add_child(ax)
	cyl(ax, 0.025, 0.03, 0.7, Vector3(0, 0.3, 0), mat("bark", Color("#3d2a1c")), 5)
	box(ax, Vector3(0.22, 0.14, 0.04), Vector3(0.08, 0.02, 0), mat("steel", Color("#9aa0a8"), 0.3))
	cyl(n, 0.22, 0.26, 0.25, Vector3(-0.9, 0.12, 1.05), logm, 8)  # stump


## A fisher's hut on stilts with drying nets, a rowing boat and a fish rack.
func fisher(pos: Vector3) -> void:
	var n := node_at(pos, -20)
	var timber := mat("timber", Color("#4a3322"))
	var plank := mat("plank", Color("#6a5034"))
	var net := mat("net", Color("#8a8070"))
	box(n, Vector3(1.9, 0.12, 1.6), Vector3(0, 0.45, 0), mat("deck", Color("#7a5a38")))   # deck
	for x in [-0.85, 0.85]:
		for z in [-0.7, 0.7]:
			box(n, Vector3(0.12, 0.6, 0.12), Vector3(x, 0.2, z), timber)
	box(n, Vector3(1.3, 0.9, 1.1), Vector3(-0.2, 0.96, -0.1), plank)
	prism_roof(n, 1.7, 1.5, 0.7, Vector3(-0.2, 1.75, -0.1), mat("thatch", Color("#6e5430")), 90)
	box(n, Vector3(0.4, 0.6, 0.05), Vector3(-0.2, 0.82, 0.46), mat("door", Color("#3a2618")))
	box(n, Vector3(0.26, 0.24, 0.05), Vector3(0.3, 1.05, 0.46), mat("window", Color("#ffb24a"), 0.5, Color("#ff9a30"), 1.5))
	# drying net between two poles
	for z in [-0.6, 0.6]:
		box(n, Vector3(0.06, 1.2, 0.06), Vector3(0.85, 1.05, z), timber)
	box(n, Vector3(0.03, 0.7, 1.15), Vector3(0.85, 1.2, 0), net)
	# fish rack
	box(n, Vector3(0.5, 0.04, 0.04), Vector3(0.55, 1.45, 0.75), timber)
	for k in 3:
		box(n, Vector3(0.06, 0.18, 0.04), Vector3(0.4 + k * 0.15, 1.33, 0.75), mat("fish", Color("#9aa8b0"), 0.4))
	# a small rowing boat pulled up beside it
	var boat := Node3D.new()
	boat.position = Vector3(-0.3, 0.12, 1.25)
	boat.rotation_degrees.y = 75
	n.add_child(boat)
	box(boat, Vector3(1.1, 0.18, 0.42), Vector3(0, 0, 0), mat("boat", Color("#5a3e26")))
	box(boat, Vector3(0.9, 0.06, 0.3), Vector3(0, 0.1, 0), mat("boatin", Color("#3a2818")))
	box(boat, Vector3(0.05, 0.04, 0.9), Vector3(0.1, 0.16, 0), timber, Vector3(0, 20, 0))   # oar
	# a basket of the catch
	cyl(n, 0.18, 0.14, 0.2, Vector3(0.45, 0.6, -0.45), mat("basket", Color("#8a6a3a")), 8)


func quarry(pos: Vector3) -> void:
	var n := node_at(pos, 10)
	var rockm := mat("rock", Color("#6d6a63"))
	var cutm := mat("cutstone", Color("#9a948a"))
	var timber := mat("timber", Color("#4a3322"))
	# rock face
	sphere(n, 1.0, Vector3(-0.5, 0.4, -0.7), rockm, Vector3(1.3, 0.9, 0.9))
	sphere(n, 0.7, Vector3(0.6, 0.3, -0.9), rockm, Vector3(1.1, 0.8, 0.9))
	sphere(n, 0.6, Vector3(-0.4, 0.9, -0.6), mat("moss", Color("#4d5a30")), Vector3(1.2, 0.35, 0.9))
	# cut blocks stacked
	for i in 3:
		box(n, Vector3(0.45, 0.35, 0.45), Vector3(0.8 + (i % 2) * 0.5, 0.18, 0.6 - (i / 2) * 0.5), cutm, Vector3(0, i * 15, 0))
	box(n, Vector3(0.45, 0.35, 0.45), Vector3(1.05, 0.53, 0.55), cutm, Vector3(0, 8, 0))
	# timber hoist
	for a in [0.0, 2.1, 4.2]:
		var leg := cyl(n, 0.04, 0.05, 2.0, Vector3(-0.2 + cos(a) * 0.4, 0.95, 0.4 + sin(a) * 0.4), timber, 5)
		leg.rotation_degrees = Vector3(-sin(a) * 12, 0, cos(a) * 12)
	box(n, Vector3(0.01, 0.8, 0.01), Vector3(-0.2, 1.4, 0.4), mat("string", Color("#d8d0c0")))
	box(n, Vector3(0.3, 0.25, 0.3), Vector3(-0.2, 0.95, 0.4), cutm)
	# cart and pick
	box(n, Vector3(0.7, 0.3, 0.5), Vector3(-1.1, 0.35, 0.8), mat("plank", Color("#6a5034")))
	for z in [0.55, 1.05]:
		cyl(n, 0.18, 0.18, 0.06, Vector3(-1.1, 0.18, z), mat("barrel", Color("#6a4a2c")), 10).rotation_degrees = Vector3(90, 0, 0)
	sphere(n, 0.18, Vector3(-1.1, 0.5, 0.8), rockm, Vector3(1.3, 0.6, 1))


func stone_wall(pos: Vector3) -> void:
	var n := node_at(pos, -18)
	var st := mat("stone2", Color("#8a8478"))
	var st3 := mat("stone3", Color("#6e695f"))
	box(n, Vector3(3.8, 0.3, 1.3), Vector3(0, 0.1, 0), mat("berm", Color("#4f3c28")))
	box(n, Vector3(3.6, 1.6, 0.9), Vector3(0, 0.95, 0), st)
	box(n, Vector3(3.7, 0.15, 1.0), Vector3(0, 1.8, 0), st3)
	for i in 5:
		box(n, Vector3(0.45, 0.45, 0.95), Vector3(-1.6 + i * 0.8, 2.1, 0), st)
	# block courses
	for row in 3:
		for i in 5:
			box(n, Vector3(0.66, 0.04, 0.02), Vector3(-1.5 + i * 0.75 + (row % 2) * 0.35, 0.45 + row * 0.45, 0.46), st3)
	for x in [-1.8, 1.8]:
		box(n, Vector3(0.6, 2.2, 1.05), Vector3(x, 1.1, 0), st3)


func barracks(pos: Vector3) -> void:
	var n := node_at(pos, 20)
	var st := mat("stone", Color("#6a655c"))
	var st2 := mat("stone3", Color("#5a564e"))
	var timber := mat("timber", Color("#4a3322"))
	var team := mat("team", Color("#2f56a8"))
	var gold := mat("gold", Color("#c9a868"), 0.3)
	var roof := mat("roofblue", Color("#2c3e66"))
	var roof2 := mat("roofblue2", Color("#24345a"))
	var steel := mat("steel", Color("#9aa0a8"), 0.3)
	# plinth, stone ground floor, timbered upper floor
	box(n, Vector3(3.6, 0.5, 2.4), Vector3(0, 0.25, 0), st2)
	box(n, Vector3(3.3, 1.0, 2.1), Vector3(0, 1.0, 0), st)
	for x in [-1.65, 1.65]:       # quoins: bigger corner stones
		for k in 3:
			box(n, Vector3(0.22, 0.22, 2.16), Vector3(x, 0.62 + k * 0.3, 0), st2)
	box(n, Vector3(3.45, 0.12, 2.25), Vector3(0, 1.52, 0), timber)   # jetty beam
	box(n, Vector3(3.4, 0.9, 2.2), Vector3(0, 2.0, 0), mat("plaster", Color("#9c8f76")))
	for x in [-1.66, -0.55, 0.55, 1.66]:
		box(n, Vector3(0.14, 0.95, 2.28), Vector3(x, 2.0, 0), timber)
	for x in [-1.1, 1.1]:         # diagonal braces
		for z in [-1.12, 1.12]:
			box(n, Vector3(0.08, 0.95, 0.06), Vector3(x, 2.0, z), timber, Vector3(0, 0, 40 if x < 0 else -40))
	box(n, Vector3(3.5, 0.1, 2.3), Vector3(0, 2.48, 0), timber)
	# shingled roof with gold-trimmed eaves and a little bell turret
	prism_roof(n, 3.9, 2.8, 1.3, Vector3(0, 3.1, 0), roof2, 0)
	shingles(n, 3.9, 2.8, 1.3, Vector3(0, 3.1, 0), roof, roof2, 0, 7)
	box(n, Vector3(3.95, 0.08, 0.1), Vector3(0, 2.48, 1.4), gold)
	box(n, Vector3(3.95, 0.08, 0.1), Vector3(0, 2.48, -1.4), gold)
	box(n, Vector3(0.5, 0.5, 0.5), Vector3(-0.9, 3.95, 0), timber)
	prism_roof(n, 0.7, 0.7, 0.45, Vector3(-0.9, 4.42, 0), roof, 0)
	sphere(n, 0.1, Vector3(-0.9, 3.95, 0.26), gold)
	# gate: big double door with iron bands, banners and torches either side
	door(n, Vector3(0, 0.98, 1.06), 0.9, 1.1)
	box(n, Vector3(1.1, 0.14, 0.12), Vector3(0, 1.6, 1.1), gold)
	for x in [-1.1, 1.1]:
		window(n, Vector3(x, 2.0, 1.12), 0.36, 0.3)
		var ban := box(n, Vector3(0.5, 0.85, 0.04), Vector3(x, 1.0, 1.08), team)   # banners on the wall
		box(n, Vector3(0.56, 0.05, 0.06), Vector3(x, 1.44, 1.09), timber)
		box(n, Vector3(0.16, 0.16, 0.02), Vector3(x, 1.08, 1.11), gold, Vector3(0, 0, 45))   # emblem
		ban.scale = Vector3(1, 1, 1)
		torch(n, Vector3(x * 0.55, 1.35, 1.1))
	for x in [-1.1, 0, 1.1]:     # shields hung along the side
		cyl(n, 0.16, 0.16, 0.04, Vector3(1.71, 2.0, x * 0.7), team, 10).rotation_degrees = Vector3(0, 0, 90)
		cyl(n, 0.05, 0.05, 0.05, Vector3(1.73, 2.0, x * 0.7), gold, 6).rotation_degrees = Vector3(0, 0, 90)
	# flag pole on the turret
	cyl(n, 0.03, 0.03, 1.4, Vector3(-0.9, 5.2, 0), mat("pole", Color("#3a2a1c")), 4)
	box(n, Vector3(0.7, 0.4, 0.03), Vector3(-0.53, 5.65, 0), mat("banner", Color("#2f56a8")))
	# training yard: low fence, weapon rack, dummy, archery butt
	for k in 7:
		var fx := -1.8 + k * 0.6
		cyl(n, 0.04, 0.05, 0.55, Vector3(fx, 0.27, 2.25), timber, 5)
	box(n, Vector3(3.7, 0.06, 0.06), Vector3(0, 0.45, 2.25), timber)
	box(n, Vector3(3.7, 0.06, 0.06), Vector3(0, 0.25, 2.25), timber)
	box(n, Vector3(0.9, 0.08, 0.1), Vector3(-1.2, 0.8, 1.7), timber)
	for x in [-1.62, -0.78]:
		box(n, Vector3(0.08, 0.9, 0.08), Vector3(x, 0.45, 1.7), timber)
	for i2 in 3:
		box(n, Vector3(0.04, 1.1, 0.04), Vector3(-1.5 + i2 * 0.3, 0.55, 1.75), steel, Vector3(8, 0, 0))
		box(n, Vector3(0.14, 0.04, 0.04), Vector3(-1.5 + i2 * 0.3, 0.35, 1.78), gold)
	var d := Node3D.new()
	d.position = Vector3(1.3, 0, 1.75)
	d.rotation_degrees.y = 30
	n.add_child(d)
	cyl(d, 0.05, 0.05, 1.3, Vector3(0, 0.65, 0), timber, 5)
	box(d, Vector3(0.7, 0.08, 0.08), Vector3(0, 1.0, 0), timber)
	cyl(d, 0.2, 0.22, 0.55, Vector3(0, 0.95, 0), mat("hay", Color("#8f7a40")), 8)
	sphere(d, 0.15, Vector3(0, 1.38, 0), mat("hay", Color("#8f7a40")))
	var butt := cyl(n, 0.32, 0.32, 0.18, Vector3(0.35, 0.45, 1.85), mat("hay", Color("#8f7a40")), 12)
	butt.rotation_degrees = Vector3(80, 0, 0)
	cyl(n, 0.2, 0.2, 0.19, Vector3(0.35, 0.45, 1.86), mat("target_ring", Color("#a8302a")), 12).rotation_degrees = Vector3(80, 0, 0)
	cyl(n, 0.08, 0.08, 0.2, Vector3(0.35, 0.45, 1.87), gold, 10).rotation_degrees = Vector3(80, 0, 0)
	barrel(n, Vector3(1.85, 0, -0.6))
	crate(n, Vector3(1.9, 0, 0.3), 0.4)


func sanctum(pos: Vector3) -> void:
	var n := node_at(pos, 15)
	var st := mat("stone2", Color("#8a8478"))
	var st3 := mat("stone3", Color("#6e695f"))
	var violet := mat("violet", Color("#4a3a7a"))
	var gold := mat("gold", Color("#c9a868"), 0.3)
	cyl(n, 2.3, 2.5, 0.5, Vector3(0, 0.25, 0), st3, 8)
	cyl(n, 1.8, 2.0, 1.8, Vector3(0, 1.4, 0), st, 8)
	cyl(n, 2.0, 2.0, 0.15, Vector3(0, 2.35, 0), gold, 8)
	cyl(n, 0.0, 2.1, 1.6, Vector3(0, 3.2, 0), violet, 8)
	# slender spire
	cyl(n, 0.55, 0.7, 2.2, Vector3(0, 4.2, 0), st, 8)
	cyl(n, 0.0, 0.75, 1.4, Vector3(0, 6.0, 0), violet, 8)
	cyl(n, 0.76, 0.76, 0.08, Vector3(0, 5.3, 0), gold, 8)
	var crystal := sphere(n, 0.28, Vector3(0, 7.05, 0), mat("mana", Color("#b89cff"), 0.2, Color("#7a4cff"), 1.3), Vector3(0.7, 1.4, 0.7))
	crystal.rotation_degrees = Vector3(0, 45, 0)
	# arched door and glowing windows
	box(n, Vector3(0.7, 1.1, 0.06), Vector3(0, 0.95, 1.92), mat("door", Color("#3a2618")))
	for a in [-0.9, 0.9]:
		box(n, Vector3(0.22, 0.5, 0.05), Vector3(sin(a) * 1.9, 1.6, cos(a) * 1.9), mat("manawin", Color("#c8b0ff"), 0.3, Color("#8a60ff"), 2.0), Vector3(0, rad_to_deg(a), 0))
	box(n, Vector3(0.18, 0.4, 0.05), Vector3(0, 4.3, 0.62), mat("manawin", Color("#c8b0ff"), 0.3, Color("#8a60ff"), 2.0))
	# standing rune stones
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		box(n, Vector3(0.3, 1.0, 0.18), Vector3(cos(a) * 2.7, 0.5, sin(a) * 2.7), st3, Vector3(0, -rad_to_deg(a), 4))
		box(n, Vector3(0.12, 0.3, 0.2), Vector3(cos(a) * 2.7, 0.65, sin(a) * 2.7), mat("manawin", Color("#c8b0ff"), 0.3, Color("#8a60ff"), 2.0), Vector3(0, -rad_to_deg(a), 4))
	var l := OmniLight3D.new()
	l.light_color = Color("#8a60ff")
	l.light_energy = 1.6
	l.omni_range = 4.0
	l.position = Vector3(0, 7.0, 0.5)
	n.add_child(l)



## The Lorehall: a scholars' hall with a steep slate roof, a domed star-tower and a reading yard.
func lorehall(pos: Vector3) -> void:
	var n := node_at(pos, -15)
	var st := mat("stone", Color("#6a655c"))
	var st2 := mat("stone2", Color("#8a8478"))
	var timber := mat("timber", Color("#4a3322"))
	var slate := mat("slate", Color("#3c4048"))
	var gold := mat("gold", Color("#c9a868"), 0.3)
	var glow := mat("window", Color("#ffb24a"), 0.5, Color("#ff9a30"), 1.5)
	box(n, Vector3(3.4, 0.4, 2.4), Vector3(-0.3, 0.2, 0), st)
	box(n, Vector3(3.0, 1.7, 2.0), Vector3(-0.3, 1.25, 0), mat("plaster", Color("#9c8f76")))
	for x in [-1.75, -0.75, 0.25, 1.15]:
		box(n, Vector3(0.14, 1.75, 2.08), Vector3(x, 1.25, 0), timber)
	prism_roof(n, 3.5, 2.6, 1.9, Vector3(-0.3, 3.05, 0), slate, 0)
	box(n, Vector3(3.55, 0.1, 0.1), Vector3(-0.3, 2.12, 1.32), gold)
	# tall arched windows full of lamplight
	for x in [-1.25, -0.25, 0.7]:
		box(n, Vector3(0.35, 0.8, 0.06), Vector3(x, 1.4, 1.02), glow)
		box(n, Vector3(0.45, 0.08, 0.08), Vector3(x, 1.84, 1.04), st2)
	box(n, Vector3(0.6, 0.95, 0.06), Vector3(-0.3, 0.85, -1.02), mat("door", Color("#3a2618")))
	# domed star-tower with a brass telescope
	cyl(n, 0.75, 0.85, 3.6, Vector3(1.55, 1.8, -0.4), st2, 10)
	cyl(n, 0.9, 0.9, 0.2, Vector3(1.55, 3.65, -0.4), st, 10)
	sphere(n, 0.8, Vector3(1.55, 3.75, -0.4), mat("dome", Color("#2c3e66")), Vector3(1, 0.8, 1))
	var tel := cyl(n, 0.07, 0.12, 1.2, Vector3(1.85, 4.35, -0.1), gold, 8)
	tel.rotation_degrees = Vector3(40, 0, -35)
	box(n, Vector3(0.25, 0.4, 0.06), Vector3(1.55, 2.6, 0.43), glow)
	var l := OmniLight3D.new()
	l.light_color = Color("#ffb060")
	l.light_energy = 1.2
	l.omni_range = 4.0
	l.position = Vector3(-0.3, 1.5, 1.6)
	n.add_child(l)
	# reading yard: lectern with an open book, crates of scrolls, a banner
	cyl(n, 0.06, 0.1, 0.9, Vector3(-1.5, 0.45, 1.75), timber, 6)
	box(n, Vector3(0.5, 0.06, 0.38), Vector3(-1.5, 0.95, 1.75), timber, Vector3(-20, 0, 0))
	box(n, Vector3(0.44, 0.04, 0.32), Vector3(-1.5, 0.99, 1.75), mat("page", Color("#e8dcc0")), Vector3(-20, 0, 0))
	crate(n, Vector3(0.6, 0, 1.6), 0.45)
	for k in 4:
		var sc := cyl(n, 0.05, 0.05, 0.4, Vector3(0.48 + k * 0.08, 0.5, 1.6), mat("page", Color("#e8dcc0")), 6)
		sc.rotation_degrees = Vector3(0, 0, 90)
	cyl(n, 0.03, 0.03, 2.2, Vector3(-2.1, 1.1, 0.9), mat("pole", Color("#3a2a1c")), 4)
	box(n, Vector3(0.05, 0.8, 0.5), Vector3(-2.1, 1.7, 1.17), mat("banner", Color("#2f56a8")))
	box(n, Vector3(0.06, 0.2, 0.2), Vector3(-2.08, 1.8, 1.17), gold)


# ---------------------------------------------------------------- world decorations

func palm(kind: int) -> void:
	var n := node_at(Vector3.ZERO)
	var trunk := mat("palmtrunk", Color("#7a5e3e"))
	var ring := mat("palmring", Color("#5e4630"))
	var lean := 8.0 + kind * 6.0
	var top := Vector3.ZERO
	for k in 6:
		var seg := cyl(n, 0.15 - k * 0.012, 0.18 - k * 0.012, 0.6, Vector3(sin(deg_to_rad(lean)) * k * 0.6 * (0.3 + k * 0.1), 0.3 + k * 0.55, 0), trunk if k % 2 == 0 else ring, 6)
		seg.rotation_degrees.z = -lean * (0.3 + k * 0.12)
		top = seg.position + Vector3(0, 0.35, 0)
	var leaf := mat("palmleaf" + str(kind), [Color("#4f6a2a"), Color("#5c7030")][kind])
	for k in 7:
		var a := TAU * k / 7.0
		var fr := Node3D.new()
		fr.position = top
		fr.rotation = Vector3(0, a, 0)
		n.add_child(fr)
		var b := box(fr, Vector3(0.32, 0.05, 1.5), Vector3(0, -0.2, 0.7), leaf, Vector3(25, 0, 0))
		b.scale = Vector3(1, 1, 1)
	sphere(n, 0.12, top + Vector3(0.1, -0.15, 0.1), mat("coconut", Color("#4a3622")))


func cactus(kind: int) -> void:
	var n := node_at(Vector3.ZERO)
	var g := mat("cactus", Color("#5a7a3c"))
	var g2 := mat("cactusd", Color("#4a6a32"))
	var h := 2.2 + kind * 0.6
	cyl(n, 0.24, 0.28, h, Vector3(0, h / 2, 0), g, 8)
	sphere(n, 0.24, Vector3(0, h, 0), g)
	for side in [-1, 1]:
		var y: float = h * (0.4 + 0.15 * (side + 1))
		box(n, Vector3(0.5, 0.2, 0.2), Vector3(side * 0.35, y, 0), g2)
		cyl(n, 0.13, 0.15, 0.8, Vector3(side * 0.55, y + 0.4, 0), g2, 7)
		sphere(n, 0.13, Vector3(side * 0.55, y + 0.8, 0), g2)
	if kind == 1:
		sphere(n, 0.1, Vector3(0, h + 0.2, 0), mat("cflower", Color("#d0607a")))


func deadbush() -> void:
	var n := node_at(Vector3.ZERO)
	var w := mat("deadwood", Color("#6a5a48"))
	for k in 6:
		var b := box(n, Vector3(0.06, 0.9, 0.06), Vector3(0, 0.3, 0), w, Vector3(rng.randf_range(25, 55), k * 60 + rng.randf() * 20, 0))
		b.translate_object_local(Vector3(0, 0.3, 0))
	sphere(n, 0.3, Vector3(0, 0.1, 0), mat("sandrock", Color("#a8865a")), Vector3(1.2, 0.4, 1))


## Small ground details, built at tile scale (1 unit = 1 tile): flowers, bushes, stumps,
## fallen logs, pebbles and reeds. Kept to a handful of primitives each.
func deco(kind: String) -> void:
	var n := node_at(Vector3.ZERO)
	var stem := mat("stem", Color("#4a6a2a"))
	var bark := mat("bark", Color("#3d2a1c"))
	var wood := mat("cutwood", Color("#b08a5a"))
	match kind:
		"deco_flower0", "deco_flower1", "deco_flower2":
			var cols := [Color("#e8e4d8"), Color("#f0c040"), Color("#a070d0")]
			var pet := mat("petal" + kind.right(1), cols[int(kind.right(1))], 0.6)
			for k in 5:   # a little clump
				var p := Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
				var h := rng.randf_range(0.12, 0.2)
				box(n, Vector3(0.018, h, 0.018), p + Vector3(0, h / 2, 0), stem)
				sphere(n, 0.05, p + Vector3(0, h, 0), pet, Vector3(1, 0.55, 1))
		"deco_bush":
			# a low, ragged shrub: several faceted leaf lumps of two greens around a few twigs
			var leaf := mat("bushleaf", Color("#34502a"))
			var leaf2 := mat("bushleaf2", Color("#465f2c"))
			for k in 3:
				var a := k * TAU / 3.0 + rng.randf()
				box(n, Vector3(0.015, 0.2, 0.015), Vector3(cos(a) * 0.06, 0.1, sin(a) * 0.06), bark, Vector3(cos(a) * 25, 0, sin(a) * 25))
			for k in 6:
				var a := rng.randf() * TAU
				var d := rng.randf_range(0.0, 0.16)
				var r := rng.randf_range(0.09, 0.15)
				var lm := MeshInstance3D.new()
				lm.mesh = _facet_mesh(r, Vector3(1.1, 0.8, 1.0), Vector3(rng.randf() * 40, k, rng.randf() * 40), 1.0)
				lm.material_override = leaf if k % 2 == 0 else leaf2
				lm.position = Vector3(cos(a) * d, r * 0.8 + rng.randf_range(0.0, 0.08), sin(a) * d)
				n.add_child(lm)
			if rng.randf() < 0.5:   # berries
				for k in 4:
					sphere(n, 0.022, Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.12, 0.24), rng.randf_range(0.05, 0.18)), mat("berry", Color("#a02a2a"), 0.4))
		"deco_stump":
			cyl(n, 0.1, 0.12, 0.14, Vector3(0, 0.07, 0), bark, 7)
			cyl(n, 0.095, 0.095, 0.01, Vector3(0, 0.145, 0), wood, 7)
			for k in 3:   # roots
				var a := k * TAU / 3.0 + 0.4
				box(n, Vector3(0.16, 0.04, 0.05), Vector3(cos(a) * 0.12, 0.02, sin(a) * 0.12), bark, Vector3(0, -rad_to_deg(a), 0))
		"deco_log":
			var lg := cyl(n, 0.07, 0.08, 0.7, Vector3(0, 0.07, 0), bark, 7)
			lg.rotation_degrees = Vector3(0, 0, 90)
			var e1 := cyl(n, 0.068, 0.068, 0.01, Vector3(0.355, 0.07, 0), wood, 7)
			e1.rotation_degrees = Vector3(0, 0, 90)
			box(n, Vector3(0.05, 0.12, 0.04), Vector3(-0.1, 0.16, 0.02), bark, Vector3(0, 0, -30))   # broken branch
			sphere(n, 0.05, Vector3(0.12, 0.13, 0.03), mat("moss", Color("#4d5a30")), Vector3(1.4, 0.5, 1))
		"deco_pebbles":
			var pm := mat("pebble", Color("#7a766c"))
			var pm2 := mat("pebble2", Color("#5e5a52"))
			for k in rng.randi_range(3, 5):
				sphere(n, rng.randf_range(0.045, 0.1), Vector3(rng.randf_range(-0.25, 0.25), 0.01, rng.randf_range(-0.25, 0.25)), pm if k % 2 else pm2, Vector3(1.3, 0.55, 1))
		"deco_reeds":
			var reed := mat("reed", Color("#6a7a3a"))
			var cat := mat("cattail", Color("#5a3a22"))
			for k in 7:
				var p := Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
				var h := rng.randf_range(0.25, 0.45)
				box(n, Vector3(0.015, h, 0.015), p + Vector3(0, h / 2, 0), reed, Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-12, 12)))
				if k % 3 == 0:
					cyl(n, 0.022, 0.022, 0.08, p + Vector3(0, h, 0), cat, 5)
		"deco_bones":   # bleached remains in the wilds (desert and cave)
			var bone := mat("bone", Color("#cfc6a8"))
			box(n, Vector3(0.3, 0.03, 0.03), Vector3(0, 0.02, 0), bone, Vector3(0, 30, 0))
			box(n, Vector3(0.22, 0.03, 0.03), Vector3(0.05, 0.02, 0.08), bone, Vector3(0, -50, 0))
			sphere(n, 0.06, Vector3(-0.14, 0.04, -0.06), bone, Vector3(1, 0.8, 1.2))


func mesa(kind: int) -> void:
	var n := node_at(Vector3.ZERO)
	var a := mat("mesa_a", Color("#a8603a"))
	var b := mat("mesa_b", Color("#c07a4a"))
	var c := mat("mesa_c", Color("#8a4a2e"))
	var h := 1.2 + kind * 0.5
	cyl(n, 0.9, 1.2, h * 0.5, Vector3(0, h * 0.25, 0), c, 7)
	cyl(n, 0.8, 0.9, h * 0.3, Vector3(0, h * 0.65, 0), b, 7)
	cyl(n, 0.7, 0.8, h * 0.2, Vector3(0, h * 0.9, 0), a, 7)
	sphere(n, 0.35, Vector3(1.0, 0.15, 0.3), c, Vector3(1.2, 0.6, 1))


func shroom(kind: int) -> void:
	var n := node_at(Vector3.ZERO)
	var stem := mat("shstem", Color("#cfc4a8"))
	var cap: Material = [mat("shcap0", Color("#5a3a7a"), 0.6, Color("#8a5aff"), 0.6), mat("shcap1", Color("#2e6a6a"), 0.6, Color("#3affd0"), 0.6)][kind]
	var h := 2.0 + kind * 0.7
	cyl(n, 0.16, 0.26, h, Vector3(0, h / 2, 0), stem, 7)
	sphere(n, 1.0, Vector3(0, h, 0), cap, Vector3(1.1, 0.45, 1.1))
	for k in 5:
		var a := TAU * k / 5.0
		sphere(n, 0.09, Vector3(cos(a) * 0.6, h + 0.25, sin(a) * 0.6), mat("shspot", Color("#e8e0ff"), 0.5, Color("#c0b0ff"), 1.5))
	cyl(n, 0.1, 0.14, 0.7, Vector3(0.5, 0.35, 0.3), stem, 6)
	sphere(n, 0.35, Vector3(0.5, 0.72, 0.3), cap, Vector3(1.1, 0.5, 1.1))


func crystal() -> void:
	var n := node_at(Vector3.ZERO)
	var m := mat("crystal", Color("#8ab8ff"), 0.15, Color("#4a8aff"), 1.8)
	for k in 5:
		var a := TAU * k / 5.0
		var c := cyl(n, 0.0, 0.18 + k * 0.03, 1.2 + k * 0.35, Vector3(cos(a) * 0.25, 0.5 + k * 0.15, sin(a) * 0.25), m, 5)
		c.rotation_degrees = Vector3(cos(a) * 18, 0, sin(a) * 18)
	sphere(n, 0.4, Vector3(0, 0.1, 0), mat("cavestone", Color("#3e3c44")), Vector3(1.3, 0.5, 1.1))
	var l := OmniLight3D.new()
	l.light_color = Color("#6aa0ff")
	l.light_energy = 0.8
	l.omni_range = 3.0
	l.position = Vector3(0, 1.2, 0)
	n.add_child(l)


func stalag(kind: int) -> void:
	var n := node_at(Vector3.ZERO)
	var m := mat("cavestone", Color("#3e3c44"))
	var m2 := mat("cavestone2", Color("#55525a"))
	var h := 2.5 + kind * 1.2
	cyl(n, 0.0, 0.9, h, Vector3(0, h / 2, 0), m, 7)
	cyl(n, 0.0, 0.45, h * 0.6, Vector3(0.6, h * 0.3, 0.2), m2, 6)
	cyl(n, 0.0, 0.35, h * 0.4, Vector3(-0.4, h * 0.2, -0.4), m2, 6)


func willow(kind: int) -> void:
	var n := node_at(Vector3.ZERO)
	var bark := mat("bark", Color("#3d2a1c"))
	cyl(n, 0.12, 0.26, 1.7, Vector3(0, 0.85, 0), bark, 6)
	for k in 3:   # a few heavy limbs fanning out
		var a := TAU * k / 3.0 + kind
		box(n, Vector3(0.08, 0.9, 0.08), Vector3(cos(a) * 0.3, 1.8, sin(a) * 0.3), bark, Vector3(sin(a) * 35, 0, -cos(a) * 35))
	var lm := mat("willow" + str(kind), [Color("#3e5a2a"), Color("#4a6230")][kind])
	var lm2 := mat("willow_d", Color("#33482a"))
	# a lumpy, faceted crown instead of one round ball
	for k in 7:
		var a := TAU * k / 7.0 + rng.randf() * 0.5
		var d := 0.0 if k == 0 else rng.randf_range(0.55, 0.85)
		var lump := MeshInstance3D.new()
		lump.mesh = _facet_mesh(rng.randf_range(0.5, 0.7), Vector3(1.1, 0.65, 1.1), Vector3(rng.randf() * 40, k, kind * 9.0), 1.0)
		lump.material_override = lm if k % 2 == 0 else lm2
		lump.position = Vector3(cos(a) * d, 2.3 + (0.25 if k == 0 else rng.randf_range(-0.15, 0.1)), sin(a) * d)
		n.add_child(lump)
	for k in 22:   # hanging strands of leaves, of uneven length, all round the crown
		var a := TAU * k / 22.0 + rng.randf() * 0.2
		var ln := rng.randf_range(0.8, 1.5)
		var r := rng.randf_range(0.95, 1.2)
		box(n, Vector3(0.14, ln, 0.05), Vector3(cos(a) * r, 2.15 - ln / 2.0, sin(a) * r), lm if k % 3 else lm2, Vector3(rng.randf_range(-6, 6), -rad_to_deg(a) + 90, 0))


# ---------------------------------------------------------------- baking

## World size of each kind: buildings fit their footprint, units are small next to them.
const SCALE := {
	"hearth": 0.5, "cottage": 0.62, "farm": 0.42, "woodcut": 0.36, "fisher": 0.4, "quarry": 0.38, "warehouse": 0.5, "manawell": 0.45,
	"lantern": 0.6, "tower": 0.4, "barracks": 0.5, "sanctum": 0.36, "lorehall": 0.48,
	"swordsman": 0.6, "paladin": 0.6, "vanguard": 0.6, "arbalester": 0.6, "archer": 0.6, "mage": 0.6, "cleric": 0.6, "warden": 0.6,
	"husk": 0.55, "skitter": 0.55, "brute": 0.55, "nest": 0.62, "bloater": 0.55, "thornback": 0.55, "behemoth": 0.55,
}


func _build(kind: String) -> void:
	match kind:
		"swordsman", "paladin", "archer", "mage", "warden", "vanguard", "arbalester":
			soldier(Vector3.ZERO, 0, kind)
		"cleric": cleric(Vector3.ZERO, 0)
		"husk": gloam(1.0, 0.28)
		"skitter": gloam(0.62, 0.9)
		"brute": gloam(2.1, 0.15, true)
		"bloater": bloater()
		"thornback": thornback()
		"behemoth": behemoth()
		"nest": nest()
		"hearth": hearth(Vector3.ZERO)
		"cottage": cottage(Vector3.ZERO, 0)
		"farm":
			farm(Vector3.ZERO, 0)
			scarecrow(Vector3(1.6, 0, 1.4))
		"woodcut": woodcutter(Vector3.ZERO)
		"quarry": quarry(Vector3.ZERO)
		"fisher": fisher(Vector3.ZERO)
		"manawell": manawell(Vector3.ZERO)
		"lantern":
			var n := node_at(Vector3.ZERO)
			for i in 5:
				var a := TAU * i / 5.0
				sphere(n, 0.16, Vector3(cos(a) * 0.22, 0.05, sin(a) * 0.22), mat("rock", Color("#6d6a63")), Vector3(1, 0.6, 1))
			lamp_post(Vector3(-0.2, 0, 0))
		"tower": tower(Vector3.ZERO)
		"barracks": barracks(Vector3.ZERO)
		"sanctum": sanctum(Vector3.ZERO)
		"lorehall": lorehall(Vector3.ZERO)
		"palisade_post": palisade_post()
		"palisade_arm": palisade_arm()
		"stonewall_post": stonewall_post()
		"stonewall_arm": stonewall_arm()
		"deadbush": deadbush()
		"crystal": crystal()
		_:
			if kind.begins_with("palm"):
				palm(int(kind.substr(4)))
			elif kind.begins_with("cactus"):
				cactus(int(kind.substr(6)))
			elif kind.begins_with("mesa"):
				mesa(int(kind.substr(4)))
			elif kind.begins_with("shroom"):
				shroom(int(kind.substr(6)))
			elif kind.begins_with("stalag"):
				stalag(int(kind.substr(6)))
			elif kind.begins_with("willow"):
				willow(int(kind.substr(6)))
			elif kind.begins_with("tree"):
				tree_kind(int(kind.substr(4)))
			elif kind.begins_with("deco_"):
				deco(kind)
			elif kind.begins_with("rock"):
				rock(Vector3.ZERO, 0.8 + int(kind.substr(4)) * 0.35)


## Returns {"mesh", "lights", "smoke"} for a kind, built once and cached.
func get_baked(kind: String) -> Dictionary:
	if baked.has(kind):
		return baked[kind]
	if ResourceLoader.exists(MODEL_DIR % kind):
		var got := _load_model(kind)
		if not got.is_empty():
			baked[kind] = got
			return got
	rng.seed = hash(kind)
	holder = Node3D.new()
	_build(kind)
	var s: float = SCALE.get(kind, 1.0)
	for p in ["tree", "palm", "cactus", "shroom", "willow", "deadbush", "crystal"]:
		if kind.begins_with(p):
			s = 0.42
	for p in ["rock", "mesa", "stalag"]:
		if kind.begins_with(p):
			s = 0.5
	var root := Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3.ZERO)
	var groups := {}
	var lights := []
	var smokes := []
	_collect(holder, root, groups, lights, smokes)
	var mesh := ArrayMesh.new()
	for m in groups:
		var st: SurfaceTool = groups[m]
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	holder.free()
	holder = null
	var out := {"mesh": mesh, "lights": lights, "smoke": smokes, "scale": s}
	baked[kind] = out
	return out


## A Blender-made model: its textured surface gets the textured fog-aware material, a glowing
## surface keeps its emission, and the "smoke" and "light" markers become smoke and lights.
func _load_model(kind: String) -> Dictionary:
	var ps: PackedScene = load(MODEL_DIR % kind)
	if ps == null:
		return {}
	var root := ps.instantiate()
	var mesh := ArrayMesh.new()
	var lights := []
	var smokes := []
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var it: Array = stack.pop_back()
		var node: Node = it[0]
		var xf: Transform3D = it[1]
		for c in node.get_children():
			if not c is Node3D:
				continue
			var t: Transform3D = xf * (c as Node3D).transform
			var nm := String(c.name).to_lower()
			if c is MeshInstance3D and c.mesh != null:
				for si in c.mesh.get_surface_count():
					var arr: Array = c.mesh.surface_get_arrays(si)
					var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					for i in verts.size():
						verts[i] = t * verts[i]
					arr[Mesh.ARRAY_VERTEX] = verts
					if arr[Mesh.ARRAY_NORMAL] != null:
						var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
						for i in nrm.size():
							nrm[i] = (t.basis * nrm[i]).normalized()
						arr[Mesh.ARRAY_NORMAL] = nrm
					mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
					mesh.surface_set_material(mesh.get_surface_count() - 1, _model_mat(kind, c.mesh.surface_get_material(si)))
			elif nm.begins_with("smoke"):
				smokes.append(t.origin)
			elif nm.begins_with("light"):
				var l: Array = MODEL_LIGHTS.get(kind, [Color("#ffa850"), 1.2, 3.0])
				lights.append([t.origin, l[0], l[1], l[2]])
			stack.append([c, t])
	root.free()
	return {"mesh": mesh, "lights": lights, "smoke": smokes, "scale": SCALE.get(kind, 1.0), "modeled": true}


func _model_mat(kind: String, src: Material) -> Material:
	var sm := src as StandardMaterial3D
	if sm == null:
		return src
	if sm.emission_enabled:
		return mat(kind + "_" + sm.resource_name, sm.albedo_color.darkened(0.35), 0.4, sm.emission.darkened(0.2), clampf(sm.emission_energy_multiplier * 0.4, 0.5, 1.3))
	var m := ShaderMaterial.new()
	m.shader = LOWPOLY_TEX
	m.set_shader_parameter("albedo_tex", sm.albedo_texture)
	m.set_shader_parameter("normal_tex", sm.normal_texture)
	if kind in ["husk", "skitter", "brute", "thornback", "behemoth", "bloater"]:
		m.set_shader_parameter("lift", 0.42 if kind in ["husk", "skitter"] else 0.3)
	elif kind.begins_with("tree"):
		m.set_shader_parameter("lift", 0.18 if kind in ["tree0", "tree1", "tree2"] else 0.12)
	if sm.roughness_texture != null:
		m.set_shader_parameter("rough_tex", sm.roughness_texture)
		m.set_shader_parameter("has_rough", true)
	return m


## UV2 carries the walk-cycle rig: x = limb code * 4 + (pivot z + 1) (0 = not a limb),
## y = pivot height, both in baked model space.
func _collect(n: Node, xf: Transform3D, groups: Dictionary, lights: Array, smokes: Array, rig := Vector2.ZERO) -> void:
	for c in n.get_children():
		if not c is Node3D:
			continue
		var t: Transform3D = xf * (c as Node3D).transform
		var crig := rig
		if c.has_meta("limb"):
			var pv: Vector3 = xf * Vector3(0, float(c.get_meta("pivot")), float(c.get_meta("pivot_z", 0.0)))
			# x packs the limb code and the pivot's z: code * 4 + (z + 1); y is the pivot height
			crig = Vector2(int(c.get_meta("limb")) * 4.0 + clampf(pv.z + 1.0, 0.0, 3.9), pv.y)
		if c is MeshInstance3D and c.mesh != null:
			var m: Material = c.material_override
			if not groups.has(m):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[m] = st
			for si in c.mesh.get_surface_count():
				groups[m].append_from(_tinted(c.mesh, si, crig), 0, t)
		elif c is OmniLight3D:
			lights.append([t.origin, c.light_color, c.light_energy, c.omni_range * xf.basis.get_scale().x])
		elif c is CPUParticles3D:
			smokes.append(t.origin)
			continue
		_collect(c, t, groups, lights, smokes, crig)


func _tinted(mesh: Mesh, si: int, rig: Vector2) -> ArrayMesh:
	var arr := mesh.surface_get_arrays(si)
	var n: int = arr[Mesh.ARRAY_VERTEX].size()
	var uv2 := PackedVector2Array()
	uv2.resize(n)
	uv2.fill(rig)
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out
