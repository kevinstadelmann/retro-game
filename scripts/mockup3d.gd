extends Node3D
## 3D look mockup: angled RTS camera, chunky low-poly models, real light and
## shadows, a dense horde. Run with:  godot --path . res://scenes/mockup3d.tscn -- --shot out.png

var rng := RandomNumberGenerator.new()
var mats := {}

func mat(key: String, col: Color, rough := 0.85, emit := Color.BLACK, emit_e := 0.0) -> StandardMaterial3D:
	if mats.has(key):
		return mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	mats[key] = m
	return m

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
	sm.radial_segments = 8
	sm.rings = 5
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

func node_at(pos: Vector3, rot_y := 0.0) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation_degrees.y = rot_y
	add_child(n)
	return n

# ---------------------------------------------------------------- terrain
func noise_h(n: FastNoiseLite, x: float, z: float) -> float:
	var r := Vector2(x, z).length()
	var wild: float = clamp((r - 16.0) / 10.0, 0.0, 1.0)
	return n.get_noise_2d(x, z) * (0.25 + wild * 1.4)

func build_terrain() -> void:
	var n := FastNoiseLite.new()
	n.seed = 7
	n.frequency = 0.06
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var size := 90
	var step := 1.5
	var grass := Color("#4f5a30")
	var dry := Color("#655f38")
	var dirt := Color("#6b5236")
	var dark := Color("#39432a")
	var cn := FastNoiseLite.new()
	cn.seed = 3
	cn.frequency = 0.12
	for iz in range(-size / 2, size / 2):
		for ix in range(-size / 2, size / 2):
			var q := [Vector2(ix, iz), Vector2(ix + 1, iz), Vector2(ix + 1, iz + 1), Vector2(ix, iz + 1)]
			var v := []
			for p in q:
				var x: float = p.x * step
				var z: float = p.y * step
				v.append(Vector3(x, noise_h(n, x, z), z))
			var c: Vector3 = (v[0] + v[2]) * 0.5
			var r := Vector2(c.x, c.z).length()
			var t := cn.get_noise_2d(c.x, c.z) * 0.5 + 0.5
			var col := grass.lerp(dry, t)
			if r > 22.0:
				col = col.lerp(dark, clamp((r - 22.0) / 18.0, 0.0, 0.8))
			if r < 6.5 or abs(c.x - 1.0) < 1.6 and c.z > 0 or abs(c.z + 1.0) < 1.4 and c.x < 0:
				col = col.lerp(dirt, 0.75)
			col = col * (0.95 + rng.randf() * 0.06)
			col.a = 1
			st.set_color(col)
			for i in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(v[i])
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	mi.material_override = m
	add_child(mi)

	# murky pond
	var w := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 10)
	w.mesh = pm
	w.position = Vector3(-30, -0.35, 22)
	w.material_override = mat("water", Color("#2b3a3c"), 0.15)
	add_child(w)

# ---------------------------------------------------------------- props
func tree(pos: Vector3, s: float) -> void:
	var n := node_at(pos, rng.randf() * 360)
	n.scale = Vector3.ONE * s
	cyl(n, 0.12, 0.18, 1.0, Vector3(0, 0.5, 0), mat("bark", Color("#3d2a1c")), 6)
	var g: Color = [Color("#2c4a26"), Color("#36552a"), Color("#26402a")][rng.randi() % 3]
	var m := mat("pine" + str(g), g)
	cyl(n, 0.0, 1.1, 1.6, Vector3(0, 1.5, 0), m, 7)
	cyl(n, 0.0, 0.85, 1.4, Vector3(0, 2.3, 0), m, 7)
	cyl(n, 0.0, 0.55, 1.1, Vector3(0, 3.0, 0), m, 7)

func rock(pos: Vector3, s: float) -> void:
	var n := node_at(pos, rng.randf() * 360)
	var m := mat("rock", Color("#6d6a63"))
	sphere(n, 0.8 * s, Vector3(0, 0.2, 0), m, Vector3(1.2, 0.7, 1.0))
	sphere(n, 0.5 * s, Vector3(0.6 * s, 0.1, 0.3), m, Vector3(1.0, 0.8, 1.1))

