"""Rebuild the dress for every body of the dataset and run its gates on each: the generator sized from that body's
tape (DRESS_BODY), godot/dress.gd's build and gates with that body inside it. Writes data/sweep.json and prints, for
each gate, how many bodies pass, and the bodies that fail.
Run: python3 bodies/sweep.py   (G: the Godot build; the bodies made and measured first)
"""
import json, os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here)
G = os.path.expanduser(os.environ.get("G", "~/src/entities-godot-csg/bin/godot.linuxbsd.editor.x86_64"))
bodies = [b["name"] for b in json.load(open(os.path.join(here, "data/bodies.json")))]
if __name__ == "__main__" and len(sys.argv) > 1:
    bodies = [b for b in bodies if any(re.search(a, b) for a in sys.argv[1:])]

def one(name):
    gen = subprocess.run(["node", "gen_dress.mjs"], cwd=os.path.join(root, "dress"), env={**os.environ, "DRESS_BODY": name},
                         capture_output=True, text=True)
    if gen.returncode:
        return {"body": name, "error": gen.stderr.strip().splitlines()[-1][:200]}
    path = f"/tmp/sweep-{name}.json"
    open(path, "w").write(gen.stdout)
    run = subprocess.run([G, "--headless", "--path", ".", "--script", "dress.gd", "--", "--no-write"], cwd=os.path.join(root, "godot"),
                         env={**os.environ, "DRESS_BODY": name, "DRESS_JSON": path, "GODOT_MCP_PORT": "0"},
                         capture_output=True, text=True, timeout=600)
    out = run.stdout
    def grab(pat, cast=str):
        m = re.search(pat, out)
        return cast(m.group(1)) if m else None
    rec = {"body": name, "exit": run.returncode,
           "triangles": grab(r"simplified: \d+ -> (\d+)", int),
           "inside_body_mm3": grab(r"inside the body .*?: (\d+) mm\^3", int),
           "pieces": grab(r"pieces: (\d+)", int),
           "open": grab(r"crossed by the body and arm lines \(0 = open\): (\{.*\})"),
           "colour_misses": grab(r"vertices reading another part's colour: (.*)"),
           "clashes": grab(r"clashes \(unsewn parts sharing volume, CSG intersection\): (.*)"),
           "unsewn": grab(r"not sewn: (.*?) share")}
    rec["json"] = path
    return rec

def main():
    global bodies
    with ThreadPoolExecutor(max_workers=int(os.environ.get("JOBS", "8"))) as ex:
        rows = list(ex.map(one, bodies))
    json.dump(rows, open(os.path.join(here, "data/sweep.json"), "w"), indent=1)
    gates = {
        "generated": lambda r: "error" not in r,
        "on the body, not in it (0 mm^3)": lambda r: r.get("inside_body_mm3") == 0,
        "welded (1 piece)": lambda r: r.get("pieces") == 1,
        "wearable (lines open)": lambda r: r.get("open") is not None and not re.search(r": [1-9]", r["open"]),
        "UVs on their colours": lambda r: r.get("colour_misses") == "none",
        "no clashes": lambda r: r.get("clashes") == "none",
        "every part sewn": lambda r: "error" not in r and r.get("unsewn") is None,
        "budget (<= 3,572 triangles)": lambda r: (r.get("triangles") or 10**9) <= 3572,
        "all gates (exit 0)": lambda r: r.get("exit") == 0,
    }
    for g, f in gates.items():
        bad = [r["body"] for r in rows if not f(r)]
        print(f"{len(rows) - len(bad):4d} of {len(rows)}  {g}" + (f"   fails: {', '.join(bad[:6])}{' ...' if len(bad) > 6 else ''}" if bad else ""))

if __name__ == "__main__":
    main()
