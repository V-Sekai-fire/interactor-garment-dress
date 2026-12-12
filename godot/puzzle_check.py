"""Spike 6011: decode the PuzzlePole on the dress's views (puzzle.gd) and check the UV2 the CSG union carried.

Run after puzzle.gd: uvx --from calib-targets==0.18.0 --with opencv-python-headless python puzzle_check.py [lane]
Every decoded corner names its place on the pole (master row and column). Passes when the views decode corners,
every one of them belongs to the pole (its column in the strip; rows count modulo the circumference), and together they cover
all 24 positions around the body, the wrap seam at the back included. lane drop-uv2 is the planted control: UV2
zeroed, as a CSG without the patch leaves it; it must decode nothing.
"""
import glob
import json
import sys

import calib_targets as ct
import cv2

geo = json.load(open("puzzlepole.json"))
lane = sys.argv[1] if len(sys.argv) > 1 else "dress"
params = ct.PuzzleBoardParams.for_board(ct.PuzzleBoardSpec(rows=geo["circumference"] + 3, cols=geo["axial"] + 1,
                                                           cell_size=geo["square_mm"]))
around, bad, total, record = set(), 0, 0, {}
for path in sorted(glob.glob(f"../level2/puzzle/{lane}-*.png"), key=lambda p: int(p.rsplit("-", 1)[1][:-4])):
    gray = cv2.imread(path, cv2.IMREAD_GRAYSCALE)
    det = ct.detect_puzzleboard(gray, params=params)
    corners = det.corners if det is not None else []
    view_around, view_bad = set(), 0
    for c in corners:
        row, col = divmod(c.id, 501)
        k = row - geo["start_row"]
        # The pole repeats every `circumference` rows, so a corner read across the wrap seam may name the next or the
        # previous turn (row 51 is row 3 again); its row is taken modulo the circumference. Its column must be on the pole.
        if not (geo["axial_start_col"] <= col <= geo["axial_start_col"] + geo["axial"]):
            view_bad += 1
            continue
        view_around.add(k % geo["circumference"])
    around |= view_around
    bad += view_bad
    total += len(corners)
    record[path.rsplit("/", 1)[1]] = {"corners": len(corners), "outside the pole": view_bad, "around": sorted(view_around)}
    print(f"{path.rsplit('/', 1)[1]:18s} corners {len(corners):4d}  outside the pole {view_bad}  around {sorted(view_around)}")
print(f"{lane}: {total} corners, {bad} outside the pole, {len(around)} of {geo['circumference']} positions around")
ok = total > 0 and bad == 0 and len(around) == geo["circumference"]
if lane == "drop-uv2":
    ok = total == 0
json.dump({"lane": lane, "corners": total, "outside": bad, "around": sorted(around), "views": record},
          open(f"../level2/puzzle-{lane}.json", "w"), indent=1)
print("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
