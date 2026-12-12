"""Spike 6011 bake: dress.obj (from solidcraft-cli) + dress.json parts -> dress.gltf.

Lazy unwrapping, by rule instead of by seams: every vertex of a part gets
  u = the centre of its colour column in the texture,
  v = its height along the part's axis (Z for the body, |X| for the sleeves),
      0 at the top of the part's group and 1 at its bottom.
The skirt group (overskirt and hem bands) shares one column whose bottom rows
are the hem stripes, so the bands come from the texture, not from materials.
The 64 x 64 texture is ours, drawn here. Flat faces: no normals are written,
so a glTF viewer draws flat normals. Units mm -> m, Z up -> Y up, front -Y -> +Z.

The same rule, as a function of position, gives the OpenUSD stage its UVs: it
reads SolidCraft's export (solidcraft.usda, not committed) and writes dress.usda
with primvars:st on every mesh and one UsdPreviewSurface material reading
dress.png, bound to every part. SolidCraft's exact B-reps stay in it.

Run: uvx --with usd-core python bake.py   (writes dress.png, dress.gltf, dress.usda)
"""
import base64, json, struct, zlib

SIZE, COL = 64, 8  # 8 columns, 8 pixels wide

def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))

NAVY, BLUE, CREAM, ORANGE = rgb('#1f2b5c'), rgb('#2f6fbe'), rgb('#f1e2d3'), rgb('#e0784a')
LIGHT_BLUE = rgb('#5b93d6')

# Groups share a column and a v range. axis: index into (x, y, z); flip: v grows with the coordinate.
GROUPS = {
    'top':     dict(col=0, colour=NAVY, axis=2, parts=['Bodice', 'Peplum']),
    'skirt':   dict(col=1, colour=BLUE, axis=2, parts=['Overskirt', 'Hem1', 'Hem2', 'Hem3', 'Hem4']),
    'under':   dict(col=2, colour=CREAM, axis=2, parts=['Petticoat']),
    'sleeveR': dict(col=3, colour=CREAM, axis=0, flip=True, parts=['SleeveR']),
    'sleeveL': dict(col=3, colour=CREAM, axis=0, parts=['SleeveL']),
    'cuffs':   dict(col=4, colour=LIGHT_BLUE, axis=2, parts=['CuffR', 'CuffL']),
    'buttons': dict(col=5, colour=ORANGE, axis=2, parts=['Button1', 'Button2', 'Button3', 'Button4']),
}
HEM_STRIPES = {'Hem1': NAVY, 'Hem2': CREAM, 'Hem3': ORANGE, 'Hem4': NAVY}


def read_obj(path):
    vs, parts, cur = [], {}, None
    for line in open(path):
        t = line.split()
        if not t:
            continue
        if t[0] == 'v':
            vs.append(tuple(map(float, t[1:4])))
        elif t[0] == 'o':
            cur = parts.setdefault(' '.join(t[1:]), [])
        elif t[0] == 'f':
            idx = [int(x.split('/')[0]) - 1 for x in t[1:]]
            for i in range(1, len(idx) - 1):
                cur.append((idx[0], idx[i], idx[i + 1]))
    return vs, parts


def shade(c, k):
    return tuple(max(0, min(255, round(x * k))) for x in c)


def png(pixels):
    raw = b''.join(b'\0' + bytes(sum((pixels[y][x] for x in range(SIZE)), ())) for y in range(SIZE))
    chunk = lambda tag, data: struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', SIZE, SIZE, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


vs, faces = read_obj('dress.obj')
names = [p['name'] for p in json.load(open('dress.json'))['parts']]
missing = set(names) ^ set(faces)
assert not missing, f'parts and OBJ objects differ: {missing}'

# v range of each group along its axis; v = 0 at the top (high Z, or the shoulder end of a sleeve).
span = {}
for g, d in GROUPS.items():
    cs = [vs[i][d['axis']] for p in d['parts'] for f in faces[p] for i in f]
    span[g] = (min(cs), max(cs))

