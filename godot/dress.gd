# Spike 6011, one shot: build the dress through CSG (dress_build.gd), print what the union kept, write dress.glb.
# Run: godot --headless --path . --script dress.gd [-- --plant-capped | --plant-loose]
#   --plant-capped builds every part as a capped solid (the first, unwearable design): the body and arm lines must
#   then cross triangles, and the run exits 1.
#   --plant-loose moves the buttons 5 mm off the bodice, as the first design had them: the union must then be more
#   than one piece, and the run exits 1.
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
	if OS.get_cmdline_user_args().has("--plant-loose"):
		for p in parts:
			if p.name.begins_with("Button"):
				for ring in p.rings:
					for q in ring:
						q[1] -= 5.0
	var out: Dictionary = await Build.union(root, parts)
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
	if rep.pieces.size() != 1:
		printerr("not welded: the union is %d pieces, so a part would fall off" % rep.pieces.size())
		quit(1)
		return
	if out.mesh == null:
		printerr("the CSG union is empty")
		quit(1)
		return
	var err := Build.export_glb(root, out.mesh, Build.dir() + "dress.glb")
	print("dress.glb: ", error_string(err))
	quit(0 if err == OK else 1)