func cottage(pos: Vector3, rot: float) -> void:
	var n := node_at(pos, rot)
	box(n, Vector3(0.3, 0.3, 0.3), Vector3(0, 0, 0), mat("stone", Color("#6a655c")))
	box(n, Vector3(2.4, 0.4, 2.0), Vector3(0, 0.2, 0), mat("stone", Color("#6a655c")))
	box(n, Vector3(2.2, 1.2, 1.8), Vector3(0, 1.0, 0), mat("plaster", Color("#9c8f76")))
	for x in [-1.05, 1.05]:
		box(n, Vector3(0.14, 1.3, 0.14), Vector3(x, 1.0, 0.86), mat("timber", Color("#4a3322")))
		box(n, Vector3(0.14, 1.3, 0.14), Vector3(x, 1.0, -0.86), mat("timber", Color("#4a3322")))
	prism_roof(n, 2.7, 2.2, 1.6, Vector3(0, 2.4, 0), mat("thatch", Color("#6e5430")), 90)
	box(n, Vector3(0.5, 0.8, 0.06), Vector3(0, 0.8, 0.92), mat("door", Color("#3a2618")))
	box(n, Vector3(0.4, 0.35, 0.06), Vector3(0.65, 1.2, 0.92), mat("window", Color("#ffb24a"), 0.5, Color("#ff9a30"), 1.5))
	box(n, Vector3(0.35, 0.9, 0.35), Vector3(0.7, 2.7, -0.4), mat("stone", Color("#6a655c")))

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

func tower(pos: Vector3) -> void:
	var n := node_at(pos, rng.randf() * 90)
	var st := mat("stone2", Color("#8a8478"))
	cyl(n, 1.0, 1.3, 4.2, Vector3(0, 2.1, 0), st, 8)
	cyl(n, 1.4, 1.2, 0.5, Vector3(0, 4.4, 0), mat("timber", Color("#4a3322")), 8)
	cyl(n, 0.0, 1.7, 1.8, Vector3(0, 5.6, 0), mat("roofblue", Color("#2c3e66")), 8)
	cyl(n, 0.03, 0.03, 1.2, Vector3(0, 7.0, 0), mat("pole", Color("#3a2a1c")), 4)
	box(n, Vector3(0.6, 0.35, 0.03), Vector3(0.3, 7.35, 0), mat("banner", Color("#2f56a8")))
	var l := OmniLight3D.new()
	l.light_color = Color("#ffa850")
	l.light_energy = 1.6
	l.omni_range = 7.0
	l.position = Vector3(0, 4.8, 0)
	n.add_child(l)

func wall_segment(a: Vector3, b: Vector3) -> void:
	var mid := (a + b) * 0.5
	var len := a.distance_to(b)
	var n := node_at(mid)
	n.look_at_from_position(mid, b, Vector3.UP)
	var m := mat("palisade", Color("#5a4028"))
	var count := int(len / 0.45)
	for i in count:
		var z := -len * 0.5 + (i + 0.5) * len / count
		var h := 1.8 + rng.randf() * 0.3
		cyl(n, 0.0, 0.22, 0.4, Vector3(0, h + 0.2, z), m, 5)
		cyl(n, 0.22, 0.22, h, Vector3(0, h * 0.5, z), m, 5)

func manawell(pos: Vector3) -> void:
	var n := node_at(pos)
	var st := mat("stone3", Color("#6e695f"))
	cyl(n, 1.6, 1.8, 0.7, Vector3(0, 0.35, 0), st, 10)
	cyl(n, 1.3, 1.3, 0.1, Vector3(0, 0.66, 0), mat("mana", Color("#b89cff"), 0.2, Color("#7a4cff"), 3.0), 10)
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

