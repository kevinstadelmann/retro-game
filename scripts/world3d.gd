extends Node3D
## The 3D view of the simulation: terrain, forests, buildings, troops, the Gloam horde,
## projectiles, lighting, day and night, fog of war and the build-placement overlay.
## One world unit is one map tile. Sim pixel (x, y) maps to world (x / T, 0, y / T).

const T := Defs.T
const K := 1.0 / Defs.T
const MW := Defs.MW
const MH := Defs.MH
const CHUNK := 32
const GHOST := preload("res://shaders/ghost.gdshader")
const TEAM_GLOAM := Defs.Team.GLOAM
const TEAM_PLAYER := Defs.Team.PLAYER

var sim: Sim
var main   # main.gd: camera, selection, placing, night factor
var models := Models.new()

var env := Environment.new()
var sun := DirectionalLight3D.new()
var ground := MeshInstance3D.new()
var ground_mat := ShaderMaterial.new()
var deco_root := Node3D.new()
var grass_root := Node3D.new()   # grass chunks: hidden as a whole when zoomed far out
var bld_root := Node3D.new()
var unit_root := Node3D.new()
var fog_vis_tex: ImageTexture
var fog_seen_tex: ImageTexture
var fog_version := -1
var overlay_img: Image
var overlay_tex: ImageTexture
var overlay_key := ""
var mini_base: Image

var bnodes := {}      # building id -> Node3D
var gates := {}       # gate building id -> [left door, right door, how open 0..1]
var blights := {}     # building id -> [OmniLight3D, base energy]
var walls_dirty := true
var facing := {}      # unit id -> [last drawn pos, yaw, stride phase, swing]
var _prune_t := 5.0
var nest_nodes := {}  # nest id -> MeshInstance3D
var gloam_mm := {}    # gloam type -> MultiMeshInstance3D
var troop_mm := {}
const GLOAM_KINDS := ["husk", "skitter", "brute", "bloater", "thornback", "behemoth"]
const ANIM_STYLE := {"swordsman": 1, "paladin": 1, "warden": 1, "vanguard": 1, "arbalester": 5, "archer": 2, "mage": 3, "cleric": 3, "husk": 4, "skitter": 4, "brute": 4,
	"bloater": 4, "thornback": 4, "behemoth": 4}
const STRIDE := 0.5          # world units per full walk cycle for a man-sized unit
const STRIDE_SCALE := {"skitter": 0.55, "brute": 1.8, "paladin": 1.15, "vanguard": 1.15, "warden": 1.25, "bloater": 0.7, "thornback": 1.1, "behemoth": 2.8}    # player unit type -> MultiMeshInstance3D
var ring_mm: MultiMeshInstance3D
var arrow_mm: MultiMeshInstance3D
var fire_mm: MultiMeshInstance3D
var burst_mm: MultiMeshInstance3D
var ghost := MeshInstance3D.new()
var ghost_mat := ShaderMaterial.new()
var ghost_kind := ""


func _ready() -> void:
	var we := WorldEnvironment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#0b0c0d")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#8a90a8")
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.08
	env.tonemap_white = 5.0
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.92
	env.adjustment_contrast = 1.06
	# a light haze far from the camera, so zoomed-out views get depth (colour set per world)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 30.0
	env.fog_depth_end = 140.0
	env.fog_depth_curve = 1.6
	env.fog_density = 0.25
	env.fog_sky_affect = 0.0
	we.environment = env
	add_child(we)

	sun.light_color = Color("#ffd9a8")
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.shadow_blur = 1.6
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL  # one shadow pass
	sun.directional_shadow_max_distance = 60.0
	sun.rotation_degrees = Vector3(-50, -35, 0)
	add_child(sun)
	var fill := DirectionalLight3D.new()   # cool rim from the other side so shadows aren't flat black
	fill.light_color = Color("#7f90c0")
	fill.light_energy = 0.3
	fill.rotation_degrees = Vector3(-25, 150, 0)
	add_child(fill)

	var pm := PlaneMesh.new()
	pm.size = Vector2(MW, MH)
	ground.mesh = pm
	ground.position = Vector3(MW / 2.0, 0, MH / 2.0)
	ground_mat.shader = load("res://shaders/terrain3d.gdshader")
	ground_mat.set_shader_parameter("map_tiles", Vector2(MW, MH))
	ground.material_override = ground_mat
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	add_child(deco_root)
	add_child(grass_root)
	add_child(bld_root)
	add_child(unit_root)

	ring_mm = _make_mm(_ring_mesh(), _flat_mat(Color("#ffd36b")), false)
	var arrow_mat := StandardMaterial3D.new()
	arrow_mat.vertex_color_use_as_albedo = true
	arrow_mat.roughness = 0.8
	arrow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	arrow_mm = _make_mm(_arrow_mesh(), arrow_mat, false)
	var fb := SphereMesh.new()
	fb.radius = 0.14
	fb.height = 0.28
	fb.radial_segments = 8
	fb.rings = 4
	fire_mm = _make_mm(fb, _flat_mat(Color("#ffb050"), 4.0), false)
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.07
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.vertex_color_use_as_albedo = true
	burst_mm = _make_mm(bm, bmat, true)
	for t in GLOAM_KINDS:
		gloam_mm[t] = _make_mm(models.get_baked(t).mesh, null, false, true)
		gloam_mm[t].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for t in ["swordsman", "archer", "paladin", "vanguard", "arbalester", "mage", "cleric", "warden"]:
		troop_mm[t] = _make_mm(models.get_baked(t).mesh, null, false, true)
		troop_mm[t].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	ghost_mat.shader = GHOST
	ghost.material_override = ghost_mat
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.visible = false
	add_child(ghost)

	RenderingServer.global_shader_parameter_set("fog_world", Vector2(MW, MH))


func _make_mm(mesh: Mesh, m: Material, colors: bool, custom := false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors
	mm.use_custom_data = custom   # walk cycle: stride phase and swing
	mm.mesh = mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if m != null:
		mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-10, -10, -10), Vector3(MW + 20, 40, MH + 20))  # moving instances: never cull
	add_child(mmi)
	return mmi


