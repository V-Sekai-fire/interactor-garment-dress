"""Spike 6011: trace the screencast's wireframe orbit (17.5 to 25 s: 60 distinct frames, a clean grey background)
against our dress from every angle. Each reference frame's silhouette is matched to the best of our renders on a
yaw x pitch grid (godot/orbit.gd), both normalised to unit area and centred on their centroid; the frame's score is
its IoU on a camera path traced through all the frames at once (Viterbi, the pose moving smoothly), so a
near-mirror view cannot stand in for the real one. Reports the mean and the worst frames.

Run: uvx --with opencv-python-headless --with numpy python orbit.py [video] [--ours DIR]
The video is the operator's local screencast and is not in the repository.
"""
import glob, sys, json
import cv2
import numpy as np

VIDEO = next((a for a in sys.argv[1:] if a.endswith(".mp4")), "/home/setup/Videos/Screencasts/Screencast From 2026-12-11 17-15-07.mp4")
OURS = sys.argv[sys.argv.index("--ours") + 1] if "--ours" in sys.argv else "orbit-ours"
N = 160  # the common grid the silhouettes are compared on

def norm(m):
    ys, xs = np.nonzero(m)
    cy, cx = ys.mean(), xs.mean()
    s = (N * 0.42) / np.sqrt(len(ys) / np.pi)  # unit area: the shape's equal-area disc has radius 0.42 N
    M = np.float32([[s, 0, N / 2 - s * cx], [0, s, N / 2 - s * cy]])
    return cv2.warpAffine(m.astype(np.uint8) * 255, M, (N, N), flags=cv2.INTER_AREA) > 127

def reference_frames():
    cap = cv2.VideoCapture(VIDEO)
    fps = cap.get(cv2.CAP_PROP_FPS)
    out, prev, t = [], None, 0.0
    cap.set(cv2.CAP_PROP_POS_MSEC, 17500)
    while True:
        ok, im = cap.read()
        t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000
        if not ok or t > 25.0:
            break
        g = cv2.cvtColor(im[:, 160:], cv2.COLOR_BGR2GRAY)
        bg = cv2.medianBlur(g, 101).astype(int)
        m = (np.abs(g.astype(int) - bg) > 20).astype(np.uint8)
        m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((15, 15), np.uint8))
        n, lab, st, _ = cv2.connectedComponentsWithStats(m)
        sil = (lab == 1 + np.argmax(st[1:, cv2.CC_STAT_AREA])).astype(np.uint8) * 255
        h, w = sil.shape
        flood = sil.copy()
        cv2.floodFill(flood, np.zeros((h + 2, w + 2), np.uint8), (0, 0), 255)
        sil = (sil | cv2.bitwise_not(flood)) > 0
        if prev is not None and (sil ^ prev).sum() < 0.01 * sil.sum():
            continue
        prev = sil
        out.append((round(t, 2), norm(sil)))
    return out

ours = {}
for f in sorted(glob.glob(OURS + "/y*_p*.png")):
    k = f.split("/")[-1][:-4]
    ours[k] = norm(cv2.imread(f, cv2.IMREAD_GRAYSCALE) > 127)
keys = list(ours)
stack = np.stack([ours[k] for k in keys])
frames = reference_frames()
I = np.array([((stack & r).sum((1, 2)) / (stack | r).sum((1, 2))) for _, r in frames])  # frames x poses
# The camera moves smoothly, so the poses are traced as one path (Viterbi): each frame's cost is 1 - IoU, and a
# step costs STEP per 10 degrees of yaw or pitch moved. Without it the best pose jumps between near-mirror views.
STEP = 0.01
yaw = np.array([int(k[1:4]) for k in keys]); pitch = np.array([int(k[6:]) for k in keys])
dy = np.abs(yaw[:, None] - yaw[None, :]); dy = np.minimum(dy, 360 - dy)
move = STEP * (dy + np.abs(pitch[:, None] - pitch[None, :])) / 10
cost = 1 - I[0]; back = []
for i in range(1, len(frames)):
    tot = cost[:, None] + move
    back.append(tot.argmin(0)); cost = tot.min(0) + 1 - I[i]
path = [int(cost.argmin())]
for bk in reversed(back):
    path.append(int(bk[path[-1]]))
path = path[::-1]
rows = [{"t": t, "iou": round(float(I[i, path[i]]), 3), "pose": keys[path[i]], "free_iou": round(float(I[i].max()), 3)}
        for i, (t, _) in enumerate(frames)]
ious = np.array([r["iou"] for r in rows])
worst = sorted(rows, key=lambda r: r["iou"])[:6]
print(f"{len(rows)} reference frames; mean IoU {ious.mean():.3f}, min {ious.min():.3f}, frames under 0.85: {(ious < 0.85).sum()}")
print("worst:", worst)
json.dump({"ours": OURS, "frames": rows, "mean": round(float(ious.mean()), 3)}, open(f"orbit-{OURS.strip('/').split('/')[-1]}.json", "w"), indent=1)
