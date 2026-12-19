extends Node3D
## Dev tool: renders key art for the store page (a village at dusk, the horde at the wall).
## godot --path . --resolution 1920x1080 res://tools/keyart.tscn -- --out /tmp/k.png [--cam wide|tall]

var models := Models.new()
var rng := RandomNumberGenerator.new()


func _place(kind: String, pos: Vector3, rot := 0.0, s := 1.0) -> void:
	var bk: Dictionary = models.get_baked(kind)
	var mi := MeshInstance3D.new()
	mi.mesh = bk.mesh
	mi.position = pos
	mi.rotation.y = rot
	mi.scale = Vector3.ONE * s
	add_child(mi)
	for l in bk.lights:
		var ol := OmniLight3D.new()
		ol.position = pos + l[0].rotated(Vector3.UP, rot)
		ol.light_color = l[1]
		ol.light_energy = l[2] * 1.3
		ol.omni_range = maxf(l[3] * 1.8, 2.5)
		add_child(ol)


func _crowd(kind: String, items: Array) -> void:
	# items: [pos, facing, strike, style]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = models.get_baked(kind).mesh
	mm.instance_count = items.size()
	for i in items.size():
		var it: Array = items[i]
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, it[1]), it[0]))
		mm.set_instance_custom_data(i, Color(rng.randf() * TAU, 0.5, it[2], it[3] + 0.98))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)


func _ready() -> void:
	rng.seed = 11
	var args := OS.get_cmdline_user_args()
	var out: String = args[args.find("--out") + 1]
	var tall := args.has("tall")
	var img := Image.create(4, 4, false, Image.FORMAT_R8)
	img.fill(Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	RenderingServer.global_shader_parameter_set("fog_world", Vector2(1, 1))
	RenderingServer.global_shader_parameter_set("fog_vis_map", tex)
	RenderingServer.global_shader_parameter_set("fog_seen_map", tex)

	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#1a1830")
	sm.sky_horizon_color = Color("#c0603a")
	sm.ground_horizon_color = Color("#3a2a28")
	sm.ground_bottom_color = Color("#141018")
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#6a6a9a")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.fog_enabled = true
	env.fog_light_color = Color("#5a3a48")
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 22.0
	env.fog_depth_end = 70.0
	env.fog_density = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#ff9a60")
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60
	sun.rotation_degrees = Vector3(-22, -125, 0)
	add_child(sun)

	# ground: grass with darker trodden earth around the village
	var gp := PlaneMesh.new()
	gp.size = Vector2(400, 400)
	gp.subdivide_width = 4
	gp.subdivide_depth = 4
	var gm := StandardMaterial3D.new()
	var nt := NoiseTexture2D.new()
	nt.width = 1024
	nt.height = 1024
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.02
	nt.noise = fn
	var grad := Gradient.new()
	grad.set_color(0, Color("#1e2a14"))
	grad.set_color(1, Color("#4a5226"))
	nt.color_ramp = grad
	await nt.changed
	gm.albedo_texture = nt
	gm.uv1_scale = Vector3(30, 30, 30)
	gm.roughness = 1.0
	var ground := MeshInstance3D.new()
	ground.mesh = gp
	ground.material_override = gm
	add_child(ground)

	# the village
	_place("hearth", Vector3(0, 0, 0), 0.2)
	_place("cottage", Vector3(-3.6, 0, -1.2), 0.3)
	_place("cottage", Vector3(-2.8, 0, -4.0), -0.2)
	_place("cottage", Vector3(3.2, 0, -3.6), 0.5)
	_place("barracks", Vector3(3.6, 0, -0.6), -0.4)
	_place("lorehall", Vector3(-0.4, 0, -4.6), 0.0)
	_place("farm", Vector3(-6.4, 0, -3.2), 0.1)
	_place("farm", Vector3(-6.0, 0, 0.6), 0.0)
	_place("woodcut", Vector3(6.4, 0, -3.4), 0.6)
	_place("sanctum", Vector3(1.8, 0, -7.0), 0.2)
	_place("manawell", Vector3(-3.4, 0, -7.2), 0.0)
	_place("tower", Vector3(-3.0, 0, 3.2), 0.0)
	_place("tower", Vector3(3.6, 0, 3.2), 0.0)
	_place("lantern", Vector3(1.6, 0, 2.0), 0.4)
	_place("lantern", Vector3(-1.8, 0, 2.0), 2.6)
	# a stone wall across the front, with a palisade wing
	for x in range(-7, 8):
		var kind := "stonewall" if absi(x) < 5 else "palisade"
		var p := Vector3(x, 0, 3.6)
		_place(kind + "_post", p)
		if x < 7:
			_place(kind + "_arm", p)
		if x > -7:
			_place(kind + "_arm", p, PI)
	# defenders on the wall line
	var sw: Array = []
	var ar: Array = []
	var pal: Array = []
	for i in 9:
		sw.append([Vector3(-4.0 + i, 0, 2.7 + rng.randf() * 0.2), 0.0, rng.randf(), 1])
	for i in 8:
		ar.append([Vector3(-3.6 + i * 1.0, 0, 1.6 + rng.randf() * 0.3), 0.0, rng.randf(), 2])
	for i in 3:
		pal.append([Vector3(-1.2 + i * 1.2, 0, 2.2), 0.0, rng.randf(), 1])
	_crowd("swordsman", sw)
	_crowd("archer", ar)
	_crowd("paladin", pal)
	_crowd("warden", [[Vector3(0.1, 0, 2.5), 0.0, 0.6, 1]])
	_crowd("mage", [[Vector3(-2.4, 0, 1.0), 0.0, 0.7, 3], [Vector3(2.4, 0, 1.0), 0.0, 0.2, 3]])
	_crowd("cleric", [[Vector3(0.6, 0, 1.0), 0.0, 0.3, 3]])
	# the horde
	var kinds := {"husk": [], "skitter": [], "brute": [], "thornback": [], "bloater": []}
	for i in 260:
		var x := rng.randf_range(-12, 12)
		var z := 4.3 + pow(rng.randf(), 1.6) * 18.0 + absf(x) * 0.1
		var r := rng.randf()
		var k := "husk"
		if r < 0.22:
			k = "skitter"
		elif r < 0.3:
			k = "brute"
		elif r < 0.36:
			k = "thornback"
		elif r < 0.4:
			k = "bloater"
		kinds[k].append([Vector3(x, 0, z), PI + rng.randf_range(-0.3, 0.3), rng.randf(), 4])
	for k in kinds:
		_crowd(k, kinds[k])
	_crowd("behemoth", [[Vector3(1.5, 0, 9.0), PI - 0.15, 0.8, 4]])
	_place("nest", Vector3(-8.0, 0, 15.0), 0.0)
	# forest behind and to the sides
	for i in 220:
		var a := rng.randf() * TAU
		var d := rng.randf_range(11, 30)
		var p := Vector3(cos(a) * d, 0, sin(a) * d - 6)
		if p.z > 3:
			continue
		var t := "tree%d" % [rng.randi_range(0, 4)]
		_place(t, p, rng.randf() * TAU, rng.randf_range(1.0, 1.5))

	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	if tall:
		cam.fov = 50
		cam.position = Vector3(13.0, 6.5, 12.0)
		cam.look_at(Vector3(-0.5, 0.8, 3.5))
	else:
		cam.fov = 40
		cam.position = Vector3(17.0, 5.5, 10.5)
		cam.look_at(Vector3(-0.5, 0.2, 4.2))
	for f in 8:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
