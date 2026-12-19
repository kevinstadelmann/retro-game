extends Node3D
## Dev tool for the catalog: renders a portrait of any baked model on a transparent background.
## godot --path . --resolution 640x640 res://tools/portraits.tscn -- --out /tmp/p warden fisher nest

var models := Models.new()

func _ready() -> void:
	get_viewport().transparent_bg = true
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#8a90a8")
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#ffd9a8")
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50, -35, 0)
	add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 28
	add_child(cam)
	cam.current = true
	RenderingServer.global_shader_parameter_set("fog_world", Vector2(1, 1))
	var img := Image.create(4, 4, false, Image.FORMAT_R8)
	img.fill(Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	RenderingServer.global_shader_parameter_set("fog_vis_map", tex)
	RenderingServer.global_shader_parameter_set("fog_seen_map", tex)
	var args := OS.get_cmdline_user_args()
	var out: String = args[args.find("--out") + 1]
	DirAccess.make_dir_recursive_absolute(out)
	var kinds := args.slice(args.find("--out") + 2)
	var bust := kinds.has("--bust")   # icon framing: head and shoulders, no ground disc
	kinds.erase("--bust")
	for k in kinds:
		var holder := Node3D.new()
		add_child(holder)
		var ground := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		var bk: Dictionary = models.get_baked(k)
		var aabb: AABB = bk.mesh.get_aabb()
		var r := maxf(aabb.size.x, aabb.size.z) * 0.62 + 0.1
		cm.top_radius = r; cm.bottom_radius = r; cm.height = 0.04
		var gm := StandardMaterial3D.new()
		gm.albedo_color = Color("#4a5a30")
		cm.material = gm
		ground.mesh = cm
		ground.position.y = -0.02
		if not bust:
			holder.add_child(ground)
		var mi := MeshInstance3D.new()
		mi.mesh = bk.mesh
		holder.add_child(mi)
		for l in bk.lights:
			var ol := OmniLight3D.new()
			ol.position = l[0]; ol.light_color = l[1]; ol.light_energy = l[2]; ol.omni_range = l[3]
			holder.add_child(ol)
		var tgt := Vector3(0, aabb.size.y * 0.45, 0)
		var size := maxf(aabb.size.length(), 0.3)
		cam.position = tgt + Vector3(0.55, 0.62, 1.0).normalized() * size * 2.4
		if bust:
			tgt = Vector3(0, aabb.position.y + aabb.size.y * 0.7, 0)
			cam.position = tgt + Vector3(0.45, 0.22, 1.0).normalized() * aabb.size.y * 1.55
			sun.light_energy = 0.85
			e.ambient_light_energy = 0.45
		cam.look_at(tgt, Vector3.UP)
		for f in 5:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out + "/" + k + ".png")
		holder.queue_free()
		await get_tree().process_frame
	get_tree().quit()