func _flat_mat(c: Color, glow := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c * glow
	m.albedo_color.a = 1.0
	return m


## A wooden arrow: thin shaft, dark iron head (pointing -Z, the way looking_at faces) and
## pale fletching, so it reads as an arrow in flight instead of a glowing streak.
func _arrow_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := func(c: Vector3, h: Vector3, col: Color) -> void:
		st.set_color(col)
		var v := []
		for i in 8:
			v.append(c + Vector3(h.x * (1 if i & 1 else -1), h.y * (1 if i & 2 else -1), h.z * (1 if i & 4 else -1)))
		for q in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
			for k in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(v[q[k]])
	box.call(Vector3(0, 0, 0.02), Vector3(0.012, 0.012, 0.24), Color("#6e4c2c"))    # shaft
	box.call(Vector3(0, 0, -0.25), Vector3(0.026, 0.01, 0.04), Color("#3a3a3e"))    # head
	box.call(Vector3(0, 0, 0.21), Vector3(0.004, 0.035, 0.055), Color("#d8d0bc"))   # fletching
	box.call(Vector3(0, 0, 0.21), Vector3(0.035, 0.004, 0.055), Color("#a83a2a"))
	st.generate_normals()
	return st.commit()


func _ring_mesh() -> Mesh:
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 24
	tm.ring_segments = 4
	return tm


static func w(p: Vector2, y := 0.0) -> Vector3:
	return Vector3(p.x * K, y, p.y * K)


# ---------------------------------------------------------------- worlds

## Each world's ground palette, light and sky. Colors are linear-ish sRGB triples.
const LOOKS := {
	"vale": {"ground": {}, "bg": Color("#0b0c0d"), "amb": Color("#8a90a8"), "amb_e": 0.55,
		"sun": Color("#ffd9a8"), "sun_e": 1.1, "sun_rot": Vector3(-50, -35, 0)},
	"desert": {"ground": {
			"meadow_a": Color(0.26, 0.31, 0.13), "meadow_b": Color(0.35, 0.38, 0.17),
			"bare_a": Color(0.66, 0.52, 0.32), "bare_b": Color(0.76, 0.62, 0.40), "bare_c": Color(0.70, 0.50, 0.30),
			"forest_a": Color(0.55, 0.42, 0.26), "forest_b": Color(0.62, 0.50, 0.30),
			"rock_a": Color(0.55, 0.32, 0.20), "rock_b": Color(0.66, 0.40, 0.26),
			"dirt_a": Color(0.56, 0.40, 0.24), "dirt_b": Color(0.62, 0.46, 0.28),
			"water_a": Color(0.08, 0.20, 0.22), "water_b": Color(0.14, 0.32, 0.32), "shore_c": Color(0.50, 0.46, 0.28)},
		"bg": Color("#120d08"), "amb": Color("#b0a08a"), "amb_e": 0.48,
		"sun": Color("#ffe2b0"), "sun_e": 1.1, "sun_rot": Vector3(-62, -20, 0)},
	"mountain": {"ground": {
			"meadow_a": Color(0.16, 0.24, 0.16), "meadow_b": Color(0.20, 0.30, 0.20),
			"bare_a": Color(0.20, 0.19, 0.20), "bare_b": Color(0.26, 0.25, 0.26), "bare_c": Color(0.22, 0.20, 0.18),
			"forest_a": Color(0.14, 0.12, 0.18), "forest_b": Color(0.18, 0.15, 0.22),
			"rock_a": Color(0.16, 0.15, 0.17), "rock_b": Color(0.22, 0.21, 0.24),
			"dirt_a": Color(0.25, 0.20, 0.16), "dirt_b": Color(0.30, 0.24, 0.19),
			"water_a": Color(0.03, 0.05, 0.09), "water_b": Color(0.06, 0.10, 0.18), "shore_c": Color(0.18, 0.17, 0.18)},
		"bg": Color("#050506"), "amb": Color("#6070a0"), "amb_e": 0.42,
		"sun": Color("#9ab0e0"), "sun_e": 0.45, "sun_rot": Vector3(-75, -10, 0)},
	"lakes": {"ground": {
			"meadow_a": Color(0.18, 0.27, 0.13), "meadow_b": Color(0.25, 0.34, 0.16),
			"bare_a": Color(0.34, 0.34, 0.24), "bare_b": Color(0.40, 0.40, 0.28),
			"water_a": Color(0.06, 0.13, 0.17), "water_b": Color(0.12, 0.24, 0.30), "shore_c": Color(0.40, 0.38, 0.28)},
		"bg": Color("#0a0c0e"), "amb": Color("#8a98b0"), "amb_e": 0.58,
		"sun": Color("#fff0d0"), "sun_e": 1.05, "sun_rot": Vector3(-45, -50, 0)},
}
var look: Dictionary = LOOKS.vale
const GROUND_DEFAULTS := {
	"meadow_a": Color(0.20, 0.25, 0.12), "meadow_b": Color(0.28, 0.31, 0.15),
	"bare_a": Color(0.30, 0.27, 0.20), "bare_b": Color(0.36, 0.32, 0.24), "bare_c": Color(0.33, 0.34, 0.21),
	"forest_a": Color(0.11, 0.14, 0.09), "forest_b": Color(0.17, 0.19, 0.12),
	"rock_a": Color(0.30, 0.29, 0.27), "rock_b": Color(0.41, 0.39, 0.36),
	"dirt_a": Color(0.31, 0.24, 0.16), "dirt_b": Color(0.40, 0.32, 0.22),
	"water_a": Color(0.07, 0.11, 0.13), "water_b": Color(0.13, 0.19, 0.22), "shore_c": Color(0.30, 0.27, 0.20),
}


## Graphics options: soft, sharp sun shadows (big shadow map, wide filter) or cheaper ones,
## and edge smoothing (MSAA) off, 2x or 4x.
func set_quality(soft_shadows: bool, msaa: int) -> void:
	RenderingServer.directional_shadow_atlas_set_size(4096 if soft_shadows else 2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH if soft_shadows else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.positional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH if soft_shadows else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(msaa, 0, 2)]


func apply_look(world_id: String) -> void:
	look = LOOKS.get(world_id, LOOKS.vale)
	for k in GROUND_DEFAULTS:
		var c: Color = look.ground.get(k, GROUND_DEFAULTS[k])
		ground_mat.set_shader_parameter(k, Vector3(c.r, c.g, c.b))
	var ma: Color = look.ground.get("meadow_a", GROUND_DEFAULTS.meadow_a)
	var bb: Color = look.ground.get("bare_b", GROUND_DEFAULTS.bare_b)
	ground_mat.set_shader_parameter("lush_c", Vector3(ma.r * 0.75, ma.g * 0.9, ma.b * 1.0))
	ground_mat.set_shader_parameter("dry_c", Vector3(bb.r * 1.05, bb.g * 1.05, bb.b * 0.85))
	env.background_color = look.bg
	env.fog_light_color = look.amb.darkened(0.6).lerp(look.bg, 0.3)
	sun.rotation_degrees = look.sun_rot


# ---------------------------------------------------------------- new map

func build_map() -> void:
	var m := sim.map
	apply_look(m.world)
	var data := PackedByteArray()
	data.resize(MW * MH * 4)
	var trail := PackedByteArray()
	trail.resize(MW * MH * 2)
	mini_base = Image.create(MW, MH, false, Image.FORMAT_RGBA8)
	var gp := func(k: String) -> Color: return look.ground.get(k, GROUND_DEFAULTS[k])
	var mini_cols := {
		Defs.Terrain.GRASS: gp.call("bare_b"), Defs.Terrain.MEADOW: gp.call("meadow_b"),
		Defs.Terrain.TREE: gp.call("forest_b").darkened(0.2).lerp(Color("#2a4a22"), 0.4),
		Defs.Terrain.ROCK: gp.call("rock_b").lightened(0.15), Defs.Terrain.WATER: gp.call("water_b").lightened(0.1),
	}
	for i in MW * MH:
		var t: int = m.terr[i]
		data[i * 4] = 255 if t == Defs.Terrain.MEADOW else 0
		data[i * 4 + 1] = 255 if t == Defs.Terrain.TREE else 0
		data[i * 4 + 2] = 255 if t == Defs.Terrain.ROCK else 0
		data[i * 4 + 3] = 255 if t == Defs.Terrain.WATER else 0
		trail[i * 2] = 255 if m.trail[i] else 0
		trail[i * 2 + 1] = 255 if m.ley[i] else 0
		var c: Color = mini_cols[t]
		if m.trail[i]:
			c = gp.call("dirt_b")
		if m.ley[i]:
			c = c.lerp(Color("#b07cff"), 0.75)
		mini_base.set_pixel(i % MW, i / MW, c)
	ground_mat.set_shader_parameter("terrain_map", ImageTexture.create_from_image(Image.create_from_data(MW, MH, false, Image.FORMAT_RGBA8, data)))
	ground_mat.set_shader_parameter("trail_map", ImageTexture.create_from_image(Image.create_from_data(MW, MH, false, Image.FORMAT_RG8, trail)))
	overlay_img = Image.create(MW, MH, false, Image.FORMAT_RGBA8)
	overlay_tex = ImageTexture.create_from_image(overlay_img)
	ground_mat.set_shader_parameter("overlay_map", overlay_tex)
	overlay_key = ""
	_build_decorations()
	for id in bnodes:
		bnodes[id].queue_free()
	bnodes.clear()
	blights.clear()
	for id in nest_nodes:
		nest_nodes[id].queue_free()
	nest_nodes.clear()
	facing.clear()
	smooth.clear()
	walls_dirty = true
	fog_version = -1
	update_fog()


## Forests and rock fields as chunked MultiMeshes, so the camera culls what it can't see.
func _build_decorations() -> void:
	for c in deco_root.get_children() + grass_root.get_children():
		c.queue_free()
	_chunk_seen.clear()
	_grass.clear()
	ground_mat.set_shader_parameter("style", 1 if grass_style > 0 else 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var m := sim.map
	var wd: Dictionary = Defs.WORLDS[m.world]
	var center := Vector2(m.center)
	for cy in range(0, MH, CHUNK):
		for cx in range(0, MW, CHUNK):
			var lists := {}
			for y in range(cy, mini(cy + CHUNK, MH)):
				for x in range(cx, mini(cx + CHUNK, MW)):
					var t: int = m.terr[y * MW + x]
					if t == Defs.Terrain.TREE:
						var dist := Vector2(x, y).distance_to(center)
						var n := 2 if rng.randf() < 0.35 else 1
						for k in n:
							var kinds: Array = wd.trees
							var kind: String = kinds[rng.randi() % kinds.size()]
							if dist > 50 and rng.randf() < 0.12:
								kind = wd.far_tree
							var s := rng.randf_range(0.85, 1.25) * (0.75 if k == 1 else 1.0)
							var p := Vector3(x + 0.5 + rng.randf_range(-0.3, 0.3), 0, y + 0.5 + rng.randf_range(-0.3, 0.3))
							_push(lists, kind, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), p))
					elif grass_style > 0 and (t == Defs.Terrain.MEADOW or t == Defs.Terrain.GRASS):
						_scatter_grass(lists, rng, x, y, t)
						_ground_detail(lists, rng, x, y, t, wd)
					elif t == Defs.Terrain.MEADOW and rng.randf() < 0.7:
						for k in rng.randi_range(1, 3):
							var p := Vector3(x + rng.randf(), 0.09, y + rng.randf())
							_push(lists, "tuft", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.3)), p))
						_ground_detail(lists, rng, x, y, t, wd)
					elif t == Defs.Terrain.GRASS or t == Defs.Terrain.MEADOW:
						_ground_detail(lists, rng, x, y, t, wd)
					elif t == Defs.Terrain.ROCK:
						var p := Vector3(x + 0.5 + rng.randf_range(-0.2, 0.2), 0, y + 0.5 + rng.randf_range(-0.2, 0.2))
						var rk: Array = wd.rocks
						_push(lists, rk[rng.randi() % rk.size()], Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.2)), p))
			for kind in lists:
				var xs: Array = lists[kind]
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				if kind.begins_with("grass"):
					mm.mesh = _grass_mesh(kind)
				else:
					mm.mesh = _tuft_mesh() if kind == "tuft" else models.get_baked(kind).mesh
				mm.instance_count = xs.size()
				for i in xs.size():
					mm.set_instance_transform(i, xs[i])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.visible = false   # shown once any tile of its chunk has been explored
				mmi.set_meta("chunk", Vector2i(cx, cy))
				if kind.begins_with("grass"):
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					mmi.visibility_range_end = 55.0
					mmi.visibility_range_end_margin = 8.0
					mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				elif kind == "tuft" or kind in ["deco_flower0", "deco_flower1", "deco_flower2", "deco_pebbles", "deco_reeds", "deco_bones"]:
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				(grass_root if kind.begins_with("grass") else deco_root).add_child(mmi)
	_update_flatten()


