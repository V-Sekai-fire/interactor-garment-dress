"""Spike 6011: does the dress's front silhouette match the reference's? Intersection over union of the two shapes,
each scaled to the same height and centred (the cameras differ), from render-dress.png and the reference's mask.

Run after level2.gd: uvx --with opencv-python-headless --with numpy python silhouette.py [render.png]
The reference's mask (ref-mask.png) is cut once by GrabCut from thumbnail.jpeg (--remask redoes it). Passes at
IoU 0.85 or more, a threshold set before the reshape; the first shape (IoU 0.64) is its planted control.
Writes silhouette.png: red is the reference only, blue ours only, grey both; and prints the half-width profile.
"""
import sys
import cv2
import numpy as np

H, W = 800, 900
render = next((a for a in sys.argv[1:] if a.endswith(".png")), "render-dress.png")
if "--remask" in sys.argv or not cv2.haveImageReader("ref-mask.png") or cv2.imread("ref-mask.png") is None:
    ref = cv2.imread("thumbnail.jpeg")
    mask = np.zeros(ref.shape[:2], np.uint8)
    cv2.grabCut(ref, mask, (560, 20, 820, 1050), np.zeros((1, 65)), np.zeros((1, 65)), 6, cv2.GC_INIT_WITH_RECT)
    m = np.where((mask == 1) | (mask == 3), 255, 0).astype(np.uint8)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m)
    cv2.imwrite("ref-mask.png", np.where(lab == 1 + np.argmax(stats[1:, cv2.CC_STAT_AREA]), 255, 0).astype(np.uint8))
ref_mask = cv2.imread("ref-mask.png", cv2.IMREAD_GRAYSCALE) > 127
ours = cv2.imread(render).astype(int)
our_mask = np.abs(ours - ours[5, 5]).sum(2) > 30


def normalise(a):
    ys, xs = np.where(a)
    a = a[ys.min(): ys.max() + 1, xs.min(): xs.max() + 1].astype(np.uint8)
    a = cv2.resize(a, (max(1, a.shape[1] * H // a.shape[0]), H), interpolation=cv2.INTER_NEAREST) > 0
    out = np.zeros((H, W), bool)
    x0 = (W - a.shape[1]) // 2
    out[:, max(0, x0): x0 + a.shape[1]] = a[:, max(0, -x0): max(0, -x0) + min(W, a.shape[1])]
    return out


R, O = normalise(ref_mask), normalise(our_mask)
iou = (R & O).sum() / (R | O).sum()
img = np.full((H, W, 3), 235, np.uint8)
img[R & ~O] = (60, 60, 200)
img[O & ~R] = (200, 90, 60)
img[R & O] = (120, 120, 120)
cv2.imwrite("silhouette.png", img)


def half_width(a, k):
    xs = np.where(a[k])[0]
    return (xs.max() - xs.min()) // 2 if len(xs) else 0


print("half-width by row (of 800), reference / ours:", [(k, half_width(R, k), half_width(O, k)) for k in range(0, H, 80)])
print(f"silhouette IoU {iou:.3f} (pass at 0.85)")
print("PASS" if iou >= 0.85 else "FAIL")
sys.exit(0 if iou >= 0.85 else 1)