def v_of(g, p):
    d, (lo, hi) = GROUPS[g], span[g]
    t = (p[d['axis']] - lo) / (hi - lo)
    return t if d.get('flip') else 1 - t

# Texture: each column a vertical gradient of its colour (lighter at the top).
pix = [[(0, 0, 0)] * SIZE for _ in range(SIZE)]
for g, d in GROUPS.items():
    for y in range(SIZE):
        c = shade(d['colour'], 1.08 - 0.2 * (y + 0.5) / SIZE)
        for x in range(d['col'] * COL, d['col'] * COL + COL):
            pix[y][x] = c
# Hem stripes: the skirt column's rows that the hem bands' v ranges cover.
for hp, c in HEM_STRIPES.items():
    vv = [v_of('skirt', vs[i]) for f in faces[hp] for i in f]
    for y in range(int(min(vv) * SIZE), min(SIZE, int(max(vv) * SIZE + 0.999))):
        for x in range(GROUPS['skirt']['col'] * COL, GROUPS['skirt']['col'] * COL + COL):
            pix[y][x] = c
image = png(pix)
open('dress.png', 'wb').write(image)

group_of = {p: g for g, d in GROUPS.items() for p in d['parts']}
blob, accessors, views, nodes, meshes = bytearray(), [], [], [], []

def add_view(data, target):
    while len(blob) % 4:
        blob.append(0)
    views.append(dict(buffer=0, byteOffset=len(blob), byteLength=len(data), target=target))
    blob.extend(data)
    return len(views) - 1

for p in names:
    g = group_of[p]
    u = (GROUPS[g]['col'] + 0.5) * COL / SIZE
    used = sorted({i for f in faces[p] for i in f})
    remap = {i: k for k, i in enumerate(used)}
    pos = [(x / 1000, z / 1000, -y / 1000) for x, y, z in (vs[i] for i in used)]
    # Keep v inside a texel of the stripes it belongs to (a band's v range is its stripe rows).
    uv = [(u, min(max(v_of(g, vs[i]), 0.5 / SIZE), 1 - 0.5 / SIZE)) for i in used]
    if p in HEM_STRIPES:
        vv = [t for _, t in uv]
        mid = (min(vv) + max(vv)) / 2
        uv = [(u, mid) for _ in uv]
    idx = [remap[i] for f in faces[p] for i in f]
    a = len(accessors)
    accessors.append(dict(bufferView=add_view(b''.join(struct.pack('<3f', *q) for q in pos), 34962),
                          componentType=5126, count=len(pos), type='VEC3',
                          min=[min(q[k] for q in pos) for k in range(3)], max=[max(q[k] for q in pos) for k in range(3)]))
    accessors.append(dict(bufferView=add_view(b''.join(struct.pack('<2f', *q) for q in uv), 34962),
                          componentType=5126, count=len(uv), type='VEC2'))
    accessors.append(dict(bufferView=add_view(struct.pack(f'<{len(idx)}I', *idx), 34963),
                          componentType=5125, count=len(idx), type='SCALAR'))
    meshes.append(dict(name=p, primitives=[dict(attributes=dict(POSITION=a, TEXCOORD_0=a + 1), indices=a + 2, material=0)]))
    nodes.append(dict(name=p, mesh=len(meshes) - 1))

gltf = dict(
    asset=dict(version='2.0', generator='garrison spike 6011 bake.py'),
    scene=0, scenes=[dict(name='Dress', nodes=list(range(len(nodes))))], nodes=nodes, meshes=meshes,
    materials=[dict(name='Dress', pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicFactor=0, roughnessFactor=1),
                    doubleSided=True)],
    textures=[dict(source=0, sampler=0)],
    samplers=[dict(magFilter=9728, minFilter=9728, wrapS=33071, wrapT=33071)],
    images=[dict(uri='data:image/png;base64,' + base64.b64encode(image).decode(), name='dress.png')],
    accessors=accessors, bufferViews=views,
    buffers=[dict(byteLength=len(blob), uri='data:application/octet-stream;base64,' + base64.b64encode(bytes(blob)).decode())],
)
json.dump(gltf, open('dress.gltf', 'w'), separators=(',', ':'))
tris = sum(len(faces[p]) for p in names)
print(f'dress.gltf: {len(names)} parts, {tris} triangles, texture {SIZE} x {SIZE}')


