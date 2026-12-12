"""The body dataset the dress is rebuilt for: ANNY bodies (rig and topology "soma", the mesh measure measures, 18,056
points, metres, Z up, front -Y) over a grid of phenotypes, so the garment is checked on every kind of adult body, not
one. Each body is written as <name>.obj and as <name>.msh (sinew-mocap/measure's MSH1, for measure_guest), and
bodies.json lists them with their phenotypes. ANNY is Python only, so this one step is Python; nothing per frame is.

Run: uvx --with anny --with torch --with pyyaml --with roma --with pillow python bodies/make_bodies.py [out dir]
Grid: gender (0 male, 1 female), age (adults: 0.5, 0.75), weight, height and muscle (0, 0.5, 1), proportions 0.5;
ethnicity sliders at ANNY's defaults. 2 x 2 x 3 x 3 x 3 = 108 bodies, plus "reference" (gender 1, every other slider
at its default), the body measure's fixtures were taken on.
"""
import itertools, json, os, struct, sys
import numpy as np
import torch
import anny

JOINTS = "Hips Chest Neck1 Neck2 HeadEnd LeftArm LeftHand LeftLeg RightLeg RightArm LeftShoulder".split()
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "data")
os.makedirs(out, exist_ok=True)
torch.set_grad_enabled(False)
model = anny.Anny(rig="soma", topology="soma", pose_parameterization="local-ref", phenotypes="all")
model.eval()
faces = np.asarray(model.faces).astype(np.uint32)

def write(name, pheno):
    r = model(phenotype_kwargs=pheno)
    V = r["rest_vertices"][0].double().numpy()
    poses = r["rest_bone_poses"][0, :, :3, 3].double().numpy()
    joints = {n: poses[i] for i, n in enumerate(model.bone_labels) if n in JOINTS}
    with open(os.path.join(out, name + ".obj"), "w") as f:
        f.writelines(f"v {x:.6f} {y:.6f} {z:.6f}\n" for x, y, z in V)
        f.writelines(f"f {a + 1} {b + 1} {c + 1}\n" for a, b, c in faces)
    with open(os.path.join(out, name + ".msh"), "wb") as f:
        f.write(b"MSH1" + struct.pack("<III", len(V), len(faces), len(joints)))
        for n in sorted(joints):
            f.write(struct.pack("<B", len(n)) + n.encode() + struct.pack("<3d", *joints[n]))
        f.write(V.astype("<f8").tobytes())
        f.write(faces.astype("<u4").tobytes())
    return {"name": name, "phenotype": pheno, "height_m": float(V[:, 2].max() - V[:, 2].min())}

rows = [write("reference", {"gender": 1.0})]
grid = itertools.product([0.0, 1.0], [0.5, 0.75], [0.0, 0.5, 1.0], [0.0, 0.5, 1.0], [0.0, 0.5, 1.0])
for g, a, w, h, m in grid:
    pheno = {"gender": g, "age": a, "weight": w, "height": h, "muscle": m, "proportions": 0.5}
    rows.append(write(f"g{g:g}-a{a:g}-w{w:g}-h{h:g}-m{m:g}", pheno))
json.dump(rows, open(os.path.join(out, "bodies.json"), "w"), indent=1)
print(f"{len(rows)} bodies in {out}; heights {min(r['height_m'] for r in rows):.3f} to {max(r['height_m'] for r in rows):.3f} m")