# ---------------------------------------------------------------- units
func soldier(pos: Vector3, rot: float, kind: String) -> void:
	var n := node_at(pos, rot)
	var team := mat("team", Color("#2f56a8"))
	var steel := mat("steel", Color("#9aa0a8"), 0.35)
	var skin := mat("skin", Color("#c99a78"))
	var s := 1.0
	if kind == "paladin":
		s = 1.25
		steel = mat("gold", Color("#c9a868"), 0.3)
	n.scale = Vector3.ONE * s
	box(n, Vector3(0.22, 0.45, 0.22), Vector3(-0.13, 0.22, 0), mat("leg", Color("#3a3028")))
	box(n, Vector3(0.22, 0.45, 0.22), Vector3(0.13, 0.22, 0), mat("leg", Color("#3a3028")))
	box(n, Vector3(0.55, 0.6, 0.35), Vector3(0, 0.75, 0), steel if kind != "archer" else mat("leather", Color("#5a4a30")))
	box(n, Vector3(0.6, 0.18, 0.4), Vector3(0, 1.0, 0), team)
	sphere(n, 0.2, Vector3(0, 1.3, 0), skin)
	match kind:
		"swordsman", "paladin":
			sphere(n, 0.22, Vector3(0, 1.36, 0), steel, Vector3(1, 0.8, 1))
			box(n, Vector3(0.08, 0.6, 0.45), Vector3(-0.38, 0.75, 0.1), team)  # shield
			box(n, Vector3(0.06, 0.8, 0.06), Vector3(0.36, 0.9, 0.25), steel, Vector3(40, 0, 0))
		"archer":
			box(n, Vector3(0.05, 1.0, 0.05), Vector3(-0.35, 0.9, 0.15), mat("bark", Color("#3d2a1c")), Vector3(0, 0, 10))
			sphere(n, 0.23, Vector3(0, 1.38, -0.03), mat("hood", Color("#3e5230")), Vector3(1, 0.9, 1.1))
		"mage":
			cyl(n, 0.25, 0.4, 0.9, Vector3(0, 0.45, 0), mat("robe", Color("#4a3a7a")), 8)
			cyl(n, 0.0, 0.25, 0.55, Vector3(0, 1.6, 0), mat("robe", Color("#4a3a7a")), 8)
			cyl(n, 0.03, 0.03, 1.4, Vector3(0.35, 0.8, 0), mat("bark", Color("#3d2a1c")), 4)
			sphere(n, 0.12, Vector3(0.35, 1.55, 0), mat("orb", Color("#ffcf6a"), 0.2, Color("#ff7a20"), 4.0))
	# selection ring
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.48
	tm.outer_radius = 0.55
	tm.rings = 16
	ring.mesh = tm
	ring.position.y = 0.03
	ring.material_override = mat("sel", Color("#7dff7a"), 1.0, Color("#3aff3a"), 1.5)
	n.add_child(ring)

func build_horde(center: Vector3, radius: float, count: int, spread: float) -> void:
	# one MultiMesh per body part keeps thousands of Gloam cheap
	var parts := [
		[_mk_box(Vector3(0.45, 0.7, 0.32)), Vector3(0, 0.75, 0), mat("husk", Color("#3e4238"))],
		[_mk_sphere(0.2), Vector3(0, 1.25, 0.08), mat("huskh", Color("#4c5044"))],
		[_mk_box(Vector3(0.14, 0.45, 0.14)), Vector3(-0.12, 0.22, 0), mat("huskl", Color("#3a3a30"))],
		[_mk_box(Vector3(0.14, 0.45, 0.14)), Vector3(0.12, 0.22, 0), mat("huskl", Color("#3a3a30"))],
		[_mk_box(Vector3(0.1, 0.55, 0.1)), Vector3(-0.3, 0.9, 0.25), mat("husk", Color("#3e4238"))],
		[_mk_box(Vector3(0.1, 0.55, 0.1)), Vector3(0.3, 0.9, 0.25), mat("husk", Color("#3e4238"))],
		[_mk_sphere(0.05), Vector3(-0.07, 1.28, 0.26), mat("eye", Color("#b0ff5a"), 0.5, Color("#7aff2a"), 2.5)],
		[_mk_sphere(0.05), Vector3(0.07, 1.28, 0.26), mat("eye", Color("#b0ff5a"), 0.5, Color("#7aff2a"), 2.5)],
	]
	var xforms := []
	for i in count:
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * radius
		var p := center + Vector3(cos(a) * d * spread, 0, sin(a) * d)
		var face := atan2(-p.x, -p.z) + rng.randf_range(-0.4, 0.4)
		var b := Basis(Vector3.UP, face).scaled(Vector3.ONE * rng.randf_range(0.85, 1.2))
		b = b.rotated(Vector3(cos(face), 0, -sin(face)), rng.randf_range(0.1, 0.35))  # hunched lean
		xforms.append(Transform3D(b, p))
	for part in parts:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = part[0]
		mm.instance_count = count
		for i in count:
			var t: Transform3D = xforms[i]
			mm.set_instance_transform(i, Transform3D(t.basis, t.origin + t.basis * part[1]))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = part[2]
		add_child(mmi)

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