## Small details on open ground: flowers and bushes in meadows, stumps and logs where the forest
## starts, reeds along the water, pebbles (and bones in the harsher worlds) on bare ground.
## Kept sparse, and nothing near the Hearth where you build.
func _ground_detail(lists: Dictionary, rng: RandomNumberGenerator, x: int, y: int, t: int, wd: Dictionary) -> void:
	var m := sim.map
	if Vector2(x, y).distance_to(Vector2(m.center)) < 9:
		return
	var near_tree := false
	var near_water := false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if m.in_map(nx, ny):
			var nt: int = m.terr[ny * MW + nx]
			near_tree = near_tree or nt == Defs.Terrain.TREE
			near_water = near_water or nt == Defs.Terrain.WATER
	var r := rng.randf()
	var kind := ""
	var harsh: bool = m.world == "desert" or m.world == "mountain"
	if near_water and r < 0.45:
		kind = "deco_reeds" if m.world != "desert" or rng.randf() < 0.5 else "deco_pebbles"
	elif near_tree and r < 0.12:
		kind = ("deco_stump" if rng.randf() < 0.55 else "deco_log") if m.world != "mountain" else "deco_pebbles"
	elif t == Defs.Terrain.MEADOW and r < 0.28:
		kind = "deco_flower%d" % (rng.randi() % 3)
	elif t == Defs.Terrain.MEADOW and r < 0.34:
		kind = "deco_bush"
	elif t == Defs.Terrain.GRASS and r < 0.07:
		kind = "deco_pebbles"
	elif t == Defs.Terrain.GRASS and r < (0.085 if harsh else 0.1):
		kind = "deco_bones" if harsh else "deco_bush"
	if kind == "":
		return
	var p := Vector3(x + rng.randf_range(0.2, 0.8), 0, y + rng.randf_range(0.2, 0.8))
	_push(lists, kind, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.2)), p))


