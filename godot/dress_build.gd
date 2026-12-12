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
# The PuzzlePole UV test (puzzle.gd): when set, the body's parts carry the pole's texture coordinates in UV2 instead
# of their part index: around the body for the pole's circumference, down it for the pole's length.
static var puzzle := {}
const BODY := ["Bodice", "Peplum", "Overskirt", "Hem1", "Hem2", "Hem3", "Hem4", "Petticoat"]
const ARM := 18.0 # mm, the radius of the channel cut along each sleeve
const REST := [Vector3(0, 0.25, 0), Vector3(0, 0.30, 0), Vector3(0, 0.38, 0), Vector3(0.058, 0.40, 0), Vector3(-0.058, 0.40, 0)]

static func dir() -> String:
	return ProjectSettings.globalize_path("res://")

static func source() -> String:
	var env := OS.get_environment("DRESS_JSON")
	return env if env != "" else dir() + "../dress/dress.json"

static func load_parts() -> Array:
	var data = JSON.parse_string(FileAccess.get_file_as_string(source()))
	return data.parts if data is Dictionary else []

static func bone_of(name: String) -> int:
	if name.begins_with("Bodice") or name.begins_with("Button") or name.begins_with("Bow") or name == "Collar":
		return 2
	if name == "Peplum":
		return 1
	if name.begins_with("Sleeve") or name.begins_with("Cuff"):
		return 3 if name.ends_with("R") else 4
	return 0

# Model space (mm, Z up, front -Y) to Godot (m, Y up, front +Z): a rotation, so winding is kept.
static func to_godot(p: Array) -> Vector3:
	return Vector3(p[0], p[2], -p[1]) * 0.001

# The lazy-unwrap rule gen_dress.mjs writes: a narrow strip a part, projected from the front (u follows the cross
# axis), running down the part (v follows the height, or a sleeve's length). The cloth's inner side reads the
# column's right-hand strip, painted darker.
const AXIS := {"x": 0, "y": 1, "z": 2}
static func uv_of(uv: Dictionary, p: Array, inner := false) -> Vector2:
	var u: float = (uv.ui if inner else uv.uo) + uv.su * (p[AXIS[uv.cross]] - uv.c0)
	if uv.has("t"):
		return Vector2(u, uv.t)
	var c: float = p[AXIS[uv.key]]
	return Vector2(u, uv.v0 + (uv.v1 - uv.v0) * (c - uv.top) * uv.dir / uv.len)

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
		out.append([c[0] + d.x * k, c[1] + d.y * k, c[2] + d.z * k, true]) # the 4th entry marks the inner side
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
	var on_pole: bool = not puzzle.is_empty() and part.name in BODY
	for t in tris:
		var corners: Array = [t[0], t[2], t[1]] if vol > 0.0 else t
		var pole_uv := pole_uvs(corners) if on_pole else []
		for k in 3:
			var p: Array = corners[k]
			st.set_uv(uv_of(part.uv, p, p.size() > 3))
			st.set_uv2(pole_uv[k] if on_pole else (Vector2.ZERO if not puzzle.is_empty() else Vector2(index, 0)))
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
	# The arm channels: a solid tube along each sleeve's axis (part.arm), from inside the body out past the cuff,
	# subtracted last so the arm can pass from the body into the sleeve. Its cut faces take the bodice's UVs, colour
	# and bone.
	var bodice := parts.map(func(q): return q.name).find("Bodice")
	for q in parts:
		if not q.has("arm") or not q.name.begins_with("Sleeve"):
			continue
		var a := Vector3(q.arm[0][0], q.arm[0][1], q.arm[0][2])
		var b := Vector3(q.arm[1][0], q.arm[1][1], q.arm[1][2])
		var d := (b - a).normalized()
		var u := d.cross(Vector3.UP).normalized() if absf(d.y) < 0.9 else Vector3.RIGHT
		var w := d.cross(u).normalized()
		var tube_rings := []
		for t in [-0.5, 1.3]:
			var c: Vector3 = a + (b - a) * t
			var pts := []
			for k in 12:
				var ang := TAU * k / 12
				var p: Vector3 = c + (u * cos(ang) + w * sin(ang)) * float(q.get("channel", ARM))
				pts.append([p.x, p.y, p.z])
			tube_rings.append(pts)
		var tube := {"name": "Arm" + q.name.right(1), "color": parts[bodice].color, "uv": parts[bodice].uv,
			"body": true, "rings": tube_rings, "bone": 2}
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
	# The body's line runs up its vertical axis from below the dress to above it.
	var zs := []
	for q in parts:
		for r in q.rings:
			for p in r:
				zs.append(float(p[2]))
	var lines := {"Body": [Vector3(0, zs.min() * 0.001 - 0.05, 0), Vector3(0, zs.max() * 0.001 + 0.05, 0)]}
	for q in parts:
		if q.has("arm") and q.name.begins_with("Sleeve"):
			# From the shoulder joint inside the body, out along the sleeve's axis past the cuff.
			var a := to_godot(q.arm[0])
			var b := to_godot(q.arm[1])
			lines["Arm " + q.name.right(1)] = [a - (b - a) * 0.4, a + (b - a) * 1.4]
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
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED # double-sided, as the reference's cloth (glTF doubleSided)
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

