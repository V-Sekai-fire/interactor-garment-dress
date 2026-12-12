"""Frontier learning for the dress over the body dataset.

A level is a family of bodies with fixed attributes (gender x age x weight: 12 levels, plus the reference body); a
problem is one body in it (height x muscle). A problem succeeds when the preflight is clear (bodies/flight.exs pre: the
body's tapes from measure_guest and the geodesic rope against the dress's rings), every gate of godot/dress.gd passes
with that body inside the dress, the postflight is clear (flight.exs post: clearance and ease along the body's tapes
on the built dress) AND the vision judge (level2/judge.py, EditScore style) scores its front render at least
JUDGE_PASS overall. Per level, s of n succeed; the frontier is the levels with 0 < s < n, and a level's regret is
1[s >= 1] - s/n. A change to the dress stays only when training success rises (ties: the mean judge score).

The validation set is fixed and never tuned on: in every level, the bodies with (height, muscle) = (0.5, 0.5) and
(1, 0), 24 bodies. Training is every other body, 85 with the reference.

Run as a oneshot service: systemd-run --user -p Type=oneshot --unit=frontier-N -E NINFER_API_KEY=... -E MEASURE_GUEST=...
  python3 bodies/frontier.py "what changed" [--validation]   (needs the desktop session for the shots)
Appends the iteration to CHANGELOG.md and writes bodies/data/frontier-<n>.json.
"""
import json, os, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here)
sys.path.insert(0, here); sys.path.insert(0, os.path.join(root, "level2"))
import sweep, judge

JUDGE_PASS = 6.0
G = sweep.G
HOST_LIBS = os.path.expanduser("~/.cache/entities-godot/host-libs")
SCRATCH = "/tmp/frontier/"
VALIDATION = {("0.5", "0.5"), ("1", "0")}

def attrs(name):
    m = re.match(r"g([\d.]+)-a([\d.]+)-w([\d.]+)-h([\d.]+)-m([\d.]+)", name)
    return m.groups() if m else None

def level(name):
    a = attrs(name)
    return "reference" if a is None else f"g{a[0]}-a{a[1]}-w{a[2]}"

def is_validation(name):
    a = attrs(name)
    return a is not None and (a[3], a[4]) in VALIDATION

def shot(rec):
    os.makedirs(SCRATCH, exist_ok=True)
    subprocess.run([G, "--path", ".", "--script", "shots.gd", "--", "--front-only", "--out", SCRATCH], cwd=os.path.join(root, "godot"),
                   env={**os.environ, "DRESS_BODY": rec["body"], "DRESS_JSON": rec["json"], "GODOT_MCP_PORT": "0", "LD_LIBRARY_PATH": HOST_LIBS},
                   capture_output=True, timeout=300)
    return SCRATCH + f"{rec['body']}-front.png"

ELIXIR = subprocess.run(["bash", "-lc", "which elixir"], capture_output=True, text=True).stdout.strip()

def flight(mode, body, path):
    r = subprocess.run([ELIXIR, os.path.join(here, "flight.exs"), mode, body, path], capture_output=True, text=True, timeout=900)
    return {"clear": r.returncode == 0, "report": [l.strip() for l in r.stdout.splitlines() if l.startswith("  ")]}

def one(name):
    rec = sweep.one(name)
    if "json" in rec:
        rec["preflight"] = flight("pre", name, rec["json"])
        obj = f"/tmp/frontier-dress-{name}.obj"
        G_ENV = {**os.environ, "DRESS_BODY": name, "DRESS_JSON": rec["json"], "GODOT_MCP_PORT": "0"}
        subprocess.run([G, "--headless", "--path", ".", "--script", "dress.gd", "--", "--no-write", "--postflight-out", obj],
                       cwd=os.path.join(root, "godot"), env=G_ENV, capture_output=True, timeout=600)
        rec["postflight"] = flight("post", name, obj) if os.path.exists(obj) else {"clear": False, "report": ["no dress built"]}
        if os.path.exists(obj):
            os.remove(obj)
        if not (rec["preflight"]["clear"] and rec["postflight"]["clear"]):
            rec["exit"] = rec.get("exit") or 1
    return rec

