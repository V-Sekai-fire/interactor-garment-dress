# Media shots: a body of the dataset (DRESS_BODY) wearing the dress made for it (DRESS_JSON, or ../dress/dress.json),
# drawn with the dress's checked toon material and light, from the front and three quarters, 1920 x 1080.
# Run: DRESS_BODY=name DRESS_JSON=path godot --path . --script shots.gd -- --out DIR   (needs a window)
extends SceneTree
const Build = preload("res://dress_build.gd")
const SIZE := Vector2i(1920, 1080)
var vp: SubViewport
var cam: Camera3D

func _initialize() -> void:
	vp = SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("2a2d34")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.35, 0.35, 0.38)
	vp.add_child(env)
	cam = Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.0 / PI * 3.0
	sun.rotation = Vector3(deg_to_rad(-30), deg_to_rad(20), 0)
	vp.add_child(sun)
	run.call_deferred()

func run() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[a.find("--out") + 1] if a.has("--out") else "/tmp/"
	var parts := Build.load_parts()
	var u: Dictionary = await Build.union(vp, parts)
	var mesh := Build.simplify(u.mesh)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://dress_view.gdshader")
	var t := Build.texture()
	mat.set_shader_parameter("tex", t)
	mat.set_shader_parameter("tex_linear", t)
	var dress := MeshInstance3D.new()
	dress.mesh = mesh
	dress.material_override = mat
	vp.add_child(dress)
	var body := MeshInstance3D.new()
	body.mesh = Build.body_mesh()
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color("b9a89c")
	skin.roughness = 0.8
	body.material_override = skin
	vp.add_child(body)
	var box := body.mesh.get_aabb()
	var c := box.get_center()
	var dist := box.size.y * 2.1
	var name := OS.get_environment("DRESS_BODY")
	var views := [["front", 0.0]] if a.has("--front-only") else [["front", 0.0], ["three-quarter", 35.0]]
	for view in views:
		var yaw := deg_to_rad(view[1])
		cam.position = c + Vector3(sin(yaw), 0.12, cos(yaw)) * dist
		cam.look_at_from_position(cam.position, c)
		for i in 4:
			await process_frame
		vp.get_texture().get_image().save_png(out + "%s-%s.png" % [name if name != "" else "reference", view[0]])
	quit()