## Grass: several clumps per meadow tile, a few short dry ones on bare ground, thinner on trails
## and around the Hearth where the colony treads.
var grass_style := 2   # 0 the old flat ground without grass; 2 the full grass (1 a lighter variant)
func _scatter_grass(lists: Dictionary, rng: RandomNumberGenerator, x: int, y: int, t: int) -> void:
	var m := sim.map
	var dist := Vector2(x, y).distance_to(Vector2(m.center))
	var trod := 0.35 if m.trail[y * MW + x] else 1.0
	if dist < 4:
		trod *= 0.3
	var n := 0
	var kind := "grass"
	if t == Defs.Terrain.MEADOW:
		# thinner where the meadow ends, so the edge frays instead of stopping dead
		var edge := 0
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if m.in_map(x + d.x, y + d.y) and m.terr[(y + d.y) * MW + x + d.x] != Defs.Terrain.MEADOW:
				edge += 1
		n = int(round(rng.randf_range(4.0, 7.0) * GRASS_DENSITY[grass_style] * trod * (1.0 - edge * 0.18)))
	else:
		kind = "grass_dry"
		var patch := _gnoise(x, y)
		var thin: float = {"desert": 0.35, "mountain": 0.6}.get(m.world, 1.0)
		n = int(round(rng.randf_range(0.0, 3.0) * patch * GRASS_DENSITY[grass_style] * trod * thin))
		# a few lush clumps spill over from a neighbouring meadow, on the side that faces it
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if m.in_map(x + d.x, y + d.y) and m.terr[(y + d.y) * MW + x + d.x] == Defs.Terrain.MEADOW:
				for k in rng.randi_range(1, 3):
					var f := Vector2(rng.randf(), rng.randf())
					if d.x != 0: f.x = 0.5 + d.x * (0.5 - rng.randf() * rng.randf() * 0.6)
					if d.y != 0: f.y = 0.5 + d.y * (0.5 - rng.randf() * rng.randf() * 0.6)
					var sc := rng.randf_range(0.6, 1.0)
					_push(lists, "grass", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), Vector3(x + f.x, 0.0, y + f.y)))
	for k in n:
		var p := Vector3(x + rng.randf(), 0.0, y + rng.randf())
		var sc := rng.randf_range(0.7, 1.25)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.2), sc))
		_push(lists, kind, Transform3D(basis, p))

const GRASS_DENSITY := [0.0, 1.0, 1.25]

## Smooth 0..1 patches, so dry grass grows in drifts rather than evenly.
func _gnoise(x: int, y: int) -> float:
	var v := sin(x * 0.21 + cos(y * 0.13) * 2.0) * 0.5 + sin(y * 0.17 - x * 0.07 + 1.3) * 0.5
	return clampf(v * 0.5 + 0.5, 0.0, 1.0) ** 1.5


var _grass := {}
var flatten_img: Image
var flatten_tex: ImageTexture
func _grass_mesh(kind: String) -> Mesh:
	if _grass.has(kind):
		return _grass[kind]
	var dry := kind == "grass_dry"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77 if dry else 31
	var blades := 9 if dry else 20
	var tall := (0.2 if dry else 0.28) * (1.2 if grass_style == 2 else 1.0)
	for i in blades:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * (0.16 if dry else 0.26)
		var base := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var face := rng.randf() * TAU
		var side := Vector3(cos(face), 0.0, sin(face))
		var lean_dir := Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(0.04, 0.16) + Vector3(-side.z, 0, side.x) * rng.randf_range(-0.05, 0.05)
		var h := tall * rng.randf_range(0.55, 1.1)
		var w := rng.randf_range(0.022, 0.036)
		var segs := 2
		var pts := []
		for s in segs + 1:
			var f := float(s) / segs
			var c := base + lean_dir * f * f + Vector3(0, h * f, 0)
			var ww := w * (1.0 - f * 0.85)
			pts.append([c - side * ww, c + side * ww, f])
		for s in segs:
			var p0 = pts[s]
			var p1 = pts[s + 1]
			var tri := [[p0[0], p0[2]], [p0[1], p0[2]], [p1[1], p1[2]], [p0[0], p0[2]], [p1[1], p1[2]], [p1[0], p1[2]]]
			if s == segs - 1:   # the tip is one triangle to a point
				tri = [[p0[0], p0[2]], [p0[1], p0[2]], [(p1[0] + p1[1]) * 0.5, p1[2]]]
			for v in tri:
				st.set_color(Color(v[1], 0, 0))
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0])
	var mesh := st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/grass.gdshader")
	# blade colours follow the world's own ground: lush from its meadow, dry from its bare soil
	var gp := func(k: String) -> Color: return look.ground.get(k, GROUND_DEFAULTS[k])
	var pal := {}
	if dry:
		pal = {"root_col": gp.call("bare_a") * 0.38, "tip_a": gp.call("bare_b") * 1.15,
			"tip_b": gp.call("bare_b").lerp(gp.call("meadow_b"), 0.4) * 1.1}
	else:
		pal = {"root_col": gp.call("meadow_a") * 0.32, "tip_a": gp.call("meadow_a") * 1.55,
			"tip_b": gp.call("meadow_b") * 1.4}
	for k in pal:
		var c: Color = pal[k]
		mat.set_shader_parameter(k, Vector3(c.r, c.g, c.b))
	mat.set_shader_parameter("map_tiles", Vector2(MW, MH))
	if flatten_tex == null:
		flatten_img = Image.create(MW, MH, false, Image.FORMAT_L8)
		flatten_tex = ImageTexture.create_from_image(flatten_img)
	mat.set_shader_parameter("flatten_map", flatten_tex)
	mat.set_shader_parameter("grow", maxf(_grass_k, 0.0) if _grass_k >= 0.0 else 1.0)
	mesh.surface_set_material(0, mat)
	_grass[kind] = mesh
	return mesh



## Grass flattens under buildings and walls.
func _update_flatten() -> void:
	if flatten_img == null:
		return
	flatten_img.fill(Color.BLACK)
	for b in sim.buildings:
		for yy in b.d.h:
			for xx in b.d.w:
				var px: int = b.tx + xx
				var py: int = b.ty + yy
				if px >= 0 and py >= 0 and px < MW and py < MH:
					flatten_img.set_pixel(px, py, Color.WHITE)
	flatten_tex.update(flatten_img)


## Grass shrinks into the ground as you zoom out and is not drawn at all past that: from up
## there it is a few pixels, and it would cost a third of the frame.
const GRASS_FADE := Vector2(26.0, 38.0)
var _grass_k := -1.0
func _update_grass() -> void:
	var k := 1.0 - smoothstep(GRASS_FADE.x, GRASS_FADE.y, float(main.cam_dist))
	if is_equal_approx(k, _grass_k):
		return
	_grass_k = k
	grass_root.visible = k > 0.0
	ground_mat.set_shader_parameter("grass_k", k if grass_style > 0 else 0.0)
	for g in _grass.values():
		(g as Mesh).surface_get_material(0).set_shader_parameter("grow", k)


var _tuft: Mesh
func _tuft_mesh() -> Mesh:
	if _tuft == null:
		var pm := PrismMesh.new()
		pm.size = Vector3(0.16, 0.2, 0.012)
		var m: ShaderMaterial = models.mat("tuft", Color("#7a9440")).duplicate()
		pm.material = m
		_tuft = pm
	return _tuft


func _push(lists: Dictionary, kind: String, t: Transform3D) -> void:
	if not lists.has(kind):
		lists[kind] = []
	lists[kind].append(t)


# ---------------------------------------------------------------- per frame

func _process(_dt: float) -> void:
	if sim == null or main == null or overlay_img == null:
		return
	update_fog()
	_update_grass()
	_update_lighting()
	_sync_buildings()
	_sync_gates(_dt)
	_sync_units()
	_sync_nests()
	_sync_gloam()
	_sync_rings()
	_sync_fx()
	_update_ghost()
	_update_overlay()


