# Spike 6011, the colour checker in Godot: the 24 ColorChecker Classic patches (../chart/colorchecker2005.csv),
# each a 4 x 4 sRGB texture on a quad, drawn with the dress's own material (dress_view.gdshader) and light, read
# back from the window, and scored in CIEDE2000 against the patch (lit, light in front) and against the patch
# times the shade colour in linear light (shade, light behind). Nothing is scored against the reference until
# this passes: mean at most 2 in both lanes; the planted lanes (textures read as linear) must miss.
# Needs a real window (no --headless): godot-host godot --path . --script chart.gd [-- --energy E] [--scan]
#   --scan finds the light energy on the chart (0.1 to 1, step 0.01) and prints the best; chart.json gets the record.
extends SceneTree

const SHADE := [200, 180, 210]
const W := 600
const H := 400

var patches := []
var light: DirectionalLight3D
var mat_of := []

func _initialize() -> void:
	root.size = Vector2i(W, H)
	root.title = "Spike 6011 · colour checker through the dress's material"
	root.msaa_3d = Viewport.MSAA_DISABLED
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	root.use_debanding = false
	var f := FileAccess.open(ProjectSettings.globalize_path("res://") + "../chart/colorchecker2005.csv", FileAccess.READ)
	f.get_csv_line()
	while not f.eof_reached():
		var r := f.get_csv_line()
		if r.size() < 8:
			continue
		patches.append({"no": int(r[0]), "name": r[1], "lab": [float(r[2]), float(r[3]), float(r[4])],
			"srgb": [int(r[5]), int(r[6]), int(r[7])]})
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.35, 0.35)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	root.add_child(env)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 4.0
	cam.position = Vector3(0, 0, 5)
	root.add_child(cam)
	light = DirectionalLight3D.new()
	light.shadow_enabled = false
	root.add_child(light)
	var shader: Shader = load("res://dress_view.gdshader")
	for i in patches.size():
		var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
		var s: Array = patches[i].srgb
		img.fill(Color8(s[0], s[1], s[2]))
		var t := ImageTexture.create_from_image(img)
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("tex", t)
		m.set_shader_parameter("tex_linear", t)
		var q := MeshInstance3D.new()
		q.mesh = QuadMesh.new()
		q.mesh.size = Vector2(1, 1)
		q.material_override = m
		q.position = Vector3((i % 6) - 2.5, 1.5 - (i / 6), 0)
		root.add_child(q)
		mat_of.append(m)
	run.call_deferred()

func lane(front: bool, energy: float, linear: bool) -> Dictionary:
	light.rotation = Vector3.ZERO if front else Vector3(0, PI, 0) # the light shines along its -Z
	light.light_energy = energy
	for m in mat_of:
		m.set_shader_parameter("linear_lane", linear)
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var sx := float(img.get_width()) / W
	var sy := float(img.get_height()) / H
	var shade_lin := SHADE.map(func(v): return to_lin(v / 255.0))
	var rows := []
	var total := 0.0
	var worst := 0.0
	for i in patches.size():
		var p: Dictionary = patches[i]
		var c := img.get_pixel(int(((i % 6) + 0.5) * 100 * sx), int(((i / 6) + 0.5) * 100 * sy))
		var got := [roundi(c.r * 255), roundi(c.g * 255), roundi(c.b * 255)]
		var want: Array = p.lab if front else lin_to_lab([to_lin(p.srgb[0] / 255.0) * shade_lin[0], to_lin(p.srgb[1] / 255.0) * shade_lin[1], to_lin(p.srgb[2] / 255.0) * shade_lin[2]])
		var de := de2000(want, srgb_to_lab(got))
		total += de
		worst = maxf(worst, de)
		rows.append({"no": p.no, "name": p.name, "got": got, "de": snappedf(de, 0.01)})
	return {"light": "front" if front else "back", "energy": energy, "tex": "linear" if linear else "srgb",
		"mean": total / patches.size(), "max": worst, "rows": rows}

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var energy := 1.0
	if args.has("--energy"):
		energy = float(args[args.find("--energy") + 1])
	var record := {"engine": Engine.get_version_info().string, "shade": SHADE}
	if args.has("--scan"):
		var best := {"mean": INF}
		var scan := []
		var e := 0.1
		while e <= 1.0001:
			var r: Dictionary = await lane(true, e, false)
			scan.append([snappedf(e, 0.01), snappedf(r.mean, 0.01)])
			if r.mean < best.mean:
				best = r
			e += 0.01
		print("scan (energy, lit mean): ", scan)
		energy = best.energy
		record.scan = scan
	record.energy = energy
	record.lanes = []
	var ok := true
	for spec in [[true, false, true], [false, false, true], [true, true, false], [false, true, false]]:
		var r: Dictionary = await lane(spec[0], energy, spec[1])
		var passed: bool = r.mean <= 2.0
		var as_wanted: bool = passed == spec[2]
		ok = ok and as_wanted
		var worst_row = r.rows.reduce(func(a, b): return a if a.de >= b.de else b)
		print("%-6s %-7s energy %.2f  mean %5.2f  max %5.2f (%d %s)  %s" % [r.light, r.tex, energy, r.mean, r.max,
			worst_row.no, worst_row.name, ("pass" if passed else "miss") + ("" if as_wanted else "  <- WRONG")])
		r.mean = snappedf(r.mean, 0.001)
		r.max = snappedf(r.max, 0.001)
		record.lanes.append(r)
	print("RESULT: ", "OK" if ok else "FAIL")
	var out := FileAccess.open(ProjectSettings.globalize_path("res://") + "chart.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(record, " "))
	out.close()
	quit(0 if ok else 1)

static func to_lin(c: float) -> float:
	return c / 12.92 if c <= 0.04045 else pow((c + 0.055) / 1.055, 2.4)

static func srgb_to_lab(rgb8: Array) -> Array:
	return lin_to_lab([to_lin(rgb8[0] / 255.0), to_lin(rgb8[1] / 255.0), to_lin(rgb8[2] / 255.0)])

# sRGB (D65) to Lab D50 through Bradford, as ../chart/chart.js.
static func lin_to_lab(c: Array) -> Array:
	var r: float = c[0]
	var g: float = c[1]
	var b: float = c[2]
	var X := 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
	var Y := 0.2126729 * r + 0.7151522 * g + 0.072175 * b
	var Z := 0.0193339 * r + 0.119192 * g + 0.9503041 * b
	var x50 := 1.0478112 * X + 0.0228866 * Y - 0.050127 * Z
	var y50 := 0.0295424 * X + 0.9904844 * Y - 0.0170491 * Z
	var z50 := -0.0092345 * X + 0.0150436 * Y + 0.7521316 * Z
	var f := func(t: float) -> float: return pow(t, 1.0 / 3.0) if t > 216.0 / 24389.0 else (24389.0 / 27.0 * t + 16.0) / 116.0
	var fx: float = f.call(x50 / 0.96422)
	var fy: float = f.call(y50)
	var fz: float = f.call(z50 / 0.82521)
	return [116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz)]

