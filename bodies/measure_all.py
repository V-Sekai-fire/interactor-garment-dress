"""Measure every body in data/ with sinew-mocap/measure's measure_guest (the Lean tape measure; its native build, or
set MEASURE_GUEST), writing data/<name>.measure.json: where each tape sits (planes_m, m) and every settled field as
the guest's tape reads it: a circumference is the tape laid on the body's surface (its ring through the mesh), not a
plane's cut.
Run: python3 bodies/measure_all.py [data dir]   (measure's flake: nix build .#measure-guest-native)
"""
import json, os, re, subprocess, sys

here = os.path.dirname(os.path.abspath(__file__))
data = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "data")
guest = os.environ.get("MEASURE_GUEST") or subprocess.run(
    ["nix", "build", os.environ.get("MEASURE_FLAKE", "github:sinew-mocap/measure/224a9ae696525fde7ff1d1d8ed6355c92a232bba") + "#measure-guest-native", "--no-link", "--print-out-paths"],
    capture_output=True, text=True, check=True).stdout.strip() + "/bin/measure_guest"
bodies = json.load(open(os.path.join(data, "bodies.json")))
for b in bodies:
    out = subprocess.run([guest, "measure", os.path.join(data, b["name"] + ".msh")], capture_output=True, text=True, timeout=600)
    planes, fields = {}, {}
    for line in out.stdout.splitlines():
        c = line.split("\t")
        if c[0] == "P":
            planes[c[1]] = float(c[2])
        elif c[0] == "F" and c[5] != "pending":
            fields[c[2]] = float(c[5])
    json.dump({"guest": guest, "planes_m": planes, "fields": fields}, open(os.path.join(data, b["name"] + ".measure.json"), "w"), indent=1)
    b["measured"] = sorted(fields)
print(f"measured {len(bodies)} bodies with {guest}")
