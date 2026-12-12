# Spike 6011 viewer, kept warm: one Godot process that builds the dress through CSG (dress_build.gd), shows the
# union with what it kept, and rebuilds when ../dress/dress.json changes (each build also writes dress.glb).
# 1280 x 720, in the Chibifire design system (res://look, res://fonts: ./setup_design.sh).
# Run: godot --path . --script viewer.gd [-- --observatory] [--shot OUT.png]   (drag to orbit, wheel to zoom)
#   --shot saves the window after the first build and quits, printing FIT ok or the controls that leave the window.
extends SceneTree

const Look = preload("res://look/look.gd")
const Build = preload("res://dress_build.gd")
const SIZE := Vector2i(1280, 720)
const MODES := ["Texture by UV", "Part by UV2", "Vertex colour", "Bone"]

var parts: Array = []
var mtime := 0
var building := false
var skel: Skeleton3D
var mesh_node: MeshInstance3D
var shader_mat: ShaderMaterial
var cam_pivot: Node3D
var cam: Camera3D
var yaw := 0.0
var pitch := -0.15
var dist := 1.25
var dragging := false
var turn := true
var posed := false

var big: Label
var lines: Array[Label] = []
var attr_rows := {}
var parts_label: Label
var open_label: Label
var chart_label: Label
var xray := false
var xray_mat: ShaderMaterial
var overlaps: Node3D
var overlap_count := [0, 0]
var below := false
var status: Label
var mode_buttons: Array[Button] = []
var planted_button: Button
var pose_button: Button
var turn_button: Button
var shot := ""
# For the orbit fit (../level2/fit.py), driven over MCP: builds counts finished rebuilds (gates included),
# rebuild() forces one, and request_silhouettes() renders orbit.gd's silhouettes off screen; sil_done counts them.
var builds := 0
var sil_done := 0
var sil_vp: SubViewport

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--observatory"):
		Look.scheme("observatory")
	if args.has("--shot") and args.find("--shot") + 1 < args.size():
		shot = args[args.find("--shot") + 1]
	root.title = "Spike 6011 · cute dress through Godot CSG"
	root.size = SIZE
	Look.fit(root, SIZE)
	root.theme = Look.make()
	var ground := Look.sky(root)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, Look.T.SPACE_PAGE_COMPACT)
	ground.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Look.GAP)
	margin.add_child(row)
	var view := view_panel()
	row.add_child(side_panel())
	row.add_child(view)
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	timer.timeout.connect(watch)
	root.add_child(timer)
	watch.call_deferred()

# The 3D view: a card holding a SubViewport with the skinned union, a light and an orbit camera.
func view_panel() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	col.add_child(Look.kicker("Spike 6011 · Godot CSG with vertex attributes"))
	var h := Label.new()
	h.text = "Cute dress, built warm"
	Look.heading(h, Look.T.FONT_SIZE_PANEL_HEADING)
	Look.fixed(h, 1)
	col.add_child(h)
	var frame := PanelContainer.new()
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_stylebox_override("panel", Look.box(Look.c("card"), int(Look.t("RADIUS_CARD")), Look.c("line"), 1))
	col.add_child(frame)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.gui_input.connect(view_input)
	frame.add_child(svc)
	var vp := SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_4X
	vp.own_world_3d = true
	svc.add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Look.c("card")
	# Lit as the colour checker passed it (chart.gd): one white light at 1/pi, no ambient, linear tonemap.
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-40), deg_to_rad(30), 0)
	sun.light_energy = 1.0 / PI
	sun.shadow_enabled = false
	vp.add_child(sun)
	cam_pivot = Node3D.new()
	cam_pivot.position = Vector3(0, 0.25, 0)
	vp.add_child(cam_pivot)
	cam = Camera3D.new()
	cam.fov = 35
	cam_pivot.add_child(cam)
	place_camera()
	skel = Build.skeleton()
	vp.add_child(skel)
	mesh_node = MeshInstance3D.new()
	skel.add_child(mesh_node)
	mesh_node.skeleton = NodePath("..")
	shader_mat = ShaderMaterial.new()
	shader_mat.shader = load("res://dress_view.gdshader")
	var pc := PackedColorArray()
	for i in 12:
		pc.append(Look.t("PART_MASK_%02d" % (i + 1)))
	shader_mat.set_shader_parameter("part_colours", pc)
	# X-ray: the cloth faint and see-through, every part in its own colour, so what is inside shows.
	xray_mat = ShaderMaterial.new()
	xray_mat.shader = Shader.new()
	xray_mat.shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform vec4 part_colours[12] : source_color;