func update_fog() -> void:
	if sim.fog_version == fog_version or sim.fog_vis.size() != MW * MH:
		return
	fog_version = sim.fog_version
	var vis := Image.create_from_data(MW, MH, false, Image.FORMAT_L8, sim.fog_vis)
	var seen := Image.create_from_data(MW, MH, false, Image.FORMAT_L8, sim.fog_seen)
	_reveal_chunks()
	if fog_vis_tex == null:
		fog_vis_tex = ImageTexture.create_from_image(vis)
		fog_seen_tex = ImageTexture.create_from_image(seen)
		RenderingServer.global_shader_parameter_set("fog_vis_map", fog_vis_tex)
		RenderingServer.global_shader_parameter_set("fog_seen_map", fog_seen_tex)
	else:
		fog_vis_tex.update(vis)
		fog_seen_tex.update(seen)


## Forest chunks nobody has explored are pure black under the fog: don't draw them at all.
var _chunk_seen := {}
func _reveal_chunks() -> void:
	if _chunk_seen.size() == (MW / CHUNK) * (MH / CHUNK):
		return
	var seen := sim.fog_seen
	for cy in range(0, MH, CHUNK):
		for cx in range(0, MW, CHUNK):
			var key := Vector2i(cx, cy)
			if _chunk_seen.has(key):
				continue
			var found := false
			for y in range(cy, mini(cy + CHUNK, MH), 2):
				var row := y * MW
				for x in range(cx, mini(cx + CHUNK, MW), 2):
					if seen[row + x]:
						found = true
						break
				if found:
					break
			if found:
				_chunk_seen[key] = true
				for c in deco_root.get_children() + grass_root.get_children():
					if c.get_meta("chunk", Vector2i(-1, -1)) == key:
						c.visible = true


## Golden afternoon by day; a cold blue night when a horde marches. Fires and lanterns take over.
func _update_lighting() -> void:
	var night: float = main.night
	# a bright, cold moonlit night: the mood shifts to blue, but you can still read the field
	sun.light_energy = lerpf(look.sun_e, look.sun_e * 0.55, night)
	sun.light_color = (look.sun as Color).lerp(Color("#a8b8f0"), night)
	env.ambient_light_energy = lerpf(look.amb_e, look.amb_e * 0.85, night)
	env.ambient_light_color = (look.amb as Color).lerp(Color("#7a8cc4"), night)
	var t := Time.get_ticks_msec() / 1000.0
	# Every light costs an extra pass in this renderer, so only the few nearest the
	# camera burn (more at night, when they matter); the rest stay dark.
	var max_lights := 4 + int(night * 6.0)
	var focus: Vector3 = main.focus
	var order := blights.keys()
	order.sort_custom(func(a, b): return blights[a][0].global_position.distance_squared_to(focus) < blights[b][0].global_position.distance_squared_to(focus))
	for i in order.size():
		var id: int = order[i]
		var pair: Array = blights[id]
		var l: OmniLight3D = pair[0]
		l.visible = i < max_lights
		if l.visible:
			var flicker := 1.0 + sin(t * 11.0 + id) * 0.06 + sin(t * 23.0 + id * 2.0) * 0.04
			l.light_energy = pair[1] * lerpf(0.35, 1.25, night) * flicker
	# keep crisp shadows around what the camera looks at
	sun.directional_shadow_max_distance = clampf(main.cam_dist * 1.8, 25.0, 80.0)


func _sync_buildings() -> void:
	var alive := {}
	var changed := false
	for b in sim.buildings:
		alive[b.id] = true
		if not bnodes.has(b.id):
			_add_building(b)
			changed = true
	for id in bnodes.keys():
		if not alive.has(id):
			changed = true
			if Defs.BUILDINGS.get(bnodes[id].get_meta("type"), {}).has("wall"):
				walls_dirty = true
			bnodes[id].queue_free()
			bnodes.erase(id)
			blights.erase(id)
	if changed:
		_update_flatten()
	if walls_dirty:
		walls_dirty = false
		for b in sim.buildings:
			if b.d.has("wall"):
				_build_wall(b)
	_sync_sites()


var sites := {}   # building id -> [ShaderMaterial, model height] while it's being built
var site_shader: Shader = preload("res://shaders/construction.gdshader")


## Buildings under construction wear a milky veil that clears from the ground up.
func _sync_sites() -> void:
	for b in sim.buildings:
		var n: Node3D = bnodes.get(b.id)
		if n == null:
			continue
		if not b.built():
			if not sites.has(b.id) or not is_instance_valid(sites[b.id][2]) or sites[b.id][3] != n.get_child_count():
				var m := ShaderMaterial.new()
				m.shader = site_shader
				m.set_shader_parameter("t_off", float(b.id))
				var h := 0.4
				for mi in n.find_children("*", "MeshInstance3D", true, false):
					mi.material_overlay = m
					h = maxf(h, mi.get_aabb().end.y)
				sites[b.id] = [m, h, n, n.get_child_count()]
			var st: Array = sites[b.id]
			st[0].set_shader_parameter("cut", st[1] * b.progress())
		elif sites.has(b.id):
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				mi.material_overlay = null
			sites.erase(b.id)
	for id in sites.keys():
		if not bnodes.has(id):
			sites.erase(id)


func _add_building(b: Sim.Building) -> void:
	var n := Node3D.new()
	n.set_meta("type", b.type)
	n.position = Vector3(b.tx + b.d.w / 2.0, 0, b.ty + b.d.h / 2.0)
	bld_root.add_child(n)
	bnodes[b.id] = n
	if b.d.has("wall"):
		walls_dirty = true
		return
	var bk := models.get_baked(b.type)
	var mi := MeshInstance3D.new()
	mi.mesh = bk.mesh
	n.add_child(mi)
	# one warm light per building (the brightest one the model has)
	var best: Array = []
	for l in bk.lights:
		if best.is_empty() or l[2] > best[2]:
			best = l
	if not best.is_empty():
		var ol := OmniLight3D.new()
		ol.position = best[0]
		ol.light_color = best[1]
		ol.omni_range = maxf(best[3] * 1.8, 2.5)
		ol.shadow_enabled = false
		n.add_child(ol)
		blights[b.id] = [ol, best[2] * (1.6 if b.type == "hearth" else 1.0)]
	var s: float = bk.scale
	for p in bk.smoke:
		var fx := Node3D.new()
		fx.scale = Vector3.ONE * s
		n.add_child(fx)
		models.smoke(fx, p / s)


## Wall tiles connect to their wall neighbours: a post plus one arm per neighbour.
func _build_wall(b: Sim.Building) -> void:
	var n: Node3D = bnodes.get(b.id)
	if n == null:
		return
	for c in n.get_children():
		c.queue_free()
	if b.d.has("gate"):
		_build_gate(b, n)
		return
	var kind := "palisade" if b.type == "palisade" else "stonewall"
	var post := MeshInstance3D.new()
	post.mesh = models.get_baked(kind + "_post").mesh
	n.add_child(post)
	var arm: Mesh = models.get_baked(kind + "_arm").mesh
	var dirs := [[Vector2i(1, 0), 0.0], [Vector2i(0, 1), -PI / 2], [Vector2i(-1, 0), PI], [Vector2i(0, -1), PI / 2]]
	for d in dirs:
		var o: Vector2i = d[0]
		var other: Sim.Building = sim.by_id.get(sim.map.occ_at(b.tx + o.x, b.ty + o.y))
		if other != null and (other.d.has("wall") or other.type in ["tower", "lantern"]):
			var mi := MeshInstance3D.new()
			mi.mesh = arm
			mi.rotation.y = d[1]
			n.add_child(mi)


