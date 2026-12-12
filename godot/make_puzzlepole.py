"""Spike 6011: write the PuzzlePole texture puzzle.gd puts in UV2 (puzzlepole.png, puzzlepole.json).

Run: uvx --from calib-targets==0.18.0 --with opencv-python-headless python make_puzzlepole.py
A seamless PuzzlePole strip (calib-targets; the PuzzleBoard pattern, CC0, wrapped round a cylinder) of 48 squares
around and 40 along, 10 mm squares at 200 dpi: small texels, so a square on the dress is many pixels and the dots
stay sharp. Checked here: the flat strip must decode.
"""
import json
import sys

import calib_targets as ct
import cv2
import numpy as np

CIRC, AX, SQ, M, DPI = 48, 40, 10.0, 10.0, 200
page = ct.PageSpec(size=ct.PageSize(kind="custom", width_mm=AX * SQ + 2 * M, height_mm=(CIRC + 2) * SQ + 2 * M), margin_mm=M)
bundle = ct.render_target_bundle(ct.puzzlepole_document(CIRC, AX, SQ, page=page, render=ct.RenderOptions(png_dpi=DPI)))
img = cv2.imdecode(np.frombuffer(bundle.png_bytes, np.uint8), cv2.IMREAD_GRAYSCALE)
cv2.imwrite("puzzlepole.png", img)
target = json.loads(bundle.json_text)["target"]
geo = {"circumference": CIRC, "axial": AX, "square_mm": SQ, "margin_mm": M, "page_mm": [AX * SQ + 2 * M, (CIRC + 2) * SQ + 2 * M],
       "png_px": [img.shape[1], img.shape[0]], "start_row": target["start_row"], "axial_start_col": target["axial_start_col"]}
json.dump(geo, open("puzzlepole.json", "w"), indent=1)
det = ct.detect_puzzleboard(img, params=ct.PuzzleBoardParams.for_board(ct.PuzzleBoardSpec(rows=CIRC + 3, cols=AX + 1, cell_size=SQ)))
print(f"puzzlepole.png {img.shape[1]} x {img.shape[0]}, flat decode {0 if det is None else len(det.corners)} corners")
sys.exit(0 if det is not None and len(det.corners) > 0 else 1)