# CIEDE2000 (Sharma, Wu, Dalal 2005), kL = kC = kH = 1, as ../chart/chart.js.
static func de2000(l1: Array, l2: Array) -> float:
	var rad := PI / 180.0
	var C1 := Vector2(l1[1], l1[2]).length()
	var C2 := Vector2(l2[1], l2[2]).length()
	var Cb := (C1 + C2) / 2.0
	var G := 0.5 * (1.0 - sqrt(pow(Cb, 7) / (pow(Cb, 7) + pow(25.0, 7))))
	var ap1: float = (1.0 + G) * l1[1]
	var ap2: float = (1.0 + G) * l2[1]
	var Cp1 := Vector2(ap1, l1[2]).length()
	var Cp2 := Vector2(ap2, l2[2]).length()
	var hue := func(b: float, a: float) -> float:
		if b == 0.0 and a == 0.0:
			return 0.0
		var h := atan2(b, a) / rad
		return h + 360.0 if h < 0.0 else h
	var hp1: float = hue.call(l1[2], ap1)
	var hp2: float = hue.call(l2[2], ap2)
	var dLp: float = l2[0] - l1[0]
	var dCp := Cp2 - Cp1
	var dhp := 0.0
	if Cp1 * Cp2 != 0.0:
		dhp = hp2 - hp1
		if dhp > 180.0:
			dhp -= 360.0
		elif dhp < -180.0:
			dhp += 360.0
	var dHp := 2.0 * sqrt(Cp1 * Cp2) * sin(dhp / 2.0 * rad)
	var Lbp: float = (l1[0] + l2[0]) / 2.0
	var Cbp := (Cp1 + Cp2) / 2.0
	var hbp := hp1 + hp2
	if Cp1 * Cp2 != 0.0:
		if absf(hp1 - hp2) <= 180.0:
			hbp /= 2.0
		else:
			hbp = (hbp + 360.0) / 2.0 if hp1 + hp2 < 360.0 else (hbp - 360.0) / 2.0
	var T := 1.0 - 0.17 * cos((hbp - 30.0) * rad) + 0.24 * cos(2.0 * hbp * rad) + 0.32 * cos((3.0 * hbp + 6.0) * rad) - 0.2 * cos((4.0 * hbp - 63.0) * rad)
	var dTh := 30.0 * exp(-pow((hbp - 275.0) / 25.0, 2))
	var Rc := 2.0 * sqrt(pow(Cbp, 7) / (pow(Cbp, 7) + pow(25.0, 7)))
	var Sl := 1.0 + 0.015 * pow(Lbp - 50.0, 2) / sqrt(20.0 + pow(Lbp - 50.0, 2))
	var Sc := 1.0 + 0.045 * Cbp
	var Sh := 1.0 + 0.015 * Cbp * T
	var Rt := -sin(2.0 * dTh * rad) * Rc
	return sqrt(pow(dLp / Sl, 2) + pow(dCp / Sc, 2) + pow(dHp / Sh, 2) + Rt * (dCp / Sc) * (dHp / Sh))
