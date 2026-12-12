# Spike 6011, level 2: the dress (simplified union, 3,296 triangles) drawn with the material the colour checker
# passed (dress_view.gdshader at a light of 1/pi), from the front as the reference thumbnail, then the same view as
# part IDs for exact region masks. Each region's mean colour (CIEDE2000, Lab D50) is compared with the mean of the
# same region of the thumbnail (../level2/regions.json boxes): success is at most 10 in every region.
# Needs a real window: godot-host godot --path . --script level2.gd [-- --uv-off]
#   --uv-off is the planted lane: every vertex at its column's middle row, which must miss on the hem bands.
extends SceneTree

const Build = preload("res://dress_build.gd")
const Chart = preload("res://chart.gd")
const SIZE := Vector2i(1920, 1080)

var mat: ShaderMaterial
var vp: SubViewport

func _initialize() -> void:
	root.title = "Spike 6011 · level 2 render"
	# The thumbnail's size, off screen (a window is clamped to the display and the project's size).
	vp = SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_DISABLED
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.36, 0.36, 0.36)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	vp.add_child(env)
	var cam := Camera3D.new()
	cam.fov = 30
	cam.position = Vector3(0, 0.32, 1.38) # framed as the thumbnail: the dress about 850 px tall, centred
	cam.look_at_from_position(cam.position, Vector3(0, 0.245, 0))
	vp.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.0 / PI
	sun.rotation = Vector3(deg_to_rad(-30), deg_to_rad(20), 0) # from the front, above and to the right
	vp.add_child(sun)
	run.call_deferred()

func run() -> void:
	var parts := Build.load_parts()
	var out: Dictionary = await Build.union(vp, parts)
	var mesh := Build.simplify(out.mesh)
	mat = ShaderMaterial.new()
	mat.shader = load("res://dress_view.gdshader")
	var t := Build.texture()
	mat.set_shader_parameter("tex", t)
	mat.set_shader_parameter("tex_linear", t)
	mat.set_shader_parameter("planted", OS.get_cmdline_user_args().has("--uv-off"))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	vp.add_child(mi)
	var dir := Build.dir() + "../level2/"
	var lane := "uv-off" if OS.get_cmdline_user_args().has("--uv-off") else "dress"
	var shot := await grab()
	shot.save_png(dir + "render-%s.png" % lane)
	mat.set_shader_parameter("mode", 4)
	var ids := await grab()
	var ref := Image.load_from_file(dir + "thumbnail.jpeg")
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "regions.json"))
	var names := parts.map(func(q): return q.name)
	var record := {"lane": lane, "triangles": mesh.get_faces().size() / 3, "regions": {}}
	var ok := true
	for region in spec.regions:
		var want := {}
		for n in spec.regions[region].parts:
			want[names.find(n)] = true
		var ours := mean_lab(shot, func(x, y): return want.has(roundi(ids.get_pixel(x, y).r8 / 8.0)) and ids.get_pixel(x, y).r8 % 8 == 0 and not is_bg(ids, x, y))
		var boxes: Array = spec.regions[region].boxes
		var theirs := mean_lab(ref, func(x, y): return boxes.any(func(b): return x >= b[0] and x < b[2] and y >= b[1] and y < b[3]))
		var de := Chart.de2000(theirs.lab, ours.lab)
		ok = ok and de <= 10.0
		record.regions[region] = {"dE00": snappedf(de, 0.01), "ours": ours.srgb, "reference": theirs.srgb, "pixels": ours.n}
		print("%-10s dE00 %5.2f  ours %s  reference %s  (%d px)" % [region, de, ours.srgb, theirs.srgb, ours.n])
	print("RESULT: ", "pass" if ok else "miss")
	var f := FileAccess.open(dir + "level2-%s.json" % lane, FileAccess.WRITE)
	f.store_string(JSON.stringify(record, " "))
	f.close()
	quit()

func is_bg(img: Image, x: int, y: int) -> bool:
	var c := img.get_pixel(x, y)
	return absf(c.r - c.g) < 0.01 and absf(c.g - c.b) < 0.01 and c.r > 0.2

func grab() -> Image:
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img

# The mean colour of the pixels `keep` accepts, averaged in linear light, as Lab D50 and as sRGB.
func mean_lab(img: Image, keep: Callable) -> Dictionary:
	var acc := Vector3.ZERO
	var n := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			if keep.call(x, y):
				var c := img.get_pixel(x, y)
				acc += Vector3(Chart.to_lin(c.r), Chart.to_lin(c.g), Chart.to_lin(c.b))
				n += 1
	if n == 0:
		return {"lab": [0.0, 0.0, 0.0], "srgb": [0, 0, 0], "n": 0}
	acc /= n
	var enc := func(v: float) -> int: return roundi(255.0 * (v * 12.92 if v <= 0.0031308 else 1.055 * pow(v, 1.0 / 2.4) - 0.055))
	return {"lab": Chart.lin_to_lab([acc.x, acc.y, acc.z]), "srgb": [enc.call(acc.x), enc.call(acc.y), enc.call(acc.z)], "n": n}