def evaluate(names):
    with ThreadPoolExecutor(max_workers=int(os.environ.get("JOBS", "12"))) as ex:
        rows = list(ex.map(one, names))
    passing = [r for r in rows if r.get("exit") == 0]
    with ThreadPoolExecutor(max_workers=4) as ex:
        pngs = list(ex.map(shot, passing))
    def j(p):
        try:
            return judge.judge(p, crop_render=(480, 0, 1440, 1080))
        except Exception as e:
            return {"error": str(e)[:200]}
    with ThreadPoolExecutor(max_workers=3) as ex:   # NInfer serves 3 at once
        verdicts = list(ex.map(j, pngs))
    for r, v in zip(passing, verdicts):
        r["judge"] = v
    for r in rows:
        if r.get("json") and os.path.exists(r["json"]):
            os.remove(r["json"])
        r["success"] = r.get("exit") == 0 and r.get("judge", {}).get("overall", 0) >= JUDGE_PASS
    return rows

def table(rows):
    lv = {}
    for r in rows:
        lv.setdefault(level(r["body"]), []).append(r["success"])
    out = {k: {"s": sum(v), "n": len(v), "regret": (1 if sum(v) >= 1 else 0) - sum(v) / len(v)} for k, v in sorted(lv.items())}
    return out

def main():
    note = next((a for a in sys.argv[1:] if not a.startswith("--")), "")
    val = "--validation" in sys.argv
    names = [b["name"] for b in json.load(open(os.path.join(here, "data/bodies.json")))]
    names = [n for n in names if is_validation(n) == val]
    t0 = time.time()
    rows = evaluate(names)
    lv = table(rows)
    s = sum(r["success"] for r in rows)
    scores = [r["judge"]["overall"] for r in rows if "overall" in r.get("judge", {})]
    mean = sum(scores) / len(scores) if scores else 0.0
    gates = sum(r.get("exit") == 0 for r in rows)
    pre = sum(r.get("preflight", {}).get("clear", False) for r in rows)
    post = sum(r.get("postflight", {}).get("clear", False) for r in rows)
    frontier = [k for k, v in lv.items() if 0 < v["s"] < v["n"]]
    k = len([f for f in os.listdir(os.path.join(here, "data")) if f.startswith("frontier-")])
    rec = {"iteration": k, "note": note, "set": "validation" if val else "training", "success": s, "n": len(rows), "gates_pass": gates,
           "judge_mean": round(mean, 2), "levels": lv, "frontier": frontier, "seconds": round(time.time() - t0), "rows": rows}
    json.dump(rec, open(os.path.join(here, f"data/frontier-{k}.json"), "w"), indent=1)
    defects = {}
    for r in rows:
        for d in r.get("judge", {}).get("defects", [])[:2]:
            key = re.sub(r"[^a-z ]", "", d.lower()).split()[:3]
            defects[" ".join(key)] = defects.get(" ".join(key), 0) + 1
    top = sorted(defects.items(), key=lambda x: -x[1])[:5]
    line = (f"\n## Iteration {k} ({rec['set']}): {note}\n\n"
            f"Success {s} of {len(rows)} (preflight clear {pre}, postflight clear {post}, all gates {gates}, judge mean {mean:.2f} on the bodies that pass the gates, pass at "
            f"{JUDGE_PASS:g}). Frontier levels: {', '.join(frontier) or 'none'}. Per level s/n: "
            + ", ".join(f"{a} {v['s']}/{v['n']}" for a, v in lv.items()) + ".\n"
            + (f"Most named defects (first words): {'; '.join(f'{d} ({c})' for d, c in top)}.\n" if top else ""))
    cl = os.path.join(root, "CHANGELOG.md")
    if not os.path.exists(cl):
        open(cl, "w").write("# CHANGELOG: the frontier-learning record\n\nEach iteration: what changed, the success over the "
                            "training bodies (or the held-out validation bodies), and whether the change stayed.\n")
    open(cl, "a").write(line)
    print(line)

if __name__ == "__main__":
    main()
