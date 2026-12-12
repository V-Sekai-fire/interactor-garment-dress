# Spike 6011: a cute dress remade in SolidCraft, with lazy-unwrapped UVs

Goal: rebuild the look of MinionsArt's "Cute Dress" (Sketchfab, 2018-04-06,
3,572 faces, a 64 x 64 texture, "Lazy Unwrapping") as an original Garrison
garment: parts lofted in SolidCraft, UVs set by a rule instead of unwrapping,
one original 64 x 64 texture, baked to glTF. The MinionsArt model is a
reference to study, not an input: its files are not used.

## What the reference shows

Studied from the Sketchfab Model Inspector (a screencast scrubbed with contact
sheets, 2026-12-11):

- Low poly, four-sided faces in regular rows and rings. The overskirt is about
  five rows from waist to hem; its hem ring zigzags in and out, so the pleats
  are geometry.
- Under it, a shorter and wider petticoat whose edge is a jagged polygon of
  about 16 points; over the hip, a short peplum with two points at the front.
- A bodice of about eight rings with a scoop neckline and a button placket
  (four buttons); puffed short sleeves with a cuff band; bows at the collar and
  cuffs (two loops and two tails each).
- UVs: every island is a tall strip almost zero wide, in a few narrow columns
  of the texture. A part's faces sit on one column (its colour) and run down
  it (its gradient); the skirt's hem crosses the column's striped rows, which
  gives the hem bands.

## Method

| Part | SolidCraft |
| --- | --- |
| Overskirt | `surface.loft` from a waist polygon to a pleated hem star |
| Hem bands | four `surface.loft` bands that carry on the pleats |
| Petticoat | `surface.loft` from a ring tucked in the hem to a jagged star |
| Peplum | `surface.loft` from a ring to a polygon pointed at the front |
| Bodice | `surface.loft` of elliptical polygon sections |
| Sleeves | `surface.loft` of a puff profile's rings; a lofted cuff band |
| Buttons | `solid.cylinder`, four on the placket |
| Bows | lofted loops and thin tails (not scripted yet) |

Sections are closed polylines (`sketch.line` with `closed: true`) on offset
planes. A part of more than two sections is lofted one pair of neighbouring
sections at a time and the rows sewn into one body (`surface.stitch`), so each
row is ruled, flat quads in rows like the reference's, where a loft through
all the sections at once is one smooth surface. With `--chord 1000` each ruled
quad exports as two triangles.
The script runs headless:
`solidcraft-cli run dress.json --out dress.obj --chord 1000`.

The UV rule, applied by the bake to each part's vertices:

- `u`: the centre of the part's colour column in the texture.
- `v`: the vertex's height along the part's axis, 0 at its top and 1 at its
  bottom; the overskirt's last rows cross the striped rows of its column.

The texture is ours: 64 x 64, one vertical gradient column a colour (navy,
blue, cream, white, gold, light blue), and stripe rows (navy, white, orange)
at the bottom of the skirt column.

Shading is our toon shader, MToon, starting with three-vrm: the
`MToonMaterial` of `@pixiv/three-vrm-materials-mtoon` 3.6.1 (MIT, MToon 1.0) on
three.js 0.187.0, drawn in a page. The texture is `map` (sRGB), each part's
shade colour is `shadeColorFactor`, and one white directional light shines.
The libraries are fetched at a pinned version by the spike's harness, not
committed.

## Gate (written before the run)

Colour is held to the colour checker rule (the `toon-to-pbr-chart` method):
nothing is scored against the reference until the renderer passes the chart.

Level 1, the chart through three-vrm's MToon:

- [x] Success: the 24 patches of the ColorChecker Classic (Lab D50, the
  Lab-consistent sRGB column of `colorchecker2005.csv`), each a 4 x 4 sRGB
  texture used as `map` and `shadeMultiplyTexture` with `color` white and the
  dress's shade colour as `shadeColorFactor`, drawn lit (light from the front)
  and shaded (light from behind), one page load a configuration, read back
  from the canvas: CIEDE2000 mean at most 2 for both, against the patch (lit)
  and the patch times the shade colour in linear light (shade). The light's
  intensity for three.js is found on this chart, not copied from Godot.
- [x] Planted lane: the patch textures left in linear colour space (no
  `colorSpace = SRGBColorSpace`) must miss.

Level 2, the dress, only after level 1 passes:

- [ ] Success: rendered with three-vrm's MToon from the reference
  thumbnail's camera, the
  mean CIEDE2000 of each region (bodice, skirt, hem bands, sleeves, petticoat,
  bow) to the same region of the thumbnail is at most 10, and the dress has at
  most 3,572 triangles.
