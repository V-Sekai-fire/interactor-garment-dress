# interactor-garment-dress

A low-poly dress built as a wearable, welded, skinned garment in Godot CSG
(entities-godot `dev/csg-vertex-attributes`, which carries UVs, colour and
skin weights through the boolean), with every gate checked against a planted
control. It began as spike 6011 in `V-Sekai-fire/garrison-sandbox-fire`
(PR 8) and moved here because it is garment tooling, not part of the MMO
challenge entry; the history was carried over without the reference
thumbnail, which is fetched at run time and never committed.

## Spike 6011: a cute dress with lazy-unwrapped UVs (SolidCraft, then Godot CSG)

Goal: rebuild the look of MinionsArt's "Cute Dress" (Sketchfab, 2018-04-06,
3,572 faces, a 64 x 64 texture, "Lazy Unwrapping") as an original Garrison
garment: parts lofted in SolidCraft, UVs set by a rule instead of unwrapping,
one original 64 x 64 texture, all written by SolidCraft to OpenUSD. The
MinionsArt model is a reference to study, not an input: its files are not
used.

### What the reference shows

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

### Method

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
`solidcraft-cli run dress.json --save dress.sc --chord 1000`.

The UVs and the material are SolidCraft's too (the spike's rule: if
SolidCraft cannot write them, it fails). The script ends with one
`render.surface.import` a part: it embeds our texture in the design, in a
render setup named `Dress`, through a planar frame. A frame maps a point
`p` to `((p - origin)·u / |u|², (p - origin)·v / |v|²)`, and the frames
give the UV rule:

- `u`: the centre of the part's colour column in the texture. The frame's
  `u` is 10⁶ mm long, so across the dress a part's `u` moves under 0.0002
  (a texel is 0.016).
- `v`: the vertex's height along its group's axis (Z, or X for a sleeve), 0
  at the group's top and 1 at its bottom. A hem band's `v` is pinned to the
  middle of its stripe rows.

`file.export` to a `.usdz` with `render_setup: "Dress"` writes each mesh's
`primvars:st` from its frame, a `UsdPreviewSurface` reading the texture, and
the texture itself into the package. No step after SolidCraft touches the
file.

The texture is ours: 64 x 64, one vertical gradient column a colour (navy,
blue, cream, light blue, orange), and stripe rows (navy, cream, orange) at
the bottom of the skirt column.

Shading is our toon shader, MToon, starting with three-vrm: the
`MToonMaterial` of `@pixiv/three-vrm-materials-mtoon` 3.6.1 (MIT, MToon 1.0) on
three.js 0.187.0, drawn in a page. The texture is `map` (sRGB), each part's
shade colour is `shadeColorFactor`, and one white directional light shines.
The libraries are fetched at a pinned version by the spike's harness, not
committed.

### Gate (written before the run)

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

### Work

- [x] Build `solidcraft-cli` and loft one skirt tier from a script.
- [x] Script every part but the bows; export.
- [ ] Script the bows.
- [x] Apply the UV rule and the texture in SolidCraft; export OpenUSD.
- [x] Pass the chart through three-vrm's MToon (level 1).
- [ ] Render the dress with three-vrm's MToon beside the thumbnail and score
  (level 2).

### Level 1 record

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

### Result: SolidCraft failed, Godot CSG carries it

The rule (operator, 2026-12-11): unless the modeller itself writes the UVs
and materials, it fails. SolidCraft failed the spike: its UVs and material
come only from a render setup's projection frames, in a `.usdz` package, and
the operator rejected that path. The build record below stays as the record
of that attempt.

The Godot path uses entities-godot `dev/csg-vertex-attributes` (`e0d23b18bc`,
"Carry UV2, colour and skin weights through CSG booleans").
`dress/gen_dress.mjs` writes the dress as data, each part's rings (mm), its
UV rule and the part it is sewn to, and draws `dress.png`;
`godot/dress_build.gd` builds each part with UVs, UV2 = (part index, 0), its
colour and a skin weight to one of five bones, and unions all 22 in one
`CSGCombiner3D`.

What the screencast of the reference showed, and what the dress does now:

- Cloth: the reference is one-sided cloth drawn double-sided. Ours is cloth
  2.5 mm thick (outer surface, the same rings 2.5 mm in, a rim at each end),
  closed for Manifold and open at the hem, neck and cuffs, drawn
  double-sided (`doubleSided` in the glb).