## A gate turns to line up with its wall (east-west unless the wall runs north-south),
## with two door leaves that swing open when your troops come near.
func _build_gate(b: Sim.Building, n: Node3D) -> void:
	var ns: bool = b.d.h > b.d.w   # the turned gate sits in a north-south wall
	if b.d.w == b.d.h:   # an old one-tile gate: line it up with its wall
		var wall := func(o: Vector2i) -> bool:
			var other: Sim.Building = sim.by_id.get(sim.map.occ_at(b.tx + o.x, b.ty + o.y))
			return other != null and (other.d.has("wall") or other.type in ["tower", "lantern"])
		ns = (wall.call(Vector2i(0, 1)) or wall.call(Vector2i(0, -1))) and not (wall.call(Vector2i(1, 0)) or wall.call(Vector2i(-1, 0)))
	var pivot := Node3D.new()
	pivot.rotation.y = PI / 2 if ns else 0.0
	if b.d.w == b.d.h:
		pivot.scale = Vector3(0.5, 1, 1)
	n.add_child(pivot)
	var frame := MeshInstance3D.new()
	frame.mesh = models.get_baked("gate_frame").mesh
	pivot.add_child(frame)
	# tall banners on both towers, so a gate stands out from the wall from any angle
	var pole_m := models.mat("gate_pole", Color("#3a2a1c"))
	var flag_m := models.mat("gate_banner", Color("#2f5596"), 0.9)
	var trim_m := models.mat("gate_trim", Color("#c9a868"), 0.5)
	for sx in [-1.0, 1.0]:
		models.cyl(pivot, 0.03, 0.035, 0.95, Vector3(sx * 0.9, 1.72 + 0.475, 0), pole_m, 6)
		# flags fly at 45°, outwards, so they read whichever way the wall runs
		var out := Vector3(sx, 0, -sx).normalized() * 0.2
		models.box(pivot, Vector3(0.4, 0.5, 0.025), Vector3(sx * 0.9, 2.36, 0) + out, flag_m, Vector3(0, 45, 0))
		models.box(pivot, Vector3(0.4, 0.05, 0.03), Vector3(sx * 0.9, 2.09, 0) + out, trim_m, Vector3(0, 45, 0))
	var door: Mesh = models.get_baked("gate_door").mesh
	var l := MeshInstance3D.new()
	l.mesh = door
	l.position = Vector3(-0.78, 0, 0)
	pivot.add_child(l)
	var r := MeshInstance3D.new()
	r.mesh = door
	r.position = Vector3(0.78, 0, 0)
	r.rotation.y = PI
	pivot.add_child(r)
	var was: float = gates[b.id][2] if gates.has(b.id) else 0.0
	gates[b.id] = [l, r, was]


func _sync_gates(dt: float) -> void:
	for id in gates.keys():
		var b: Sim.Building = sim.by_id.get(id)
		var g: Array = gates[id]
		if b == null or not b.alive or not is_instance_valid(g[0]):
			gates.erase(id)
			continue
		var want := 0.0
		for u in sim.units_near(b.pos, 40):
			if b.built() and u.team == Defs.Team.PLAYER and u.alive and u.pos.distance_to(b.pos) < 36:
				want = 1.0
				break
		g[2] = move_toward(g[2], want, dt * 2.5)
		var a: float = g[2] * 1.45
		g[0].rotation.y = a
		g[1].rotation.y = PI - a


func _face(u: Sim.Unit, dt_hint: float, ip: Vector2) -> Array:
	var f: Array = facing.get(u.id, [ip, 0.0, 0.0, 0.0])
	var yaw: float = f[1]
	var moved: Vector2 = ip - f[0]
	var want := yaw
	var aim: float = f[4] if f.size() > 4 else 0.0
	var archer: bool = ANIM_STYLE.get(u.type, 0) == 2
	if u.target != null and u.target.alive and (u.pos.distance_to(u.target.pos) < 40 or (archer and aim > 0.05)):
		var d: Vector2 = u.target.pos - u.pos
		want = atan2(d.x, d.y) + (1.2 * aim if archer else 0.0)   # archers stand side-on to shoot
	var spd: float = smooth[u.id][1] if smooth.has(u.id) else moved.length() / maxf(dt_hint, 0.001)
	if moved.length() > 0.02 and spd > 3.0:
		want = atan2(moved.x, moved.y)
	yaw = lerp_angle(yaw, want, clampf(dt_hint * 9.0, 0.0, 1.0))
	var step := moved.length()
	# a troop trading blows stands its ground: the crowd nudging it doesn't start a walk cycle
	var walking := spd > (7.0 if u.planted else 3.0)
	# stride: one full step cycle per STRIDE world units, scaled with the body
	var stride: float = STRIDE * STRIDE_SCALE.get(u.type, 1.0)
	var phase: float = fmod(f[2] + step * K * TAU / stride, TAU * 8.0)
	var amp: float = move_toward(f[3], 0.6 if walking else 0.0, dt_hint * 5.0)
	if not walking and amp > 0.0:
		phase = move_toward(phase, round(phase / PI) * PI, dt_hint * 6.0)   # settle the feet together
	facing[u.id] = [ip, yaw, phase, amp, f[4] if f.size() > 4 else 0.0]
	return [yaw, walking, phase, amp]


## Per-unit animation data for the shader: stride phase, swing, strike, style + engagement.
func _walk_of(u: Sim.Unit) -> Color:
	var f: Array = facing.get(u.id, [Vector2.ZERO, 0.0, 0.0, 0.0])
	var style: int = ANIM_STYLE.get(u.type, 0)
	var engaged := false
	if u.target != null and u.target.alive and style > 0:
		var reach: float = u.d.range + u.target.d.get("r", 8.0) + 6.0 if u.target is Sim.Unit else u.d.range + 24.0
		engaged = u.pos.distance_to(u.target.pos) <= reach
	var aim: float = move_toward(f[4] if f.size() > 4 else 0.0, 1.0 if engaged else 0.0, get_process_delta_time() * 6.0)
	f.resize(5)
	f[4] = aim
	facing[u.id] = f
	var r := 0.0
	if engaged:
		var rate: float = u.d.rate
		var since: float = rate - u.cd          # seconds since the last blow
		match style:
			1:      # raise over 0.35 s, hold a beat, cut down so the blade lands on the blow
				if u.cd > 0.09:
					r = smoothstep(0.0, 1.0, clampf((0.45 - u.cd) / 0.35, 0.0, 1.0))
				else:
					r = u.cd / 0.09
				# alternate an overhead chop with a sideways slash, blow by blow
				var n := int(round((sim.game_time + u.cd) / maxf(rate, 0.1))) + u.id
				r += 2.0 * float(n % 2)
			4:   # wind up just before the blow, strike through right after it
				r = maxf(clampf(1.0 - u.cd / 0.3, 0.0, 1.0), clampf(1.0 - since / 0.16, 0.0, 1.0))
			2:      # nock, draw over the last 0.8 s, hold; on the loose the hand flies back, then nock again
				if since < 0.3:
					r = 1.25 - since / 0.3 * 1.25
				else:
					r = smoothstep(0.0, 1.0, clampf(1.0 - (u.cd - 0.1) / 0.8, 0.0, 1.0))
			5:      # crossbow: kicks on the loose, dips while it is spanned, back up in time for the shot
				r = clampf(1.0 - since / 0.2, 0.0, 1.0) * 0.4
				if since > 0.4:
					r = -smoothstep(0.0, 1.0, clampf((since - 0.4) / 0.4, 0.0, 1.0)) * smoothstep(0.0, 1.0, clampf((u.cd - 0.2) / 0.5, 0.0, 1.0))
				r = (r + 1.0) * 0.5   # 0.5 is level, below it dips, above it kicks up
			3:
				r = maxf(clampf(1.0 - u.cd / 0.35, 0.0, 1.0), clampf(1.0 - since / 0.3, 0.0, 1.0))
	return Color(f[2], f[3], r, style + aim * 0.98)


