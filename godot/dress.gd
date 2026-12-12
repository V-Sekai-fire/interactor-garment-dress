# Spike 6011, one shot: build the dress through CSG (dress_build.gd), print what the union kept, write dress.glb.
# Run: godot --headless --path . --script dress.gd
extends SceneTree

const Build = preload("res://dress_build.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var parts := Build.load_parts()
	var out: Dictionary = await Build.union(root, parts)
	var rep: Dictionary = out.report
	print("union: %d surface(s), %d vertices, %d triangles, %.1f ms" % [rep.surfaces, rep.vertices, rep.triangles, rep.ms])
	print("attributes: ", rep.attributes)
	print("parts by UV2 (%d of %d): %s" % [rep.parts.size(), parts.size(), rep.parts])
	print("bones (%d of %d): %s" % [rep.bones.size(), Build.BONES.size(), rep.bones])
	if out.mesh == null:
		printerr("the CSG union is empty")
		quit(1)
		return
	var err := Build.export_glb(root, out.mesh, Build.dir() + "dress.glb")
	print("dress.glb: ", error_string(err))
	quit(0 if err == OK else 1)