- UVs: the reference's lazy unwrap is narrow strips in four tall columns,
  overlapping. Ours is the same: four 16 px columns, each part a 6 px strip
  projected from the front (u follows x, or y for a sleeve) running down the
  part (v follows the height, or a sleeve's length). The inner side reads the
  column's second strip, painted darker.
- Shapes: a sailor collar and a bow (knot, two loops, two tails), puffed
  sleeves with ruffled cuffs, a flared pointed peplum, ten deep pleats to a
  scalloped hem and a zigzag petticoat.

Gates, each with a planted control that must fail:

| Gate | Dress | Planted control |
| --- | --- | --- |
| Wearable: a line up the body and along each sleeve crosses no triangle | 0, 0, 0 | `capped` parts: 24, 6, 6 |
| Sewn: each part shares volume with its parent (CSG intersection) | 7 to 4,596 mm^3 | `loose` buttons 5 mm off: 0 |
| No clashes: no other pair of parts shares volume (CSG intersection) | none | `clash` bow loops into the collar |
| Welded: the union is one connected piece | 1 | `loose`: 5 |
| UVs: every vertex's texel is its part's colour | 0 misses | `shift` one column: 11 parts miss |
| Simplified union within 2.5 mm of the full one, at most 3,572 triangles | 3,340, max 2.09 mm | `uncapped` simplifier: 12.9 mm |
| Colour checker through the dress's material (`chart.gd`) | lit 0.31, shade 0.19 | textures read as linear: 18.03, 14.94 |
| UV2 through CSG: the PuzzlePole decodes all round (`puzzle.gd`) | 1,686 corners, 48 of 48 | UV2 dropped: 0 corners |
| Level 2: each region's dE00 to the thumbnail at most 10 | 3.66 to 6.79 | UV rule off: hem bands 26.2, bow 34.1 |
| Silhouette: IoU with the thumbnail's, at equal height | 0.884 | the first shape: 0.639 |

The controls are `godot/dress.gd -- --plant-...` (capped, loose, clash,
shift, uncapped), `level2.gd -- --uv-off` and `puzzle.gd -- --drop-uv2`.

The colour checker is level 1 again, now in Godot: the 24 ColorChecker
Classic patches drawn with the dress's own toon material
(`godot/dress_view.gdshader`: the texture lit, the texture times the shade
colour `#C8B4D2` away from the light, no ambient), read back from a real
window and scored in CIEDE2000 (mean at most 2). The light's energy was found
on the chart: a scan of 0.1 to 1 by 0.01 has its minimum at 0.32, and 1/pi
gives lit 0.31 (max 2.89, cyan's gamut clip) and shade 0.19; the record is
`godot/chart.json`. The viewer and level 2 use that light.

The union is 6,482 triangles; Manifold's cut seams leave fans of thin triangles,
and meshoptimizer (Godot's `SurfaceTool.generate_lod`, error cap 0.0025 of the
dress's size, about 1.4 mm) brings it to 3,340 with smooth normals (the union
comes back with a flat normal on every face, so the normals are dropped before
merging corners and made again after), measured against the full union both ways
by `godot/deviation.py` (trimesh). Godot's own first LOD level has no cap and
moves the sleeves by up to 12.9 mm.

Level 2 (`godot/level2.gd`, records in `level2/`): the dress is drawn with the
checked material and light, from the front, at the thumbnail's 1920 x 1080, then
again as part IDs for exact region masks; each region's mean colour is compared
with the thumbnail inside hand-placed boxes (`level2/regions.json`). The
thumbnail is MinionsArt's public Sketchfab picture of the model, with no licence
given: `level2/fetch_thumbnail.sh` fetches it for the measurement, and it and
every image made from it stay out of the repository. The silhouette check
(`level2/silhouette.py`) cuts the reference's shape with GrabCut. The first
shape matched at IoU 0.639: the reference has hanging puffed sleeves, a short
peplum and a bell skirt, ours had horizontal sleeves, a flared peplum and a wide
cone. Reshaped from the measured half-widths, it is 0.884, and the cream was
darkened to the reference's (`#DCCBB8`; the sleeves were 10.7 before).

![Ours, as level 2 renders it](level2/render-front.png)

Tracing the screencast (`level2/orbit.py`): one thumbnail is one view, and the
screencast's wireframe orbit (17.5 to 25 s) has 147 distinct frames on a clean
background. Each frame's silhouette is cut out and compared with our dress
rendered from 324 angles (`godot/orbit.gd`: every 10 degrees of yaw, pitch -10
to 70, about 15 s), both scaled to unit area. The camera's poses are traced as
one smooth path through all the frames (Viterbi; the best pose frame by frame
jumps between near-mirror views), and it comes out as the reference's
turntable: yaw 140 down through 0 to 240, a look from above near 23 s, then the
front. Our dress: mean IoU 0.875 over the 147 frames (min 0.741, 31 frames
under 0.85); the first shape, its control: 0.661. The worst frames are the
views from above: there the reference's puffed sleeves stand out further, its
hem is rounder (ours shows the pleat points), and our collar and shoulders are
wider. `level2/orbit-orbit-ours.json` holds every frame's pose and score.

The PuzzlePole (`godot/make_puzzlepole.py`, calib-targets 0.18; the
PuzzleBoard pattern, CC0, wrapped seamlessly round a cylinder, 48 squares
around and 40 along, small texels) is put in UV2 on the body's parts, the
channel the CSG patch carries; eight views of the simplified union decode
1,686 corners, each naming its place on the pole, together all 48 positions
round the body. The first try decoded nothing: around the body the strip ran
mirrored, and a PuzzleBoard does not decode mirrored.

![The PuzzlePole in UV2, from 45 degrees](level2/puzzle-45.png)

![The viewer, paper and ink](godot/viewer.png)

![From below, taken over MCP: open hem, hollow skirt and bodice](godot/viewer-below.png)

`godot/viewer.gd` is the warm viewer: one Godot process, 1280 x 720 in the
Chibifire design system, that rebuilds the union and rewrites `dress.glb`
whenever `dress/dress.json` changes, and shows every gate above. It is also
an MCP server: the transport-godot-mcp runtime (`8d00a22`, an autoload)
answers on `http://127.0.0.1:8789/mcp`, so an agent drives the same warm
process (`run_script` on `get_tree()`, which is `viewer.gd`, and
`screenshot`; both pictures were taken that way). It reads one attribute at a
time (texture by UV, part by UV2, vertex colour, bone), has the planted lane
(UV off: the hem stripes go), poses the arms down by their bones, which only
moves the sleeves if the skin weights survived, and looks up through the hem.

Build and run, from an entities-godot checkout of the branch, with the Linux
devshell from entities-godot `dev/linux-devshell` (scons through a shared
object cache in `~/.cache/entities-godot/scons`; a full editor build took
12 min 23 s cold):

```sh
F="git+file://$HOME/src/entities-godot-devshell?shallow=1"
nix develop "$F" -c godot-scons target=editor tests=yes scu_build=yes
node dress/gen_dress.mjs > dress/dress.json
cd godot && ./setup_design.sh
G=<checkout>/bin/godot.linuxbsd.editor.x86_64
"$G" --headless --path . --script dress.gd && python3 check_glb.py
nix develop "$F" -c godot-host "$G" --path . --script chart.gd
nix develop "$F" -c godot-host "$G" --path . --script viewer.gd
```

`godot-host` gives the Nix-built binary the host's GPU and Wayland libraries.
`viewer.gd -- --shot out.png` saves the window and checks that no control
leaves it (`FIT ok` in both schemes; `--observatory` for the dark one).

### Build record

Built on the desk (Fedora, `solidcraft-cli` 0.61.0 from SolidCraft `733da033`,
release, built in 29 min 35 s), with the files in `dress/`:

1. `node gen_dress.mjs > dress.json` writes the command script (16 parts,
   one body a part, then 16 `render.surface.import`) and draws the texture,
   `dress.png` (64 x 64, one gradient column a colour, the hem stripes at the
   bottom of the skirt column).
2. `solidcraft-cli run dress.json --save dress.sc --chord 1000
   --param-check strict` runs in about 1 s with no parameter problems. Its
   only warnings are thin triangles on the hem bands' pleat points.
   `dress.sc` is SolidCraft's own format (a `solidcraft-container/1` ZIP:
   the parametric document with its 62 steps, the render setup with the
   texture embedded, and a saved model), to edit the dress in SolidCraft
   again. Two runs differ only in the step timings its saved model records.
3. `solidcraft-cli run export.json --in dress.sc` (`export.json`: one
   `file.export` to `dress.usdz` with `render_setup: "Dress"` and
   `chord: 1000`) writes `dress.usdz`, the
   intermediate: OpenUSD, Z up, metres, root prim `dress`, one `Xform` a part
   named as in SolidCraft, each with its mesh, SolidCraft's exact
   `BrepArray`, `primvars:st` and a bound `UsdPreviewSurface`, and
   `dress.png` packaged. Pixar's `usd-core` finds 16 meshes, 1,168 triangles
   (the reference has 3,572 faces), each with a UV a vertex. Two exports
   write the same bytes.
4. `uvx --with selenium python snap.py out.png [query]` draws `dress.usdz`
   through three.js's `USDLoader` with three-vrm's MToon as the chart passed
   it (`index.html`, `view.js`), from the package's own UVs and texture.
   Serve this spike's folder (`python3 -m http.server`) and open
   `dress/index.html`.

| Front | From behind, three quarters |
| --- | --- |
| ![front](dress/render-front.png) | ![back](dress/render-back-quarter.png) |

What it shows: the overskirt's pleats and the petticoat's zigzag are
geometry, and the hem bands' navy, cream and orange stripes come from the
texture's skirt column through SolidCraft's UVs, not from separate
materials. `index.html?uv=mid` is the planted lane: every vertex of a part
at its column's middle row. With SolidCraft's UVs the hem region shows navy,
cream and orange (12,744, 9,771 and 1,944 pixels); with `uv=mid` it shows no
navy or orange (the hem is plain skirt blue, and the 8,795 cream pixels are
the petticoat).

- The first export, one smooth loft a part at the default chord, was a
  9.3 MB OBJ; ruled rows at `--chord 1000` give the triangle count above.
- The petticoat first started above the hem (z 140) and showed through the
  hem's pleat troughs; it now starts inside the last band (z 64).
- SolidCraft writes the UVs and texture only into a `.usdz` package with a
  render setup; a plain `.usda` export has neither.

Not measured: level 2. It needs the reference thumbnail, which is not on the
desk, and masks for its regions.