## Where to draw a unit this frame: between its last two sim steps (the sim ticks at a
## fixed rate, the screen as fast as it can), so motion stays smooth at any frame rate.
## Drawn positions glide after the simulated ones: sleepy Gloam that think only every few
## ticks, tile-to-tile steering and crowd nudges would otherwise read as jerks and twitches.
var smooth := {}   # unit id -> [drawn position, smoothed speed in px/s]
const GLIDE := 12.0
func _glide(u: Sim.Unit, dt: float, ip: Vector2) -> Vector2:
	var sm: Array = smooth.get(u.id, [ip, 0.0])
	var sp: Vector2 = sm[0]
	if sp.distance_to(ip) > 3.0 * Defs.T or dt <= 0.0:
		sp = ip   # a jump (spawn, load, teleport): don't slide across the map
	else:
		var np := sp.lerp(ip, 1.0 - exp(-dt * GLIDE))
		var spd := lerpf(float(sm[1]), np.distance_to(sp) / dt, 1.0 - exp(-dt * 6.0))
		sm[1] = spd
		sp = np
	sm[0] = sp
	smooth[u.id] = sm
	return sp


func _unit_xform(u: Sim.Unit, dt: float) -> Transform3D:
	var ip: Vector2 = _glide(u, dt, u.prev.lerp(u.pos, main.sim_alpha))
	var fw := _face(u, dt, ip)
	var yaw: float = fw[0]
	var p := w(ip)
	p.y = absf(sin(fw[2])) * 0.04 * fw[3]   # a small bob on every step
	var lean := 0.0
	if u.target != null and u.target.alive and u.d.get("melee", false) and u.planted:
		# step into the blow and lean over it, easing out after
		var since: float = u.d.rate - u.cd
		var k: float = clampf(1.0 - since / 0.28, 0.0, 1.0) if since < 0.28 else clampf(1.0 - u.cd / 0.1, 0.0, 1.0) * 0.6
		k = k * k * (3.0 - 2.0 * k)
		var d: Vector2 = (u.target.pos - u.pos).normalized()
		p += Vector3(d.x, 0, d.y) * 0.1 * k
		lean = 0.16 * k
	elif u.team == Defs.Team.GLOAM and u.hit > 0.0:
		lean = -0.25 * u.hit / 0.12   # flinch back when struck
	var basis := Basis(Vector3.UP, yaw)
	if lean != 0.0:
		basis = basis * Basis(Vector3.RIGHT, lean)
	return Transform3D(basis, p)


## Nests stay on the map once you have seen them, like buildings, with a green glow.
func _sync_nests() -> void:
	var alive := {}
	for n in sim.nests:
		if not n.alive:
			continue
		var tx := int(n.pos.x / Defs.T)
		var ty := int(n.pos.y / Defs.T)
		if sim.fog_seen[ty * MW + tx] == 0:
			continue
		alive[n.id] = true
		if not nest_nodes.has(n.id):
			var bk: Dictionary = models.get_baked("nest")
			var mi := MeshInstance3D.new()
			mi.mesh = bk.mesh
			mi.position = w(n.pos)
			mi.rotation.y = float(n.id % 7)
			unit_root.add_child(mi)
			var l := OmniLight3D.new()
			l.light_color = Color("#9aff5a")
			l.light_energy = 1.6
			l.omni_range = 3.0
			l.shadow_enabled = false
			l.position = Vector3(0, 0.9, 0)
			mi.add_child(l)
			nest_nodes[n.id] = mi
		var hurt: float = 1.0 - n.hp / n.max_hp
		nest_nodes[n.id].scale = Vector3.ONE * (1.0 + 0.04 * sin(Time.get_ticks_msec() / 260.0 + n.id)) * (1.0 - hurt * 0.25)
	for id in nest_nodes.keys():
		if not alive.has(id):
			nest_nodes[id].queue_free()
			nest_nodes.erase(id)


func _sync_units() -> void:
	var dt := get_process_delta_time()
	var lists := {}
	for t in troop_mm:
		lists[t] = [[], []]
	for u in sim.units:
		if u.team != TEAM_PLAYER or not lists.has(u.type):
			continue
		var l: Array = lists[u.type]
		l[0].append(_unit_xform(u, dt))
		l[1].append(_walk_of(u))
	_fill_walkers(troop_mm, lists)
	_prune_t -= dt
	if _prune_t <= 0.0:   # forget the walk state of the dead now and then
		_prune_t = 5.0
		var keep := {}
		var keep_s := {}
		for u in sim.units:
			if u.alive and facing.has(u.id):
				keep[u.id] = facing[u.id]
			if u.alive and smooth.has(u.id):
				keep_s[u.id] = smooth[u.id]
		facing = keep
		smooth = keep_s


## The Gloam are drawn with one MultiMesh per kind, only where your people can see them.
func _sync_gloam() -> void:
	var dt := get_process_delta_time()
	var lists := {}
	for t in GLOAM_KINDS:
		lists[t] = [[], []]
	var view: Rect2 = main.view_rect_px().grow(48)
	for u in sim.units_in_rect(view):
		if u.team != TEAM_GLOAM or not u.alive or u.state == Sim.STATE_NEST or not sim.visible_at(u.pos):
			continue
		var l: Array = lists[u.type]
		l[0].append(_unit_xform(u, dt))
		l[1].append(_walk_of(u))
	if sim.diff.get("admin", false) and sim.sleep_cells.size() == Sim.AW * Sim.AW:
		# Admin sees everything, sleepers parked in the quiet wilds included
		var cs := float(Sim.ACT * T)
		for cy in range(maxi(int(view.position.y / cs), 0), mini(int(view.end.y / cs) + 1, Sim.AW)):
			for cx in range(maxi(int(view.position.x / cs), 0), mini(int(view.end.x / cs) + 1, Sim.AW)):
				for u in sim.sleep_cells[cy * Sim.AW + cx]:
					if u.alive and view.has_point(u.pos):
						var l: Array = lists[u.type]
						l[0].append(_unit_xform(u, dt))
						l[1].append(_walk_of(u))
	_fill_walkers(gloam_mm, lists)