- [ ] Planted lane: the same mesh with the UV rule off (every vertex of a part
  at its column's middle row) must miss the colour target on the hem bands.

## Work

- [x] Build `solidcraft-cli` and loft one skirt tier from a script.
- [x] Script every part but the bows; export.
- [ ] Script the bows.
- [x] Apply the UV rule and draw the texture; bake to glTF.
- [x] Pass the chart through three-vrm's MToon (level 1).
- [ ] Render the dress with three-vrm's MToon beside the thumbnail and score
  (level 2).

## Level 1 record

Measured on the desk (Fedora, headless Firefox through geckodriver, three.js
r187, `@pixiv/three-vrm-materials-mtoon` 3.6.1, shade colour `#C8B4D2`,
`MToonMaterial` defaults otherwise), with `chart/run_chart.py`:

| Lane | Light | Textures | Mean dE00 | Max dE00 |
| --- | --- | --- | --- | --- |
| lit | front | sRGB | 0.31 | 2.89 (18 cyan) |
| shade | behind | sRGB | 0.19 | 0.52 (1 dark skin) |
| planted lit | front | linear | 18.03 | 28.28 |
| planted shade | behind | linear | 14.95 | 20.08 |

- The intensity found on the chart is pi (3.1416): three.js lights are
  physical, and MToon's lit term carries Lambert's 1/pi. On a scan of 0.5 to
  2.0 by 0.05 the lit mean falls from 28.6 to 8.6; pi gives 0.31.
- Cyan's 2.89 is its gamut clip: the patch is outside sRGB and the CSV marks
  it so. Every other patch is under 0.75.
- Both success lanes pass (mean at most 2) and both planted lanes miss.

Run it again: `npm install` in `chart/` (pinned in `chart/package.json`, not
committed), then `uvx --with selenium python run_chart.py` with geckodriver on
`PATH`.

## Build record

Built on the desk (Fedora, `solidcraft-cli` 0.61.0 from SolidCraft `733da033`,
release, built in 29 min 35 s), with the files in `dress/`:

1. `node gen_dress.mjs > dress.json` writes the command script (16 parts, one
   body a part) and the part list with each part's colour.
2. `solidcraft-cli run dress.json --save dress.sc --out dress.obj
   --chord 1000 --param-check strict` runs in about 1 s with no parameter
   problems, then `solidcraft-cli run --in dress.sc --out solidcraft.usda
   --chord 1000` exports the saved design. Their only warnings are thin
   triangles on the hem bands' pleat points. `dress.sc` is SolidCraft's own
   format (a `solidcraft-container/1` ZIP: the parametric document with its
   62 steps, and a saved model), to edit the dress in SolidCraft again. Two
   runs differ only in the step timings its saved model records.
   `solidcraft-cli eval` gives the same 16 bodies by name, 316 faces and
   390,008 mm² of area for `dress.json` and `dress.sc`.
3. `uvx --with usd-core python bake.py` applies the UV rule, draws the
   64 x 64 texture (`dress.png`) and writes two files:
   - `dress.gltf`: 16 parts, 1,396 triangles (the reference has 3,572
     faces), one material, nearest filtering.
   - `dress.usda`, the intermediate: SolidCraft's OpenUSD stage as text
     (Z up, metres, root prim `dress`, one `Xform` a part named as in
     SolidCraft, each a `Mesh` and SolidCraft's exact `BrepArray`) with the
     UV rule added as `primvars:st` on every mesh and one `UsdPreviewSurface`
     material reading `dress.png` bound to every part. Pixar's `usd-core`
     finds 16 meshes (1,168 triangles: SolidCraft meshes the USD itself),
     each bound to the material with a UV a vertex.

   Two bakes write the same bytes. `dress.obj` and `solidcraft.usda`, the
   inputs `bake.py` reads, are not committed.
4. `uvx --with selenium python snap.py out.png [yaw]` draws `dress.gltf` with
   three-vrm's MToon as the chart passed it (`index.html`, `view.js`).
   `usd.html` draws `dress.usda` the same way through three.js's
   `USDLoader`, from the stage's own UVs and material; it looks the same.
   Serve this spike's folder (`python3 -m http.server`) and open
   `dress/usd.html`. `dress/usd.html?uv=mid` is the planted lane: every
   vertex of a part at its column's middle row. With the stage's UVs, the
   hem region shows navy, orange and cream stripes (12,744, 4,643 and 7,377
   pixels); with `uv=mid` it shows no navy or orange at all (the hem is
   plain skirt blue, and the 8,795 cream pixels are the petticoat), so the
   stripes come from the UVs reading the texture.

| Front | From behind, three quarters |
| --- | --- |
| ![front](dress/render-front.png) | ![back](dress/render-back-quarter.png) |

What it shows: the hem bands' navy, cream and orange stripes come from the
texture's skirt column through the UV rule, not from separate materials, and
the overskirt's pleats and the petticoat's zigzag are geometry.

- The first export, one smooth loft a part at the default chord, was a
  9.3 MB OBJ; ruled rows at `--chord 1000` give the 1,396 triangles above.
- The petticoat first started above the hem (z 140) and showed through the
  hem's pleat troughs; it now starts inside the last band (z 64).

Not measured: level 2. It needs the reference thumbnail, which is not on the
desk, and masks for its regions.