# OpenUSD: the same rule on SolidCraft's stage (metres, Z up: the rule works in mm).
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, Vt

stage = Usd.Stage.Open('solidcraft.usda')
root = stage.GetDefaultPrim().GetPath()
look = UsdShade.Material.Define(stage, root.AppendPath('Looks/Dress'))
surface = UsdShade.Shader.Define(stage, look.GetPath().AppendChild('Surface'))
surface.CreateIdAttr('UsdPreviewSurface')
surface.CreateInput('metallic', Sdf.ValueTypeNames.Float).Set(0.0)
surface.CreateInput('roughness', Sdf.ValueTypeNames.Float).Set(1.0)
reader = UsdShade.Shader.Define(stage, look.GetPath().AppendChild('St'))
reader.CreateIdAttr('UsdPrimvarReader_float2')
reader.CreateInput('varname', Sdf.ValueTypeNames.String).Set('st')
texture = UsdShade.Shader.Define(stage, look.GetPath().AppendChild('Texture'))
texture.CreateIdAttr('UsdUVTexture')
texture.CreateInput('file', Sdf.ValueTypeNames.Asset).Set('./dress.png')
texture.CreateInput('sourceColorSpace', Sdf.ValueTypeNames.Token).Set('sRGB')
texture.CreateInput('wrapS', Sdf.ValueTypeNames.Token).Set('clamp')
texture.CreateInput('wrapT', Sdf.ValueTypeNames.Token).Set('clamp')
texture.CreateInput('st', Sdf.ValueTypeNames.Float2).ConnectToSource(reader.ConnectableAPI(), 'result')
texture.CreateOutput('rgb', Sdf.ValueTypeNames.Float3)
surface.CreateInput('diffuseColor', Sdf.ValueTypeNames.Color3f).ConnectToSource(texture.ConnectableAPI(), 'rgb')
look.CreateSurfaceOutput().ConnectToSource(surface.ConnectableAPI(), 'surface')

usd_parts, usd_tris = 0, 0
for prim in stage.Traverse():
    if prim.GetTypeName() != 'Mesh':
        continue
    p = prim.GetParent().GetName()
    assert p in group_of, f'{prim.GetPath()}: no part {p}'
    g = group_of[p]
    u = (GROUPS[g]['col'] + 0.5) * COL / SIZE
    mesh = UsdGeom.Mesh(prim)
    pts = [tuple(c * 1000 for c in q) for q in mesh.GetPointsAttr().Get()]
    # UsdUVTexture's t runs up the image; the glTF's v runs down it.
    st = [(u, 1 - min(max(v_of(g, q), 0.5 / SIZE), 1 - 0.5 / SIZE)) for q in pts]
    if p in HEM_STRIPES:
        tt = [t for _, t in st]
        st = [(u, (min(tt) + max(tt)) / 2) for _ in st]
    pv = UsdGeom.PrimvarsAPI(prim).CreatePrimvar('st', Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.vertex)
    pv.Set(Vt.Vec2fArray([Gf.Vec2f(*q) for q in st]))
    UsdShade.MaterialBindingAPI.Apply(prim).Bind(look)
    usd_parts += 1
    usd_tris += sum(n - 2 for n in mesh.GetFaceVertexCountsAttr().Get())
assert usd_parts == len(names), f'{usd_parts} USD meshes for {len(names)} parts'
stage.GetRootLayer().Export('dress.usda')
print(f'dress.usda: {usd_parts} parts, {usd_tris} triangles, UVs and one material')