varying vec2 v_uv2;
void vertex() { v_uv2 = UV2; }
void fragment() {
	ALBEDO = part_colours[int(round(v_uv2.x)) % 12].rgb;
	ALPHA = 0.12;
}"""
	xray_mat.set_shader_parameter("part_colours", pc)
	overlaps = Node3D.new()
	overlaps.visible = false
	skel.add_child(overlaps)
	set_texture()
	status = Label.new()
	status.text = "Building…"
	Look.muted(status)
	Look.fixed(status, 1)
	col.add_child(status)
	return col

# The side: what the union kept, how to look at it, and the build state.
func side_panel() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = Look.T.WINDOW_COLUMN
	col.add_theme_constant_override("separation", Look.GAP)
	var union := Look.card(col, "Union")
	big = Look.big(union, "triangles")
	for i in 2:
		var l := Label.new()
		Look.muted(l)
		Look.fixed(l, 1)
		union.add_child(l)
		lines.append(l)
	var kept := Look.card(col, "Kept through the boolean")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	kept.add_child(grid)
	for a in ["UV", "UV2", "Colour", "Bones", "Weights"]:
		var name := Label.new()
		name.text = a
		Look.fixed(name, 1, 90)
		var count := Label.new()
		Look.muted(count)
		Look.fixed(count, 1, 110)
		var tag := Label.new()
		Look.fixed(tag, 1, 60)
		for n in [name, count, tag]:
			grid.add_child(n)
		attr_rows[a] = [count, tag]
	parts_label = Label.new()
	Look.muted(parts_label)
	Look.fixed(parts_label, 1)
	kept.add_child(parts_label)
	open_label = Label.new()
	Look.fixed(open_label, 1)
	kept.add_child(open_label)
	var show := Look.card(col, "Show")
	chart_label = Label.new()
	Look.fixed(chart_label, 1)
	show.add_child(chart_label)
	read_chart()
	var modes := GridContainer.new()
	modes.columns = 2
	show.add_child(modes)
	for i in MODES.size():
		var b := Button.new()
		b.text = MODES[i]
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(set_mode.bind(i))
		modes.add_child(b)
		mode_buttons.append(b)
	var toggles := HBoxContainer.new()
	show.add_child(toggles)
	planted_button = toggle(toggles, "UV off", func(on): shader_mat.set_shader_parameter("planted", on))
	pose_button = toggle(toggles, "Arms", func(on): posed = on; pose())
	turn_button = toggle(toggles, "Turn", func(on): turn = on)
	toggle(toggles, "Below", func(on): below = on; place_camera())
	toggle(toggles, "X-ray", set_xray)
	turn_button.button_pressed = true
	set_mode(0)
	return col

func toggle(parent: Control, text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.toggled.connect(f)
	parent.add_child(b)
	return b

func set_mode(i: int) -> void:
	shader_mat.set_shader_parameter("mode", i)
	for k in mode_buttons.size():
		mode_buttons[k].set_pressed_no_signal(k == i)
	planted_button.disabled = i != 0

# Arms down 55 degrees, by bone pose: proof that the skin weights came through the union.
func pose() -> void:
	for b in [3, 4]:
		var s := -1.0 if b == 3 else 1.0
		skel.set_bone_pose_rotation(b, Quaternion(Vector3.BACK, s * deg_to_rad(55)) if posed else Quaternion.IDENTITY)

func view_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			dragging = e.pressed
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = maxf(0.4, dist * 0.9)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = minf(3.0, dist * 1.1)
		place_camera()
	elif e is InputEventMouseMotion and dragging:
		yaw -= e.relative.x * 0.01
		pitch = clampf(pitch - e.relative.y * 0.01, -1.3, 1.3)
		place_camera()

func place_camera() -> void:
	cam_pivot.rotation = Vector3(deg_to_rad(80) if below else pitch, yaw, 0)
	cam.position = Vector3(0, 0, dist)

func _process(delta: float) -> bool:
	if turn and not dragging and cam_pivot != null:
		yaw += delta * 0.4
		place_camera()
	return false

# Rebuild when the source changes; the window keeps drawing while the union is made (a build is ~30 ms).
func watch() -> void:
	var m := FileAccess.get_modified_time(Build.source())
	if m == mtime or building:
		return
	mtime = m
	building = true
	parts = Build.load_parts()
	var out: Dictionary = await Build.union(root, parts)
	building = false
	var full_tris := 0
	if out.mesh != null:
		full_tris = out.report.triangles
		out.mesh = Build.simplify(out.mesh)
		var ms: float = out.report.ms
		out.report = Build.report(out.mesh, parts)
		out.report.ms = ms
	var rep: Dictionary = out.report
	if out.mesh == null:
		status.text = "The union came out empty: a part is not closed · watching dress/dress.json for the next save"
		status.add_theme_color_override("font_color", Look.c("bad"))
		return
	var mesh: ArrayMesh = out.mesh
	mesh.surface_set_material(0, xray_mat if xray else shader_mat)
	mesh_node.mesh = mesh
	mesh_node.skin = skel.create_skin_from_rest_transforms()
	pose()
	set_texture()
	var err := Build.export_glb(root, mesh, Build.dir() + "dress.glb")
	big.text = str(rep.triangles)
	lines[0].text = "budget 3,572 · %d parts · cloth 2.5 mm, double-sided" % parts.size()
	lines[1].text = "union %d triangles, simplified to 1.1 mm · %.0f ms · %s" % [full_tris, rep.ms, Time.get_time_string_from_system()]
	for a in attr_rows:
		var n: int = rep.attributes.get(a, 0)
		attr_rows[a][0].text = "%d" % n
		attr_rows[a][1].text = "kept" if n > 0 else "lost"
		attr_rows[a][1].add_theme_color_override("font_color", Look.c("good") if n > 0 else Look.c("bad"))
	parts_label.text = "Parts found by UV2 %d of %d · bones weighted %d of %d" % [rep.parts.size(), parts.size(), rep.bones.size(), Build.BONES.size()]
	var open: Dictionary = rep.get("open", {})
	var shut: Array = open.keys().filter(func(k): return open[k] > 0)
	var welded: bool = rep.pieces.size() == 1
	var misses := Build.colour_misses(mesh, parts)
	var seams: Dictionary = await Build.seams(root, parts)
	var unsewn := seams.keys().filter(func(k): return seams[k] < 1.0)
	var clash: Dictionary = await Build.clashes(root, parts)
	var through := clash.keys().filter(func(k): return not clash[k].sewn)
	show_overlaps(clash)
	var loose := []
	for piece in rep.pieces.slice(1):
		loose.append_array(piece.parts)
	if not shut.is_empty():
		open_label.text = "Closed: %s cross the cloth" % ", ".join(shut)
	elif not misses.is_empty():
		open_label.text = "UVs miss the texture on %s" % ", ".join(misses.keys())
	elif not through.is_empty():
		open_label.text = "Passing through each other: %s" % ", ".join(through)
	elif not unsewn.is_empty():
		open_label.text = "Not sewn, would fall off: %s" % ", ".join(unsewn)
	elif not welded:
		open_label.text = "Not welded, %d pieces: %s would fall off" % [rep.pieces.size(), ", ".join(loose)]
	else:
		open_label.text = "Wearable, sewn, no clashes, every UV on its colour"
	open_label.add_theme_color_override("font_color", Look.c("good") if shut.is_empty() and welded and misses.is_empty() and unsewn.is_empty() and through.is_empty() else Look.c("bad"))
	status.remove_theme_color_override("font_color")
	status.text = "Watching dress/dress.json, a save rebuilds · dress.glb %s · drag to orbit, wheel to zoom" % ("written" if err == OK else "not written: " + error_string(err))
	builds += 1
	if shot != "":
		take_shot.call_deferred()

func rebuild() -> void:
	mtime = -1
	watch()

func request_silhouettes(poses: Array, out: String) -> void:
	_silhouettes.call_deferred(poses, out)

# The same camera as orbit.gd: fov 30, 480 x 270, 1.6 m from the mesh's centre, unlit white on black.
func _silhouettes(poses: Array, out: String) -> void:
	if sil_vp == null:
		sil_vp = SubViewport.new()
		sil_vp.size = Vector2i(480, 270)
		sil_vp.own_world_3d = true
		sil_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(sil_vp)
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_COLOR
		env.environment.background_color = Color.BLACK
		sil_vp.add_child(env)
		var c := Camera3D.new()
		c.fov = 30
		sil_vp.add_child(c)
		var mi := MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = mat
		sil_vp.add_child(mi)
	var mi: MeshInstance3D = sil_vp.get_child(2)
	var c: Camera3D = sil_vp.get_child(1)
	mi.mesh = mesh_node.mesh
	var centre := mi.mesh.get_aabb().get_center()
	DirAccess.make_dir_recursive_absolute(out)
	for k in poses:
		var yaw_r := deg_to_rad(float(k.substr(1, 3)))
		var pr := deg_to_rad(float(k.substr(6)))
		c.position = centre + Vector3(sin(yaw_r) * cos(pr), sin(pr), cos(yaw_r) * cos(pr)) * 1.6
		c.look_at_from_position(c.position, centre)
		await process_frame
		await process_frame
		sil_vp.get_texture().get_image().save_png(out + k + ".png")
	sil_done += 1

func take_shot() -> void:
	turn = false
	yaw = 0.5
	below = OS.get_cmdline_user_args().has("--below")
	place_camera()
	for i in 30:
		await process_frame
	root.get_texture().get_image().save_png(shot)
	var bad := []
	var win := Rect2(Vector2.ZERO, Vector2(SIZE))
	for n in root.find_children("*", "Control", true, false):
		var c := n as Control
		if c.is_visible_in_tree() and not win.grow(1).encloses(c.get_global_rect()):
			bad.append("%s %s" % [c.name, c.get_global_rect()])
	print("FIT ok" if bad.is_empty() else "FIT FAIL " + str(bad))
	quit()

func set_texture() -> void:
	var t := Build.texture()
	shader_mat.set_shader_parameter("tex", t)
	shader_mat.set_shader_parameter("tex_linear", t)

# The colour checker's last record (chart.gd writes chart.json): the material in texture mode is the one it scored.
func read_chart() -> void:
	var rec = JSON.parse_string(FileAccess.get_file_as_string(Build.dir() + "chart.json"))
	if not rec is Dictionary or not rec.has("lanes"):
		chart_label.text = "Colour checker not run: chart.gd"
		chart_label.add_theme_color_override("font_color", Look.c("warn"))
		return
	var lit: float = rec.lanes[0].mean
	var shade: float = rec.lanes[1].mean
	var ok: bool = lit <= 2.0 and shade <= 2.0 and rec.lanes[2].mean > 2.0 and rec.lanes[3].mean > 2.0
	chart_label.text = "Colour checker dE00: lit %.2f · shade %.2f · %s" % [lit, shade, "pass" if ok else "fail"]
	chart_label.add_theme_color_override("font_color", Look.c("good") if ok else Look.c("bad"))

# X-ray on: the cloth see-through and the CSG overlaps drawn solid on top of it, green where a part is sewn to its
# parent, red where two parts pass through each other.
func set_xray(on: bool) -> void:
	xray = on
	if mesh_node.mesh != null:
		mesh_node.mesh.surface_set_material(0, xray_mat if on else shader_mat)
	overlaps.visible = on
	if on:
		status.text = "X-ray: sewn overlaps in green (%d), parts passing through each other in red (%d)" % overlap_count
	else:
		status.text = "Watching dress/dress.json, a save rebuilds · drag to orbit, wheel to zoom"

func show_overlaps(clash: Dictionary) -> void:
	for c in overlaps.get_children():
		c.queue_free()
	overlap_count = [0, 0]
	for k in clash:
		if clash[k].mesh == null:
			continue
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.no_depth_test = true
		m.render_priority = 1
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Look.c("good") if clash[k].sewn else Look.c("bad")
		var mi := MeshInstance3D.new()
		mi.mesh = clash[k].mesh
		mi.material_override = m
		overlaps.add_child(mi)
		overlap_count[0 if clash[k].sewn else 1] += 1