func _fill_walkers(mms: Dictionary, lists: Dictionary) -> void:
	for t in lists:
		var xs: Array = lists[t][0]
		var ws: Array = lists[t][1]
		var mm: MultiMesh = mms[t].multimesh
		if mm.instance_count < xs.size():
			mm.instance_count = maxi(64, xs.size() * 2)
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_custom_data(i, ws[i])
		mm.visible_instance_count = xs.size()


func _sync_rings() -> void:
	var xs := []
	for s in main.selected:
		if s is Sim.Unit:
			var r: float = s.d.r * K * 1.7
			xs.append(Transform3D(Basis.from_scale(Vector3(r, 0.05, r)), w(s.pos, 0.03)))
		elif s is Sim.Building:
			var r2: float = maxf(s.d.w, s.d.h) * 0.75
			xs.append(Transform3D(Basis.from_scale(Vector3(r2, 0.05, r2)), Vector3(s.tx + s.d.w / 2.0, 0.03, s.ty + s.d.h / 2.0)))
	var mm := ring_mm.multimesh
	if mm.instance_count < xs.size():
		mm.instance_count = xs.size() * 2
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
	mm.visible_instance_count = xs.size()


func _sync_fx() -> void:
	var arrows := []
	var fires := []
	for s in sim.shots:
		var f: float = clampf(s.t / s.dur, 0.0, 1.0)
		var a: Vector3 = w(s.from, 0.7)
		var b: Vector3 = w(s.to_pos, 0.4)
		var p := a.lerp(b, f)
		if s.splash > 0:
			p.y += sin(f * PI) * 1.2
			fires.append(Transform3D(Basis(), p))
		else:
			var arc := 0.35 + a.distance_to(b) * 0.12   # longer shots fly higher
			p.y += sin(f * PI) * arc
			var dir := (b - a) + Vector3(0, arc * PI * cos(f * PI), 0)   # nose follows the arc
			if dir.length() > 0.01 and absf(dir.normalized().y) < 0.99:
				arrows.append(Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), p))
	_fill(arrow_mm.multimesh, arrows)
	_fill(fire_mm.multimesh, fires)
	var mm := burst_mm.multimesh
	var n := sim.bursts.size()
	if mm.instance_count < n:
		mm.instance_count = n * 2
	for i in n:
		var pb: Dictionary = sim.bursts[i]
		var c: Color = pb.c
		var life: float = clampf(pb.t * 2.0, 0.2, 1.0)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * life), Vector3(pb.p.x * K, 0.35 + (1.0 - life) * 0.5, pb.p.y * K)))
		mm.set_instance_color(i, c)
	mm.visible_instance_count = n


func _fill(mm: MultiMesh, xs: Array) -> void:
	if mm.instance_count < xs.size():
		mm.instance_count = xs.size() * 2
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
	mm.visible_instance_count = xs.size()


# ---------------------------------------------------------------- placement preview

func _update_ghost() -> void:
	var t: String = main.placing
	if t == "":
		ghost.visible = false
		return
	var kind := t
	if Defs.BUILDINGS[t].has("gate"):
		kind = "gate_frame"
	elif Defs.BUILDINGS[t].has("wall"):
		kind = t + "_post"
	ghost.rotation.y = PI / 2 if t == "gate_v" else 0.0
	if ghost_kind != kind:
		ghost.mesh = models.get_baked(kind).mesh
		ghost_kind = kind
	var d: Dictionary = Defs.BUILDINGS[t]
	var g: Vector2i = main.ghost_tile()
	var ok: bool = sim.can_place(t, g.x, g.y) and sim.why_not(t) == ""
	ghost.position = Vector3(g.x + d.w / 2.0, 0.02, g.y + d.h / 2.0)
	ghost_mat.set_shader_parameter("tint", Color(0.55, 1.0, 0.55, 0.5) if ok else Color(1.0, 0.45, 0.4, 0.5))
	ghost.visible = true


## Tints tiles on the ground: the warm zone you may build in, the footprint, the tiles a
## gatherer or farm would harvest (and those already taken), or a selected gatherer's tiles.
func _update_overlay() -> void:
	var key := ""
	var sel_b: Sim.Building = main.selected_building()
	if main.placing != "":
		var g: Vector2i = main.ghost_tile()
		key = "p%s%d,%d,%d" % [main.placing, g.x, g.y, sim.buildings.size()]
	elif sel_b != null and (sel_b.d.has("gather") or sel_b.d.has("field")):
		key = "s%d,%d" % [sel_b.id, sim.buildings.size()]
	ground_mat.set_shader_parameter("overlay_alpha", 0.0 if key == "" else 1.0)
	if key == overlay_key:
		return
	overlay_key = key
	if key == "":
		return
	overlay_img.fill(Color(0, 0, 0, 0))
	var m := sim.map
	if main.placing != "":
		var t: String = main.placing
		var d: Dictionary = Defs.BUILDINGS[t]
		var g: Vector2i = main.ghost_tile()
		for b in sim.buildings:
			if b.d.has("warm"):
				var c := Vector2(b.tx + b.d.w / 2.0, b.ty + b.d.h / 2.0)
				var r: float = b.d.warm
				for y in range(int(c.y - r) - 1, int(c.y + r) + 2):
					for x in range(int(c.x - r) - 1, int(c.x + r) + 2):
						if m.in_map(x, y) and Vector2(x + 0.5, y + 0.5).distance_to(c) <= r:
							overlay_img.set_pixel(x, y, Color(1.0, 0.62, 0.25, 0.14))
		var res_t := -1
		var tiles := []
		if d.has("gather"):
			res_t = d.gather
			for y in range(-3, 4):
				for x in range(-3, 4):
					if x * x + y * y <= 10:
						tiles.append(Vector2i(g.x + x, g.y + y))
		elif d.has("field"):
			res_t = d.field
			for y in range(g.y - 1, g.y + d.h + 1):
				for x in range(g.x - 1, g.x + d.w + 1):
					tiles.append(Vector2i(x, y))
		for p in tiles:
			if m.in_map(p.x, p.y) and m.t_at(p.x, p.y) == res_t:
				var taken: bool = m.claim[p.y * MW + p.x] != 0
				overlay_img.set_pixel(p.x, p.y, Color(0.55, 0.12, 0.1, 0.55) if taken else Color(1.0, 0.85, 0.35, 0.5))
		var ok: bool = sim.can_place(t, g.x, g.y) and sim.why_not(t) == ""
		for y in range(g.y, g.y + d.h):
			for x in range(g.x, g.x + d.w):
				if m.in_map(x, y):
					overlay_img.set_pixel(x, y, Color(0.4, 0.95, 0.4, 0.6) if ok else Color(1.0, 0.3, 0.25, 0.6))
	else:
		for i in m.claim.size():
			if m.claim[i] == sel_b.id:
				overlay_img.set_pixel(i % MW, i / MW, Color(1.0, 0.85, 0.35, 0.45))
	overlay_tex.update(overlay_img)
