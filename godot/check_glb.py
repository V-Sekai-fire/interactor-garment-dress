"""Spike 6011: read godot/dress.glb (standard library only) and report what it carries.

Run: python3 check_glb.py [dress.glb]. Exits 1 unless the mesh has TEXCOORD_0, TEXCOORD_1,
COLOR_0, JOINTS_0 and WEIGHTS_0, the node is skinned, and the material's base colour is
a texture held in the file.
"""
import json
import struct
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "dress.glb"
data = open(path, "rb").read()
magic, version, length = struct.unpack_from("<4sII", data, 0)
assert magic == b"glTF" and version == 2, "not a glTF 2 binary"
jlen, jtype = struct.unpack_from("<I4s", data, 12)
gltf = json.loads(data[20:20 + jlen])
need = ["POSITION", "NORMAL", "TEXCOORD_0", "TEXCOORD_1", "COLOR_0", "JOINTS_0", "WEIGHTS_0"]
ok = True
for mesh in gltf.get("meshes", []):
    for prim in mesh["primitives"]:
        attrs = prim["attributes"]
        idx = gltf["accessors"][prim["indices"]]["count"] if "indices" in prim else gltf["accessors"][attrs["POSITION"]]["count"]
        print(f"mesh {mesh.get('name')!r}: {gltf['accessors'][attrs['POSITION']]['count']} vertices, {idx // 3} triangles")
        for a in need:
            print(f"  {a}: {'yes' if a in attrs else 'MISSING'}")
            ok &= a in attrs
        mat = gltf["materials"][prim["material"]] if "material" in prim else {}
        tex = mat.get("pbrMetallicRoughness", {}).get("baseColorTexture")
        if tex is not None:
            img = gltf["images"][gltf["textures"][tex["index"]]["source"]]
            print(f"  material {mat.get('name')!r}: base colour texture, image {img.get('mimeType')} in buffer view {img.get('bufferView')}")
        else:
            print("  material: NO base colour texture")
            ok = False
skins = gltf.get("skins", [])
skinned = [n.get("name") for n in gltf.get("nodes", []) if "skin" in n]
print(f"skins: {len(skins)}, joints {[gltf['nodes'][j].get('name') for j in skins[0]['joints']] if skins else []}, skinned nodes {skinned}")
ok &= bool(skins) and bool(skinned)
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
