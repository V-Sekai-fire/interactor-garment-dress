"""Spike 6011: reshape the dress to the screencast's orbit (orbit.py's score), by coordinate search on the shape
parameters of ../dress/gen_dress.mjs, run in the warm viewer (godot/viewer.gd, its MCP server on port 8789). Each
trial: write the parameters' dress.json, have the viewer rebuild with its gates (rejected if any fails), render
only the poses on the traced camera path off screen and score each frame's IoU at its own pose. The objective is the mean IoU plus the worst decile's mean, so the views from above count.
The video's silhouettes are cut once and cached (orbit-ref.npz, not committed).

Run: uvx --with opencv-python-headless --with numpy python fit.py   (with the viewer running)
"""
import json, os, subprocess, sys
import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
DRESS = os.path.join(HERE, "../dress"); GODOT_DIR = os.path.join(HERE, "../godot")
G = os.path.expanduser(os.environ.get("G", "~/src/entities-godot-csg/bin/godot.linuxbsd.editor.x86_64"))
ENV = {**os.environ, "GODOT_MCP_PORT": "0", "LD_LIBRARY_PATH": os.path.expanduser("~/.cache/entities-godot/host-libs")}
sys.argv = [sys.argv[0]]
src = open(os.path.join(HERE, "orbit.py")).read()
exec(src.split("ours = {}")[0])  # VIDEO, N, norm, reference_frames

cache = os.path.join(HERE, "orbit-ref.npz")
if not os.path.exists(cache):
    fr = reference_frames()
    np.savez_compressed(cache, t=np.array([t for t, _ in fr]), m=np.stack([m for _, m in fr]))
ref = np.load(cache)
path = {f["t"]: f["pose"] for f in json.load(open(os.path.join(HERE, "orbit-orbit-ours.json")))["frames"]}
poses = [path[round(float(t), 2)] for t in ref["t"]]
open("/tmp/fit-poses.txt", "w").write("\n".join(sorted(set(poses))))

import time, urllib.request
def mcp(source):
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "run_script", "arguments": {"source": source}}})
    req = urllib.request.Request("http://127.0.0.1:8789/mcp", body.encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(req, timeout=60))["result"]["structuredContent"]["value"]

def wait(field, n):
    while mcp(f"return root.get_tree().{field}") < n:
        time.sleep(0.05)

POSES = json.dumps(sorted(set(poses)))
def trial(params):
    """One trial in the warm viewer (viewer.gd over MCP, port 8789): rebuild with its gates, render the poses."""
    j = subprocess.run(["node", "gen_dress.mjs"], cwd=DRESS, env={**os.environ, "DRESS_PARAMS": json.dumps(params)},
                       capture_output=True, text=True, check=True).stdout
    open(os.path.join(DRESS, "dress.json"), "w").write(j)
    n = mcp("var t = root.get_tree()\nt.rebuild()\nreturn t.builds")
    wait("builds", n + 1)
    gate = mcp("return root.get_tree().open_label.text")
    if gate != "Wearable, sewn, no clashes, every UV on its colour":
        return None, [gate]
    out = "/tmp/fit-views/"
    m = mcp(f"var t = root.get_tree()\nt.request_silhouettes({POSES}, \"{out}\")\nreturn t.sil_done")
    wait("sil_done", m + 1)
    views = {k: norm(cv2.imread(out + k + ".png", cv2.IMREAD_GRAYSCALE) > 127) for k in set(poses)}
    iou = np.array([(views[k] & m).sum() / (views[k] | m).sum() for k, m in zip(poses, ref["m"])])
    worst = np.sort(iou)[: max(1, len(iou) // 10)].mean()
    return {"mean": float(iou.mean()), "worst10": float(worst), "score": float(iou.mean() + worst)}, []

# Start from the best of the global search (fit.json's first run); then every ring's width on its own.
STEPS = {"puff": 0.1, "cap": 0.1, "sleeveX": 6, "sleeveZ": 8, "shoulderX": 3, "pleat": 0.25, "collar": 0.06,
         "skirt": 0.04, "flare": 0.05, "bodY": 0.05, "skY": 0.05,
         **{f"{n}.{i}": 0.06 for n in ("bod", "sk", "sl") for i in range(5)}}
best = {"puff": 1, "cap": 1.05, "sleeveX": 120.5, "sleeveZ": 322, "shoulderX": 55, "pleat": 1.0625, "collar": 1.18,
        "skirt": 1, "flare": 1, "bodY": 1, "skY": 1, **{f"{n}.{i}": 1 for n in ("bod", "sk", "sl") for i in range(5)}}
log = []
r, _ = trial(best); best_r = r
print("start", best, r, flush=True); log.append({"params": dict(best), **r})
for rnd in range(4):
    improved = False
    for k, step in STEPS.items():
        for sgn in (1, -1):
            while True:
                cand = dict(best); cand[k] = round(best[k] + sgn * step, 4)
                r, why = trial(cand)
                log.append({"params": cand, **(r or {"rejected": why})})
                if r is None or r["score"] <= best_r["score"] + 1e-4:
                    print(f"  {k} {cand[k]}: {'gate ' + str(why) if r is None else 'no gain %.4f' % r['score']}", flush=True)
                    break
                best, best_r, improved = cand, r, True
                print(f"  {k} {cand[k]}: {r}", flush=True)
    for k in STEPS:
        STEPS[k] /= 2
    print("round", rnd, best, best_r, flush=True)
    if not improved and rnd > 0:
        break
json.dump({"best": best, "result": best_r, "trials": log}, open(os.path.join(HERE, "fit.json"), "w"), indent=1)
trial(best)  # leave dress.json at the best shape
print("best", best, best_r)