# ---------------------------------------------------------------- scene
func _ready() -> void:
	rng.seed = 11
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#1a1d1c")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#8a90a8")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = Color("#2a2e30")
	e.fog_density = 0.012
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = 1.2
	e.adjustment_enabled = true
	e.adjustment_saturation = 0.85
	e.adjustment_contrast = 1.1
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#ffd9a8")
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80.0
	sun.rotation_degrees = Vector3(-48, -35, 0)
	add_child(sun)

	build_terrain()
	hearth(Vector3(0, 0, 0))
	manawell(Vector3(-7, 0, -6))
	cottage(Vector3(6.5, 0, -5), -20)
	cottage(Vector3(-6.5, 0, 4), 160)
	cottage(Vector3(8, 0, 4.5), 200)
	cottage(Vector3(-2, 0, -9), 10)
	cottage(Vector3(3, 0, 9), 185)
	farm(Vector3(-12, 0, -2), 0)
	farm(Vector3(12, 0, -10), 30)
	# palisade ring with towers
	var pts := []
	for i in 14:
		var a := TAU * i / 14.0
		pts.append(Vector3(cos(a) * 17.0, 0, sin(a) * 15.5))
	for i in pts.size():
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[(i + 1) % pts.size()]
		if i == 3:
			continue  # gate gap toward the horde
		wall_segment(a, b)
		if i % 2 == 0:
			tower(a)
	# wilderness
	for i in 900:
		var a := rng.randf() * TAU
		var d := rng.randf_range(21.0, 64.0)
		var p := Vector3(cos(a) * d, 0, sin(a) * d)
		if p.distance_to(Vector3(-30, 0, 22)) < 8:
			continue
		if p.distance_to(Vector3(14, 0, 30)) < 13:  # the clearing the horde comes through
			continue
		tree(p + Vector3(0, -0.1, 0), rng.randf_range(0.9, 1.5))
	for i in 40:
		var a := rng.randf() * TAU
		var d := rng.randf_range(14.0, 50.0)
		rock(Vector3(cos(a) * d, 0, sin(a) * d), rng.randf_range(0.7, 1.6))
	# defenders at the gate
	var gate := Vector3(5, 0, 15.5)
	var kinds := ["paladin", "paladin", "paladin", "swordsman", "swordsman", "swordsman", "swordsman", "swordsman"]
	for i in kinds.size():
		soldier(gate + Vector3(-3.5 + i * 1.0, 0, 1.2 + (i % 2) * 0.4), 20, kinds[i])
	for i in 6:
		soldier(gate + Vector3(-2.5 + i * 1.0, 0, -1.4), 20, "archer")
	for i in 3:
		soldier(gate + Vector3(-1.0 + i * 1.2, 0, -3.0), 20, "mage")
	# the horde pouring out of the woods
	build_horde(Vector3(14, 0, 30), 11.0, 1400, 1.4)
	build_horde(Vector3(9, 0, 21), 3.0, 120, 1.6)

	var cam := Camera3D.new()
	cam.fov = 40
	cam.position = Vector3(-6, 30, -16)
	add_child(cam)
	cam.look_at(Vector3(5, 0, 13), Vector3.UP)
	cam.current = true

	var args := OS.get_cmdline_user_args()
	var i := args.find("--shot")
	if i >= 0:
		var path: String = args[i + 1]
		var mode: String = args[i + 2] if args.size() > i + 2 else "day"
		if mode == "night":
			sun.light_energy = 0.35
			sun.light_color = Color("#8a9ad0")
			e.ambient_light_energy = 0.25
			e.ambient_light_color = Color("#5a6aa0")
		if mode == "close":
			cam.fov = 30
			cam.position = Vector3(-2, 14, 4)
			cam.look_at(Vector3(6, 0, 18), Vector3.UP)
		for f in 6:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)
		get_tree().quit()
