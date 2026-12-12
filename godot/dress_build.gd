# Spike 6011: build the dress in Godot from ../dress/dress.json (the rings and UV rule gen_dress.mjs writes).
# Each garment part is a thin shell, wearable: its outer surface, the same surface WALL mm further in, and a rim
# joining them at each end, so it is a closed solid (as Manifold needs) yet open at the hem, neck and cuffs.
# Buttons stay solid. After the union, an arm channel is cut through the bodice wall at each shoulder.
# Each part carries the lazy-unwrap UVs, UV2 = (part index, 0), the part's colour and a
# skin weight to one bone; one CSGCombiner3D unions them. The dev/csg-vertex-attributes patch carries UV2,
# colour and skin weights through the boolean. Used by dress.gd (one-shot export) and viewer.gd (the window).
extends RefCounted

const BONES := ["Hips", "Spine", "Chest", "UpperArm.R", "UpperArm.L"]
const WALL := 2.5 # mm, the cloth's thickness
const ARM := 22.0 # mm, the radius of the channel cut from shoulder to cuff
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

static func centre(ring: Array) -> Array:
	var c := [0.0, 0.0, 0.0]
	for p in ring:
		for k in 3:
			c[k] += p[k] / ring.size()
	return c

# The ring moved WALL mm towards its centre, point by point (the pleats keep their shape).
static func inset(ring: Array) -> Array:
	var c := centre(ring)
	var out := []
	for p in ring:
		var d := Vector3(p[0] - c[0], p[1] - c[1], p[2] - c[2])
		var k := maxf(0.0, 1.0 - WALL / maxf(d.length(), 0.001))
		out.append([c[0] + d.x * k, c[1] + d.y * k, c[2] + d.z * k])
	return out

static func part_mesh(index: int, part: Dictionary) -> ArrayMesh:
	var rings: Array = part.rings
	var n: int = rings[0].size()
	var solid: bool = part.get("body", false)
	var inner := []
	for ring in rings:
		inner.append(inset(ring))
	var tris := []
	for r in rings.size() - 1:
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		var ia: Array = inner[r]
		var ib: Array = inner[r + 1]
		for i in n:
			var j := (i + 1) % n
			tris.append([a[i], b[i], b[j]])
			tris.append([a[i], b[j], a[j]])
			if not solid:
				tris.append([ia[i], ib[j], ib[i]])
				tris.append([ia[i], ia[j], ib[j]])
	for end in [0, rings.size() - 1]:
		var o: Array = rings[end]
		var c := centre(o)
		var w: Array = inner[end]
		for i in n:
			var j := (i + 1) % n
			if solid: # a cap fanned from the centre
				tris.append([c, o[i], o[j]] if end == 0 else [c, o[j], o[i]])
			elif end == 0: # a rim from the outer ring to the inner one
				tris.append([o[i], o[j], w[j]])
				tris.append([o[i], w[j], w[i]])
			else:
				tris.append([o[j], o[i], w[i]])
				tris.append([o[j], w[i], w[j]])
	# Godot's front faces are clockwise: outward faces give a negative signed volume.
	var vol := 0.0
	for t in tris:
		vol += to_godot(t[0]).dot(to_godot(t[1]).cross(to_godot(t[2])))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var colour := Color(part.color)
	var bone: int = part.get("bone", bone_of(part.name))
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
	# The arm channels: a solid tube along each arm, inside every sleeve and cuff, subtracted last so the arm can
	# pass from the body into the sleeve. Its cut faces take the bodice's UVs, colour and bone.
	var bodice := parts.map(func(q): return q.name).find("Bodice")
	for s in [1, -1]:
		var ring := func(x: float) -> Array:
			var pts := []
			for k in 12:
				var t := TAU * k / 12
				pts.append([x, ARM * cos(t), 418.0 + ARM * sin(t)])
			return pts
		var tube := {"name": "Arm" + ("R" if s > 0 else "L"), "color": parts[bodice].color, "uv": parts[bodice].uv,
			"body": true, "rings": [ring.call(s * 40.0), ring.call(s * 135.0)], "bone": 2}
		var m := CSGMesh3D.new()
		m.name = tube.name
		m.mesh = part_mesh(bodice, tube)
		m.operation = CSGShape3D.OPERATION_SUBTRACTION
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
	# Wearable: a line up the body's axis and a line out along each arm must cross no triangle.
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(verts.size()))
	var lines := {"Body": [Vector3(0, -0.2, 0), Vector3(0, 0.7, 0)],
		"Arm R": [Vector3(0, 0.418, 0), Vector3(0.2, 0.418, 0)], "Arm L": [Vector3(0, 0.418, 0), Vector3(-0.2, 0.418, 0)]}
	rep.pieces = pieces(verts, idx, arr[Mesh.ARRAY_TEX_UV2], parts)
	rep.open = {}
	for name in lines:
		var hits := 0
		for t in range(0, idx.size(), 3):
			if Geometry3D.segment_intersects_triangle(lines[name][0], lines[name][1], verts[idx[t]], verts[idx[t + 1]], verts[idx[t + 2]]) != null:
				hits += 1
		rep.open[name] = hits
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

# The union's connected pieces, joined through shared vertex positions (to 0.01 mm): a garment that is one welded
# piece has exactly one. Each piece lists the parts (by UV2) it holds, largest piece first.
static func pieces(verts: PackedVector3Array, idx: PackedInt32Array, uv2, parts: Array) -> Array:
	var key_of := {}
	var parent := PackedInt32Array()
	var vid := PackedInt32Array()
	vid.resize(verts.size())
	for i in verts.size():
		var v := verts[i]
		var k := Vector3i(roundi(v.x * 1e5), roundi(v.y * 1e5), roundi(v.z * 1e5))
		if not key_of.has(k):
			key_of[k] = parent.size()
			parent.append(parent.size())
		vid[i] = key_of[k]
	var find := func(x: int) -> int:
		while parent[x] != x:
			parent[x] = parent[parent[x]]
			x = parent[x]
		return x
	for t in range(0, idx.size(), 3):
		var a: int = find.call(vid[idx[t]])
		for c in [1, 2]:
			var b: int = find.call(vid[idx[t + c]])
			if a != b:
				parent[b] = a
	var groups := {}
	for t in range(0, idx.size(), 3):
		var r: int = find.call(vid[idx[t]])
		if not groups.has(r):
			groups[r] = {"triangles": 0, "parts": {}}
		groups[r].triangles += 1
		if uv2 != null:
			groups[r].parts[parts[clampi(roundi(uv2[idx[t]].x), 0, parts.size() - 1)].name] = true
	var out := []
	for r in groups:
		out.append({"triangles": groups[r].triangles, "parts": groups[r].parts.keys()})
	out.sort_custom(func(x, y): return x.triangles > y.triangles)
	return out
