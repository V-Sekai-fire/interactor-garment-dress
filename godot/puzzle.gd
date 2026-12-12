# Spike 6011, the PuzzlePole UV test: the body's parts (bodice, peplum, skirt, hem bands, petticoat) carry a
# PuzzlePole (calib-targets; the PuzzleBoard pattern wrapped round a cylinder, seamless) in UV2, the channel the
# dev/csg-vertex-attributes patch carries through the booleans. The union (simplified, as shipped) is drawn unlit
# from 8 directions around it, 1920 x 1080 each, into ../level2/puzzle/; puzzle_check.py decodes them.
# Needs a real window: godot-host godot --path . --script puzzle.gd [-- --drop-uv2]
#   --drop-uv2 is the planted lane: UV2 zeroed on the union, as a CSG without the patch leaves it; nothing may decode.
extends SceneTree

const Build = preload("res://dress_build.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var geo: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Build.dir() + "puzzlepole.json"))
	var parts := Build.load_parts()
	var top := -INF
	var bottom := INF
	for q in parts:
		if q.name in Build.BODY:
			for ring in q.rings:
				for p in ring:
					top = maxf(top, p[2])
					bottom = minf(bottom, p[2])
	geo.top = top
	geo.length = top - bottom
	Build.puzzle = geo
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var out: Dictionary = await Build.union(vp, parts)
	var mesh := Build.simplify(out.mesh)
	var drop := OS.get_cmdline_user_args().has("--drop-uv2")
	if drop:
		var arr := mesh.surface_get_arrays(0)
		var z := PackedVector2Array()
		z.resize(arr[Mesh.ARRAY_VERTEX].size())
		arr[Mesh.ARRAY_TEX_UV2] = z
		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.5, 0.5, 0.5)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	vp.add_child(env)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://dress_view.gdshader")
	var img := Image.load_from_file(Build.dir() + "puzzlepole.png")
	img.convert(Image.FORMAT_RGB8)
	img.generate_mipmaps()
	mat.set_shader_parameter("puzzle_tex", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("mode", 5)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	vp.add_child(mi)
	var cam := Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	var dir := Build.dir() + "../level2/puzzle/"
	DirAccess.make_dir_recursive_absolute(dir)
	var lane := "drop-uv2" if drop else "dress"
	for k in 8:
		var yaw := TAU * k / 8
		var pos := Vector3(sin(yaw), 0.0, cos(yaw)) * 1.1 + Vector3(0, 0.30, 0)
		cam.look_at_from_position(pos, Vector3(0, 0.24, 0))
		for f in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(dir + "%s-%d.png" % [lane, k * 45])
	print("wrote 8 views to level2/puzzle/ (%s)" % lane)
	quit()
