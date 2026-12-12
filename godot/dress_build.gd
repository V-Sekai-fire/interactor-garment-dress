# Spike 6011: build the dress in Godot from ../dress/dress.json (the rings and UV rule gen_dress.mjs writes).
# Each part is a closed ArrayMesh with the lazy-unwrap UVs, UV2 = (part index, 0), the part's colour and a
# skin weight to one bone; one CSGCombiner3D unions them. The dev/csg-vertex-attributes patch carries UV2,
# colour and skin weights through the boolean. Used by dress.gd (one-shot export) and viewer.gd (the window).
extends RefCounted

const BONES := ["Hips", "Spine", "Chest", "UpperArm.R", "UpperArm.L"]
const REST := [Vector3(0, 0.25, 0), Vector3(0, 0.30, 0), Vector3(0, 0.38, 0), Vector3(0.06, 0.418, 0), Vector3(-0.06, 0.418, 0)]

static func dir() -> String:
	return ProjectSettings.globalize_path("res://")

static func source() -> String:
	return dir() + "../dress/dress.json"

static func load_parts() -> Array:
	var data = JSON.parse_string(FileAccess.get_file_as_string(source()))
	return data.parts if data is Dictionary else []

static func bone_of(name: String) -> int:
	if name.begins_with("Bodice") or name.begins_with("Button"):
		return 2
	if name == "Peplum":
		return 1
	if name.begins_with("Sleeve") or name.begins_with("Cuff"):
		return 3 if name.ends_with("R") else 4
	return 0

# Model space (mm, Z up, front -Y) to Godot (m, Y up, front +Z): a rotation, so winding is kept.
static func to_godot(p: Array) -> Vector3:
	return Vector3(p[0], p[2], -p[1]) * 0.001

static func uv_of(uv: Dictionary, p: Array) -> Vector2:
	if uv.has("t"):
		return Vector2(uv.s, uv.t)
	var c: float = p[0] if uv.key == "x" else p[2]
	return Vector2(uv.s, (c - uv.top) * uv.dir / uv.len)

static func part_mesh(index: int, part: Dictionary) -> ArrayMesh:
	var rings: Array = part.rings
	var n: int = rings[0].size()
	var tris := []
	for r in rings.size() - 1:
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		for i in n:
			var j := (i + 1) % n
			tris.append([a[i], b[i], b[j]])
			tris.append([a[i], b[j], a[j]])
	# Caps fanned from each end ring's centre, wound to match the sides: a closed solid, as Manifold needs.
	for end in [0, rings.size() - 1]:
		var ring: Array = rings[end]
		var c := [0.0, 0.0, 0.0]
		for p in ring:
			for k in 3:
				c[k] += p[k] / n
		for i in n:
			var j := (i + 1) % n
			tris.append([c, ring[i], ring[j]] if end == 0 else [c, ring[j], ring[i]])
	# Godot's front faces are clockwise: outward faces give a negative signed volume.
	var vol := 0.0
	for t in tris:
		vol += to_godot(t[0]).dot(to_godot(t[1]).cross(to_godot(t[2])))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var colour := Color(part.color)
	var bone := bone_of(part.name)
	for t in tris:
		for p in ([t[0], t[2], t[1]] if vol > 0.0 else t):
			st.set_uv(uv_of(part.uv, p))
			st.set_uv2(Vector2(index, 0))
			st.set_color(colour)
			st.set_bones(PackedInt32Array([bone, 0, 0, 0]))
			st.set_weights(PackedFloat32Array([1, 0, 0, 0]))
			st.add_vertex(to_godot(p))
	st.index()
	st.generate_normals()
	return st.commit()

# The union of every part, built under `host` (it must be in the tree; CSG updates on the next frame).
# Returns {mesh, report}; mesh is null when the union came out empty.
static func union(host: Node, parts: Array) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var csg := CSGCombiner3D.new()
	csg.visible = false
	host.add_child(csg)
	for i in parts.size():
		var m := CSGMesh3D.new()
		m.name = parts[i].name
		m.mesh = part_mesh(i, parts[i])
		csg.add_child(m)
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	var meshes: Array = csg.get_meshes()
	var mesh: ArrayMesh = meshes[1] if meshes.size() > 1 else null
	csg.queue_free()
	var rep := report(mesh, parts)
	rep.ms = (Time.get_ticks_usec() - t0) / 1000.0
	return {"mesh": mesh, "report": rep}

static func report(mesh: ArrayMesh, parts: Array) -> Dictionary:
	var rep := {"surfaces": 0, "vertices": 0, "triangles": 0, "attributes": {}, "parts": [], "bones": []}
	if mesh == null or mesh.get_surface_count() == 0:
		return rep
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	rep.surfaces = mesh.get_surface_count()
	rep.vertices = verts.size()
	rep.triangles = (arr[Mesh.ARRAY_INDEX].size() if arr[Mesh.ARRAY_INDEX] != null else verts.size()) / 3
	for k in [["UV", Mesh.ARRAY_TEX_UV], ["UV2", Mesh.ARRAY_TEX_UV2], ["Colour", Mesh.ARRAY_COLOR], ["Bones", Mesh.ARRAY_BONES], ["Weights", Mesh.ARRAY_WEIGHTS]]:
		rep.attributes[k[0]] = arr[k[1]].size() if arr[k[1]] != null else 0
	var seen := {}
	if arr[Mesh.ARRAY_TEX_UV2] != null:
		for v in arr[Mesh.ARRAY_TEX_UV2]:
			seen[parts[clampi(roundi(v.x), 0, parts.size() - 1)].name] = true
	rep.parts = seen.keys()
	var bones := {}
	if arr[Mesh.ARRAY_BONES] != null:
		var bw: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		for i in range(0, bw.size(), 4):
			bones[BONES[bw[i]]] = true
	rep.bones = bones.keys()
	return rep

static func texture() -> Texture2D:
	var img := Image.load_from_file(dir() + "../dress/dress.png")
	return ImageTexture.create_from_image(img) if img != null else null

static func skeleton() -> Skeleton3D:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	for b in BONES.size():
		skel.add_bone(BONES[b])
		skel.set_bone_rest(b, Transform3D(Basis(), REST[b]))
	skel.reset_bone_poses()
	return skel

# Write the union as dress.glb: a Skeleton3D, the skinned mesh, a material with the texture.
static func export_glb(host: Node, mesh: ArrayMesh, path: String) -> Error:
	var copy: ArrayMesh = mesh.duplicate()
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Dress"
	mat.albedo_texture = texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 1.0
	copy.surface_set_material(0, mat)
	var root := Node3D.new()
	root.name = "Dress"
	var skel := skeleton()
	root.add_child(skel)
	var mi := MeshInstance3D.new()
	mi.name = "DressMesh"
	mi.mesh = copy
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.skin = skel.create_skin_from_rest_transforms()
	skel.owner = root
	mi.owner = root
	host.add_child(root)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(root, state)
	if err == OK:
		err = doc.write_to_filesystem(state, path)
	root.queue_free()
	return err