# Every vertex's texel must be its part's colour (shaded: the texture's gradient and the darker inner side scale it).
# Returns the parts whose vertices read another colour, with how many.
static func colour_misses(mesh: ArrayMesh, parts: Array, shift := Vector2.ZERO) -> Dictionary:
	var img := Image.load_from_file(dir() + "../dress/dress.png")
	var arr := mesh.surface_get_arrays(0)
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var uv2s: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	var palette := {}
	for p in parts:
		palette[p.color] = Color(p.color)
	var misses := {}
	for i in uvs.size():
		var uv := uvs[i] + shift
		var texel := img.get_pixel(clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1), clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1))
		var want: String = parts[clampi(roundi(uv2s[i].x), 0, parts.size() - 1)].color
		# The nearest palette colour after taking the shade out (the hue and saturation decide).
		var best := ""
		var best_d := INF
		for name in palette:
			var c: Color = palette[name]
			var k := (texel.r * c.r + texel.g * c.g + texel.b * c.b) / maxf(c.r * c.r + c.g * c.g + c.b * c.b, 1e-6)
			var d := Vector3(texel.r - k * c.r, texel.g - k * c.g, texel.b - k * c.b).length()
			if d < best_d:
				best_d = d
				best = name
		if best != want:
			var name: String = parts[clampi(roundi(uv2s[i].x), 0, parts.size() - 1)].name
			misses[name] = misses.get(name, 0) + 1
	return misses

# The volume each part shares with the part it is sewn to (part.on), by CSG intersection, in mm^3. A part that only
# touches its parent (a shared face, no shared volume) or misses it gets 0: it would fall off.
static func seams(host: Node, parts: Array) -> Dictionary:
	var names := parts.map(func(q): return q.name)
	var jobs := []
	for i in parts.size():
		if not parts[i].has("on"):
			continue
		var j: int = names.find(parts[i].on)
		var csg := CSGCombiner3D.new()
		csg.visible = false
		var a := CSGMesh3D.new()
		a.mesh = part_mesh(i, parts[i])
		var b := CSGMesh3D.new()
		b.mesh = part_mesh(j, parts[j])
		b.operation = CSGShape3D.OPERATION_INTERSECTION
		csg.add_child(a)
		csg.add_child(b)
		host.add_child(csg)
		jobs.append([parts[i].name, csg])
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	var out := {}
	for job in jobs:
		var meshes: Array = job[1].get_meshes()
		var vol := 0.0
		if meshes.size() > 1 and meshes[1] != null and meshes[1].get_surface_count() > 0:
			var arr: Array = meshes[1].surface_get_arrays(0)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
			for t in range(0, idx.size(), 3):
				vol += v[idx[t]].dot(v[idx[t + 1]].cross(v[idx[t + 2]]))
		out[job[0]] = absf(vol) / 6.0 * 1e9
		job[1].queue_free()
	return out

