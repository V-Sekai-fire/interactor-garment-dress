# Spike 6011, one shot: build the dress through CSG (dress_build.gd), print what the union kept, write dress.glb.
# Run: godot --headless --path . --script dress.gd [-- --full | --plant-capped | --plant-loose | --plant-shift | --plant-uncapped | --plant-clash]
#   then: uvx --with trimesh --with scipy --with rtree python deviation.py (the simplified union against the full one)
#   --plant-clash pushes the bow loops 6 mm back into the collar: the clash check must fail.
#   --full skips the simplification; --plant-uncapped simplifies without an error cap, which deviation.py must fail.
#   --plant-capped builds every part as a capped solid (the first, unwearable design): the body and arm lines must
#   then cross triangles, and the run exits 1.
#   --plant-loose moves the buttons 5 mm off the bodice, as the first design had them: the union must then be more
#   than one piece, and the run exits 1.
#   --plant-shift reads every UV one column (16 px) to the right: vertices must then read other colours, and the run
#   exits 1.
extends SceneTree

const Build = preload("res://dress_build.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var parts := Build.load_parts()
	var capped := OS.get_cmdline_user_args().has("--plant-capped")
	if capped:
		for p in parts:
			p.body = true
	if OS.get_cmdline_user_args().has("--plant-clash"):
		for p in parts:
			if p.name.begins_with("BowLoop"):
				for ring in p.rings:
					for q in ring:
						q[1] += 6.0 # back into the collar, as the first bow sat
	if OS.get_cmdline_user_args().has("--plant-loose"):
		for p in parts:
			if p.name.begins_with("Button"):
				for ring in p.rings:
					for q in ring:
						q[1] -= 5.0
	var out: Dictionary = await Build.union(root, parts)
	var full: ArrayMesh = out.mesh
	if full != null and not OS.get_cmdline_user_args().has("--full"):
		out.mesh = Build.simplify(full, OS.get_cmdline_user_args().has("--plant-uncapped"))
		if not OS.get_cmdline_user_args().has("--no-write"): # the sweep runs many bodies at once
			Build.write_obj(full, Build.dir() + "union-full.obj")
			Build.write_obj(out.mesh, Build.dir() + "union-simplified.obj")
		out.report = Build.report(out.mesh, parts)
		out.report.ms = 0.0
		print("simplified: %d -> %d triangles" % [Build.report(full, parts).triangles, out.report.triangles])
	var rep: Dictionary = out.report
	print("union: %d surface(s), %d vertices, %d triangles, %.1f ms" % [rep.surfaces, rep.vertices, rep.triangles, rep.ms])
	print("attributes: ", rep.attributes)
	print("parts by UV2 (%d of %d): %s" % [rep.parts.size(), parts.size(), rep.parts])
	print("bones (%d of %d): %s" % [rep.bones.size(), Build.BONES.size(), rep.bones])
	print("triangles crossed by the body and arm lines (0 = open): ", rep.get("open", {}))
	print("pieces: %d" % rep.pieces.size())
	for piece in rep.pieces:
		print("  %d triangles: %s" % [piece.triangles, ", ".join(piece.parts)])
	var open: Dictionary = rep.get("open", {})
	if open.values().any(func(h): return h > 0):
		printerr("not wearable: a body or arm line crosses the cloth")
		quit(1)
		return
	var shift := Vector2(0.25, 0) if OS.get_cmdline_user_args().has("--plant-shift") else Vector2.ZERO
	var misses := Build.colour_misses(out.mesh, parts, shift)
	print("vertices reading another part's colour: ", misses if not misses.is_empty() else "none")
	if not misses.is_empty():
		printerr("UVs miss the texture: %s" % misses)
		quit(1)
		return
	var seams: Dictionary = await Build.seams(root, parts)
	var loose := seams.keys().filter(func(k): return seams[k] < 1.0)
	print("seams (mm^3 shared with the part each hangs from): ", seams.keys().map(func(k): return "%s %.0f" % [k, seams[k]]))
	var ua := OS.get_cmdline_user_args()
	if ua.has("--postflight-out"):
		Build.write_welded_obj(out.mesh, ua[ua.find("--postflight-out") + 1])
	var on_body: float = await Build.body_clash(root, out.mesh)
	print("dress inside the body (CSG intersection with ANNY-SOMA-X): ", "no body (run body/from_measure.py)" if on_body < 0 else "%.0f mm^3" % on_body)
	var clash: Dictionary = await Build.clashes(root, parts)
	var bad := clash.keys().filter(func(k): return not clash[k].sewn)
	print("clashes (unsewn parts sharing volume, CSG intersection): ", bad.map(func(k): return "%s %.0f mm^3" % [k, clash[k].mm3]) if not bad.is_empty() else "none")
	if not bad.is_empty():
		printerr("parts pass through each other: %s" % ", ".join(bad))
		quit(1)
		return
	if not loose.is_empty():
		printerr("not sewn: %s share no volume with what they hang from, so they would fall off" % ", ".join(loose))
		quit(1)
		return
	if rep.pieces.size() != 1:
		printerr("not welded: the union is %d pieces, so a part would fall off" % rep.pieces.size())
		quit(1)
		return
	if out.mesh == null:
		printerr("the CSG union is empty")
		quit(1)
		return
	var err := OK if OS.get_cmdline_user_args().has("--no-write") else Build.export_glb(root, out.mesh, Build.dir() + "dress.glb")
	print("dress.glb: ", error_string(err))
	quit(0 if err == OK else 1)
