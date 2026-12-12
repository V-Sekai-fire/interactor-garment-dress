# Spike 6011: our dress's silhouette from a grid of camera angles, for tracing the screencast's orbit
# (../level2/orbit.py). Unlit white on black, 480 x 270, fov 30, the camera orbiting the dress's centre.
# Run: godot --path . --script orbit.gd [-- --json other.json --out DIR --poses FILE]   (needs a window)
# --poses renders only the poses listed (one name a line, as y130_p+70), for the fit's quick scoring.
extends SceneTree
const Build = preload("res://dress_build.gd")
const SIZE := Vector2i(480, 270)
const YAWS := 36   # every 10 degrees
const PITCHES := [-10, 0, 10, 20, 30, 40, 50, 60, 70]
var vp: SubViewport
var cam: Camera3D

func _initialize() -> void:
	vp = SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	root.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	vp.add_child(env)
	cam = Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	run.call_deferred()

func arg(name: String, default: String) -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find(name)
	return a[i + 1] if i >= 0 and i + 1 < a.size() else default

func run() -> void:
	var src := arg("--json", "")
	var parts: Array = Build.load_parts() if src == "" else JSON.parse_string(FileAccess.get_file_as_string(src)).parts
	var out: Dictionary = await Build.union(vp, parts)
	var mesh := Build.simplify(out.mesh)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color.WHITE
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	vp.add_child(mi)
	var aabb := mesh.get_aabb()
	var c := aabb.get_center()
	var dist := 1.6
	var dir := arg("--out", Build.dir() + "../level2/orbit-ours/")
	DirAccess.make_dir_recursive_absolute(dir)
	var only := {}
	var poses_file := arg("--poses", "")
	if poses_file != "":
		for k in FileAccess.get_file_as_string(poses_file).split("\n", false):
			only[k] = true
	for p in PITCHES:
		for k in YAWS:
			if not only.is_empty() and not only.has("y%03d_p%+03d" % [k * 10, p]):
				continue
			var yaw := deg_to_rad(k * 360.0 / YAWS)
			var pr := deg_to_rad(float(p))
			cam.position = c + Vector3(sin(yaw) * cos(pr), sin(pr), cos(yaw) * cos(pr)) * dist
			cam.look_at_from_position(cam.position, c)
			await process_frame
			await process_frame
			vp.get_texture().get_image().save_png(dir + "y%03d_p%+03d.png" % [k * 10, p])
	print("wrote %d views to %s" % [YAWS * PITCHES.size() if only.is_empty() else only.size(), dir])
	quit()
