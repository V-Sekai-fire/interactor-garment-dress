"""Write the ANNY-SOMA-X body that sinew-mocap/measure measured (docs/anny-soma-x.usda: 18,056 points, Z up, metres,
the front facing -Y) as body/anny-soma-x.obj, for the dress generator and the Godot checks. Not committed: it is made
from measure's checkout. Run: uvx --with usd-core python body/from_measure.py [path/to/measure]
"""
import hashlib, json, os, sys
from pxr import Usd, UsdGeom

measure = sys.argv[1] if len(sys.argv) > 1 else "/mnt/fire/3-interactor/measure"
src = os.path.join(measure, "docs/anny-soma-x.usda")
stage = Usd.Stage.Open(src)
assert UsdGeom.GetStageUpAxis(stage) == "Z" and UsdGeom.GetStageMetersPerUnit(stage) == 1.0
mesh = UsdGeom.Mesh(stage.GetPrimAtPath("/AnnySomaX"))
pts = mesh.GetPointsAttr().Get()
idx = list(mesh.GetFaceVertexIndicesAttr().Get())
assert set(mesh.GetFaceVertexCountsAttr().Get()) == {3}
here = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(here, "anny-soma-x.obj"), "w") as f:
    for p in pts:
        f.write(f"v {p[0]:.6f} {p[1]:.6f} {p[2]:.6f}\n")
    for i in range(0, len(idx), 3):
        f.write(f"f {idx[i] + 1} {idx[i + 1] + 1} {idx[i + 2] + 1}\n")
sha = hashlib.sha256(open(src, "rb").read()).hexdigest()
print(f"body/anny-soma-x.obj: {len(pts)} points, {len(idx) // 3} triangles, from {src} (sha256 {sha[:12]})")