# The union, simplified: Manifold's cut seams leave fans of thin triangles on flat cloth. meshoptimizer (Godot's
# SurfaceTool.generate_lod, attribute seams locked as borders) collapses them while the error stays under
# `error` of the mesh's size: 0.0025 of the dress's 0.56 m is about 1.4 mm, and deviation.py measures the result
# (at most 2.5 mm, the cloth's thickness). uncapped = true takes Godot's first LOD level instead, which has no
# error cap: the planted control, which deviation.py must fail.
const SIMPLIFY_ERROR := 0.0025
static func simplify(mesh: ArrayMesh, uncapped := false) -> ArrayMesh:
	# The union comes back with a flat normal on every face (faceted). Drop the normals and tangents first, so
	# corners that agree on position, UVs, colour and weights merge, and smooth normals are made after the LOD.
	var raw := mesh.surface_get_arrays(0)
	raw[Mesh.ARRAY_NORMAL] = null
	raw[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(raw)
	st.index()
	var arrays := st.commit_to_arrays()
	if uncapped:
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
		im.generate_lods(25.0, 60.0, [])
		arrays[Mesh.ARRAY_INDEX] = im.get_surface_lod_indices(0, 0)
	else:
		var st2 := SurfaceTool.new()
		st2.create_from_arrays(arrays)
		arrays[Mesh.ARRAY_INDEX] = st2.generate_lod(SIMPLIFY_ERROR, 3)
	var smooth := SurfaceTool.new()
	smooth.create_from_arrays(arrays)
	smooth.generate_normals() # smooth: each vertex the area-weighted mean of the faces that share it
	return smooth.commit()

# Write a mesh's triangles as OBJ (m), for measuring one against another outside Godot.
static func write_obj(mesh: ArrayMesh, path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	var faces := mesh.get_faces()
	for v in faces:
		f.store_line("v %f %f %f" % [v.x, v.y, v.z])
	for t in range(0, faces.size(), 3):
		f.store_line("f %d %d %d" % [t + 1, t + 2, t + 3])
	f.close()

# Shared volume (mm^3) of every pair of parts whose bounds meet, by CSG intersection. A part may share volume only
# with the part it is sewn to (part.on) or a part sewn to it; any other pair that shares volume passes one through
# the other. Returns {"A|B": mm^3} for every pair with volume, and which of them are sewn.
static func clashes(host: Node, parts: Array) -> Dictionary:
	var meshes := []
	var boxes := []
	for i in parts.size():
		var m := part_mesh(i, parts[i])
		meshes.append(m)
		boxes.append(m.get_aabb())
	var jobs := []
	for i in parts.size():
		for j in range(i + 1, parts.size()):
			if not boxes[i].intersects(boxes[j]):
				continue
			var csg := CSGCombiner3D.new()
			csg.visible = false
			var a := CSGMesh3D.new()
			a.mesh = meshes[i]
			var b := CSGMesh3D.new()
			b.mesh = meshes[j]
			b.operation = CSGShape3D.OPERATION_INTERSECTION
			csg.add_child(a)
			csg.add_child(b)
			host.add_child(csg)
			jobs.append([i, j, csg])
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	var out := {}
	for job in jobs:
		var ms: Array = job[2].get_meshes()
		var vol := 0.0
		var shared: ArrayMesh = null
		if ms.size() > 1 and ms[1] != null and ms[1].get_surface_count() > 0:
			shared = ms[1]
			var f: PackedVector3Array = ms[1].get_faces()
			for t in range(0, f.size(), 3):
				vol += f[t].dot(f[t + 1].cross(f[t + 2]))
		vol = absf(vol) / 6.0 * 1e9
		job[2].queue_free()
		if vol >= 1.0:
			var a: Dictionary = parts[job[0]]
			var b: Dictionary = parts[job[1]]
			var sewn: bool = a.get("on", "") == b.name or b.get("on", "") == a.name
			out["%s|%s" % [a.name, b.name]] = {"mm3": snappedf(vol, 1), "sewn": sewn, "mesh": shared}
	return out

# The PuzzlePole texture coordinates of a triangle's corners: the angle around the body's vertical axis picks the
# pole's row (24 a turn, seamless), the height its column. A triangle across the wrap takes the next turn's rows, which
# the strip holds (its rows 24 and 25 repeat 0 and 1).
static func pole_uvs(corners: Array) -> Array:
	var f := []
	for p in corners:
		# 0 at the front, growing towards -x: with the column running down the body this keeps the pattern's
		# handedness (growing towards +x mirrors it, and a PuzzleBoard does not decode mirrored).
		var a := atan2(-p[0], -p[1]) / TAU
		f.append(a - floor(a))
	var lo: float = f.min()
	for k in 3:
		if f[k] - lo > 0.5:
			f[k] -= 1.0
	var lo2: float = f.min()
	if lo2 < 0.0:
		for k in 3:
			f[k] += 1.0
	var out := []
	for k in 3:
		var p: Array = corners[k]
		var row: float = 0.5 + puzzle.circumference * f[k]
		var col: float = (puzzle.top - p[2]) / puzzle.length * puzzle.axial
		out.append(Vector2((puzzle.margin_mm + col * puzzle.square_mm) / puzzle.page_mm[0],
			(puzzle.margin_mm + row * puzzle.square_mm) / puzzle.page_mm[1]))
	return out

# The person the dress is made for: ../body/anny-soma-x.obj (ANNY-SOMA-X as sinew-mocap/measure measured it; metres,
# Z up, front -Y; written by body/from_measure.py), in Godot's frame. null if it is not there.
static func body_mesh() -> ArrayMesh:
	var name := OS.get_environment("DRESS_BODY")
	var f := FileAccess.open(dir() + ("../bodies/data/%s.obj" % name if name != "" else "../body/anny-soma-x.obj"), FileAccess.READ)
	if f == null:
		return null
	var vs := PackedVector3Array()
	var idx := PackedInt32Array()
	while not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("v "):
			var c := line.split(" ")
			vs.append(Vector3(float(c[1]), float(c[3]), -float(c[2])))
		elif line.begins_with("f "):
			var c := line.split(" ")
			idx.append_array([int(c[1]) - 1, int(c[3]) - 1, int(c[2]) - 1]) # the frame change keeps winding; Godot's front is clockwise
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vs
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m

# The dress on the person: the volume (mm^3) the dress and the body share, by CSG intersection. 0 means no part of the
# body is inside the cloth; the dress must never clip the body (the fit changes the dress, never the body).
static func body_clash(host: Node, dress: ArrayMesh) -> float:
	var body := body_mesh()
	if body == null or dress == null:
		return -1.0
	var csg := CSGCombiner3D.new()
	csg.visible = false
	var a := CSGMesh3D.new()
	a.mesh = dress
	var b := CSGMesh3D.new()
	b.mesh = body
	b.operation = CSGShape3D.OPERATION_INTERSECTION
	csg.add_child(a)
	csg.add_child(b)
	host.add_child(csg)
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	var ms: Array = csg.get_meshes()
	var vol := 0.0
	if ms.size() > 1 and ms[1] != null and ms[1].get_surface_count() > 0:
		var f: PackedVector3Array = ms[1].get_faces()
		for t in range(0, f.size(), 3):
			vol += f[t].dot(f[t + 1].cross(f[t + 2]))
	csg.queue_free()
	return absf(vol) / 6.0 * 1e9

# The built dress for the postflight: welded by position (the UV seams split vertices; measure's tape and the rope need
# one vertex per point of the surface), in the body's frame (metres, Z up, front -Y), as OBJ.
static func write_welded_obj(mesh: ArrayMesh, path: String) -> void:
	var arr := mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vs.size()))
	var key_of := {}
	var remap := PackedInt32Array()
	var out := []
	for v in vs:
		var k := Vector3i(roundi(v.x * 1e6), roundi(v.y * 1e6), roundi(v.z * 1e6))
		if not key_of.has(k):
			key_of[k] = out.size()
			out.append(v)
		remap.append(key_of[k])
	var f := FileAccess.open(path, FileAccess.WRITE)
	for v in out:
		f.store_line("v %.6f %.6f %.6f" % [v.x, -v.z, v.y])
	for t in range(0, idx.size(), 3):
		var a := remap[idx[t]]
		var b := remap[idx[t + 1]]
		var c := remap[idx[t + 2]]
		if a != b and b != c and a != c:
			f.store_line("f %d %d %d" % [a + 1, c + 1, b + 1]) # back to counter-clockwise in the body's frame
	f.close()
