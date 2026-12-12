"""Spike 6011: how far the simplified union (union-simplified.obj) is from the full one (union-full.obj), both ways.

Run after dress.gd: uvx --with trimesh --with scipy --with rtree python deviation.py
Passes when the largest distance either way is at most 2.5 mm, the cloth's thickness, and the result has at most
3,572 triangles (the reference's budget). dress.gd -- --plant-uncapped writes a simplification without an error
cap, which must fail here.
"""
import sys
import numpy as np
import trimesh

full = trimesh.load("union-full.obj", process=False, force="mesh")
simple = trimesh.load("union-simplified.obj", process=False, force="mesh")
LIMIT_MM, BUDGET = 2.5, 3572


def one_way(a, b, seed):
    pts, _ = trimesh.sample.sample_surface(a, 60000, seed=seed)
    pts = np.vstack([pts, a.vertices])
    _, d, _ = trimesh.proximity.closest_point(b, pts)
    return d * 1000


d1, d2 = one_way(full, simple, 1), one_way(simple, full, 2)
worst = max(d1.max(), d2.max())
print(f"triangles: {len(full.faces)} -> {len(simple.faces)} (budget {BUDGET})")
print(f"full -> simplified: mean {d1.mean():.2f} mm, p99 {np.percentile(d1, 99):.2f} mm, max {d1.max():.2f} mm")
print(f"simplified -> full: mean {d2.mean():.2f} mm, p99 {np.percentile(d2, 99):.2f} mm, max {d2.max():.2f} mm")
ok = worst <= LIMIT_MM and len(simple.faces) <= BUDGET
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
